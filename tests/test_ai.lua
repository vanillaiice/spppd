-- The AI training foundation: tactics as data, the arena, the tuner's
-- optimiser and the observation (docs/ai-training.md).
local h = require("tests.harness")
local AI = require("src.ai_controller")
local arena = require("src.sim.arena")
local observe = require("src.sim.observe")
local sepCMA = require("tests.sep_cmaes")
local Race = require("src.sim.race")
local garage = require("src.entities.garage")
local raceLog = require("src.race_log")
local NetDriver = require("src.sim.net_driver")
local catalog = require("src.tracks.catalog")
local config = require("src.config")

local DT = config.PHYSICS_DT

local function finite(v) return v == v and v > -math.huge and v < math.huge end

h.describe("AI tactics", function()
  h.it("drives on AI.TACTICS unless told otherwise", function()
    local race = Race.new({ mode = "race", track = arena.track("mirage"), laps = 1, opponents = 0, spec = garage[1], seed = 1 })
    local ai = AI.new(race.track, race.player, {})
    for k, v in pairs(AI.TACTICS) do h.assertEq(ai.t[k], v, k) end
    local other = AI.new(race.track, race.player, { tactics = { followGap = 2.5 } })
    h.assertEq(other.t.followGap, 2.5)
    h.assertEq(AI.TACTICS.followGap, 1.5, "the defaults stay put")
    h.assertTrue(not pcall(AI.new, race.track, race.player, { tactics = { nonsense = 1 } }), "an unknown tactic is refused")
    race:destroy()
  end)

  h.it("a bot file can't carry a field the arena doesn't know", function()
    h.assertTrue(not pcall(arena.bot, { name = "x", skil = 0.9 }))
    h.assertTrue(not pcall(arena.bot, { tactics = { gripshare = 1 } }))
    local bot = arena.bot({ skill = 0.9 })
    h.assertEq(bot.reaction, 0)
    h.assertEq(bot.wobble, 0)
  end)
end)

h.describe("AI arena", function()
  local function race(seed, bots)
    return arena.race({ track = "speedway", car = "smiley", laps = 1, seed = seed, bots = bots })
  end

  h.it("runs the same race the same way", function()
    local bots = { arena.bot(arena.PRESETS.pro), arena.bot({ name = "wobbly", skill = 0.9, wobble = 0.15 }) }
    local a, b = race(3, bots), race(3, bots)
    for g = 1, 2 do
      h.assertEq(a[g].place, b[g].place)
      h.assertEq(a[g].time, b[g].time)
      h.assertEq(a[g].contacts, b[g].contacts)
    end
    h.assertTrue(a[1].time and a[2].time, "both finish")
  end)

  h.it("a faster bot wins, wherever it starts", function()
    local ace, rookie = arena.bot(arena.PRESETS.ace), arena.bot(arena.PRESETS.rookie)
    for i = 1, 2 do
      local bots, sides = arena.grid(ace, rookie, 2, i)
      h.assertEq(arena.score(race(i, bots), sides), 1, "match " .. i)
    end
  end)

  h.it("deals the grid out fairly", function()
    local a, b = { name = "a" }, { name = "b" }
    local one, s1 = arena.grid(a, b, 4, 1)
    local two, s2 = arena.grid(a, b, 4, 2)
    h.assertTrue(one[1] ~= two[1], "pole swaps between matches")
    local count = 0
    for g = 1, 4 do if s1[g] == 1 then count = count + 1 end end
    h.assertEq(count, 2, "two of each side")
    h.assertEq(s1[1] ~= s1[2], true, "the sides take turns down the grid")
    h.assertEq(s2[1] ~= s2[2], true)
    -- One of side 1 ahead of both of side 2: 2 of 4 pairs.
    h.assertNear(arena.score({ { place = 1 }, { place = 2 }, { place = 4 }, { place = 3 } }, { 1, 2, 1, 2 }), 0.5, 1e-9)
  end)

  h.it("matches go round the tracks and cars", function()
    local plan = { tracks = { "a", "b" }, cars = { "x", "y" }, laps = 2 }
    local seen = {}
    for i = 1, 4 do
      local m = arena.match(plan, i)
      seen[m.track .. m.car] = true
      h.assertEq(m.seed, i)
    end
    h.assertTrue(seen.ax and seen.bx and seen.ay and seen.by)
  end)
end)

