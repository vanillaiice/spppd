local h = require("tests.harness")
local Race = require("src.sim.race")
local AI = require("src.ai_controller")
local Track = require("src.sim.track")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local config = require("src.config")
local raceLog = require("src.race_log")

local DT = config.PHYSICS_DT

local track
local function newRace()
  local entry = catalog.find("mirage")
  track = track or Track.new(entry.def)
  local race = Race.new({ mode = "race", track = track, laps = 2, opponents = 2, spec = garage.byId("4wd_monster") or garage[1],
    assist = "arcade", seed = 7, startDelay = 0.2 })
  race.player.driver = AI.new(track, race.player, { skill = 1 })
  for i = 2, #race.cars do race.cars[i].driver = AI.new(track, race.cars[i], { skill = 0.9 }) end
  return race, entry
end

-- Drives a logged race for `seconds` and returns the log's path.
local function logged(profile, seconds, between)
  raceLog.setProfile(profile)
  local race, entry = newRace()
  local started = raceLog.begin(race, { race.player }, { mode = "race", entry = entry, assist = "arcade", seed = 7 },
    { settings = { gearbox = "auto" } })
  for i = 1, math.floor(seconds / DT) do
    race:step(DT)
    raceLog.step()
    if between then between(i, race) end
  end
  local path = raceLog.finish("test")
  race:destroy()
  raceLog.setProfile(nil)
  return started, path
end

local function removeAll()
  for _, f in ipairs(raceLog.list()) do love.filesystem.remove(f.path) end
end

h.describe("race log", function()
  h.it("writes nothing when it's off", function()
    removeAll()
    local started, path = logged(false, 0.5)
    h.assertEq(started, false)
    h.assertEq(path, nil)
    h.assertEq(#raceLog.list(), 0)
  end)

  h.it("keeps every step of the driver, the field, events and marks", function()
    removeAll()
    local seconds = 3
    local _, path = logged("full", seconds, function(i, race)
      if i == 200 then raceLog.mark("good", 1) end
      if i == 220 then raceLog.event("crash", race.player, { hit = 12 }) end
    end)
    h.assertTrue(path and love.filesystem.getInfo(path), "a file was written")
    local log = assert(raceLog.read(path))
    local rows = log.rows[1]
    h.assertEq(#rows, math.floor(seconds / DT), "a row a step")
    h.assertEq(log.header.people[1].tier, "arcade")
    h.assertEq(log.header.format, raceLog.FORMAT)
    h.assertTrue(log.header.K.DRIFT_REAR_CUT ~= nil, "the constants it was driven with")
    h.assertTrue(log.index.rearGrip ~= nil, "full logs carry the drift model's numbers")
    h.assertEq(#log.marks, 1)
    h.assertEq(log.marks[1].kind, "good")
    local crash
    for _, e in ipairs(log.events) do if e.kind == "crash" then crash = e end end
    h.assertTrue(crash and crash.data.hit == 12 and crash.data.slot == 1, "the crash, with whose it was")
    -- Three cars at OTHER_HZ.
    local expect = math.floor(seconds * raceLog.OTHER_HZ) * 3
    h.assertTrue(math.abs(#log.others - expect) <= 3, "the field: " .. #log.others .. " of " .. expect)
    -- It moved, and the numbers line up with the car's speed.
    local last = rows[#rows]
    h.assertTrue(last[log.index.speed] > 5, "the car got going")
    local vx, vy = last[log.index.vx], last[log.index.vy]
    h.assertNear(math.sqrt(vx * vx + vy * vy), last[log.index.speed], 0.05)
    -- Nothing that names anyone.
    local header = love.filesystem.read(path) and raceLog.decode(love.filesystem.read(path)):match("\nH ([^\n]+)")
    h.assertTrue(not header:find("playerName") and not header:find("driver"), "no names")
  end)

  h.it("lite logs a quarter of the steps and leaves out the model's insides", function()
    removeAll()
    local _, path = logged("lite", 2)
    local log = assert(raceLog.read(path))
    h.assertEq(#log.rows[1], math.floor(2 / DT / 4))
    h.assertEq(log.index.rearGrip, nil)
    h.assertTrue(log.index.beta ~= nil)
  end)

  h.it("reads what's whole of a log cut short", function()
    removeAll()
    local _, path = logged("full", 12)
    local bytes = love.filesystem.read(path)
    local whole = assert(raceLog.read(path))
    love.filesystem.write(path, bytes:sub(1, #bytes - 50))
    local cut = assert(raceLog.read(path))
    h.assertTrue(#cut.rows[1] > 0 and #cut.rows[1] < #whole.rows[1], "the frames before the cut")
  end)

  h.it("the tools read it: report, CSV and a drawing", function()
    removeAll()
    local _, path = logged("full", 4)
    local tools = require("tests.racelog")
    local dir = love.filesystem.getSaveDirectory()
    local print_ = print
    print = function() end
    local ok, err = pcall(function()
      tools("report", path)
      tools("csv", path, dir .. "/test-log.csv")
      tools("svg", path, dir .. "/test-log.svg")
    end)
    print = print_
    h.assertTrue(ok, tostring(err))
    local csv = love.filesystem.read("test-log.csv")
    h.assertTrue(csv and csv:match("^slot,tick,t,"), "CSV with its columns")
    local svg = love.filesystem.read("test-log.svg")
    h.assertTrue(svg and svg:find("<polygon") and svg:find("<line"), "the road and the line")
    love.filesystem.remove("test-log.csv")
    love.filesystem.remove("test-log.svg")
    removeAll()
  end)
end)
