local h = require("tests.harness")
local modes = require("src.modes")
local menu = require("src.menu")
local settings = require("src.settings")
local Race = require("src.sim.race")
local Track = require("src.sim.track")
local catalog = require("src.tracks.catalog")

h.describe("modes", function()
  h.it("each has a name and a line for PLAY, and PLAY offers them all in order", function()
    local rows = menu.rows("play")
    h.assertEq(#rows, #modes.ORDER)
    for i, id in ipairs(modes.ORDER) do
      local mode = modes.get(id)
      h.assertEq(mode.id, id)
      h.assertTrue(type(mode.name) == "string" and type(mode.sub) == "string", id)
      h.assertEq(rows[i].label, mode.name)
    end
  end)

  h.it("anything unknown plays as a race", function()
    h.assertEq(modes.get("nonsense").id, "race")
    h.assertEq(modes.get(nil).id, "race")
  end)

  h.it("the three there were keep what they did", function()
    h.assertTrue(modes.has("race", "opponents") and modes.has("race", "standings") and modes.has("race", "split"))
    h.assertEq(modes.get("race").laps, "choose")
    h.assertTrue(modes.has("trial", "records") and not modes.has("trial", "split") and not modes.has("trial", "laps"))
    h.assertTrue(modes.has("freestyle", "anyWay") and modes.has("freestyle", "lot") and modes.has("freestyle", "drift"))
    h.assertTrue(not modes.has("freestyle", "opponents") and not modes.has("trial", "opponents"))
  end)

  h.it("setup offers GARAGE, but not in the browser, which comes without the models", function()
    local web = require("src.web")
    local was = web.on
    local function offered()
      for _, row in ipairs(menu.rows("setup")) do
        if row.id == "garage" then return true end
      end
      return false
    end
    web.on = false
    local desktop = offered()
    web.on = true
    local browser = offered()
    web.on = was
    h.assertTrue(desktop)
    h.assertTrue(not browser)
  end)

  h.it("picking a mode on PLAY opens its setup, with its rows", function()
    local saved = settings.mode
    local function labels()
      local out = {}
      for _, row in ipairs(menu.rows("setup")) do out[row.id] = true end
      return out
    end
    for _, row in ipairs(menu.rows("play")) do
      row.activate()
      h.assertEq(menu.screen, "setup")
      h.assertEq(settings.mode, row.mode)
      local kind, got = modes.get(row.mode), labels()
      h.assertEq(got.opponents == true, kind.opponents == true, row.mode .. " opponents")
      h.assertEq(got.laps == true, kind.laps ~= nil, row.mode .. " laps")
      h.assertEq(got.rules == true, kind.records == true, row.mode .. " rules")
    end
    settings.mode = saved
    menu.go("main")
  end)

  -- A grid of four on a real track, with the order set by hand.
  local function elimination(opponents)
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "elimination", track = track, laps = 9999, opponents = opponents or 3, seed = 3,
      startDelay = 0.01 })
    race.phase = "racing"
    return race
  end

  -- These cars cross the line to finish lap n, in this order.
  local function cross(race, n, ...)
    for _, car in ipairs({ ... }) do
      race.time = race.time + 0.1
      car.crossed[n] = race.time
      car.lapsDone = n
      car.distance = n * 1000 + car.distance % 1000
      race:standings()
      modes.get("elimination").onLap(race, car)
      race:standings()
    end
  end

  h.it("ELIMINATION runs one lap fewer than the cars, and needs a rival", function()
    local race = elimination(3)
    h.assertEq(race.laps, 3)
    race:destroy()
    race = elimination(5)
    h.assertEq(race.laps, 5)
    race:destroy()
  end)

  h.it("ELIMINATION: each lap, the last car to cross the line is out", function()
    local race = elimination(3)
    local you, a, b, c = race.player, race.cars[2], race.cars[3], race.cars[4]
    cross(race, 1, a, you)
    h.assertTrue(not c.outAt and not b.outAt, "last place has the lap to fight back")
    cross(race, 1, c)
    h.assertEq(b.outAt, 1, "out when the car ahead of it crosses")
    h.assertEq(#race.cars, 3, "and leaves the road")
    h.assertEq(b.place, 4)
    h.assertEq(b.outLap, 1)
    cross(race, 2, you, c)
    h.assertEq(a.outAt, 2)
    h.assertEq(a.place, 3, "out later ranks above out earlier")
    h.assertEq(b.place, 4)
    -- The last lap is a straight fight: crossing first wins, and nobody's knocked out.
    cross(race, 3, c)
    h.assertTrue(not you.outAt)
    h.assertEq(race.outLaps, 2)
    race:destroy()
  end)

  h.it("ELIMINATION: knocked out, you ghost on behind your result and the AI drives", function()
    local race = elimination(2)
    local you, a, b = race.player, race.cars[2], race.cars[3]
    cross(race, 1, a, b)
    h.assertEq(you.outAt, 1)
    h.assertEq(#race.cars, 3, "your car stays")
    h.assertTrue(you.ghostTimer > 1000, "as a ghost")
    h.assertTrue(you.driver and you.driver.update, "driven for you")
    h.assertEq(you.place, 3)
    local hud = require("src.hud")
    h.assertEq((hud.finishHeading(you.place, false, you.outAt)), "OUT IN 3RD")
    h.assertEq(hud.outText(you), "OUT AFTER LAP 1")
    -- Its laps stop counting, so it can't finish.
    for _ = 1, 240 do race:step(1 / 120) end
    h.assertTrue(not you.finished)
    race:destroy()
  end)

  -- Online, as one screen sees it: the cars in `remote` are driven elsewhere, and
  -- what's known of them is what their packets have said.
  local function onlineElimination()
    local race = elimination(2)
    race.online = true
    for i = 2, 3 do race.cars[i].remote, race.cars[i].slot, race.cars[i].seen = true, i, 0 end
    race.player.slot = 1
    return race
  end

  -- A rival's packet: across lap n at `at`, or not across as of `seen`.
  local function heard(race, car, n, at, seen)
    if at then car.crossed[n], car.lapsDone = at, n end
    car.seen = seen
    modes.get("elimination").step(race)
  end

  local function crossHere(race, n, at)
    race.time = at
    race.player.crossed[n], race.player.lapsDone = at, n
    modes.get("elimination").onLap(race, race.player)
  end

  h.it("ELIMINATION online: a near tie on the line knocks out the same car on every screen", function()
    -- Slot 1 crosses at 100.00, slot 3 at 100.05, slot 2 was across long before.
    -- On slot 1's screen, its own crossing comes first and slot 3's packet later.
    local one = onlineElimination()
    local two, three = one.cars[2], one.cars[3]
    heard(one, two, 1, 90, 95)
    crossHere(one, 1, 100.00)
    heard(one, three, 1, nil, 99.95)
    h.assertTrue(not three.outAt and not one.player.outAt, "not heard from after 100.00 yet: wait")
    heard(one, three, 1, 100.05, 100.10)
    h.assertEq(three.outAt, 1, "slot 3 crossed last")
    one:destroy()

    -- On slot 3's screen, it is the one here, and slot 1 is the packet late.
    local other = onlineElimination()
    local p1, p2 = other.cars[2], other.cars[3]
    p1.slot, p2.slot, other.player.slot = 1, 2, 3
    heard(other, p2, 1, 90, 95)
    heard(other, p1, 1, nil, 99.98)
    crossHere(other, 1, 100.05)
    h.assertTrue(not other.player.outAt and not p1.outAt, "slot 1 might have crossed first: wait")
    heard(other, p1, 1, 100.00, 100.10)
    h.assertEq(other.player.outAt, 1, "the same car is out here: this one")
    other:destroy()
  end)

  h.it("ELIMINATION online: not across when the others are, and heard from after, is out", function()
    local race = onlineElimination()
    local two, three = race.cars[2], race.cars[3]
    heard(race, two, 1, 50, 55)
    crossHere(race, 1, 60)
    heard(race, three, 1, nil, 59.9)
    h.assertTrue(not three.outAt)
    heard(race, three, 1, nil, 60.2)
    h.assertEq(three.outAt, 1)
    h.assertEq(race.laps, 2, "three cars, two laps")
    race:destroy()
  end)

  h.it("ELIMINATION driven for real: one out after lap 1, the other two race it out", function()
    local AI = require("src.ai_controller")
    local race = elimination(2)
    race.player.driver = AI.new(race.track, race.player, { skill = 0.9 })
    local all = { race.cars[1], race.cars[2], race.cars[3] }
    local t, knocked = 0, nil
    while t < 600 and not (race.phase == "finished" or #race.order > 0 and race.order[1].finished
        and race.order[2].finished) do
      race:step(1 / 60)
      t = t + 1 / 60
      for _, car in ipairs(all) do
        if car.outAt and not knocked then
          knocked = car
          -- Out the moment the second of the others crossed the line for lap 1.
          local crossed = 0
          for _, other in ipairs(all) do if other ~= car and other.lapsDone >= 1 then crossed = crossed + 1 end end
          h.assertEq(crossed, 2, "both others across")
          h.assertTrue(car.lapsDone < 1, "and it isn't")
        end
      end
    end
    h.assertTrue(knocked, "someone went out")
    h.assertEq(knocked.place, 3)
    local finished = 0
    for _, car in ipairs(all) do if car.finished then finished = finished + 1 end end
    h.assertEq(finished, 2, "the last two finish")
    race:destroy()
  end)

  h.it("ELIMINATION's setup has at least one rival and says the laps", function()
    local saved, savedOpp = settings.mode, settings.opponents
    settings.mode, settings.opponents = "elimination", 0
    local laps
    for _, row in ipairs(menu.rows("setup")) do
      if row.id == "laps" then laps = row end
    end
    h.assertEq(settings.opponents, 1)
    h.assertEq(laps.value(), "1")
    settings.opponents = 5
    h.assertEq(laps.value(), "5")
    settings.mode, settings.opponents = saved, savedOpp
  end)

  -- A stand-in car for the score: sliding or not, at a speed and angle.
  local function fakeCar()
    local car = { fenceHit = 0, model = { beta = 0, slideAngle = 0 }, speed = 20 }
    car.getSpeed = function(c) return c.speed * require("src.config").METER end
    car.drift = require("src.sim.drift_score").new()
    return car
  end
  local function slide(car, seconds, angle)
    local D = require("src.sim.drift_score")
    car.model.beta, car.model.slideAngle = math.rad(angle or 30), math.rad(angle or 30)
    for _ = 1, math.floor(seconds * 120) do D.step(car, 1 / 120) end
  end
  local function straight(car, seconds)
    slide(car, seconds, 0)
  end

  h.it("drift score: a combo banks once the car is straight, and linked slides raise the multiplier", function()
    local car = fakeCar()
    local d = car.drift
    slide(car, 1)
    h.assertTrue(d.combo > 0 and d.total == 0, "builds while sliding")
    straight(car, 0.3)
    slide(car, 1)
    h.assertEq(d.chain, 2, "a second slide inside the combo")
    straight(car, 0.3)
    slide(car, 1)
    h.assertEq(d.chain, 3)
    local pending = require("src.sim.drift_score").pending(d)
    straight(car, 1)
    h.assertEq(d.total, pending, "banked times the multiplier")
    h.assertEq(d.chain, 1)
    h.assertEq(d.top, 3)
    h.assertEq(d.best, pending)
    -- Never past five.
    for _ = 1, 8 do slide(car, 0.6) straight(car, 0.2) end
    h.assertEq(d.chain, 5)
  end)

  h.it("drift score: a wall or four wheels off loses the combo in progress, not the bank", function()
    local car = fakeCar()
    local d = car.drift
    slide(car, 1)
    straight(car, 1)
    local banked = d.total
    slide(car, 1)
    car.fenceHit = 5
    slide(car, 0.1)
    h.assertEq(d.total, banked)
    h.assertEq(d.lost, 1)
    car.fenceHit = 0
    slide(car, 1)
    car.offTrack = true
    slide(car, 0.1)
    h.assertEq(d.lost, 2)
    h.assertEq(d.total, banked)
  end)

  h.it("DRIFT ATTACK: the clock ends the run, banks what's building and keeps the best", function()
    local track = Track.new(catalog.builtin()[1].def)
    local race = Race.new({ mode = "drift", track = track, laps = 9999, opponents = 0, seed = 3, clock = 60,
      startDelay = 0.01 })
    h.assertEq(#race.cars, 1, "alone")
    h.assertEq(race.clock, 60)
    local you = race.player
    h.assertTrue(you.drift, "scored")
    race.phase = "racing"
    you.drift.combo = 100
    race.time = 60
    modes.get("drift").step(race, 0)
    h.assertTrue(you.finished)
    h.assertEq(you.drift.total, 100)
    race:destroy()
    local name = "test-drift-" .. os.time()
    h.assertEq(settings.driftBest(name, "wedge", 60), nil)
    h.assertTrue(settings.submitDrift(name, "wedge", 60, 500))
    h.assertTrue(not settings.submitDrift(name, "wedge", 60, 400))
    h.assertTrue(settings.submitDrift(name, "wedge", 60, 600))
    h.assertEq(settings.driftBest(name, "wedge", 60), 600)
    h.assertEq(settings.driftBest(name, "wedge", 90), nil, "each clock its own")
    h.assertEq(require("src.hud").points(12345), "12,345 POINTS")
  end)

  h.it("DRIFT ATTACK's setup picks the clock, and has no rivals or laps", function()
    local saved = settings.mode
    settings.mode = "drift"
    local got = {}
    for _, row in ipairs(menu.rows("setup")) do got[row.id] = row end
    h.assertTrue(got.clock, "CLOCK")
    h.assertTrue(not got.opponents and not got.laps)
    settings.mode = saved
  end)
end)

-- What the pause screen says of the race, by mode.
h.describe("pause figures", function()
  local overlays = require("src.menus.overlays")
  local function labels(mode, extra, best)
    local opts = { mode = mode, track = Track.new(catalog.find("mirage").def), laps = 3, opponents = 3, seed = 3,
      startDelay = 0.01 }
    for k, v in pairs(extra or {}) do opts[k] = v end
    local race = Race.new(opts)
    race:standings()
    race.player.bestLap = best
    local out = {}
    for _, f in ipairs(overlays.pauseFacts(race)) do out[#out + 1] = f[1] end
    race:destroy()
    return table.concat(out, " ")
  end

  h.it("a race: where you are, the lap and the time", function()
    h.assertEq(labels("race"), "POSITION LAP TIME")
  end)

  h.it("freestyle: the score and the time; drift attack: the time left", function()
    h.assertEq(labels("freestyle", { opponents = 0, laps = 9999 }), "SCORE TIME")
    h.assertEq(labels("drift", { opponents = 0, laps = 9999, clock = 60 }), "SCORE TIME LEFT")
  end)

  h.it("a trial shows the best lap once there is one", function()
    h.assertEq(labels("trial", { opponents = 0 }), "TIME")
    h.assertEq(labels("trial", { opponents = 0 }, 61.2), "TIME BEST LAP")
  end)
end)
