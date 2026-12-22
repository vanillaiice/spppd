local h = require("tests.harness")
local dynamics = require("src.sim.dynamics")
local Race = require("src.sim.race")
local AI = require("src.ai_controller")
local RemoteDriver = require("src.sim.remote_driver")
local Track = require("src.sim.track")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local config = require("src.config")
local touch = require("src.touch")
local input = require("src.input")
local settings = require("src.settings")

local DT = config.PHYSICS_DT
local M = config.METER

local function run(race, seconds, stop)
  local steps = math.floor(seconds / DT)
  for i = 1, steps do
    race:step(DT)
    if stop and stop(race) then return i * DT end
  end
  return seconds
end

local function checkFinite(race)
  for _, car in ipairs(race.cars) do
    local x, y = car.body:getPosition()
    assert(x == x and y == y and math.abs(x) < 1e6, "car left the universe: " .. tostring(x))
  end
end

-- Puts a bot's decisions through the real on-screen stick: its steering becomes
-- a thumb position, its braking a pull down, and auto gas does the rest.
local function thumbOn(bot)
  local thumb = {}
  local layout = touch.layout(1280, 720)
  local radius, rest = layout.radius, layout.rest
  local unCurve = function(steer)
    local curved = math.abs(steer) ^ (1 / 1.6) * 0.92 + 0.08
    return steer == 0 and 0 or curved * (steer > 0 and 1 or -1)
  end
  function thumb.update(_, car, race, dt)
    bot:update(car, race, dt)
    local want = car.input
    local pull = want.brake > 0.05 and 0.3 + want.brake * 0.7 or 0
    touch.moved(1, rest.x + unCurve(want.steer) * radius, rest.y + pull * radius)
    input.applyTo(want, false)
    touch.applyTo(want)
  end
  return thumb
end

-- Puts a keyboard-style bot through the on-screen buttons: one thumb on the
-- arrows, rocking or lifting, and the other on brake.
local function buttonsOn(bot)
  local thumb = {}
  local layout = touch.layout(1280, 720)
  local function find(action)
    for _, b in ipairs(layout.buttons) do
      if b.action == action then return b end
    end
  end
  local left, right, brake = find("steerLeft"), find("steerRight"), find("brake")
  local side, braking = 0, false
  function thumb.update(_, car, race, dt)
    bot:update(car, race, dt)
    local want = car.input
    local steer = want.steer > 0 and 1 or (want.steer < 0 and -1 or 0)
    if steer ~= side then
      if side ~= 0 and steer ~= 0 then
        local to = steer < 0 and left or right
        touch.moved(1, to.x, to.y)
      elseif steer == 0 then
        touch.released(1)
      else
        local to = steer < 0 and left or right
        touch.pressed(1, to.x, to.y, 1280, 720)
      end
      side = steer
    end
    if (want.brake > 0) ~= braking then
      braking = want.brake > 0
      if braking then touch.pressed(2, brake.x, brake.y, 1280, 720) else touch.released(2) end
    end
    input.applyTo(want, false)
    touch.applyTo(want)
  end
  return thumb
end

-- Drive the player with a bot and report how the laps went.
local function botLaps(entry, spec, laps, opts)
  opts = opts or {}
  local track = Track.new(entry.def)
  local crashes = 0
  local race = Race.new({ mode = "race", track = track, laps = laps, opponents = 0,
    spec = spec, assist = opts.assist or "arcade", seed = 7, startDelay = 0.5,
    onCrash = function() crashes = crashes + 1 end })
  race.player.driver = AI.new(track, race.player, {
    skill = opts.skill or 1.0, digital = opts.digital, reaction = opts.reaction,
  })
  if opts.thumb then race.player.driver = opts.thumb(race.player.driver) end
  local respawns = 0
  local realRespawn = race.respawn
  race.respawn = function(self, car) respawns = respawns + 1 return realRespawn(self, car) end
  local offSteps = 0
  run(race, 600, function(r)
    -- Sat wrecked in the run-off isn't running wide.
    if r.player.offTrack and not r.player.wreck then offSteps = offSteps + 1 end
    return r.player.finished
  end)
  local car = race.player
  local result = {
    finished = car.finished, time = car.finishTime, best = car.bestLap,
    last = car.lastLap, respawns = respawns, crashes = crashes, offSeconds = offSteps * DT, laps = car.lapsDone,
  }
  race:destroy()
  return result
end

