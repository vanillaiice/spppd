local h = require("tests.harness")
local Race = require("src.sim.race")
local AI = require("src.ai_controller")
local ReverseDriver = require("src.sim.reverse_driver")
local RemoteDriver = require("src.sim.remote_driver")
local Track = require("src.sim.track")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local config = require("src.config")
local laugh = require("src.laugh")
local car_view = require("src.render.car_view")

local M, DT = config.METER, config.PHYSICS_DT

-- A one-lap race with the player 20 m short of the flag, `turn` radians off the
-- way round, doing `speed` m/s towards it.
local function nearlyHome(opts)
  local track = Track.new(catalog.find(opts.track or "mirage").def)
  local race = Race.new({ mode = opts.mode or "race", track = track, laps = 1, opponents = opts.opponents or 1,
    spec = opts.spec or garage[1], assist = opts.assist or "arcade", seed = 7, startDelay = 0 })
  race:step(DT)
  local car = race.player
  local index = track.count - math.floor(20 / config.SAMPLE_SPACING)
  local s = track.samples[index]
  car.body:setPosition(s.x, s.y)
  car.body:setAngle(math.atan2(s.ty, s.tx) + (opts.turn or math.pi))
  car.body:setLinearVelocity(s.tx * opts.speed * M, s.ty * opts.speed * M)
  car.body:setAngularVelocity(0)
  local _, at = track:locate(s.x, s.y, index)
  car.trackIndex, car.trackS, car.distance = index, at, at
  car.driver = { update = function() end }
  return race, car
end

local function finish(race, car)
  for _ = 1, 10 / DT do
    race:step(DT)
    if car.finished then return end
  end
  error("never took the flag")
end

-- The nose against the way round: -1 is dead backwards.
local function facing(race, car)
  local s, a = race.track.samples[car.trackIndex], car.body:getAngle()
  return math.cos(a) * s.tx + math.sin(a) * s.ty
end

local function reversing(car) return getmetatable(car.driver) == ReverseDriver end

