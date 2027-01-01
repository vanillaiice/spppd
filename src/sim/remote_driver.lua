-- Moves the other player's car from network updates. Packets arrive 20 times
-- a second and some time after they were sent, so the car is steered towards
-- where it should be by now: on from where the packet had it, round the bend it
-- was in, by as long as the packet took to get here and has been here since.
local dynamics = require("src.sim.dynamics")
local config = require("src.config")

local RemoteDriver = {}
RemoteDriver.__index = RemoteDriver

-- Seconds without a packet that a car keeps rolling for, as connections and servers
-- freeze for a moment all the time, and then that it takes to come to a stop.
local COAST = 0.5
local COAST_STOP = 0.5
local MAX_BEND = 0.3            -- seconds its turning and braking are taken to go on for
-- Nearer another car than the first of these, a car is carried straight on and only
-- catches up gently: a shove looks like a bend, and following it would throw them
-- into each other. Past the second it's in clear air.
local AIR_NONE, AIR_CLEAR = 6 * config.METER, 12 * config.METER
local SNAP_DISTANCE = 300
-- How fast it closes on where it should be, a share of the gap a second. The car
-- is steered there by its speed, not put there, so Box2D sees a car that moves
-- and can push back. Put there every step, it would be shoved off and land back
-- inside us, and each screen's own car would be hammered by one that always wins.
local FOLLOW_RATE = 12
-- And the most that can add to its own speed, or take off it: in m/s, or a share of
-- the gap a second when it's a long way out. Near another car it's held to far less,
-- as a car catching up after a freeze would ram them with all of it.
local CATCH_UP, CATCH_UP_RATE = 5 * config.METER, 1
local CATCH_UP_NEAR = 1.5 * config.METER
-- Touching us, it closes more gently: where they are by now is a guess, and
-- chasing it hard when it's inside our door hammers us. Their speed still counts
-- in full, so a ram is a ram. Any higher than this and the odd lean is a crash
-- (tests/test_rivals.lua).
local TOUCH_RATE = 0.5
local TOUCH_HOLD = 0.15  -- seconds a touch counts for, as contact flickers
local NEAR_GAP = 0.5 * config.METER  -- this close side by side counts as touching
local GHOST_HOLD = 0.2  -- seconds, so it outlasts the gap between packets
-- Once it's coming to a stop it's only a guess, and would be a wall in front of
-- whoever is on its bumper. It's a ghost until they're back or gone.
local GONE_GHOST = COAST
-- Silent this long, an ELIMINATION stops waiting to hear whether they crossed.
local LOST = 3

-- How clear of other cars it is, 0 to 1, both at x, y where it's drawn and at tx, ty
-- where its packets put it.
local function clearAir(car, race, x, y, tx, ty)
  local nearest = math.huge
  for _, other in ipairs(race and race.cars or {}) do
    if other ~= car and other.body then
      local ox, oy = other.body:getPosition()
      nearest = math.min(nearest, (tx - ox) ^ 2 + (ty - oy) ^ 2, (x - ox) ^ 2 + (y - oy) ^ 2)
    end
  end
  return math.max(0, math.min(1, (math.sqrt(nearest) - AIR_NONE) / (AIR_CLEAR - AIR_NONE)))
end

-- `source()` returns the latest state and how long ago it came, or nil. The state
-- may also say how long it was on its way (`travel`) and the bend it was in
-- (`ax`, `ay`, `turn`), as network.stateOf's do.
function RemoteDriver.new(source)
  return setmetatable({ source = source }, RemoteDriver)
end

