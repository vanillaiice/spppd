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

  h.it("picking a mode on PLAY opens its setup, with its rows", function()
    local saved = settings.mode
    local function labels()
      local out = {}
      for _, row in ipairs(menu.rows("setup")) do out[row.label] = true end
      return out
    end
    for _, row in ipairs(menu.rows("play")) do
      row.activate()
      h.assertEq(menu.screen, "setup")
      h.assertEq(settings.mode, row.mode)
      local kind, got = modes.get(row.mode), labels()
      h.assertEq(got.OPPONENTS == true, kind.opponents == true, row.mode .. " opponents")
      h.assertEq(got.LAPS == true, kind.laps ~= nil, row.mode .. " laps")
      h.assertEq(got.RULES == true, kind.records == true, row.mode .. " rules")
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

  -- Puts the cars in this order, front first, and has the leader finish lap n.
  local function lap(race, order, n)
    for i, car in ipairs(order) do car.distance = (#order - i) * 10 end
    race:standings()
    local leader = order[1]
    leader.lapsDone = n
    modes.get("elimination").onLap(race, leader)
    race:standings()
  end

  h.it("ELIMINATION runs one lap fewer than the cars, and needs a rival", function()
    local race = elimination(3)
    h.assertEq(race.laps, 3)
    race:destroy()
    race = elimination(5)
    h.assertEq(race.laps, 5)
    race:destroy()
  end)

  h.it("ELIMINATION: each time the leader starts a lap, last place running is out", function()
    local race = elimination(3)
    local you, a, b, c = race.player, race.cars[2], race.cars[3], race.cars[4]
    lap(race, { a, you, b, c }, 1)
    h.assertEq(c.outAt, 1, "last place goes")
    h.assertEq(#race.cars, 3, "and leaves the road")
    h.assertEq(c.place, 4)
    h.assertEq(c.outLap, 1)
    lap(race, { a, you, b }, 1)
    h.assertEq(b.outAt, nil, "only once a lap")
    -- Someone behind the leader finishing the same lap changes nothing either.
    you.lapsDone = 1
    modes.get("elimination").onLap(race, you)
    h.assertEq(b.outAt, nil)
    lap(race, { you, a, b }, 2)
    h.assertEq(b.outAt, 2)
    h.assertEq(b.place, 3, "out later ranks above out earlier")
    h.assertEq(c.place, 4)
    h.assertTrue(not you.outAt and not a.outAt)
    race:destroy()
  end)

  h.it("ELIMINATION: knocked out, you ghost on behind your result and the AI drives", function()
    local race = elimination(2)
    local you, a, b = race.player, race.cars[2], race.cars[3]
    lap(race, { a, b, you }, 1)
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

  h.it("ELIMINATION's setup has at least one rival and says the laps", function()
    local saved, savedOpp = settings.mode, settings.opponents
    settings.mode, settings.opponents = "elimination", 0
    local laps
    for _, row in ipairs(menu.rows("setup")) do
      if row.label == "LAPS" then laps = row end
    end
    h.assertEq(settings.opponents, 1)
    h.assertEq(laps.value(), "1")
    settings.opponents = 5
    h.assertEq(laps.value(), "5")
    settings.mode, settings.opponents = saved, savedOpp
  end)
end)