h.describe("backwards", function()
  h.it("first home tail first is a backwards win, and the car backs on", function()
    local race, car = nearlyHome({ speed = 20 })
    finish(race, car)
    h.assertTrue(car.backwardsWin and reversing(car))
    race:destroy()
  end)

  h.it("nose first, sideways, second or alone isn't", function()
    for _, case in ipairs({ { turn = 0 }, { turn = math.pi / 2 }, { second = true }, { opponents = 0 } }) do
      case.speed = 20
      local race, car = nearlyHome(case)
      if case.second then
        for _, other in ipairs(race.cars) do
          if other ~= car then other.finished, other.finishTime = true, 0 end
        end
      end
      finish(race, car)
      h.assertTrue(not car.backwardsWin and not reversing(car))
      race:destroy()
    end
  end)

  h.it("a rival online who does it is seen doing it", function()
    local race, car = nearlyHome({ speed = 20 })
    local other = race.cars[1] == car and race.cars[2] or race.cars[1]
    local s = race.track.samples[1]
    local state = { x = s.x, y = s.y, vx = 0, vy = 0, a = math.atan2(s.ty, s.tx) + math.pi, steer = 0, rpm = 1000,
      throttle = 0, brake = 0, gear = 1, finish = 50 }
    other.trackIndex = 1
    other.body:setPosition(s.x, s.y)
    other.body:setAngle(state.a)
    other.remote = true
    RemoteDriver.new(function() return state, 0 end):update(other, race, DT)
    h.assertTrue(other.finished and other.backwardsWin)
    race:destroy()
  end)

  -- Slid over the line and reversed over it, in every car.
  local tracks = catalog.builtin()
  for _, assist in ipairs({ "arcade", "sport", "sim" }) do
    for _, speed in ipairs({ 8, 45 }) do
      h.it("every car backs up through the flashes, then drives off, from " .. speed .. " m/s in " .. assist, function()
        local bad, slowest = {}, 0
        for i, spec in ipairs(garage) do
          local track = tracks[(i - 1) % #tracks + 1].name
          local race, car = nearlyHome({ speed = speed, spec = spec, assist = assist, track = track, opponents = 0 })
          -- Alone, so nothing else is in the way: this is about the driving.
          car.backwardsWin = true
          car.driver = ReverseDriver.new(race.track, car)
          finish(race, car)
          local why, flashing = nil, 0
          while not why and reversing(car) and not car.driver.turning do
            race:step(DT)
            flashing = flashing + DT
            if facing(race, car) > -0.3 then why = "turned round early" end
            if car.offTrack then why = "left the road" end
            if flashing > 12 then why = "never stopped reversing" end
          end
          if not why and flashing < laugh.LENGTH then why = "stopped reversing early" end
          -- Then it turns round and drives off.
          local turning = 0
          while not why and not (facing(race, car) > 0.9 and car:getSpeed() > 10) do
            race:step(DT)
            turning = turning + DT
            if car.offTrack then why = "turned off the road" end
            if turning > 8 then why = "never drove off" end
          end
          slowest = math.max(slowest, turning)
          for _ = 1, why and 0 or 2 / DT do race:step(DT) end
          if not why and (facing(race, car) < 0.7 or car:getSpeed() < 5) then why = "didn't drive on" end
          if why then bad[#bad + 1] = spec.id .. " on " .. track .. " " .. why end
          race:destroy()
        end
        print(string.format("        turned round and away in %.1f s at most", slowest))
        h.assertEq(table.concat(bad, ", "), "")
      end)
    end
  end

  h.it("a field at racing speed gets past a car backing up and turning round, and home", function()
    local race, car = nearlyHome({ speed = 20, opponents = 5 })
    local track, back = race.track, 60
    for _, other in ipairs(race.cars) do
      if other ~= car then
        back = back + 45
        local index = car.trackIndex - math.floor(back / config.SAMPLE_SPACING)
        local s = track.samples[index]
        other.body:setPosition(s.x, s.y)
        other.body:setAngle(math.atan2(s.ty, s.tx))
        other.body:setLinearVelocity(s.tx * 40 * M, s.ty * 40 * M)
        local _, at = track:locate(s.x, s.y, index)
        other.trackIndex, other.trackS, other.distance = index, at, at
      end
    end
    for _ = 1, 40 / DT do race:step(DT) end
    for _, other in ipairs(race.cars) do h.assertTrue(other.finished, other.name .. " got home") end
    h.assertTrue(car.backwardsWin and facing(race, car) > 0.7, "driving on as usual by then")
    race:destroy()
  end)

  h.it("turned round, the ordinary AI has it", function()
    local race, car = nearlyHome({ speed = 20 })
    finish(race, car)
    local s = race.track.samples[car.trackIndex]
    car.body:setAngle(math.atan2(s.ty, s.tx))
    for _ = 1, 1 / DT do race:step(DT) end
    h.assertEq(getmetatable(car.driver), AI)
    h.assertTrue(not car.input.handbrake)
    race:destroy()
  end)

  h.it("the laugh flashes right, left, right, left, both, both, and gives the lights back", function()
    for _, lit in ipairs({ true, false }) do
      local car = { backwardsWin = true, lowBeam = lit, highBeam = false }
      local seen, last, t = {}, nil, 0
      while t < 3 do
        laugh.step(car, 1 / 60)
        local left, right = car_view.headlamps(car)
        local lamps = car.wink and (left > 0 and "L" or "") .. (right > 0 and "R" or "")
        if lamps and lamps ~= last and lamps ~= "" then seen[#seen + 1] = lamps end
        last = lamps
        t = t + 1 / 60
      end
      h.assertEq(table.concat(seen, " "), "R L R L LR LR")
      h.assertEq(car.wink, nil)
      local left, right, high = car_view.headlamps(car)
      h.assertEq(left, lit and 1 or 0)
      h.assertEq(right, lit and 1 or 0)
      h.assertEq(high, false, "on the beam it was on")
    end
  end)
end)
