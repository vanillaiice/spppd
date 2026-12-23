-- Moves the other player's car from network updates. Packets arrive 20 times
-- a second, so the car is steered towards where it should be by now.
local dynamics = require("src.sim.dynamics")
local config = require("src.config")

local RemoteDriver = {}
RemoteDriver.__index = RemoteDriver

local MAX_EXTRAPOLATION = 0.25
local SNAP_DISTANCE = 300
-- How fast it closes on where it should be, a share of the gap a second. The car
-- is steered there by its speed, not put there, so Box2D sees a car that moves
-- and can push back. Put there every step, it would be shoved off and land back
-- inside us, and each screen's own car would be hammered by one that always wins.
local FOLLOW_RATE = 12
-- Touching us, it closes more gently: their game had them beside us, ours has
-- them a packet late, and chasing that hard drives them into our door.
local TOUCH_RATE = 2
local TOUCH_HOLD = 0.15  -- seconds a touch counts for, as contact flickers
local NEAR_GAP = 0.5 * config.METER  -- this close side by side counts as touching
local GHOST_HOLD = 0.2  -- seconds, so it outlasts the gap between packets
-- Silent this long, the driver has lost their connection, and their car would
-- sit on the road as a wall. It's a ghost until they're back or gone.
local GONE_GHOST = 1
-- Silent this long, an ELIMINATION stops waiting to hear whether they crossed.
local LOST = 3

-- `source()` returns the latest state and its age in seconds, or nil.
function RemoteDriver.new(source)
  return setmetatable({ source = source }, RemoteDriver)
end

function RemoteDriver:update(car, race, dt)
  local state, age = self.source()
  if not state then return end
  age = age or 0
  -- Past this the driver has stopped sending, so don't carry them off the road.
  local stale = age > MAX_EXTRAPOLATION
  local vx, vy = stale and 0 or state.vx, stale and 0 or state.vy

  local body = car.body
  local x, y = body:getPosition()
  local tx = state.x + vx * age
  local ty = state.y + vy * age
  local dx, dy = tx - x, ty - y
  local a = body:getAngle()
  local da = (state.a - a + math.pi) % (math.pi * 2) - math.pi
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
    body:setAngle(state.a)
    body:setLinearVelocity(vx, vy)
    body:setAngularVelocity(0)
  else
    local rate = self.touching > 0 and TOUCH_RATE or FOLLOW_RATE
    body:setLinearVelocity(vx + dx * rate, vy + dy * rate)
    body:setAngularVelocity(da * rate)
  end

  local model = car.model
  model.steer, model.rpm, model.throttle, model.brake = state.steer, state.rpm, state.throttle, state.brake
  model.gear = math.max(1, state.gear)
  model.reverse = state.reverse or false
  model.boostState = state.boost and "active" or "ready"
  for _, wheel in ipairs(model.wheels) do wheel.slide = state.slide or 0 end
  -- How far sideways it is, for its tyres' sound under braking.
  local along = math.abs(vx * math.cos(state.a) + vy * math.sin(state.a))
  local across = math.abs(vy * math.cos(state.a) - vx * math.sin(state.a))
  model.slideAngle = across > config.METER and math.atan2(across, along) or 0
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
  if state.distance then
    car.distance = state.distance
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
