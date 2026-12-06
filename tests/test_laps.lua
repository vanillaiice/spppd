local h = require("tests.harness")
local json = require("src.lib.json")
local settings = require("src.settings")
local account = require("src.account")
local ghostCode = require("src.ghost_code")
local laps = require("src.laps")

local KEY = string.char(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15)
local FRAMES = { 100, -200, 0.5, 110, -190, 0.6, 120, -180, 0.7, 130, -170, 0.8 }

-- A driver of our own on a server of our own, then everything put back.
local function withDriver(server, run)
  local oldFile, oldServer, oldSend = account.FILE, settings.server, settings.sendLaps
  account.FILE, settings.server, settings.sendLaps = "test-laps-account.lua", server, true
  love.filesystem.write(account.FILE, "return " .. settings.serialize({
    [server] = { id = 1001, name = "SPEEDY", key = account.base64url(KEY), recovery = "r" },
  }))
  account.load()
  local ok, err = pcall(run)
  love.filesystem.remove(account.FILE)
  account.FILE, settings.server, settings.sendLaps = oldFile, oldServer, oldSend
  account.load()
  if not ok then error(err, 0) end
end

local function fakeNet(answer)
  local net = require("src.net_http")
  local saved = { net.askWeb, net.get, net.post }
  local seen = {}
  net.askWeb = function(_, _, done) done("https://laps.example") end
  net.get = function(url, done) seen.url = url answer(done) end
  net.post = function(url, body, done) seen.url, seen.body = url, body answer(done) end
  return seen, function() net.askWeb, net.get, net.post = saved[1], saved[2], saved[3] end
end

local function builtin(name)
  return require("src.tracks.catalog").find(name)
end