h.describe("AI tuner", function()
  h.it("separable CMA-ES finds the bottom of a bowl", function()
    local goal = { 0.2, 0.7, 0.5, 0.9 }
    local rng = love.math.newRandomGenerator(5)
    local best, f = sepCMA({ 0.5, 0.5, 0.5, 0.5 }, 0.3, 60, function(xs)
      local out = {}
      for k, x in ipairs(xs) do
        local d = 0
        for i = 1, #x do d = d + (x[i] - goal[i]) ^ 2 end
        out[k] = d
      end
      return out
    end, rng)
    h.assertTrue(f < 1e-4, "converged: " .. f)
    for i = 1, 4 do h.assertNear(best[i], goal[i], 0.02) end
  end)
end)

h.describe("AI observation", function()
  h.it("has a name for every number, and the numbers are sane", function()
    h.assertEq(#observe.NAMES, observe.SIZE)
    local race = Race.new({ mode = "race", track = arena.track("mirage"), laps = 1, opponents = 2, spec = garage[1], seed = 2,
      startDelay = 0.1 })
    race.player.driver = AI.new(race.track, race.player, { skill = 1 })
    for _ = 1, 600 do race:step(DT) end
    local obs = observe.car(race, race.player)
    h.assertEq(#obs, observe.SIZE)
    for i, v in ipairs(obs) do h.assertTrue(finite(v), observe.NAMES[i]) end
    h.assertBetween(obs[1], 0.05, 1, "moving")
    h.assertBetween(obs[6], 0.8, 1, "pointing up the road")
    h.assertEq(#observe.actions(race.player), #observe.ACTIONS)
    race:destroy()
  end)

  h.it("reads the same from a race log as from the race", function()
    raceLog.setProfile("full")
    local entry = catalog.find("mirage")
    local race = Race.new({ mode = "race", track = arena.track("mirage"), laps = 1, opponents = 2, spec = garage[1], seed = 4,
      assist = "arcade", startDelay = 0.2 })
    race.player.driver = AI.new(race.track, race.player, { skill = 1 })
    for i = 2, #race.cars do race.cars[i].driver = AI.new(race.track, race.cars[i], { skill = 0.9 }) end
    raceLog.begin(race, { race.player }, { mode = "race", entry = entry, assist = "arcade", seed = 4 }, { settings = {} })
    local live
    for i = 1, 900 do
      race:step(DT)
      raceLog.step()
      if i == 900 then live = observe.car(race, race.player) end
    end
    local path = raceLog.finish("test")
    race:destroy()
    raceLog.setProfile(nil)
    local log = raceLog.read(path)
    love.filesystem.remove(path)
    local I, last = log.index, log.rows[1][#log.rows[1]]
    local spec = log.header.people[1].spec
    -- Everyone else where the log last saw them (30 times a second).
    local field = {}
    for _, o in ipairs(log.others) do if o[2] ~= 1 then field[o[2]] = { x = o[3], y = o[4], a = o[5], speed = o[6] } end end
    local others = {}
    for _, o in pairs(field) do others[#others + 1] = o end
    local fromLog = observe.view(arena.track("mirage"), {
      x = last[I.x], y = last[I.y], a = last[I.a], vf = last[I.vx], vr = last[I.vy], yaw = last[I.yaw],
      gear = last[I.gear], rpm = last[I.rpm], redline = spec.redline, off = last[I.offTrack] == 1,
      tank = last[I.tank] / spec.boostTime, boostOn = last[I.boostOn], wreck = last[I.wreck] == 1,
    }, others)
    -- The road and the car agree to the log's rounding; the other cars to
    -- within the 30 Hz they're logged at.
    local carsFrom = 13 + #observe.AHEAD * 4
    for i = 1, observe.SIZE do
      h.assertNear(fromLog[i], live[i], i > carsFrom and 0.05 or 0.01, observe.NAMES[i])
    end
  end)
end)

-- A model of `sizes` (after the inputs), its weights from `fill(layer, i)`.
local function model(sizes, fill, bias)
  local m = { observe = observe.VERSION, mean = {}, std = {}, layers = {} }
  for i = 1, observe.SIZE do m.mean[i], m.std[i] = 0, 1 end
  local width = observe.SIZE
  for l, outputs in ipairs(sizes) do
    local layer = { inputs = width, outputs = outputs, w = {}, b = {} }
    for i = 1, width * outputs do layer.w[i] = fill and fill(l, i) or 0 end
    for o = 1, outputs do layer.b[o] = bias and bias(l, o) or 0 end
    m.layers[l] = layer
    width = outputs
  end
  return m
end

h.describe("AI learned driver", function()
  h.it("refuses a model that doesn't fit the game", function()
    h.assertEq(NetDriver.check(model({ 5 })), nil)
    h.assertEq(NetDriver.check(model({ 16, 5 })), nil)
    local old = model({ 5 })
    old.observe = observe.VERSION + 1
    h.assertTrue(NetDriver.check(old) ~= nil, "another observe version")
    h.assertTrue(NetDriver.check(model({ 4 })) ~= nil, "a hand short")
    local torn = model({ 8, 5 })
    table.remove(torn.layers[2].w)
    h.assertTrue(NetDriver.check(torn) ~= nil, "weights short")
    h.assertTrue(not pcall(arena.bot, { name = "x", model = old }), "the arena refuses it too")
  end)

  h.it("computes a layer as written: inputs scaled, tanh between, raw at the end", function()
    local m = model({ 2, 5 }, function(l, i) return ((l * 31 + i * 17) % 13 - 6) / 20 end, function(l, o) return o / 10 - l / 5 end)
    for i = 1, observe.SIZE do m.mean[i], m.std[i] = i / 100, 1 + i / 50 end
    local obs = {}
    for i = 1, observe.SIZE do obs[i] = math.sin(i) end
    local hidden = {}
    for o = 1, 2 do
      local sum = m.layers[1].b[o]
      for i = 1, observe.SIZE do sum = sum + m.layers[1].w[(o - 1) * observe.SIZE + i] * (obs[i] - m.mean[i]) / m.std[i] end
      hidden[o] = math.tanh(sum)
    end
    local out = NetDriver.forward(m, obs)
    for o = 1, 5 do
      local want = m.layers[2].b[o] + m.layers[2].w[(o - 1) * 2 + 1] * hidden[1] + m.layers[2].w[(o - 1) * 2 + 2] * hidden[2]
      h.assertNear(out[o], want, 1e-12)
    end
    local steer, throttle, brake, handbrake, boost = NetDriver.hands({ 0, 3, -3, 1, -1 })
    h.assertEq(steer, 0)
    h.assertBetween(throttle, 0.9, 1)
    h.assertBetween(brake, 0, 0.1)
    h.assertTrue(handbrake and not boost)
  end)

  h.it("drives in the arena from a bot file's model", function()
    -- Flat out and straight ahead: all it knows.
    local m = model({ 5 }, nil, function(_, o) return o == 2 and 4 or (o == 1 and 0 or -4) end)
    local bot = arena.bot({ name = "net", model = m })
    local rows = arena.race({ track = "speedway", car = "smiley", laps = 1, seed = 1, bots = { bot, arena.bot(arena.PRESETS.pro) } })
    h.assertTrue(rows[1].distance > 50, "it went: " .. rows[1].distance .. " m")
    h.assertTrue(rows[2].time ~= nil, "the AI beside it still finished")
  end)

  h.it("drives as the AI when the AI taught it, and as a person if not", function()
    local m = model({ 5 })
    h.assertTrue(NetDriver.check(m) == nil)
    local seen = {}
    for _, ai in ipairs({ false, true }) do
      m.ai = ai or nil
      local rows = arena.race({ track = "speedway", car = "smiley", laps = 1, seed = 1, bots = { arena.bot({ name = "net", model = m }) },
        onStep = function(_, cars) seen[ai] = cars[1].input.ai end })
      h.assertTrue(rows[1] ~= nil)
    end
    h.assertEq(seen[false], false)
    h.assertEq(seen[true], true)
    m.ai = "yes"
    h.assertTrue(NetDriver.check(m) ~= nil, "ai is a boolean")
  end)

  h.it("DAgger: the teacher's hands are the label, the student's drive", function()
    local dataset = require("tests.ai_dataset")
    local car = { input = {} }
    local student = { update = function(_, c) c.input.steer, c.input.throttle = -1, 0 end }
    local teacher = { update = function(_, c) c.input.steer, c.input.throttle, c.input.brake = 0.5, 1, 0 end }
    local rng = love.math.newRandomGenerator(3)
    local alone = dataset.taught(student, teacher, rng, 0)
    alone:update(car, {}, 1 / 120)
    h.assertEq(alone.label[1], 0.5)
    h.assertEq(alone.label[2], 1)
    h.assertEq(car.input.steer, -1, "the student drove")
    local always = dataset.taught(student, teacher, rng, 1)
    always:update(car, {}, 1 / 120)
    h.assertEq(car.input.steer, 0.5, "the teacher drove")
  end)
end)
