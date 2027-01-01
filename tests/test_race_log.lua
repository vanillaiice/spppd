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
  raceLog.drain()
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

  h.it("a crash and a stagger say where on the car the fence hit, for replays", function()
    removeAll()
    local rm = require("src.race_manager")
    -- Only what's logged: the bits a stagger throws need the screen's particles.
    local car_view = require("src.render.car_view")
    local stagger = car_view.stagger
    car_view.stagger = function() end
    local hl, hw
    local ok, why, path = pcall(logged, "full", 1, function(i, race)
      local car = race.player
      hl, hw = car.length / 2 / config.METER, car.width / 2 / config.METER
      if i == 60 then
        -- The fence's hardest contact, as src/world.lua leaves it: at the left front corner.
        car.fenceX, car.fenceY = car:toWorld(car.length / 2 / config.METER, -car.width / 2 / config.METER)
        rm.onStagger(car, 9)
        rm.onCrash(car, 14)
      end
    end)
    car_view.stagger = stagger
    if not ok then error(why, 0) end
    local log = assert(raceLog.read(path))
    local seen = {}
    for _, e in ipairs(log.events) do seen[e.kind] = e end
    for _, kind in ipairs({ "stagger", "crash" }) do
      local e = seen[kind]
      h.assertTrue(e ~= nil, kind)
      h.assertNear(e.data.x, hl, 0.02, kind .. " at the nose")
      h.assertNear(e.data.y, -hw, 0.02, kind .. " on the left")
    end
    h.assertEq(seen.crash.data.hit, 14)
    removeAll()
  end)

  h.it("tells the developer's own log from one to share", function()
    removeAll()
    local seen = {}
    local _, path = logged("full", 1, function(i) if i == 60 then seen.own = raceLog.own() end end)
    h.assertTrue(path ~= nil and seen.own, "the developer's own")
    raceLog.setProfile(false)
    local race, entry = newRace()
    raceLog.begin(race, { race.player }, { mode = "race", entry = entry, assist = "arcade" }, { share = true, settings = {} })
    h.assertEq(raceLog.active(), true)
    h.assertEq(raceLog.own(), false)
    raceLog.finish("test")
    race:destroy()
    raceLog.setProfile(nil)
    raceLog.drain()
    raceLog.closed()
    removeAll()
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

-- SHARE RACE LOGS (src/log_share.lua): the outbox and the sending, with the
-- network stood in for.
local settings = require("src.settings")
local net = require("src.net_http")
local online = require("src.tracks.online")
local share = require("src.log_share")

local function clearOutbox()
  for _, f in ipairs(raceLog.list(raceLog.SHARE_DIR)) do love.filesystem.remove(f.path) end
  raceLog.closed()
end

-- Drives a race logged for sharing (no profile switched on unless given).
local function sharedRace(seconds, profile)
  raceLog.setProfile(profile or false)
  local race, entry = newRace()
  local started = raceLog.begin(race, { race.player }, { mode = "race", entry = entry, assist = "arcade", seed = 7 },
    { share = true, settings = { gearbox = "auto" } })
  for _ = 1, math.floor(seconds / DT) do
    race:step(DT)
    raceLog.step()
  end
  local path = raceLog.finish("test")
  race:destroy()
  raceLog.setProfile(nil)
  raceLog.drain()
  return started, path
end

-- Stands in for the server: answer(url, body, headers) gives the reply's code.
local function standIn(answer)
  local sent = {}
  local real = { request = net.request, available = net.available, resolve = online.resolve }
  net.available = function() return true end
  online.resolve = function(done) done("https://example.test") end
  net.request = function(url, done, method, body, kind, headers)
    sent[#sent + 1] = { url = url, method = method, body = body, kind = kind, headers = headers }
    local code = answer(url, body, headers)
    if code >= 200 and code < 300 then done("{}", nil, code) else done(nil, "refused", code, "{}") end
    return #sent
  end
  return sent, function()
    net.request, net.available, online.resolve = real.request, real.available, real.resolve
  end
end

h.describe("shared race logs", function()
  local minSeconds = raceLog.SHARE_MIN_SECONDS
  local wasOn = settings.shareRaceLogs

  h.it("a shared race's lite log waits in the outbox, marked as shared", function()
    clearOutbox()
    -- Other tests' logs may still be there in this shard.
    removeAll()
    raceLog.SHARE_MIN_SECONDS = 1
    local started, path = sharedRace(2)
    raceLog.SHARE_MIN_SECONDS = minSeconds
    h.assertTrue(started, "logged with no profile switched on")
    h.assertTrue(path and path:find(raceLog.SHARE_DIR, 1, true) == 1, "in the outbox: " .. tostring(path))
    local log = assert(raceLog.read(path))
    h.assertEq(log.header.profile, "lite")
    h.assertEq(log.header.shared, true)
    h.assertEq(log.index.rearGrip, nil, "no insides")
    local closed = raceLog.closed()
    h.assertEq(#closed, 1)
    h.assertEq(closed[1], path, "reported once it's whole")
    h.assertEq(#raceLog.list(), 0, "nothing in the developer's logs")
    clearOutbox()
  end)

  h.it("a race too short to be worth sending is dropped", function()
    clearOutbox()
    local _, path = sharedRace(1)
    h.assertEq(path, nil)
    h.assertEq(#raceLog.list(raceLog.SHARE_DIR), 0)
    h.assertEq(#raceLog.closed(), 0)
  end)

  h.it("a log switched on for developing stays the developer's", function()
    clearOutbox()
    removeAll()
    raceLog.SHARE_MIN_SECONDS = 1
    local _, path = sharedRace(2, "full")
    raceLog.SHARE_MIN_SECONDS = minSeconds
    h.assertTrue(path and path:find(raceLog.DIR .. "/", 1, true) == 1 and not path:find("outbox"), tostring(path))
    h.assertEq(#raceLog.list(raceLog.SHARE_DIR), 0)
    removeAll()
    raceLog.closed()
  end)

  h.it("only offline races on built-in tracks, and only when it's on", function()
    local avail = net.available
    net.available = function() return true end
    local entry = catalog.find("mirage")
    settings.shareRaceLogs = false
    h.assertEq(share.wants({ mode = "race", entry = entry }), false, "off by default")
    settings.shareRaceLogs = true
    h.assertEq(share.wants({ mode = "race", entry = entry }), true)
    h.assertEq(share.wants({ mode = "trial", entry = entry }), true)
    h.assertEq(share.wants({ mode = "race", entry = entry, online = true }), false, "online")
    h.assertEq(share.wants({ mode = "freestyle", entry = entry }), false, "freestyle")
    h.assertEq(share.wants({ mode = "freestyle", map = {} }), false, "a city map")
    h.assertEq(share.wants({ mode = "race", entry = { builtin = false } }), false, "a player's own track")
    h.assertEq(share.wants({ mode = "race", entry = entry, demo = true }), false, "the menu's demo")
    net.available = function() return false end
    h.assertEq(share.wants({ mode = "race", entry = entry }), false, "no HTTPS (the browser)")
    net.available = avail
    settings.shareRaceLogs = wasOn
  end)

  h.it("off by default", function()
    local fresh = love.filesystem.load("src/settings.lua")()
    h.assertEq(fresh.shareRaceLogs, false)
  end)

  local function waiting(name)
    love.filesystem.createDirectory(raceLog.SHARE_DIR)
    love.filesystem.write(raceLog.SHARE_DIR .. "/" .. name, "log " .. name)
    return raceLog.SHARE_DIR .. "/" .. name
  end

  h.it("sends the outbox oldest first, one at a time, and deletes what's taken", function()
    clearOutbox()
    settings.shareRaceLogs = true
    local a, b = waiting("20261220-100000-a.slog"), waiting("20261220-110000-b.slog")
    local sent, restore = standIn(function() return 201 end)
    share.reset()
    share.update()
    h.assertEq(#sent, 1, "one at a time")
    h.assertEq(sent[1].body, "log 20261220-100000-a.slog", "oldest first")
    h.assertTrue(sent[1].url:match("^https://example%.test/api/racelogs%?install=%x+&upload=%x+&part=1&parts=1$") ~= nil,
      sent[1].url)
    h.assertEq(sent[1].method, "POST")
    h.assertEq(sent[1].kind, "application/octet-stream")
    h.assertEq(sent[1].headers, nil, "no added headers: lua-https spoils big bodies with them")
    local id = sent[1].url:match("install=(%x+)")
    h.assertTrue(id and #id == 32 and id:match("^%x+$"), "a random install id")
    h.assertEq(love.filesystem.getInfo(a), nil, "taken, so deleted")
    share.update()
    h.assertEq(#sent, 2)
    h.assertEq(love.filesystem.getInfo(b), nil)
    h.assertEq(sent[2].url:match("install=(%x+)"), id, "the same id every time")
    share.update()
    h.assertEq(#sent, 2, "nothing left")
    restore()
    settings.shareRaceLogs = wasOn
  end)

  h.it("sends a big log in parts under 64 kB, named by its hash", function()
    clearOutbox()
    settings.shareRaceLogs = true
    local path = raceLog.SHARE_DIR .. "/20261220-120000-big.slog"
    love.filesystem.createDirectory(raceLog.SHARE_DIR)
    local noise = {}
    for i = 1, 130 * 1024 do noise[i] = string.char(love.math.random(0, 255)) end
    local bytes = table.concat(noise)
    love.filesystem.write(path, bytes)
    local got = {}
    local sent, restore = standIn(function(url, body)
      local part, parts = url:match("part=(%d+)&parts=(%d+)")
      got[tonumber(part)] = body
      return tonumber(part) < tonumber(parts) and 202 or 201
    end)
    share.reset()
    share.update()
    h.assertEq(#sent, 3, "130 kB in three parts")
    local upload
    for i, s in ipairs(sent) do
      h.assertTrue(#s.body < 64 * 1024, "part " .. i .. " under 64 kB")
      h.assertTrue(s.url:find("part=" .. i .. "&parts=3", 1, true) ~= nil, s.url)
      local id = s.url:match("upload=(%x+)")
      upload = upload or id
      h.assertEq(id, upload, "one upload")
    end
    h.assertEq(table.concat(got), bytes, "the parts make the log")
    local compat = require("src.compat")
    local hash = compat.hash("sha256", bytes):gsub(".", function(c) return string.format("%02x", c:byte()) end)
    h.assertEq(upload, hash:sub(1, 32), "named by its hash")
    h.assertEq(love.filesystem.getInfo(path), nil, "taken, so deleted")
    restore()
    settings.shareRaceLogs = wasOn
  end)

  h.it("keeps a log when the server's busy or away, drops one it refuses for good", function()
    clearOutbox()
    settings.shareRaceLogs = true
    local a = waiting("20261220-100000-a.slog")
    local code = 503
    local sent, restore = standIn(function() return code end)
    share.reset()
    share.update()
    h.assertEq(#sent, 1)
    h.assertTrue(love.filesystem.getInfo(a) ~= nil, "kept for later")
    share.update()
    h.assertEq(#sent, 1, "waits before trying again")
    share.reset()
    code = 429
    share.update()
    h.assertTrue(love.filesystem.getInfo(a) ~= nil, "too many: later")
    for _, missing in ipairs({ 404, 405 }) do
      share.reset()
      code = missing
      share.update()
      h.assertTrue(love.filesystem.getInfo(a) ~= nil, missing .. ": a server that doesn't take logs yet keeps them waiting")
    end
    share.reset()
    code = 400
    share.update()
    h.assertEq(love.filesystem.getInfo(a), nil, "refused for good: dropped")
    restore()
    settings.shareRaceLogs = wasOn
  end)

  h.it("sends nothing while it's off or during a logged race; turning it off empties the outbox", function()
    clearOutbox()
    local a = waiting("20261220-100000-a.slog")
    local sent, restore = standIn(function() return 201 end)
    settings.shareRaceLogs = false
    share.reset()
    share.update()
    h.assertEq(#sent, 0, "off")
    settings.shareRaceLogs = true
    raceLog.setProfile("lite")
    local race, entry = newRace()
    raceLog.begin(race, { race.player }, { mode = "race", entry = entry, assist = "arcade" }, { settings = {} })
    share.update()
    h.assertEq(#sent, 0, "a race is on")
    raceLog.finish("test")
    race:destroy()
    raceLog.setProfile(nil)
    raceLog.drain()
    removeAll()
    share.setOn(false)
    h.assertEq(love.filesystem.getInfo(a), nil, "turning it off deletes what waits")
    h.assertEq(settings.shareRaceLogs, false)
    restore()
    settings.shareRaceLogs = wasOn
    share.reset()
  end)
end)