h.describe("ghost code", function()
  h.it("comes back as it went", function()
    local text = ghostCode.encode(FRAMES, 15)
    local frames, hz = ghostCode.decode(text)
    h.assertEq(hz, 15)
    h.assertEq(#frames, #FRAMES)
    for i = 1, #FRAMES do h.assertNear(frames[i], FRAMES[i], 1e-9, "value " .. i) end
  end)

  -- server/laps_test.go reads the same file.
  h.it("is the one the relay reads", function()
    local fixture = love.filesystem.read("server/testdata/ghost.txt")
    h.assertEq(ghostCode.encode(FRAMES, 15), fixture:gsub("%s+$", ""))
  end)

  h.it("won't send or read what isn't a lap", function()
    h.assertEq(ghostCode.encode({ 1, 2, 3 }, 15), nil, "one frame")
    h.assertEq(ghostCode.encode({ 0, 0, 0, 40000, 0, 0 }, 15), nil, "a jump no car makes")
    local long = {}
    for i = 1, (ghostCode.MAX_FRAMES + 1) * 3 do long[i] = 0 end
    h.assertEq(ghostCode.encode(long, 15), nil, "too long")
    for _, text in ipairs({ "", "G1|15|", "G2|15|eJxLYWBgsPj//78RkObCgABhDgQm", "G1|0|eJxLYWBgsPj//78RkObCgABhDgQm",
      "G1|15|!!!", "G1|15|" .. love.data.encode("string", "base64", "not zlib"), 42 }) do
      h.assertEq(ghostCode.decode(text), nil, tostring(text))
    end
  end)
end)

h.describe("lap boards", function()
  -- server/laps_test.go checks the same message.
  h.it("signs a lap as the relay checks it", function()
    h.assertEq(laps.message(1700000000, {
      track = "boat", hash = "956696ae4b39c40d", car = "rocket", handling = "sport", gearbox = "manual",
      ms = 41234, ghost = "G1|15|AAAA",
    }), "lap|1700000000|ef1205650d6731bc319c21881f00ddbdad299921dd77b8d77d8c079879a6f984")
  end)

  h.it("the relay knows these tracks and cars (make lap-data)", function()
    h.assertEq(love.filesystem.read("server/lapdata.json"), laps.serverDataText())
  end)

  h.it("only clean laps by a driver on a built-in track go up", function()
    withDriver("laps.example", function()
      local entry = builtin("boat")
      local good = { mode = "trial", rules = "clean", entry = entry, handling = "arcade" }
      h.assertEq(laps.refusal(good), nil)
      local function without(change)
        local lap = {}
        for k, v in pairs(good) do lap[k] = v end
        for k, v in pairs(change) do lap[k] = v end
        return laps.refusal(lap)
      end
      h.assertTrue(without({ rules = "open" }), "open")
      h.assertTrue(without({ mode = "race" }), "a race")
      h.assertTrue(without({ handling = "easy" }), "EASY")
      h.assertTrue(without({ entry = { name = "mine", builtin = false, def = entry.def } }), "a track of your own")
      h.assertTrue(without({ entry = false }), "the editor's test drive")
      settings.sendLaps = false
      h.assertTrue(laps.refusal(good), "turned off")
      settings.sendLaps = true
      settings.server = "nobody.example"
      h.assertTrue(laps.refusal(good), "no driver on this server")
    end)
  end)

  h.it("sends a lap signed with the device key, and reads the answer", function()
    withDriver("laps.example", function()
      local seen, undo = fakeNet(function(done)
        done(json.encode({ best = true, place = 4, of = 9, message = "4TH on BOAT" }), nil, 200)
      end)
      local got
      laps.post({ entry = builtin("boat"), car = "rocket", handling = "sim", gearbox = "manual",
        time = 41.2345, frames = FRAMES }, function(answer, why) got = answer or why end)
      undo()
      h.assertEq(seen.url, "https://laps.example/api/laps")
      h.assertEq(got.place, 4)
      local body = json.decode(seen.body)
      h.assertEq(body.driver, 1001)
      h.assertEq(body.track, "boat")
      h.assertEq(body.ms, 41235, "milliseconds, rounded")
      h.assertEq(body.handling, "sim")
      h.assertEq(body.version, require("src.config").VERSION)
      h.assertEq(body.proof, account.proofOf(KEY, laps.message(body.at, body)))
      h.assertEq(#ghostCode.decode(body.ghost), #FRAMES)
    end)
  end)

  h.it("passes on the server's reason for refusing", function()
    withDriver("laps.example", function()
      local _, undo = fakeNet(function(done)
        done(nil, "HTTP 409", 409, json.encode({ error = "Update the game to post laps on this track" }))
      end)
      local answer, why
      laps.post({ entry = builtin("boat"), car = "rocket", handling = "arcade", time = 40, frames = FRAMES },
        function(a, b) answer, why = a, b end)
      undo()
      h.assertEq(answer, nil)
      h.assertEq(why, "Update the game to post laps on this track")
    end)
  end)

  h.it("reads a board, keeping only rows that make sense", function()
    withDriver("laps.example", function()
      local seen, undo = fakeNet(function(done)
        done(json.encode({ drivers = 3, laps = {
          { id = 7, place = 1, name = "ALICE", car = "wedge", handling = "arcade", gearbox = "auto", ms = 39000, date = "2026-12-06" },
          { id = 8, place = 2, name = "BAD|NAME", car = "rocket", ms = 40000 },
          { id = 9, place = 3, name = "BOB", car = "rocket", handling = "sim", gearbox = "manual", ms = 41000 },
        } }), nil, 200)
      end)
      local board
      laps.board("boat", "rocket", function(b) board = b end)
      undo()
      h.assertEq(seen.url, "https://laps.example/api/laps/boat?car=rocket")
      h.assertEq(board.drivers, 3)
      h.assertEq(#board.rows, 2)
      h.assertEq(board.rows[1].name, "ALICE")
      h.assertEq(board.rows[2].time, 41)
    end)
  end)

  h.it("fetches a ghost to race", function()
    withDriver("laps.example", function()
      local seen, undo = fakeNet(function(done)
        done(json.encode({ id = 7, car = "wedge", ms = 39000, ghost = ghostCode.encode(FRAMES, 15) }), nil, 200)
      end)
      local frames, hz, car
      laps.ghost(7, function(a, b, c) frames, hz, car = a, b, c end)
      undo()
      h.assertEq(seen.url, "https://laps.example/api/laps/ghost/7")
      h.assertEq(#frames, #FRAMES)
      h.assertEq(hz, 15)
      h.assertEq(car, "wedge")
    end)
  end)
end)

-- make test-online runs the relay with its lap boards. A bot drives clean laps
-- on a built-in track, as a player would, and the fastest goes up: the relay's
-- checks against the track and the ghost have to let an honest lap through.
h.describe("lap boards over the network", function()
  h.it("a lap a bot drives goes on a local relay's board, and its ghost comes back", function()
    local host, port = require("tests.relay").address()
    if not host then
      print("        skipped: " .. port)
      return
    end
    local socket = require("socket")
    local net = require("src.net_http")
    if not net.available() then
      print("        skipped: no lua-https")
      return
    end
    local Race = require("src.sim.race")
    local AI = require("src.ai_controller")
    local Track = require("src.sim.track")
    local garage = require("src.entities.garage")
    local rm = require("src.race_manager")
    local config = require("src.config")

    local oldFile, oldServer, oldSend = account.FILE, settings.server, settings.sendLaps
    account.FILE, settings.server, settings.sendLaps = "test-laps-online.lua", host .. ":" .. port, true
    love.filesystem.remove(account.FILE)
    account.load()
    local ok, err = pcall(function()
      local function wait(seconds, done)
        local deadline = socket.gettime() + seconds
        while socket.gettime() < deadline and not done() do
          account.update(0.02)
          net.update()
          love.timer.sleep(0.02)
        end
      end
      account.signUp("LAPBOT" .. math.random(100, 999))
      wait(5, function() return account.driver() ~= nil end)
      h.assertTrue(account.driver(), "signed up: " .. tostring(account.message))

      local entry = builtin("boat")
      local spec = garage.byId("rocket")
      local best
      local track = Track.new(entry.def)
      local race
      local frames = {}
      race = Race.new({ mode = "trial", track = track, laps = 9999, opponents = 0, spec = spec,
        assist = "arcade", rules = "clean", seed = 3, startDelay = 0.5,
        onLap = function(_, time, clean)
          if clean and (not best or time < best.time) then best = { time = time, frames = frames } end
          frames = {}
        end })
      race.player.driver = AI.new(track, race.player, { skill = 1.0 })
      for _ = 1, math.floor(150 / config.PHYSICS_DT) do
        race:step(config.PHYSICS_DT)
        if race.phase == "racing" and rm.ghostFrameDue(race.time - race.player.lapStart, #frames / 3) then
          local car = race.player
          frames[#frames + 1] = math.floor(car.curX + 0.5)
          frames[#frames + 1] = math.floor(car.curY + 0.5)
          frames[#frames + 1] = math.floor(car.curA * 100 + 0.5) / 100
        end
        if race.player.lapsDone >= 3 then break end
      end
      race:destroy()
      h.assertTrue(best, "the bot drove a clean lap")

      local answer, why
      laps.post({ entry = entry, car = "rocket", handling = "arcade", gearbox = "auto", time = best.time,
        frames = best.frames }, function(a, b) answer, why = a, b or "" end)
      wait(5, function() return answer or why end)
      h.assertTrue(answer, "posted: " .. tostring(why))
      h.assertTrue(answer.best and answer.place >= 1, "on the board")

      local board
      laps.board("boat", "rocket", function(b, problem) board = b or problem end)
      wait(5, function() return board end)
      h.assertEq(type(board), "table", tostring(board))
      local mine
      for _, row in ipairs(board.rows) do
        if row.name == account.driver().name then mine = row end
      end
      h.assertTrue(mine, "my lap is on the board")
      h.assertEq(mine.ms, math.floor(best.time * 1000 + 0.5))

      local got
      local deadline = socket.gettime() + 5
      -- The relay writes the ghost a moment after the lap.
      repeat
        local frames2
        laps.ghost(mine.id, function(f) frames2 = f or false end)
        wait(2, function() return frames2 ~= nil end)
        got = frames2
      until got or socket.gettime() > deadline
      h.assertTrue(got, "the ghost came back")
      h.assertEq(#got, #best.frames)
      account.forget()
      wait(3, function() return account.driver() == nil end)
    end)
    love.filesystem.remove(account.FILE)
    account.FILE, settings.server, settings.sendLaps = oldFile, oldServer, oldSend
    account.load()
    if not ok then error(err, 0) end
  end)
end)

h.describe("rankings", function()
  local rankings = require("src.rankings")

  h.it("says where a driver stands in a few words", function()
    h.assertEq(rankings.describe({ races = 2, placement = 5, rank = 0, rating = 1000 }), "PLACING 2/5")
    h.assertEq(rankings.describe({ races = 9, placement = 5, rank = 12, rating = 1032 }), "1032, 12TH")
    h.assertEq(rankings.describe({ races = 9, placement = 5, rank = 0, rating = 990 }), "990")
    h.assertEq(rankings.ordinal(1) .. rankings.ordinal(2) .. rankings.ordinal(3) .. rankings.ordinal(11)
      .. rankings.ordinal(22) .. rankings.ordinal(113), "1ST2ND3RD11TH22ND113TH")
  end)

  h.it("the results line says what the race did to the rating", function()
    local menu = require("src.menu")
    local network = require("src.network_manager")
    local before = { network.rated, network.slot }
    network.slot = 2
    network.rated = nil
    h.assertTrue(menu.ratingLine():find("WHEN EVERYONE IS IN"))
    network.rated = network.unpackRated("1|1:2:980:-20:dnf,2:1:1020:20:ok|")
    h.assertEq(menu.ratingLine(), "RATING 1020 (+20)")
    h.assertEq(menu.ratedText(network.rated.seats[1], "LEFT THE RACE"), "LEFT THE RACE  -20")
    network.rated = network.unpackRated("1|1:1:1000:0:ok,2:2:1000:0:flagged|Not enough drivers finished")
    h.assertEq(menu.ratingLine(), "NOT RATED: NOT ENOUGH DRIVERS FINISHED")
    h.assertEq(menu.ratedText(network.rated.seats[2], "1:02.000"), "FLAGGED")
    network.rated, network.slot = before[1], before[2]
  end)

  h.it("RANKED without a driver name goes to PROFILE first", function()
    local menu = require("src.menu")
    local account = require("src.account")
    local network = require("src.network_manager")
    local driver = account.driver
    account.driver = function() return nil end
    menu.rankedMatch()
    account.driver = driver
    h.assertEq(menu.screen, "profile")
    h.assertTrue(account.message:find("Ranked needs a driver name"), account.message)
    h.assertEq(network.status, "idle", "nothing was asked of the server")
    menu.go("main")
  end)
end)