function RemoteDriver:update(car, race, dt)
  local state, age = self.source()
  if not state then return end
  age = age or 0
  -- Past this the driver has stopped sending, so don't carry them off the road: they
  -- roll to a stop from where they'd got to, rather than stop dead in front of someone.
  local stale = age > COAST
  local stopping = math.max(0, math.min(COAST_STOP, age - COAST))
  local ahead = (state.travel or 0) + math.min(age, COAST) + stopping - stopping * stopping / (2 * COAST_STOP)
  local vx, vy, turn = state.vx, state.vy, 0
  local tx, ty, ta = state.x + vx * ahead, state.y + vy * ahead, state.a
  local body = car.body
  local x, y = body:getPosition()
  local air = clearAir(car, race, x, y, tx, ty)
  local follow = state.ax and air or 0
  if follow > 0 then
    local ax, ay = state.ax * follow, state.ay * follow
    local bend = math.min(ahead, MAX_BEND)
    -- Braking ends at a standstill, not in reverse.
    local along = vx * ax + vy * ay
    if along < 0 then bend = math.min(bend, (vx * vx + vy * vy) / -along) end
    vx, vy = vx + ax * bend, vy + ay * bend
    tx, ty = tx + ax * bend * (ahead - bend / 2), ty + ay * bend * (ahead - bend / 2)
    turn = state.turn * follow
    ta = ta + turn * bend
  end
  local rolling = 1 - stopping / COAST_STOP
  vx, vy, turn = vx * rolling, vy * rolling, turn * rolling

  local dx, dy = tx - x, ty - y
  local a = body:getAngle()
  local da = (ta - a + math.pi) % (math.pi * 2) - math.pi
  self.touching = car.touchedCar and TOUCH_HOLD or math.max(0, (self.touching or 0) - dt)
  car.touchedCar = false
  -- About to touch counts too: their packets can put them in our door before
  -- Box2D has had a touch to report, and chasing that hard is the first hammer.
  if self.touching == 0 and race and race.cars then
    for _, other in ipairs(race.cars) do
      if other ~= car and other.body then
        local ox, oy = other.body:getPosition()
        local near = (car.width + other.width) / 2 + NEAR_GAP
        if (tx - ox) ^ 2 + (ty - oy) ^ 2 < near * near then self.touching = dt break end
      end
    end
  end
  if dx * dx + dy * dy > SNAP_DISTANCE * SNAP_DISTANCE then
    -- Back on the road after a reset, or a long way out: no point driving there.
    body:setPosition(tx, ty)
    body:setAngle(ta)
    body:setLinearVelocity(vx, vy)
    body:setAngularVelocity(0)
  else
    local rate = self.touching > 0 and TOUCH_RATE or FOLLOW_RATE
    local gap = math.sqrt(dx * dx + dy * dy)
    local most = CATCH_UP_NEAR + (math.max(CATCH_UP, gap * CATCH_UP_RATE) - CATCH_UP_NEAR) * air
    local close = gap * rate > most and most / gap or rate
    body:setLinearVelocity(vx + dx * close, vy + dy * close)
    body:setAngularVelocity(turn + da * rate)
  end

  local model = car.model
  model.steer, model.rpm, model.throttle, model.brake = state.steer, state.rpm, state.throttle, state.brake
  model.gear = math.max(1, state.gear)
  model.reverse = state.reverse or false
  model.boostState = state.boost and "active" or "ready"
  for _, wheel in ipairs(model.wheels) do wheel.slide = state.slide or 0 end
  -- How far sideways it is, for its tyres' sound under braking.
  local along = vx * math.cos(ta) + vy * math.sin(ta)
  local across = math.abs(vy * math.cos(ta) - vx * math.sin(ta))
  model.slideAngle = across > config.METER and math.atan2(across, math.abs(along)) or 0
  dynamics.showBurnout(model, math.sqrt(vx * vx + vy * vy) / config.METER)
  car.horn = state.horn or false
  -- Their game put them back on the road, so they're a ghost there. Solid here,
  -- they'd be a stopped car on the racing line that only this driver can hit.
  if state.ghost and not stale or age > GONE_GHOST then car:ghost(GHOST_HOLD) end
  -- Wrecked on their screen: only for the smoke and the dent, as their game
  -- judges the wreck itself.
  car.remoteWreck = state.wreck and not stale or false
  if state.lowBeam ~= nil then car.lowBeam, car.highBeam = state.lowBeam, state.highBeam end

  -- Their own game counts their laps. A copy worked out from a smoothed position
  -- here would disagree with it, and each screen would show a different result.
  -- Their place and gap are as late as their car was, so they're brought up to now
  -- the same way; their laps are only ever what they said.
  if state.distance then
    car.distance = state.distance + (car.finished and 0 or along * ahead)
    car.lapsDone = math.max(car.lapsDone, math.floor(state.distance / race.track.length))
  end
  -- When they crossed the line, and how late in the race their game last said
  -- so, on the race clock everyone shares: ELIMINATION's knockouts come from
  -- these. Silent too long, they're taken as not across.
  if state.lap and state.lap > 0 then car.crossed[state.lap] = state.lapAt end
  if state.seen then car.seen = math.max(car.seen or 0, state.seen) end
  if age > LOST then car.seen = math.max(car.seen or 0, race.time) end
  if state.finish and state.finish > 0 and not car.finished then
    car.finished = true
    car.finishTime = state.finish
    race:tookFlag(car)
  end
end

return RemoteDriver