h.describe("race", function()
  h.it("a car touching a barrier is marked for the sound of grinding, one on the road isn't", function()
    local track = Track.new(catalog.find("mirage").def)
    local race = Race.new({ mode = "race", track = track, laps = 1, opponents = 0, spec = garage[3],
      seed = 7, startDelay = 0 })
    local car = race.player
    run(race, 0.2)
    h.assertTrue(not car.scraped, "nothing to touch on the grid")
    local post = track.barrierL[40]
    car:teleport(post.x, post.y, 0)
    run(race, 0.1)
    h.assertTrue(car.scraped, "too gentle to be an impact, but it's touching")
    race:destroy()
  end)

  h.it("braking into a bend starts earlier than on a straight: turning takes grip from stopping", function()
    local track = Track.new(catalog.find("boat").def)
    local opts = { mu = 1.6, vmax = 90, brake = 10, accel = 6 }
    local plain = track:speedProfile(opts)
    opts.trail = 0.35
    local shared = track:speedProfile(opts)
    local slower, faster = 0, 0
    for i = 1, track.count do
      if shared[i] < plain[i] - 0.01 then slower = slower + 1 end
      if shared[i] > plain[i] + 0.01 then faster = faster + 1 end
    end
    h.assertTrue(slower > 0, "somewhere the corner leaves less to brake with")
    h.assertEq(faster, 0, "and nowhere more")
  end)

  -- Where the AI ran four wheels off once a lap after the 4.7 redraw: it braked as
  -- hard into a bend as on a straight, and at full lock it brakes at a third.
  for _, pair in ipairs({ { "boat", "rocket" }, { "boat", "wedge" }, { "highlands", "rocket" }, { "temple", "boxer" },
    { "temple", "rocket" } }) do
    h.it("the AI keeps " .. pair[2] .. " on the road round " .. pair[1], function()
      local track = Track.new(catalog.find(pair[1]).def)
      local offs = 0
      local race = Race.new({ mode = "trial", track = track, laps = 9999, opponents = 0, spec = garage.byId(pair[2]),
        assist = "arcade", rules = "clean", seed = 3, startDelay = 0.5,
        onSpoil = function(_, reason) if reason == "off" then offs = offs + 1 end end })
      race.player.driver = AI.new(track, race.player, { skill = 1.0 })
      run(race, 400, function(r) return r.player.lapsDone >= 2 end)
      h.assertEq(race.player.lapsDone, 2)
      h.assertEq(offs, 0, "all four wheels off")
      race:destroy()
    end)
  end

  -- One test per car on each track, so the shards (bin/test-parallel) share
  -- the laps out evenly and a failure names its car.
  --
  -- `make test` laps LAP_SHARE of the garage on each track, a different share
  -- on each and for each kind of driver, so every car still laps every way on
  -- several tracks; the same cars every run. `make test-full` (SPPPD_TEST_FULL)
  -- laps every car everywhere: run it before merging a change to the driving.
  local LAP_SHARE = 8
  local full = os.getenv("SPPPD_TEST_FULL") == "1"
  local function lapCars(trackIndex, variant)
    if full then return garage end
    local out = {}
    for i, spec in ipairs(garage) do
      local from = math.floor(trackIndex * #garage / #catalog.builtin()) + variant * 5
      if (i + from) % #garage < LAP_SHARE then out[#out + 1] = spec end
    end
    return out
  end

  local function lapLine(entry, spec, r)
    print(string.format("        %-10s %-15s lap %.1fs  off %.1fs  respawns %d  crashes %d",
      entry.name, spec.name, r.last or -1, r.offSeconds, r.respawns, r.crashes))
  end

  for t, entry in ipairs(catalog.builtin()) do
    for v, assist in ipairs({ "arcade", "full" }) do
      for _, spec in ipairs(lapCars(t, v)) do
        h.it("the AI laps " .. entry.name .. " in " .. spec.name .. " on " .. assist, function()
          local r = botLaps(entry, spec, 2, { assist = assist, skill = 0.98 })
          lapLine(entry, spec, r)
          h.assertTrue(r.finished, spec.name .. " did not finish, laps " .. r.laps)
          h.assertEq(r.respawns, 0, spec.name .. " needed respawns")
          h.assertTrue(r.offSeconds < 3, spec.name .. " spent too long off the road")
        end)
      end
    end

    for _, spec in ipairs(lapCars(t, 3)) do
      h.it("a keyboard player can lap " .. entry.name .. " in " .. spec.name .. " on default assists", function()
        local r = botLaps(entry, spec, 2, { digital = true, reaction = 0.05, skill = 0.9 })
        lapLine(entry, spec, r)
        h.assertTrue(r.finished, spec.name .. " did not finish, laps " .. r.laps)
        h.assertEq(r.respawns, 0, spec.name .. " needed respawns")
        -- A crude bang-bang bot, so some running wide is expected. The rule
        -- is that it's occasional: under a quarter of the race on the grass.
        h.assertTrue(r.offSeconds < r.time * 0.25,
          string.format("%s off the road for %.0f of %.0f s", spec.name, r.offSeconds, r.time))
      end)
    end

    for _, spec in ipairs(lapCars(t, 4)) do
      h.it("a thumb on the stick can lap " .. entry.name .. " in " .. spec.name .. " on auto gas", function()
        input.clear()
        touch.reset()
        settings.touch, settings.autoGas, settings.touchSteer = "on", true, "stick"
        local rest = touch.layout(1280, 720).rest
        touch.pressed(1, rest.x, rest.y, 1280, 720)
        local ok, r = pcall(botLaps, entry, spec, 2, { thumb = thumbOn, reaction = 0.08, skill = 0.9 })
        touch.reset()
        settings.touch, settings.touchSteer = "auto", "buttons"
        if not ok then error(r, 0) end
        lapLine(entry, spec, r)
        h.assertTrue(r.finished, spec.name .. " did not finish, laps " .. r.laps)
        h.assertEq(r.respawns, 0, spec.name .. " needed respawns")
        h.assertTrue(r.offSeconds < r.time * 0.2,
          string.format("%s off the road for %.0f of %.0f s", spec.name, r.offSeconds, r.time))
      end)
    end

    for _, spec in ipairs(lapCars(t, 5)) do
      h.it("a thumb on the buttons can lap " .. entry.name .. " in " .. spec.name .. " on auto gas", function()
        input.clear()
        touch.reset()
        settings.touch, settings.autoGas, settings.touchSteer = "on", true, "buttons"
        local ok, r = pcall(botLaps, entry, spec, 2, { thumb = buttonsOn, digital = true, reaction = 0.05, skill = 0.9 })
        touch.reset()
        settings.touch, settings.touchSteer = "auto", "buttons"
        if not ok then error(r, 0) end
        lapLine(entry, spec, r)
        h.assertTrue(r.finished, spec.name .. " did not finish, laps " .. r.laps)
        h.assertEq(r.respawns, 0, spec.name .. " needed respawns")
        h.assertTrue(r.offSeconds < r.time * 0.25,
          string.format("%s off the road for %.0f of %.0f s", spec.name, r.offSeconds, r.time))
      end)
    end

    h.it("draws its rivals' names by seed on " .. entry.name, function()
      local track = Track.new(entry.def)
      local function field(seed)
        local race = Race.new({ mode = "race", track = track, laps = 1, opponents = 5,
          spec = garage[3], seed = seed })
        local names, seen = {}, {}
        for i = 2, #race.cars do
          local name = race.cars[i].name
          h.assertTrue(not seen[name], name .. " is on the grid twice")
          seen[name], names[#names + 1] = true, name
        end
        race:destroy()
        return table.concat(names, " ")
      end
      h.assertEq(field(7), field(7))
      h.assertTrue(field(7) ~= field(8), "the same field twice")
    end)

    h.it("a manual car shifts for itself after the flag on " .. entry.name, function()
      local track = Track.new(entry.def)
      local race = Race.new({ mode = "race", track = track, laps = 1, opponents = 0,
        spec = garage[3], seed = 7, startDelay = 0.5, manualGearbox = true })
      h.assertEq(race.player.input.manual, true)
      race.phase = "racing"
      race.player.lapsDone = race.laps - 1
      race.player.distance = track.length * race.laps + 1
      race:step(DT)
      h.assertTrue(race.player.finished, "over the line")
      h.assertEq(race.player.input.manual, false)
      race:destroy()
    end)

    h.it("a full grid races " .. entry.name .. " to the flag", function()
      local track = Track.new(entry.def)
      local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 5,
        spec = garage[3], difficulty = "pro", seed = 11, startDelay = 0.5 })
      race.player.driver = AI.new(track, race.player, { skill = 0.93 })
      local stepsWithImpact = 0
      run(race, 400, function(r)
        checkFinite(r)
        local events = require("src.world").drainEvents()
        if #events > 0 then stepsWithImpact = stepsWithImpact + 1 end
        return r.phase == "finished"
      end)
      h.assertEq(race.phase, "finished", "race never ended")
      local finishers = 0
      for _, car in ipairs(race.cars) do
        if car.finished then finishers = finishers + 1 end
        h.assertTrue(car.lapsDone >= 1, car.name .. " never finished a lap")
      end
      local order = race:standings()
      local names = {}
      for i, car in ipairs(order) do names[i] = car.name .. string.format("(%.1f)", car.finishTime or -1) end
      print("        " .. table.concat(names, " "))
      h.assertTrue(finishers >= 5, "only " .. finishers .. " cars finished")
      race:destroy()
    end)
  end

  -- Every time a car starts touching another, while racing.
  local function countTouches(race, seconds)
    local touches, was = 0, {}
    run(race, seconds, function(r)
      if r.phase ~= "racing" then return end
      for _, car in ipairs(r.cars) do
        local now = (car.shunted or 0) > 0
        if now and not was[car] then touches = touches + 1 end
        was[car] = now
      end
    end)
    return touches
  end

  -- They all used to make for the racing line at once off the grid.
  h.it("a full grid gets away without trading paint", function()
    local total = 0
    for _, name in ipairs({ "mirage", "temple", "oasis", "speedway" }) do
      local track = Track.new(catalog.find(name).def)
      local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 5,
        spec = garage[3], difficulty = "pro", seed = 7, startDelay = 0.5 })
      race.player.driver = AI.new(track, race.player, { skill = 0.93 })
      local touches = countTouches(race, 15)
      print(string.format("        %-9s %d touches in the first 15 s", name, touches))
      total = total + touches
      race:destroy()
    end
    h.assertTrue(total <= 2, "touches off the grid: " .. total)
  end)

  -- One AI rival racing on SPEEDWAY, and the player's car as a puppet the test
  -- moves by hand each step, around the rival: put(rival, puppet, t) places it.
  -- Returns how many times they touched and the rival's distance across the
  -- road each step. It starts after `warm` seconds of the race, 4 by default.
  local function puppetRace(put, seconds, warm)
    local track = Track.new(catalog.find("speedway").def)
    local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 1,
      spec = garage[3], difficulty = "pro", seed = 3, startDelay = 0.5 })
    local rival, puppet = race.cars[2], race.player
    puppet.driver = { update = function() end }
    run(race, warm or 4)
    h.assertEq(race.phase, "racing")
    local touches, was, lats = 0, false, {}
    local t = 0
    for i = 1, math.floor(seconds / DT) do
      -- With no put, the puppet stays on the grid, out of it.
      if put then put(rival, puppet, t, track) end
      race:step(DT)
      t = t + DT
      local now = rival.shunted > 0
      if now and not was then touches = touches + 1 end
      was = now
      lats[i] = rival.lateral / M
    end
    race:destroy()
    return touches, lats
  end

  -- Sets a car going at (x, y) pointing at a, with velocity (vx, vy).
  local function hold(car, x, y, a, vx, vy)
    car.body:setPosition(x, y)
    car.body:setAngle(a)
    car.body:setLinearVelocity(vx, vy)
    car.body:setAngularVelocity(0)
  end

  -- How far apart two runs of the rival went across the road.
  local function apart(a, b)
    local most = 0
    for i = 1, #a do most = math.max(most, math.abs(a[i] - b[i])) end
    return most
  end

  h.it("a driver gets out of the way of a car coming across at it", function()
    -- From the side it's heading for anyway, so only getting out of the way helps.
    local _, alone = puppetRace(nil, 3)
    local side = alone[#alone] >= alone[1] and 1 or -1
    local touches = puppetRace(function(rival, puppet, t, track)
      local s = track.samples[rival.trackIndex]
      local lat = rival.lateral / M
      if not puppet.lat0 then puppet.lat0 = lat end
      -- Nose at its back wheels, a lane over and sliding across at 1.8 m/s.
      local across = puppet.lat0 + side * (3.2 - 1.8 * t) - lat
      local x, y = rival.body:getPosition()
      x, y = x - s.tx * 3.5 * M + s.nx * across * M, y - s.ty * 3.5 * M + s.ny * across * M
      local vx, vy = rival.body:getLinearVelocity()
      hold(puppet, x, y, math.atan2(s.ty, s.tx), vx - s.nx * side * 1.8 * M, vy - s.ny * side * 1.8 * M)
    end, 3)
    h.assertEq(touches, 0, "got hit from the side")
  end)

  h.it("a driver squeezed against the edge lifts rather than go on the grass", function()
    local side, s, lat, i, v
    local wheelsOff, behind = 0, false
    puppetRace(function(rival, puppet, _, track)
      local samples, n = track.samples, track.count
      if not side then
        -- Over by the nearer edge, with the puppet level on its other side.
        side = rival.lateral >= 0 and 1 or -1
        i, s = rival.trackIndex, rival.trackS
        local p = samples[i]
        local by = side * (p.w / 2 / M - 1.5) - rival.lateral / M
        rival.body:setPosition(rival.body:getX() + p.nx * by * M, rival.body:getY() + p.ny * by * M)
        lat = side * (p.w / 2 / M - 1.5) - side * 4.5
        v = rival:getSpeed() + 1
      end
      -- A touch quicker than it was, and coming across at 2 m/s until it has it
      -- pinned, with room for it to drop in behind.
      s = s + v * M * DT
      while samples[i % n + 1].s > samples[i].s and samples[i % n + 1].s <= s do i = i % n + 1 end
      local p = samples[i]
      local edge = p.w / 2 / M - 1.2
      lat = side > 0 and math.min(edge - 2.4, lat + 2 * DT) or math.max(-edge + 2.4, lat - 2 * DT)
      local x = p.x + p.tx * (s - p.s) + p.nx * lat * M
      local y = p.y + p.ty * (s - p.s) + p.ny * lat * M
      hold(puppet, x, y, math.atan2(p.ty, p.tx), p.tx * v * M + p.nx * side * 2 * M, p.ty * v * M + p.ny * side * 2 * M)
      for _, w in ipairs(rival.model.wheels) do
        if w.surface ~= "asphalt" and w.surface ~= "kerb" then wheelsOff = wheelsOff + 1 break end
      end
      if (s - rival.trackS) / M > (rival.spec.length + puppet.spec.length) / 2 then behind = true end
    end, 3.5, 1.5)
    h.assertEq(wheelsOff, 0, "wheels on the grass, steps")
    h.assertTrue(behind, "never dropped in behind")
  end)

  h.it("a driver brakes or steers round a car stopping in front of it", function()
    local px, py, fx, fy, v0
    local touches = puppetRace(function(rival, puppet, t)
      if not px then
        local x, y = rival.body:getPosition()
        local a = rival.body:getAngle()
        fx, fy = math.cos(a), math.sin(a)
        v0 = rival:getSpeed() * M
        px, py = x + fx * 14 * M, y + fy * 14 * M
      end
      -- 14 m up the road at its speed, then on the brakes at 9 m/s^2.
      local v = math.max(0, v0 - 9 * M * t)
      local d = v0 * math.min(t, v0 / (9 * M)) - 4.5 * M * math.min(t, v0 / (9 * M)) ^ 2
      hold(puppet, px + fx * d, py + fy * d, math.atan2(fy, fx), fx * v, fy * v)
    end, 6)
    h.assertEq(touches, 0, "ran into it")
  end)

  h.it("a driver with someone on its bumper moves over", function()
    local function tailgate(rival, puppet)
      -- A metre off its back bumper, at its speed, in line.
      local x, y = rival.body:getPosition()
      local a = rival.body:getAngle()
      local back = ((rival.spec.length + puppet.spec.length) / 2 + 1) * M
      local vx, vy = rival.body:getLinearVelocity()
      hold(puppet, x - math.cos(a) * back, y - math.sin(a) * back, a, vx, vy)
    end
    local _, alone = puppetRace(nil, 4)
    local touches, pressed = puppetRace(tailgate, 4)
    h.assertEq(touches, 0)
    local moved = apart(alone, pressed)
    h.assertTrue(moved > 1.5, string.format("stayed in line: %.2f m", moved))
  end)

  h.it("opponents race on the same grip as the player", function()
    local track = Track.new(catalog.builtin()[1].def)
    local function gripOf(assist)
      local race = Race.new({ mode = "race", track = track, laps = 1, opponents = 1, seed = 3, assist = assist })
      local player, rival = race.player.model.assist.grip, race.cars[2].model.assist.grip
      race:destroy()
      return player, rival
    end
    for _, assist in ipairs({ "arcade", "sport", "sim" }) do
      local player, rival = gripOf(assist)
      h.assertEq(rival, player, assist .. " grid grip")
    end
  end)

  h.it("every mode starts on a full tank that can't fire until lights out", function()
    for _, mode in ipairs({ "race", "trial", "freestyle" }) do
      local entry = catalog.builtin()[1]
      local race = Race.new({ mode = mode, track = Track.new(entry.def), laps = 1, opponents = 2,
        spec = garage[3], seed = 7, startDelay = 1 })
      local car = race.player
      local held = true
      car.driver = {
        boostButton = function() return held end,
        update = function(_, c) c.input.boost = held end,
      }
      for _, each in ipairs(race.cars) do h.assertEq(each.model.boostTank, each.spec.boostTime, each.name) end
      while race.phase == "countdown" do
        race:step(DT)
        h.assertEq(car.model.boostState, "ready", "no firing at the lights")
      end
      for _ = 1, 0.2 / DT do race:step(DT) end
      h.assertEq(car.model.boostState, "ready", "held through the lights, it stays off")
      held = false
      race:step(DT)
      race:step(DT)
      held = true
      race:step(DT)
      race:step(DT)
      h.assertEq(car.model.boostState, "active", "a fresh press after the start lights it")
      race:destroy()
    end
  end)

  local function onlineRace()
    local entry = catalog.builtin()[1]
    local peerState = { x = 0, y = 0, vx = 0, vy = 0, a = 0, steer = 0, rpm = 1000, throttle = 0, brake = 0, gear = 1 }
    local track = Track.new(entry.def)
    local race = Race.new({ mode = "race", track = track, laps = 1, spec = garage[3], seed = 7, startDelay = 0.1,
      online = { slot = 1, peers = { { slot = 2, spec = garage[2], color = { 1, 0, 0 }, state = function() return peerState, 0 end } } } })
    peerState.x, peerState.y, peerState.a = race.cars[2].curX, race.cars[2].curY, race.cars[2].curA
    while race.phase == "countdown" do race:step(DT) end
    return race, track
  end

  h.it("a rival who leaves after the flag isn't reported as quitting", function()
    local race, track = onlineRace()
    local peer = race.cars[2]
    peer.finished, peer.finishTime = true, 60
    h.assertEq(race:peerLeft(peer), false)
    h.assertTrue(not peer.remote, "their car is ours to drive now")
    local x, y = peer.curX, peer.curY
    for _ = 1, 3 / DT do race:step(DT) end
    checkFinite(race)
    h.assertTrue(math.abs(peer.curX - x) + math.abs(peer.curY - y) > 5 * M, "it drives on, clear of the line")

    race.player.lapsDone = race.laps - 1
    race.player.distance = track.length * race.laps + 1
    race:step(DT)
    h.assertEq(race.phase, "finished", "nobody left to wait for")
    race:destroy()
  end)

  h.it("a rival who quits mid-race isn't waited for", function()
    local race, track = onlineRace()
    local peer = race.cars[2]
    h.assertEq(race:peerLeft(peer), true)
    h.assertEq(#race.cars, 1, "their car has left the road")
    h.assertEq(race.order[2], peer, "but they're still in the standings")
    race.player.lapsDone = race.laps - 1
    race.player.distance = track.length * race.laps + 1
    race:step(DT)
    h.assertTrue(race.player.finished, "over the line")
    h.assertEq(race.phase, "finished", "no grace period for someone who's gone")
    h.assertTrue(not peer.finished, "and they did not finish")
    h.assertEq(peer.place, 2)
    race:destroy()
  end)

  h.it("a driver who quit ranks behind everyone still in the race", function()
    local race = onlineRace()
    local peer = race.cars[2]
    peer.distance = race.player.distance + 5000
    race:peerLeft(peer)
    race:step(DT)
    h.assertEq(race.player.place, 1)
    race:destroy()
  end)

  -- A race whose rival's state the test sets directly, as packets would.
  local function sharedRace(peerCount)
    local entry = catalog.builtin()[1]
    local states, peers = {}, {}
    for i = 1, peerCount do
      local slot = i + 1
      local state = { x = 0, y = 0, vx = 0, vy = 0, a = 0, steer = 0, rpm = 1000, throttle = 0, brake = 0, gear = 1 }
      states[slot] = state
      peers[i] = { slot = slot, spec = garage[slot], color = { 1, 0, 0 }, state = function() return state, 0 end }
    end
    local clock = { left = 0 }
    local race = Race.new({ mode = "race", track = Track.new(entry.def), laps = 1, spec = garage[3], seed = 7,
      online = { slot = 1, peers = peers, startIn = function() return clock.left end } })
    for i, car in ipairs(race.cars) do
      if i > 1 then
        local state = states[car.slot]
        state.x, state.y, state.a = car.curX, car.curY, car.curA
      end
    end
    return race, states, clock
  end

  h.it("the rival's own game decides its laps and finish", function()
    local race, states, clock = sharedRace(1)
    clock.left = -1
    race:step(DT)
    local peer = race.cars[2]
    states[2].distance = race.track.length * 0.5
    race:step(DT)
    h.assertEq(peer.distance, race.track.length * 0.5, "progress comes from the packet")
    h.assertTrue(not peer.finished, "not finished by being near the line")
    states[2].distance = race.track.length + 1
    states[2].finish = 61.5
    race:step(DT)
    h.assertTrue(peer.finished, "the packet says it finished")
    h.assertEq(peer.finishTime, 61.5, "at the time it says")
    race:destroy()
  end)

  h.it("both players get the same result, whoever crosses first on screen", function()
    local race, states, clock = sharedRace(1)
    clock.left = -1
    race:step(DT)
    race.time = 60
    race.player.lapsDone = 0
    race.player.distance = race.track.length + 1
    race:step(DT)
    h.assertEq(race.player.place, 1, "ahead until the rival's time arrives")
    states[2].finish = 59.9
    race:step(DT)
    h.assertEq(race.player.place, 2, "their earlier time takes the win")
    h.assertEq(race.phase, "finished", "nobody left racing")
    race:destroy()
  end)

  h.it("the race ends for everyone a fixed time after the first finish", function()
    local race, states, clock = sharedRace(2)
    clock.left = -1
    race:step(DT)
    race.time = 60
    states[2].finish = 60
    race:step(DT)
    h.assertEq(race.flagFell, 60, "the flag is out")
    h.assertEq(race.phase, "racing", "and the rest have time")
    race.time = 60 + race.FINISH_GRACE - 0.5
    race:step(DT)
    h.assertEq(race.phase, "racing", "still time left")
    race.time = 60 + race.FINISH_GRACE
    race:step(DT)
    h.assertEq(race.phase, "finished", "time is up")
    h.assertTrue(race.player.timedOut, "the player didn't finish")
    h.assertTrue(not race.player.finished, "and has no time")
    race:destroy()
  end)

  h.it("cars wait on the grid until the start is called, then follow the clock", function()
    local race, _, clock = sharedRace(1)
    clock.left = nil
    for _ = 1, 240 do race:step(DT) end
    h.assertEq(race.phase, "countdown", "held")
    h.assertTrue(race.holding, "and saying so")
    h.assertEq((race:startLights()), 0, "with the lights dark")
    clock.left = race.startDelay + 1
    race:step(DT)
    h.assertEq((race:startLights()), 0, "still dark before the lights begin")
    clock.left = race.startDelay / 2
    race:step(DT)
    h.assertEq((race:startLights()), 3, "a late game joins part way through the lights")
    clock.left = 0
    race:step(DT)
    h.assertEq(race.phase, "racing", "lights out on the shared clock")
    race:destroy()
  end)

  h.it("the lights wait while the field is looked over, then run and go out", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 1, opponents = 3, spec = garage[3], seed = 7,
      startDelay = 1.2 })
    race.held = true
    run(race, 3)
    h.assertEq(race.phase, "countdown", "held")
    h.assertEq((race:startLights()), 0, "dark while held")
    race.held = false
    run(race, 0.2 * 2 + DT)
    h.assertEq((race:startLights()), 2, "one light a sixth of the delay")
    run(race, 0.2 * 3)
    h.assertEq((race:startLights()), 5, "all five stand lit")
    run(race, 0.2 + DT)
    local lit, out = race:startLights()
    h.assertEq(race.phase, "racing", "lights out")
    h.assertEq(lit, 0, "none lit")
    h.assertTrue(out and out >= 0 and out < 0.1, "and how long since")
    race:destroy()
  end)

  h.it("the look over the field is one move: up the road, along the grid, into the chase camera", function()
    local intro = require("src.race_intro")
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 3, opponents = 3, spec = garage[3], seed = 7 })
    h.assertTrue(intro.wanted(race, { intro = true }), "a race with rivals")
    h.assertTrue(not intro.wanted(race, {}), "not unless asked: a restart goes straight to the lights")
    h.assertTrue(not intro.wanted(race, { intro = true, online = {} }), "never online")
    local start = track.samples[1]
    local scene = { start = { x = start.x, y = start.y, angle = math.atan2(start.ty, start.tx) } }
    local look = intro.new(race, scene, { entry = { name = "mirage" } })
    h.assertEq(look.title, "MIRAGE")
    h.assertNear(look.length, 7.5, 1e-6, "glide, grid pan, driver")
    local chase = { x = 10, y = 20, rot = 0.5, zoom = 1.3 }
    local opening = look:camera(chase, race.player, 1)
    h.assertTrue(opening.tilt == nil, "no squashed view")
    local _, along, lateral = track:locate(opening.x, opening.y, track.count, 50)
    h.assertNear((along - track.length) / config.METER, look.back / config.METER - 100, 0.5,
      "starts 100 m before the grid, on the road")
    h.assertNear(lateral, 0, 0.5 * config.METER, "down the middle of the road")
    -- Across the seam from the glide to the grid pan, the camera neither jumps
    -- nor stalls: its step either side matches.
    local function at(t)
      look.t = t
      return look:camera(chase, race.player, 1)
    end
    local e = 1e-3
    local before, seam, after = at(3 - e), at(3), at(3 + e)
    local function step(a, b) return math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2) end
    h.assertTrue(step(before, seam) > 0, "still moving at the seam")
    h.assertNear(step(before, seam) / step(seam, after), 1, 0.05, "same speed either side")
    h.assertNear(before.rot, after.rot, 1e-3, "same angle")
    h.assertNear(before.zoom, after.zoom, 1e-3, "same zoom")
    -- Nor from the grid pan to the driver: the pan stops where the swing starts.
    before, seam, after = at(5.6 - e), at(5.6), at(5.6 + e)
    h.assertTrue(step(before, seam) < 0.01 and step(seam, after) < 0.01, "no jump into the driver shot")
    local turn = (after.rot - before.rot + math.pi) % (2 * math.pi) - math.pi
    h.assertNear(turn, 0, 1e-3, "same angle into the driver shot")
    h.assertNear(before.zoom, after.zoom, 1e-3, "same zoom into the driver shot")
    look.t = 0
    look.shot = 1
    local cues, shots = 0, {}
    while not look:done() do
      local shot = look:where()
      shots[shot] = (shots[shot] or 0) + 1
      if look:update(1 / 30) then cues = cues + 1 end
    end
    h.assertEq(cues, 1, "only the swing to the driver gets a sound cue")
    h.assertNear(shots[2] / 30, 2.6, 1 / 30, "grid shot duration")
    h.assertNear(shots[3] / 30, 1.9, 1 / 30, "driver shot duration")
    local cam = look:camera(chase, race.player, 1)
    h.assertTrue(math.abs(cam.x - 10) < 1e-6 and math.abs(cam.rot - 0.5) < 1e-6 and math.abs(cam.zoom - 1.3) < 1e-6,
      "ends on the chase camera")
    local skipped = intro.new(race, scene, {})
    skipped:skip()
    h.assertTrue(skipped:done(), "skips")
    race:destroy()
  end)

  h.it("a slow frame doesn't flatter a phone's race time", function()
    local race, _, clock = sharedRace(1)
    clock.left = -1
    race:step(DT)
    clock.left = -10
    race:step(DT)
    h.assertNear(race.time, DT, 0.001, "a step only adds a step")
    race:syncClock()
    h.assertEq(race.time, 10, "and the real clock catches it up")
    clock.left = -5
    race:syncClock()
    h.assertEq(race.time, 10, "it never runs back")
    race:destroy()
  end)

  h.it("seats with gaps still make a tight grid", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 1, spec = garage[3], seed = 7,
      online = { slot = 2, peers = {
        { slot = 1, spec = garage[1], state = function() end },
        { slot = 4, spec = garage[2], state = function() end },
      } } })
    h.assertEq(#race.cars, 3)
    local function gridOf(n) local x, y = track:gridSlot(n) return x, y end
    local x2 = gridOf(2)
    local x3 = gridOf(3)
    h.assertNear(race.player.curX, x2, 0.01, "seat 2 is second on the grid")
    h.assertNear(race.cars[3].curX, x3, 0.01, "seat 4 is third, not fourth")
    h.assertEq(race.cars[3].name, "P4")
    race:destroy()
  end)

  h.it("online, each driver keeps their own handling", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 1, seed = 3, assist = "sim",
      online = { slot = 1, setup = "SIM MANUAL",
        peers = { { slot = 2, spec = garage[2], state = function() end, setup = "ARCADE" } } } })
    h.assertEq(race.handling, "sim")
    h.assertEq(race.player.model.assist.grip, require("src.sim.dynamics").ASSISTS.sim.grip)
    h.assertEq(race.player.setupText, "SIM MANUAL", "and the results can say how each drives")
    h.assertEq(race.cars[2].setupText, "ARCADE")
    race:destroy()
  end)

  h.it("a retired handling falls back to ARCADE for the whole grid", function()
    local dynamics = require("src.sim.dynamics")
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 1, opponents = 2, seed = 3, assist = "easy" })
    h.assertEq(race.handling, "arcade")
    h.assertEq(race.player.model.assist.mode, "arcade")
    for i = 2, #race.cars do
      h.assertEq(race.cars[i].model.assist.grip, dynamics.ASSISTS.arcade.grip, "AI on arcade")
    end
    race:destroy()
  end)

  h.it("cars wait for the lights", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 1, opponents = 3, seed = 3, startDelay = 2 })
    local x, y = race.player.body:getPosition()
    race.player.input.throttle = 1
    run(race, 1.5)
    local nx, ny = race.player.body:getPosition()
    h.assertTrue(math.abs(nx - x) + math.abs(ny - y) < 2, "jumped the start")
    h.assertEq(race.phase, "countdown")
    run(race, 1)
    h.assertEq(race.phase, "racing")
    race:destroy()
  end)

  h.it("the player and the AI both rev at the lights", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 1, opponents = 1, seed = 3, startDelay = 2 })
    local car, rival = race.player, race.cars[2]
    car.driver = { revs = function() return 1 end, update = function() end }
    local x, y = car.body:getPosition()
    run(race, 1.5)
    h.assertTrue(car.model.rpm > car.spec.redline * 0.85, "revving: " .. car.model.rpm)
    h.assertTrue(rival.model.rpm > rival.spec.redline * 0.4, "rival revs: " .. rival.model.rpm)
    local nx, ny = car.body:getPosition()
    h.assertTrue(math.abs(nx - x) + math.abs(ny - y) < 2, "jumped the start")
    run(race, 1)
    h.assertEq(race.phase, "racing")
    h.assertEq(car.input.rev, nil, "revving stops at the green")
    h.assertTrue(car.model.launch > 0, "and the launch is judged")
    race:destroy()
  end)

  h.it("better AI drivers launch better, and none of them is a machine", function()
    local track = Track.new(catalog.builtin()[1].def)
    local mean, perfects = {}, {}
    for _, difficulty in ipairs({ "rookie", "pro", "ace" }) do
      local total, count, perfect = 0, 0, 0
      for seed = 1, 12 do
        local race = Race.new({
          mode = "race", track = track, laps = 1, opponents = 5, seed = seed, difficulty = difficulty,
          startDelay = 2.5 + seed * 0.13,
        })
        run(race, 3 + seed * 0.13)
        for i = 2, #race.cars do
          local launch = race.cars[i].model.launch
          total, count = total + launch, count + 1
          if launch >= 0.85 then perfect = perfect + 1 end
        end
        race:destroy()
      end
      mean[difficulty], perfects[difficulty] = total / count, perfect / count
      print(string.format("        %-7s mean launch %.2f, %d of %d perfect", difficulty, total / count, perfect, count))
    end
    h.assertTrue(mean.ace > mean.pro and mean.pro > mean.rookie, "launches follow skill")
    h.assertTrue(mean.rookie > 0.3, "rookies still get going")
    h.assertTrue(perfects.ace < 0.9, "even aces fluff some: " .. perfects.ace)
  end)

  h.it("driving backwards over the line does not count as a lap", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 3, opponents = 0, seed = 3, startDelay = 0.1 })
    run(race, 0.2)
    local car = race.player
    local s = track.samples[track.count - 40]
    for i = 40, -40, -1 do
      local p = track.samples[(track.count - i) % track.count + 1]
      car:teleport(p.x, p.y, 0)
      race:step(DT)
    end
    h.assertEq(car.lapsDone, 0, "forwards through the line once is not a finished lap")
    for i = -40, 40 do
      local p = track.samples[(track.count - i) % track.count + 1]
      car:teleport(p.x, p.y, 0)
      race:step(DT)
    end
    h.assertEq(car.lapsDone, 0, "reversing is not a lap")
    h.assertTrue(s ~= nil)
    race:destroy()
  end)

  h.it("a real lap counts, and cutting across the infield does not", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 5, opponents = 0, seed = 3, startDelay = 0.1 })
    run(race, 0.2)
    local car = race.player
    local n = track.count
    for i = 1, n + 2 do
      local p = track.samples[i % n + 1]
      car:teleport(p.x, p.y, 0)
      race:step(DT)
    end
    h.assertEq(car.lapsDone, 1, "one full lap")
    -- now teleport three quarters of the way round in one go
    local far = track.samples[math.floor(n * 0.8)]
    car:teleport(far.x, far.y, 0)
    race:step(DT)
    for i = math.floor(n * 0.8), n + 5 do
      local p = track.samples[i % n + 1]
      car:teleport(p.x, p.y, 0)
      race:step(DT)
    end
    h.assertEq(car.lapsDone, 1, "the cut must not earn a lap")
    race:destroy()
  end)

  -- Drives the car round from the line, onto the grass for a stretch, and
  -- through a cut, a reset and a wreck. Returns what the race said.
  local function infractions(rules)
    local track = Track.new(catalog.builtin()[1].def)
    local spoils, laps = {}, {}
    local race = Race.new({ mode = "trial", track = track, laps = 9999, opponents = 0, seed = 3, startDelay = 0.1,
      rules = rules,
      onSpoil = function(_, reason) spoils[#spoils + 1] = reason end,
      onLap = function(_, _, clean) laps[#laps + 1] = clean end })
    run(race, 0.2)
    local car = race.player
    local n = track.count
    local function drive(from, to, offset)
      for i = from, to do
        local p = track.samples[i % n + 1]
        local side = offset or 0
        car:teleport(p.x + p.nx * side, p.y + p.ny * side, math.atan2(p.ty, p.tx))
        car.trackIndex = p.index
        race:step(DT)
      end
    end
    -- Out on the grass for twenty samples, twice in one lap.
    drive(1, 40)
    drive(41, 60, track.samples[50].w / 2 + 12 * M)
    drive(61, 80, track.samples[70].w / 2 + 12 * M)
    drive(81, n + 2)
    local afterOff = { spoils = #spoils, clean = car.lapClean }
    race:respawn(car)
    race:step(DT)
    local afterReset = #spoils
    -- Three quarters of the way round in one go.
    local far = math.floor(n * 0.8)
    drive(far, far)
    local afterCut = #spoils
    race:destroy()
    return spoils, laps, afterOff, afterReset, afterCut
  end

  h.it("clean rules void a lap once per infraction lap, and say why", function()
    local spoils, laps, afterOff, afterReset, afterCut = infractions("clean")
    h.assertEq(spoils[1], "off", "the grass spoils it")
    h.assertEq(laps[1], false, "that lap doesn't count")
    h.assertTrue(afterOff.clean, "the next lap starts clean")
    h.assertEq(afterOff.spoils, 1, "said once, not every step on the grass")
    h.assertEq(afterReset, 2)
    h.assertEq(spoils[2], "reset")
    h.assertEq(afterCut, 2, "the lap was already spoiled")
  end)

  h.it("open rules count every lap", function()
    local spoils, laps, afterOff, afterReset, afterCut = infractions("open")
    h.assertEq(#spoils, 0)
    h.assertEq(laps[1], true, "the grass doesn't void it")
    h.assertTrue(afterOff.clean and afterReset == 0 and afterCut == 0)
  end)

  h.it("a cut is called a cut on a clean lap", function()
    local track = Track.new(catalog.builtin()[1].def)
    local reason
    local race = Race.new({ mode = "trial", track = track, laps = 9999, opponents = 0, seed = 3, startDelay = 0.1,
      onSpoil = function(_, r) reason = r end })
    run(race, 0.2)
    local car = race.player
    local n = track.count
    for i = 1, 10 do
      local p = track.samples[i]
      car:teleport(p.x, p.y, 0)
      race:step(DT)
    end
    local far = track.samples[math.floor(n * 0.8)]
    car:teleport(far.x, far.y, 0)
    race:step(DT)
    h.assertEq(reason, "cut", "rules default to clean")
    race:destroy()
  end)

  h.it("standings put the leader first", function()
    local track = Track.new(catalog.builtin()[2].def)
    local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 2, seed = 5, startDelay = 0.1 })
    run(race, 8)
    local order = race:standings()
    h.assertEq(order[1].place, 1)
    h.assertTrue(order[1].distance >= order[2].distance, "ordering")
    race:step(DT)
    h.assertTrue(race:standings() == order and race.order == order, "no new table each step")
    h.assertEq(#order, #race.cars, "everyone listed")
    race:destroy()
  end)

  h.it("the wrong way warning comes on and goes off", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 0, seed = 3, startDelay = 0.1 })
    run(race, 0.2)
    local car = race.player
    local s = track.samples[60]
    car:teleport(s.x, s.y, math.atan2(-s.ty, -s.tx))
    car.trackIndex = 60
    car.driver = { update = function(_, c) c.input.throttle = 1 end }
    run(race, 4)
    h.assertTrue(car.wrongWay, "should warn")
    car.driver = { update = function(_, c) c.input.throttle = 0 c.input.brake = 1 end }
    run(race, 8)
    h.assertTrue(not car.wrongWay, "should clear once stopped")
    race:destroy()
  end)

  h.it("respawn puts the car back on the road, stationary", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 0, seed = 3, startDelay = 0.1 })
    run(race, 0.2)
    local car = race.player
    local s = track.samples[100]
    car:teleport(s.rx + s.nx * 60, s.ry + s.ny * 60, 1)
    car.trackIndex = 100
    race:step(DT)
    race:respawn(car)
    race:step(DT)
    local _, _, _, off = track:locate(car.body:getX(), car.body:getY(), car.trackIndex)
    h.assertEq(off, 0, "should be on the road")
    h.assertTrue(car:getSpeed() < 1, "should be stopped")
    race:destroy()
  end)

  h.it("a barrier stops a car even at very high speed", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 0, seed = 3, startDelay = 0.1 })
    run(race, 0.2)
    local car = race.player
    local s = track.samples[20]
    for _ = 1, 4 do
      car:teleport(s.x, s.y, math.atan2(s.ny, s.nx))
      car.trackIndex = s.index
      car.body:setLinearVelocity(s.nx * 90 * M, s.ny * 90 * M)
      run(race, 1.5)
      local _, _, lateral = track:locate(car.body:getX(), car.body:getY(), car.trackIndex)
      local limit = s.w / 2 + s.barrierr + 8 * M
      h.assertTrue(math.abs(lateral) < limit, string.format("punched through: %.0f > %.0f", lateral, limit))
    end
    race:destroy()
  end)

  -- Aims a car at the right-hand fence of a straight, a little short of it.
  local function aimAtFence(race, car, degrees, speed)
    local s = race.track.samples[20]
    local r = math.rad(degrees)
    local dx = s.tx * math.cos(r) + s.nx * math.sin(r)
    local dy = s.ty * math.cos(r) + s.ny * math.sin(r)
    local reach = s.w / 2 + s.barrierr - 4 * M
    car:teleport(s.x + s.nx * reach - dx * 4 * M, s.y + s.ny * reach - dy * 4 * M, math.atan2(dy, dx))
    car.trackIndex = s.index
    car.body:setLinearVelocity(dx * speed * M, dy * speed * M)
    return dx, dy
  end

  local function fenceRace(spec, opts)
    opts = opts or {}
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = opts.mode or "race", track = track, laps = 2, opponents = opts.opponents or 0, seed = 3,
      startDelay = 0.1, spec = spec, onCrash = opts.onCrash, onRecover = opts.onRecover,
      rules = opts.rules, onSpoil = opts.onSpoil })
    race.player.driver = { update = function(_, c) c.input.throttle = 1 end }
    run(race, 0.2)
    return race, race.player
  end

  h.it("hitting a fence hard wrecks the car and puts it back on the road", function()
    local crashes, recoveries = 0, 0
    local race, car = fenceRace(garage[3], {
      onCrash = function() crashes = crashes + 1 end,
      onRecover = function() recoveries = recoveries + 1 end,
    })
    aimAtFence(race, car, 60, 45)
    run(race, 0.5, function() return car.wreck end)
    h.assertTrue(car.wreck, "should be wrecked")
    h.assertEq(crashes, 1)
    run(race, 0.02)
    h.assertEq(car.input.throttle, 0, "the driver's pedal is cut off")
    h.assertEq(recoveries, 0, "not back yet")
    run(race, Race.WRECK_TIME + 0.1, function() return not car.wreck end)
    h.assertEq(recoveries, 1)
    h.assertEq(crashes, 1, "one hit is one crash")
    h.assertTrue(car:getSpeed() < 3, "starts again from a stop")
    h.assertTrue(car.ghostTimer > 0, "out of the way of the traffic")
    h.assertTrue(not car.lapClean, "a wreck spoils the lap")
    local _, _, _, off = race.track:locate(car.body:getX(), car.body:getY(), car.trackIndex)
    h.assertEq(off, 0, "should be on the road")
    run(race, 0.5)
    h.assertTrue(car.input.throttle > 0 and car.input.brake == 0, "the driver has it back")
    h.assertEq(car.model.reverse, false)
    race:destroy()
  end)

  h.it("a wreck is one void lap on clean rules and none on open", function()
    for _, rules in ipairs({ "clean", "open" }) do
      local spoils = {}
      local race, car
      race, car = fenceRace(garage[3], {
        mode = "trial", rules = rules, onSpoil = function(_, reason) spoils[#spoils + 1] = reason end,
        -- Getting to the fence takes a jump and the verge: only the wreck counts here.
        onCrash = function() spoils, car.lapClean = {}, true end,
      })
      aimAtFence(race, car, 60, 45)
      run(race, 0.5, function() return car.wreck end)
      h.assertTrue(car.wreck, rules .. ": should be wrecked")
      run(race, Race.WRECK_TIME + 0.2, function() return not car.wreck end)
      if rules == "clean" then
        h.assertEq(#spoils, 1, "the restart doesn't say it again")
        h.assertEq(spoils[1], "wreck")
        h.assertTrue(not car.lapClean)
      else
        h.assertEq(#spoils, 0)
        h.assertTrue(car.lapClean, "open rules keep the lap")
      end
      race:destroy()
    end
  end)

  h.it("a wreck gives back the road it slid along", function()
    local race, car = fenceRace(garage[3])
    aimAtFence(race, car, 25, 70)
    local index, distance
    run(race, 1, function()
      if car.wreck then
        index, distance = car.trackIndex, car.distance
        return true
      end
    end)
    h.assertTrue(index, "should be wrecked")
    run(race, Race.WRECK_TIME + 0.1, function() return not car.wreck end)
    h.assertEq(car.trackIndex, index)
    h.assertNear(car.distance, distance, 3 * config.SAMPLE_SPACING * M, "no road gained or lost")
    race:destroy()
  end)

  h.it("a hard knock short of a wreck staggers the car but leaves it driving", function()
    local staggers, crashes = {}, 0
    local race, car = fenceRace(garage[3], { onCrash = function() crashes = crashes + 1 end })
    race.onStagger = function(_, hit) staggers[#staggers + 1] = hit end
    aimAtFence(race, car, 30, 30)
    run(race, 0.6, function() return staggers[1] end)
    h.assertEq(crashes, 0, "not a wreck")
    h.assertEq(#staggers, 1, "one knock")
    h.assertBetween(staggers[1], Race.STAGGER_SPEED, Race.CRASH_SPEED)
    h.assertTrue(car.model.unsettle > 0.5, "off balance")
    run(race, 0.05)
    h.assertTrue(car.input.throttle > 0 and not car.input.wrecked, "still the driver's")
    run(race, 1)
    h.assertTrue(car.model.unsettle < 0.1, "and it soon wears off")
    race:destroy()
  end)

  h.it("glancing off a fence at speed only bounces", function()
    local crashes = 0
    local race, car = fenceRace(garage[3], { onCrash = function() crashes = crashes + 1 end })
    aimAtFence(race, car, 8, 70)
    run(race, 1)
    h.assertTrue(car.scraped, "should have touched it")
    h.assertEq(crashes, 0)
    race:destroy()
  end)

  h.it("the same hit wrecks a light car and a heavy one alike", function()
    for _, id in ipairs({ "open_wheeler", "baja_beast" }) do
      for _, case in ipairs({ { 60, 45, true }, { 10, 45, false } }) do
        local race, car = fenceRace(garage.byId(id))
        aimAtFence(race, car, case[1], case[2])
        local wrecked = run(race, 1, function() return car.wreck end) < 1
        h.assertEq(wrecked, case[3], string.format("%s at %d degrees", id, case[1]))
        race:destroy()
      end
    end
  end)

  h.it("a wreck can't reverse or earn boost on the way to a stop", function()
    local race, car = fenceRace(garage[3])
    aimAtFence(race, car, 60, 45)
    run(race, 0.5, function() return car.wreck end)
    car.model.boostTank = 1
    car.model.beta = 1
    local slideFilled = false
    run(race, Race.WRECK_TIME - 0.02, function()
      slideFilled = slideFilled or car.model.boostFilling
      h.assertEq(car.model.reverse, false, "a held brake mustn't find reverse")
      return not car.wreck
    end)
    h.assertTrue(not slideFilled, "a spin isn't a drift")
    race:destroy()
  end)

  -- A car at speed down the straight, and another nudging its rear corner from
  -- the side at push m/s. Returns how far the first turned, in degrees, and how
  -- unsettled it got.
  local function tapRear(push)
    local race, car = fenceRace(garage[3], { opponents = 1 })
    local other = race.cars[2]
    other.driver, car.driver = nil, nil
    car.input.throttle, other.input.throttle = 0.3, 0
    local s = race.track.samples[20]
    local a = math.atan2(s.ty, s.tx)
    car:teleport(s.x, s.y, a)
    car.body:setLinearVelocity(s.tx * 30 * M, s.ty * 30 * M)
    -- Beside the tail, a little behind it, closing in sideways.
    local back = -car.length * 0.45
    local side = car.width + 0.3 * M
    other:teleport(s.x + s.tx * back + s.nx * side, s.y + s.ty * back + s.ny * side, a)
    other.body:setLinearVelocity((s.tx * 30 - s.nx * push) * M, (s.ty * 30 - s.ny * push) * M)
    local most = 0
    for _ = 1, math.floor(0.8 / DT) do
      race:step(DT)
      most = math.max(most, car.model.unsettle)
    end
    local turned = math.deg(math.abs((car.body:getAngle() - a + math.pi) % (2 * math.pi) - math.pi))
    race:destroy()
    return turned, most
  end

  h.it("a hard tap on a rear corner turns the car, and leaning on it doesn't", function()
    local turned, knock = tapRear(9)
    local real = dynamics.unsettle
    dynamics.unsettle = function() end
    local held = tapRear(9)
    dynamics.unsettle = real
    print(string.format("        tap: turned %.1f deg (%.1f with the aids holding it), knock %.2f", turned, held, knock))
    h.assertTrue(knock > 0.3, "the tap knocks it off balance")
    h.assertTrue(turned > held * 1.5 and turned > 4, "and it turns further than the aids would let it")
    local _, lean = tapRear(1.5)
    h.assertTrue(lean < 0.15, "a lean is only rubbing")
  end)

  h.it("another car can't wreck you, even by shoving you into a fence", function()
    local crashes = 0
    local race, victim = fenceRace(garage[3], { opponents = 1, onCrash = function() crashes = crashes + 1 end })
    local rammer = race.cars[2]
    rammer.driver = nil
    victim.driver = nil
    victim.input.throttle = 0
    -- Parked against the fence, side on.
    local dx, dy = aimAtFence(race, victim, 90, 2)
    run(race, 1.2)
    local vx, vy = victim.body:getPosition()
    rammer:teleport(vx - dx * 8 * M, vy - dy * 8 * M, math.atan2(dy, dx))
    rammer.trackIndex = victim.trackIndex
    rammer.body:setLinearVelocity(dx * 60 * M, dy * 60 * M)
    run(race, 0.3)
    h.assertTrue(victim.fenceHit >= Race.CRASH_SPEED, "the fence should have hit it this hard")
    h.assertEq(victim.wreck, nil, "the fence didn't do this")
    h.assertEq(crashes, 0)
    race:destroy()
  end)

  h.it("a car past the flag doesn't crash, and one wrecked over the line is let go", function()
    local race, car = fenceRace(garage[3])
    car.finished, car.finishTime = true, 1
    aimAtFence(race, car, 60, 45)
    run(race, 0.5)
    h.assertEq(car.wreck, nil)
    race:destroy()

    race, car = fenceRace(garage[3])
    aimAtFence(race, car, 60, 45)
    run(race, 0.5, function() return car.wreck end)
    car.finished, car.finishTime = true, 1
    run(race, 0.05)
    h.assertEq(car.wreck, nil)
    h.assertEq(car.input.wrecked, false)
    race:destroy()
  end)

  h.it("a remote car's crash is left to its own game", function()
    local race, car = fenceRace(garage[3])
    car.remote = true
    aimAtFence(race, car, 90, 45)
    run(race, 0.5)
    h.assertEq(car.wreck, nil)
    race:destroy()
  end)

  h.it("a rival who's a ghost in their game can't be hit in this one", function()
    local race, car = fenceRace(garage[3], { opponents = 1 })
    local rival = race.cars[2]
    local state = { x = rival.curX, y = rival.curY, a = rival.curA, vx = 0, vy = 0, steer = 0, rpm = 900,
      throttle = 0, brake = 0, gear = 1, ghost = true }
    rival.remote = true
    rival.driver = RemoteDriver.new(function() return state, 0 end)
    race:step(DT)
    h.assertTrue(rival.ghostTimer > 0)
    state.ghost = false
    run(race, 0.5)
    h.assertTrue(rival.ghostTimer <= 0, "solid again once they are")
    race:destroy()
  end)

  -- The reason wrecks exist: flat out, using the fences to turn, mustn't pay.
  for _, name in ipairs({ "highlands", "boat", "harbour", "oasis" }) do
    h.it("driving at the fences loses to driving the road on " .. name, function()
      local times = {}
      for _, reckless in ipairs({ false, true }) do
        local track = Track.new(catalog.find(name).def)
        local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 0, seed = 7,
          spec = garage.byId("cyber"), assist = "arcade", startDelay = 0.5 })
        local bot = AI.new(track, race.player, { skill = 1.0 })
        race.player.driver = reckless and { update = function(_, c, r, dt)
          bot:update(c, r, dt)
          c.input.brake, c.input.throttle = 0, 1
        end } or bot
        run(race, 400, function(r) return r.player.finished end)
        times[#times + 1] = race.player.finishTime or math.huge
        race:destroy()
      end
      print(string.format("        %-10s road %.1fs  fences %.1fs", name, times[1], times[2]))
      h.assertTrue(times[2] > times[1], "the fences were quicker")
    end)
  end

  h.it("freestyle has no track and runs forever", function()
    local race = Race.new({ mode = "freestyle", spec = garage[3], seed = 3, startDelay = 0 })
    race.player.driver = { update = function(_, c) c.input.throttle = 1 c.input.steer = 0.6 end }
    run(race, 20)
    checkFinite(race)
    h.assertTrue(race.player:getSpeed() > 3, "should be moving")
    race:destroy()
  end)

  local lot = require("src.sim.lot")
  local world = require("src.world")

  local function lotRace(opts)
    opts = opts or {}
    local race = Race.new({ mode = "freestyle", lot = true, spec = garage[3], seed = 3, startDelay = 0,
      onRecover = opts.onRecover })
    race.player.driver = { update = function(_, c) c.input.throttle = 1 c.input.steer = 0 end }
    run(race, 0.05)
    return race, race.player
  end

  -- Puts the car at x, y metres, going along dx, dy at speed m/s.
  local function launch(car, x, y, dx, dy, speed)
    car:teleport(x * M, y * M, math.atan2(dy, dx))
    car.body:setLinearVelocity(dx * speed * M, dy * speed * M)
  end

  h.it("the lot has its playground, and only when asked for", function()
    local race = lotRace()
    h.assertEq(#race.cones, #lot.layout().cones)
    h.assertTrue(#race.cones >= 20, "a slalom and gates")
    -- The wall, two container blocks and the donut's tyre stack.
    h.assertEq(#world.barriers, 4)
    race:destroy()
    local bare = Race.new({ mode = "freestyle", spec = garage[3], seed = 3, startDelay = 0 })
    h.assertEq(bare.cones, nil)
    h.assertEq(#world.barriers, 0)
    bare:destroy()
  end)

  h.it("cones get knocked flying but never wreck the car", function()
    local race, car = lotRace()
    local first = lot.layout().cones[1]
    launch(car, first.x / M, first.y / M + 25, 0, -1, 30)
    local wrecked = false
    run(race, 3, function() wrecked = wrecked or car.wreck ~= nil end)
    h.assertTrue(not wrecked, "a cone wrecked the car")
    local moved = 0
    for _, cone in ipairs(race.cones) do
      local x, y = cone.body:getPosition()
      if (x - cone.homeX) ^ 2 + (y - cone.homeY) ^ 2 > (0.5 * M) ^ 2 then moved = moved + 1 end
    end
    h.assertTrue(moved >= 3, "should have bowled cones over, moved " .. moved)
    checkFinite(race)
    race:destroy()
  end)

  h.it("a container on the lot wrecks the car, which goes back clear of it", function()
    local recoveries = 0
    local race, car = lotRace({ onRecover = function() recoveries = recoveries + 1 end })
    local block = lot.layout().blocks[2]
    local cx = (block.x + block.w / 2) / M
    launch(car, cx, block.y / M - 20, 0, 1, 30)
    run(race, 1.5, function() return car.wreck end)
    h.assertTrue(car.wreck, "should be wrecked")
    run(race, Race.WRECK_TIME + 0.1, function() return not car.wreck end)
    h.assertEq(recoveries, 1)
    h.assertTrue(car:getSpeed() < 3, "starts again from a stop")
    local x, y = car.body:getPosition()
    h.assertTrue(y < block.y - 1.5 * M, string.format("should be clear of the block: %.1f m short", (block.y - y) / M))
    h.assertTrue(math.abs(x / M - cx) < 10, "back where it hit")
    h.assertTrue(math.abs(math.cos(car.body:getAngle())) > 0.95, "pointing along the wall")
    run(race, 1)
    h.assertEq(car.wreck, nil, "driving off doesn't wreck it again")
    checkFinite(race)
    race:destroy()
  end)

  h.it("knocked cones go back once you're far off, and all of them on a respawn", function()
    local race, car = lotRace()
    local near, far = race.cones[1], race.cones[#race.cones]
    car:teleport(near.homeX + 10 * M, near.homeY, 0)
    near.body:setPosition(near.homeX + 3 * M, near.homeY)
    far.body:setPosition(far.homeX + 3 * M, far.homeY)
    race.player.driver = { update = function(_, c) c.input.throttle = 0 c.input.brake = 1 end }
    run(race, 0.1)
    h.assertTrue(near.body:getX() > near.homeX + 1 * M, "a cone in view stays where it was knocked")
    h.assertEq(far.body:getX(), far.homeX, "one out of sight goes back")
    race:respawn(car)
    h.assertEq(near.body:getX(), near.homeX)
    race:destroy()
  end)

  h.it("freestyle on a circuit goes any way it likes", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "freestyle", track = track, laps = 9999, spec = garage[3], seed = 3, startDelay = 0 })
    h.assertEq(race.cones, nil, "no cones on a circuit")
    local car = race.player
    local s = track.samples[1]
    car.driver = { update = function(_, c) c.input.throttle = 0.3 end }
    car:teleport(s.x, s.y, math.atan2(-s.ty, -s.tx))
    car.body:setLinearVelocity(-s.tx * 15 * M, -s.ty * 15 * M)
    local warned = false
    run(race, 3, function() warned = warned or car.wrongWay end)
    h.assertTrue(not warned, "freestyle said wrong way")
    race:destroy()
  end)

  -- The car the pause menu swaps in, against the one it replaces.
  local function otherCar(spec)
    for _, each in ipairs(garage) do
      if math.abs(each.length - spec.length) > 0.3 and math.abs(each.mass - spec.mass) > 100 then return each end
    end
  end

  h.it("a car swapped in on the lot stands where the old one was, stopped", function()
    local race = Race.new({ mode = "freestyle", lot = true, spec = garage[3], seed = 3, startDelay = 0, assist = "sim" })
    local car = race.player
    race.player.driver = { update = function(_, c) c.input.throttle = 1 c.input.steer = 0.3 end }
    run(race, 3)
    h.assertTrue(car:getSpeed() > 5, "should be moving before the swap")
    local x, y, a = car.body:getX(), car.body:getY(), car.body:getAngle()
    local tier = car.model.assist
    car.model.boostTank = garage[3].boostTime / 4
    local spec = otherCar(garage[3])
    race:swapCar(car, spec, { 1, 0, 0 })
    h.assertNear(car.model.boostTank, spec.boostTime / 4, 1e-6, "a swap is no boost refill")
    h.assertEq(race.player, car, "the same car in the race")
    h.assertEq(car.spec, spec)
    h.assertEq(car.model.spec, spec, "with the new car's tyres and engine")
    h.assertEq(car.model.assist.mode, tier.mode, "on the same handling")
    h.assertNear(car.length, spec.length * M, 1e-6)
    h.assertNear(car.width, spec.width * M, 1e-6)
    h.assertNear(car.body:getMass(), spec.mass, 1e-3)
    h.assertEq(car.color[1], 1, "in the new paint")
    h.assertEq(car.fixture:getUserData(), car, "and the world still knows it's a car")
    h.assertNear(car.body:getX(), x, 1e-6)
    h.assertNear(car.body:getY(), y, 1e-6)
    h.assertNear(car.body:getAngle(), a, 1e-6)
    h.assertNear(car:getSpeed(), 0, 1e-6, "from a stop")
    run(race, 3)
    h.assertTrue(car:getSpeed() > 5, "and it drives off")
    checkFinite(race)
    race:destroy()
  end)

  h.it("handling changes on the move, and drives as if it had started that way", function()
    local race = Race.new({ mode = "freestyle", lot = true, spec = garage[3], seed = 3, startDelay = 0, assist = "arcade" })
    local car = race.player
    car.driver = { update = function(_, c) c.input.throttle = 1 c.input.steer = 0.3 end }
    run(race, 3)
    local model, speed, gear, tank = car.model, car:getSpeed(), car.model.gear, car.model.boostTank
    model.drift, model.hold = 1, 1
    car:setHandling("sim")
    h.assertEq(car.model, model, "the same car")
    h.assertNear(car:getSpeed(), speed, 1e-6, "still moving")
    h.assertEq(model.gear, gear)
    h.assertEq(model.boostTank, tank)
    h.assertEq(model.drift, 0, "arcade's held drift is over")
    h.assertEq(model.hold, 0)
    local fresh = dynamics.new(garage[3], "sim")
    h.assertEq(model.assist, fresh.assist)
    h.assertEq(model.tyreC, fresh.tyreC)
    for i, w in ipairs(model.wheels) do h.assertNear(w.tyreB, fresh.wheels[i].tyreB, 1e-9, "tyre " .. i) end
    run(race, 2)
    checkFinite(race)
    race:swapCar(car, garage[4])
    h.assertEq(car.model.assist.mode, "sim", "and a new car keeps it")
    race:destroy()
  end)

  h.it("a swap ends a wreck, and one against a wall isn't a crash", function()
    local race, car = lotRace()
    local block = lot.layout().blocks[2]
    local cx = (block.x + block.w / 2) / M
    launch(car, cx, block.y / M - 20, 0, 1, 30)
    run(race, 1.5, function() return car.wreck end)
    h.assertTrue(car.wreck, "should be wrecked")
    -- The longest car there is, nose to the container where the short one hit.
    local longest = garage[1]
    for _, each in ipairs(garage) do if each.length > longest.length then longest = each end end
    race:swapCar(car, longest)
    h.assertEq(car.wreck, nil, "the new car arrives whole")
    h.assertTrue(not car.input.wrecked and car.input.brake == 0, "and in the driver's hands")
    car:teleport(cx * M, block.y - (longest.length / 2 - 0.9) * M, math.pi / 2)
    car.driver = { update = function(_, c) c.input.throttle = 0 c.input.brake = 1 end }
    local wrecked = false
    run(race, 1, function() wrecked = wrecked or car.wreck ~= nil end)
    h.assertTrue(not wrecked, "being pushed out of the wall wrecked it")
    checkFinite(race)
    race:destroy()
  end)
end)
