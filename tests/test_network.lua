local h = require("tests.harness")
local network = require("src.network_manager")
local wire = require("src.tracks.wire")
local Race = require("src.sim.race")
local Track = require("src.sim.track")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local socket = require("socket")
local config = require("src.config")
local world = require("src.world")
local line = require("tests.line")

-- Independent clients for the live relay tests.
local function freshClient()
  return love.filesystem.load("src/network_manager.lua")()
end

local function relayAddress()
  local host, port = require("tests.relay").address()
  if not host then
    print("        skipped: " .. port)
    return nil
  end
  return host, port
end

-- Runs clients together until `done`, as frames of a game would.
local function pump(clients, seconds, done, each)
  local deadline = socket.gettime() + seconds
  while socket.gettime() < deadline do
    for _, client in ipairs(clients) do client.update(0.02) end
    if each then each() end
    if done() then return true end
    socket.sleep(0.01)
  end
  return false
end

local function codeFor(name)
  return name .. love.math.random(1000, 9999)
end

local function hostRace(def)
  local entry = catalog.builtin()[1]
  return { def = def or entry.def, title = "TEST", laps = 4, time = "night" }
end

local function stateOf(overrides)
  local s = { x = 100.5, y = -20.25, a = 1.5, vx = 3, vy = 4, steer = -0.2, rpm = 5000, throttle = 1, brake = 0, gear = 3 }
  for k, v in pairs(overrides or {}) do s[k] = v end
  return s
end

-- A saved track only the host has.
local function ownTrack()
  local nodes = {}
  for i = 1, 200 do
    local a = i / 200 * math.pi * 2
    nodes[i] = { x = math.cos(a) * 900 + 7.5, y = math.sin(a) * 620, wl = 34, wr = 30 }
  end
  return { title = "My Own Oval", theme = "desert", scale = 3, nodes = nodes,
    startPoint = { x = 907.5, y = 0, angle = math.pi / 2 } }
end

-- Fills a room: a host and joiners, all in the lobby.
local function fillRoom(host, port, count, race)
  local code = codeFor("R")
  local clients = {}
  clients[1] = freshClient()
  clients[1].connect(host, port, "host", code, { car = "rocket", paint = 2 }, race or hostRace())
  h.assertTrue(pump(clients, 2, function() return clients[1].status == "lobby" end), "host should get a room")
  for i = 2, count do
    clients[i] = freshClient()
    clients[i].connect(host, port, "join", code, { car = garage[i].id, paint = i }, nil)
    -- One at a time: the relay seats joins that land together in any order.
    h.assertTrue(pump(clients, 2, function() return clients[i].slot == i end), "seat " .. i .. " should be next")
  end
  h.assertTrue(pump(clients, 8, function()
    local have = 0
    for _, peer in pairs(clients[1].peers) do
      if peer.have then have = have + 1 end
    end
    return have == count - 1
  end), "everyone should arrive with the track")
  return clients
end

-- Pretends each game loaded as soon as it was told to.
local function loadWhenReady(clients)
  return function()
    for _, client in ipairs(clients) do
      if client.ready then
        client.ready = false
        client.raceLoaded()
      end
    end
  end
end

local function fakeCar(distance, finish)
  local wheels = { { slide = 0 }, { slide = 0 }, { slide = 0.5 }, { slide = 0 } }
  return { curX = 10, curY = 20, curA = 1, ghostTimer = 0, body = { getLinearVelocity = function() return 1, 2 end },
    model = { steer = 0, rpm = 3000, throttle = 1, brake = 0, gear = 2, wheels = wheels, boostState = "active", reverse = false },
    distance = distance or 0, finishTime = finish, horn = true, lowBeam = true, highBeam = false }
end

-- Puts a client on a connection like a phone's: 60 ms each way, uneven, and losing
-- a share of what it sends and receives.
local function badLine(client, loss)
  client.udp = line.rough(client.udp, { delay = 0.06, jitter = 0.02, loss = loss, seed = love.math.random(1, 1e6) })
end

h.describe("network", function()
  h.it("car state survives the trip through a packet", function()
    local s = network.unpackState(network.packState(stateOf({ round = 3, seq = 41, distance = 1234, finish = 61.25 })))
    h.assertEq(s.round, 3)
    h.assertEq(s.seq, 41)
    h.assertNear(s.x, 100.5, 0.1)
    h.assertNear(s.a, 1.5, 0.01)
    h.assertEq(s.gear, 3)
    h.assertEq(s.rpm, 5000)
    h.assertEq(s.distance, 1234)
    h.assertEq(s.finish, 61.25)
    h.assertTrue(not s.horn and not s.boost and not s.reverse)
  end)

  h.it("sync carries the race clock, then the lap crossings, where an older reader stops", function()
    local text = network.packState(stateOf({ round = 1, distance = 50, finish = 0, clock = 12.3456,
      lap = 2, lapAt = 61.25, seen = 70.5 }))
    h.assertTrue(text:find("|12%.346|2|61%.250|70%.500$"), text)
    -- The relay's referee reads the clock as field 18.
    local parts = {}
    for f in (text .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = f end
    h.assertEq(parts[18], "12.346")
    local s = network.unpackState(text)
    h.assertEq(s.lap, 2)
    h.assertEq(s.lapAt, 61.25)
    h.assertEq(s.seen, 70.5)
    h.assertEq(s.clock, 12.346)
    h.assertEq(network.unpackState(network.packState(stateOf({ round = 1 }))).clock, nil, "0 is no clock")
    local older = text:gsub("|[^|]*|[^|]*|[^|]*|[^|]*$", "")
    h.assertEq(network.unpackState(older).distance, 50, "a packet without the clock still reads")
    h.assertEq(network.unpackState(older).lap, nil, "and has no crossings")
    h.assertEq(network.unpackState(text .. "|more").lap, 2, "and later fields don't trip this reader")
    h.assertTrue(network.FEATURES >= 4, "ELIMINATION online needs the crossings")
  end)

  h.it("a setup says its mode, and ELIMINATION needs FEATURES 4 from everyone", function()
    local setup = { round = 1, hash = "abc123", chunks = 2, laps = 3, time = "day", title = "MIRAGE", needs = 4,
      mode = "elimination" }
    local read = network.unpackSetup(network.packSetup(setup))
    h.assertEq(read.mode, "elimination")
    h.assertEq(read.needs, 4)
    local older = network.packSetup(setup):gsub("|elimination$", "")
    h.assertEq(network.unpackSetup(older).mode, "race", "a setup from before modes is a race")
    h.assertEq(network.unpackSetup(older .. "|drag").mode, "race", "and a mode this game can't race is too")
    h.assertEq(network.MODES.elimination, 4)
  end)

  h.it("a ranked race's verdict reads, with or without a reason it didn't count", function()
    local rated = network.unpackRated("1|1:2:980:-20:flagged,2:1:1020:20:ok|")
    h.assertEq(rated.round, 1)
    h.assertEq(rated.seats[1].outcome, "flagged")
    h.assertEq(rated.seats[1].delta, -20)
    h.assertEq(rated.seats[2].rating, 1020)
    h.assertEq(rated.note, nil)
    local void = network.unpackRated("1||The server restarted during the race")
    h.assertEq(next(void.seats), nil)
    h.assertEq(void.note, "The server restarted during the race")
    h.assertEq(network.unpackRated("x|"), nil)
  end)

  h.it("a ranked room has no rematch, and hears its verdict", function()
    local c = freshClient()
    c.status, c.peers = "racing", { [2] = {} }
    c.match = { kind = "quick" }
    h.assertTrue(c.canRematch(), "a quick match can rematch")
    c.match = { kind = "ranked" }
    h.assertTrue(c.isRanked())
    h.assertTrue(not c.canRematch(), "ranked can't")
  end)

  h.it("flags carry what the rival's car is doing", function()
    local s = network.unpackState(network.packState(stateOf({ horn = true, boost = true, highBeam = true, slide = 0.75 })))
    h.assertTrue(s.horn and s.boost and s.highBeam)
    h.assertTrue(not s.reverse and not s.lowBeam)
    h.assertEq(s.slide, 0.75)
    h.assertTrue(network.unpackState(network.packState(stateOf({ reverse = true, lowBeam = true }))).reverse)
  end)

  h.it("a rival back on the road is a ghost here too", function()
    h.assertTrue(network.unpackState(network.packState(stateOf({ ghost = true }))).ghost)
    h.assertTrue(not network.unpackState(network.packState(stateOf({}))).ghost)
  end)

  h.it("a rival wrecked on their screen is wrecked here too", function()
    local s = network.unpackState(network.packState(stateOf({ wreck = true, horn = true })))
    h.assertTrue(s.wreck and s.horn and not s.boost and not s.ghost)
    h.assertTrue(not network.unpackState(network.packState(stateOf({}))).wreck)
  end)

  h.it("rejects malformed packets", function()
    h.assertEq(network.unpackState("sync|1|2"), nil)
    h.assertEq(network.unpackState("sync|a|b|c|d|e|f|g|h|i|j|k|l|m|n|o|p"), nil)
    h.assertEq(network.unpackState("nonsense"), nil)
    h.assertEq(network.unpackHello("hello|broken"), nil)
    h.assertEq(network.unpackHello("hello|bad|car|1|0|0|0"), nil)
    h.assertEq(network.unpackSetup("setup|broken"), nil)
  end)

  h.it("rejects numbers that would break the game", function()
    local base = network.packState(stateOf())
    for _, bad in ipairs({ "inf", "-inf", "nan", "1e308", "0x1p1024" }) do
      local parts = {}
      for chunk in base:gmatch("[^|]+") do parts[#parts + 1] = chunk end
      parts[4] = bad  -- x
      h.assertEq(network.unpackState(table.concat(parts, "|")), nil, bad .. " as a position")
    end
    local wild = network.unpackState(network.packState(stateOf({ rpm = 29000, throttle = 5, brake = -3, gear = 900 })))
    h.assertEq(wild.throttle, 1, "pedals stay pedals")
    h.assertEq(wild.brake, 0)
    h.assertEq(wild.gear, 12, "and gears stay gears")
  end)

  h.it("hello carries a driver's state", function()
    local hello = network.unpackHello(network.packHello({ car = "4wd_monster", paint = 3, have = true, ready = 2, vote = 3 }))
    h.assertEq(hello.car, "4wd_monster")
    h.assertEq(hello.paint, 3)
    h.assertTrue(hello.have)
    h.assertEq(hello.ready, 2)
    h.assertEq(hello.vote, 3)
  end)

  h.it("hello carries the handling and gearbox, and a 3.0 game's says neither", function()
    local hello = network.unpackHello(network.packHello({ car = "rocket", paint = 1, have = true, ready = 0, vote = 0,
      features = 1, handling = "sim", gearbox = "manual" }))
    h.assertEq(hello.handling, "sim")
    h.assertEq(hello.gearbox, "manual")
    local old = network.unpackHello("hello|rocket|1|1|0|0|0")
    h.assertTrue(old and old.handling == nil and old.gearbox == nil, "3.0")
    local odd = network.unpackHello("hello|rocket|1|1|0|0|1|turbo|paddles")
    h.assertTrue(odd and odd.handling == nil and odd.gearbox == nil, "only the setups there are")
    local voting = network.unpackHello(network.packHello({ car = "rocket", paint = 1, vote = 2, race = "ab12:3:dusk" }))
    h.assertEq(voting.race, "ab12:3:dusk", "which race a vote is for")
    h.assertEq(network.unpackHello("hello|rocket|1|1|0|2|1|sim|auto").race, nil, "4.0 doesn't say")
  end)

  h.it("match carries the relay's race, the countdown and the votes", function()
    local match = network.unpackMatch("quick|oasis|2|dusk|15|12|2:1,4:2")
    h.assertEq(match.kind, "quick")
    h.assertEq(match.track, "oasis")
    h.assertEq(match.laps, 2)
    h.assertEq(match.time, "dusk")
    h.assertEq(match.startIn, 15)
    h.assertEq(match.online, 12)
    h.assertEq(match.votes[2], 1)
    h.assertEq(match.votes[4], 2)
    local alone = network.unpackMatch("quick|oasis|99|day|-1|1|")
    h.assertTrue(alone and alone.startIn == -1 and next(alone.votes) == nil and alone.laps == 20, "alone, clamped")
    h.assertTrue(network.unpackMatch("quick|oasis|2|dusk|15|12||ranked things|9") ~= nil, "fields added later")
    h.assertEq(network.unpackMatch("quick|oasis|2|dusk|15"), nil, "but not one short")
    local old = network.unpackMatch("quick|oasis|2|dusk|15|12|")
    h.assertTrue(not old.canPick, "a relay from before picks offers none")
    local picked = network.unpackMatch("quick|boat|5|dusk|15|12||1:boat,3:touge|1")
    h.assertTrue(picked.canPick and picked.open)
    h.assertEq(picked.picks[1], "boat")
    h.assertEq(picked.picks[3], "touge")
    h.assertTrue(not network.unpackMatch("quick|boat|5|dusk|15|12||1:boat|0").open, "closed")
    h.assertTrue(not picked.canReady, "a relay from before START NOW offers none")
    local ready = network.unpackMatch("quick|boat|5|dusk|15|12||1:boat|1|1,3")
    h.assertTrue(ready.canReady and ready.ready[1] and ready.ready[3] and not ready.ready[2])
    h.assertEq(network.unpackMatch("quick|../x|2|dusk|15|1|"), nil, "or a track that isn't a name")
  end)

  h.it("setup carries the race, and clamps what it's told", function()
    local setup = network.unpackSetup(network.packSetup({ round = 2, hash = "abc123", chunks = 3, laps = 5, time = "dusk",
      startAt = 123.456, title = "HARBOUR" }))
    h.assertEq(setup.round, 2)
    h.assertEq(setup.hash, "abc123")
    h.assertEq(setup.chunks, 3)
    h.assertEq(setup.laps, 5)
    h.assertEq(setup.time, "dusk")
    h.assertNear(setup.startAt, 123.456, 0.001)
    h.assertEq(setup.title, "HARBOUR")
    h.assertEq(network.unpackSetup("setup|1|ab|1|999|day|0|X|0").laps, 20, "laps stay in range")
    h.assertEq(setup.needs, 0, "and it needs nothing past this version")
  end)

  -- The rule that lets 3.x games add to the protocol without leaving older 3.x
  -- games behind: fields only ever go on the end, and readers ignore extra ones.
  h.it("fields a later game adds don't trip this one", function()
    local later = "|7|something new"
    local s = network.unpackState(network.packState(stateOf({ round = 2, seq = 9, horn = true })) .. later)
    h.assertTrue(s and s.seq == 9 and s.horn, "sync")
    local hello = network.unpackHello(network.packHello({ car = "rocket", paint = 1, have = true, ready = 0, vote = 0 }) .. later)
    h.assertTrue(hello and hello.car == "rocket" and hello.features == 0, "hello")
    local setup = network.unpackSetup(network.packSetup({ round = 1, hash = "ab", chunks = 1, laps = 3, time = "day",
      title = "X", needs = 0 }) .. later)
    h.assertTrue(setup and setup.laps == 3, "setup")
    local look = network.unpackLook(network.packLook({ round = 1, neon = true, flames = 2, flameLeft = 1 }) .. later)
    h.assertTrue(look and look.neon and look.flames == 2, "look")
    h.assertEq(network.unpackHello("hello|rocket|1|1|0|0"), nil, "but a field this game needs can't be missing")
  end)

  h.it("room codes are readable", function()
    for _ = 1, 50 do
      local code = network.generateCode()
      h.assertEq(#code, 6)
      h.assertTrue(not code:find("[01OI]"), "ambiguous character in " .. code)
    end
  end)

  h.it("every built-in track survives the wire", function()
    for _, entry in ipairs(catalog.builtin()) do
      local text = wire.encode(entry.def)
      h.assertTrue(#text < wire.MAX_BYTES, entry.name .. " is too big to send")
      local def, why = wire.decode(text)
      h.assertTrue(def, entry.name .. ": " .. tostring(why))
      h.assertEq(wire.encode(def), text, entry.name .. " should encode the same both ways")
      local original, copy = Track.new(entry.def), Track.new(def)
      h.assertEq(copy.count, original.count, entry.name .. " has the same samples")
      h.assertNear(copy.length, original.length, 1, entry.name .. " is the same length")
      h.assertEq(copy.theme, original.theme)
    end
  end)

  h.it("a track from a stranger is checked before it's built", function()
    local good = wire.encode(ownTrack())
    h.assertTrue(wire.decode(good), "a normal track passes")
    local node = "node 0 0 30 30\n"
    local cases = {
      { "return os.exit()", "Lua isn't a track" },
      { "\27LJ\2bytecode", "and nor is bytecode" },
      { string.rep("x", wire.MAX_BYTES + 1), "too big" },
      { "spppd-track 1\n", "empty" },
      { "spppd-track 1\n" .. node:rep(2), "too few nodes" },
      { "spppd-track 1\n" .. node:rep(1501), "too many nodes" },
      { "spppd-track 1\nnode 1e308 0 30 30\n" .. node:rep(4), "a position out of range" },
      { "spppd-track 1\nnode nan 0 30 30\n" .. node:rep(4), "NaN" },
      { "spppd-track 1\nnode 0 0 0 30\n" .. node:rep(4), "no width" },
      { "spppd-track 1\nscale 900\n" .. node:rep(4), "a silly scale" },
      { "spppd-track 1\nrunoff 900\n" .. node:rep(4), "silly runoff" },
      { "spppd-track 1\nnode 0 0 30 30\nnode 90000 0 30 30\nnode 90000 90000 30 30\nnode 0 90000 30 30\n", "a lap too long to build" },
      { "spppd-track 1\nseg left curve " .. string.rep("1 1 ", 65) .. "\nseg right line 0 0 1 1\n", "a curve of too many points" },
      { "spppd-track 1\nseg top line 0 0 1 1\nseg right line 0 0 1 1\n", "a made-up side" },
    }
    for _, case in ipairs(cases) do
      h.assertEq(wire.decode(case[1]), nil, case[2])
    end
  end)

  h.it("what comes off the wire can only be plain values", function()
    local def = wire.decode("spppd-track 1\ntitle Bad\xff|Name\nnode 0 0 30 30\nnode 1 0 30 30\nnode 1 1 30 30\nnode 0 1 30 30\ntheme lava\n")
    h.assertEq(def.title, "BadName", "stripped to what the font can print")
    h.assertEq(def.theme, "meadow", "an unknown theme falls back")
  end)

  h.it("same shape, same hash, whatever the track is called", function()
    local a, b = ownTrack(), ownTrack()
    local _, hashA = catalog.fingerprint(a)
    local _, hashB = catalog.fingerprint(b)
    h.assertEq(hashA, hashB)
    local c = ownTrack()
    c.nodes[50].x = c.nodes[50].x + 12
    local _, hashC = catalog.fingerprint(c)
    h.assertTrue(hashC ~= hashA, "a different road is a different track")
    local entry = catalog.builtin()[3]
    local _, hash = catalog.fingerprint(entry.def)
    h.assertEq(catalog.findByHash(hash).name, entry.name, "built-ins are found by shape")
    h.assertEq(catalog.findByHash("0000000000000000"), nil)
  end)

  h.it("hosting always makes a new room code, and joining uses the one entered", function()
    local menu = require("src.menu")
    local connect = network.connect
    local sent
    network.connect = function(_, _, role, code, me, race) sent = { role = role, code = code, me = me, race = race } end
    network.roomCode = "OLD123"
    menu.connect("host")
    h.assertEq(sent.role, "host")
    h.assertEq(#sent.code, 6)
    h.assertTrue(sent.code ~= "OLD123", "a stale code was reused")
    h.assertEq(sent.race.def, catalog.find(require("src.settings").track).def)
    network.roomCode = "FRIEND"
    menu.connect("join")
    h.assertEq(sent.code, "FRIEND")
    h.assertEq(sent.race, nil, "a joiner brings no race")
    network.connect = connect
    network.roomCode = ""
  end)

  h.it("a room code can be typed over an old one, and JOIN takes it unentered", function()
    local menu, ui = require("src.menu"), require("src.ui")
    local connect = network.connect
    local sent
    network.connect = function(_, _, role, code) sent = { role = role, code = code } end
    local function row(id)
      for _, r in ipairs(menu.onlineRows()) do if r.id == id then return r end end
    end
    network.roomCode = "OLD123"
    row("roomCode").activate()
    ui.textinput("frnd42")
    h.assertEq(ui.editing.value, "frnd42", "the old code swallowed the new one")
    -- No Enter: straight to JOIN.
    h.assertTrue(not row("joinARoom").disabled)
    row("joinARoom").activate()
    h.assertEq(sent.code, "FRND42")
    h.assertEq(ui.editing, nil)
    -- Typed into an empty field, JOIN is open before Enter too.
    network.roomCode = ""
    row("roomCode").activate()
    h.assertTrue(row("joinARoom").disabled, "nothing typed yet")
    ui.textinput("ABC")
    h.assertTrue(not row("joinARoom").disabled)
    ui.cancelEditing()
    h.assertEq(network.roomCode, "", "Escape keeps what was there")
    network.connect = connect
  end)

  h.it("leaving your own room or a quick match empties the code field", function()
    network.role, network.roomCode = "host", "MINE23"
    network.disconnect()
    h.assertEq(network.roomCode, "")
    network.role, network.roomCode = "queue", "ABCDEFGH"
    network.disconnect()
    h.assertEq(network.roomCode, "", "a quick match's code lets nobody in")
    network.role, network.roomCode = "join", "FRIEND"
    network.disconnect()
    h.assertEq(network.roomCode, "FRIEND", "a joiner can try again")
    network.roomCode = ""
  end)

  h.it("a room has CHANGE CAR, and the host CHANGE TRACK, without leaving it", function()
    local menu, settings = require("src.menu"), require("src.settings")
    local saved = { network.status, network.role, network.slot, network.leader, network.me, network.peers,
      settings.car, network.vote }
    network.status, network.role, network.slot, network.leader = "lobby", "host", 1, 1
    network.me, network.peers = { car = "rocket", paint = 1 }, {}
    local function labels()
      local out = {}
      for _, row in ipairs(menu.onlineRows()) do out[row.id] = row end
      return out
    end
    local rows = labels()
    h.assertTrue(rows.changeCar and rows.changeTrack, "the host has both")
    rows.changeCar.activate()
    rows = labels()
    h.assertTrue(rows.car and rows.paint and rows.handling and rows.gearbox and rows.done)
    rows.car.right()
    h.assertEq(network.me.car, garage.byId(settings.car).id, "the change goes to the others")
    rows.done.activate()
    h.assertTrue(labels().changeCar, "and DONE goes back")
    network.role, network.leader = "join", 2
    rows = labels()
    h.assertTrue(rows.changeCar and not rows.changeTrack, "a joiner only changes car")
    network.status, network.role, network.slot, network.leader, network.me, network.peers, settings.car,
      network.vote = saved[1], saved[2], saved[3], saved[4], saved[5], saved[6], saved[7], saved[8]
  end)

  h.it("only the host sets the race, and everyone picks a car", function()
    local menu = require("src.menu")
    local function labels(rows)
      local found = {}
      for _, row in ipairs(rows) do found[row.id] = row end
      return found
    end
    network.status = "idle"
    local online = labels(menu.onlineRows())
    for _, id in ipairs({ "car", "paint", "hostARoom", "roomCode", "joinARoom", "privacyTerms" }) do
      h.assertTrue(online[id], id .. " is missing")
    end
    for _, id in ipairs({ "track", "laps", "time" }) do
      h.assertTrue(not online[id], "a joiner can see " .. id)
    end
    local host = labels(menu.hostRows())
    for _, id in ipairs({ "track", "laps", "time", "startRoom" }) do
      h.assertTrue(host[id], id .. " is missing")
    end
    network.status = "lobby"
    local joiner = labels(menu.onlineRows())
    h.assertTrue(joiner.cancel and not joiner.car and not joiner.hostARoom, "still choosing while connected")
    h.assertTrue(not joiner.startRace, "a joiner can't start the race")
    network.slot, network.leader = 1, 1
    local alone = labels(menu.onlineRows())
    h.assertTrue(alone.startRace and alone.startRace.disabled, "a host can't race alone")
    network.peers = { [2] = { have = false } }
    h.assertTrue(labels(menu.onlineRows()).startRace.disabled, "or before everyone has the track")
    network.peers = { [2] = { have = true } }
    h.assertTrue(not labels(menu.onlineRows()).startRace.disabled, "and can once they do")
    network.peers, network.slot, network.leader = {}, nil, nil
    network.status = "idle"
  end)

  h.it("the quick match wait has a TRACK row once the relay takes picks, and it stays put", function()
    local menu = require("src.menu")
    local saved = { network.status, network.role, network.match, network.myPick }
    network.status, network.role = "lobby", "queue"
    network.match = network.unpackMatch("quick|oasis|2|dusk|-1|3|")
    local labels = {}
    for i, row in ipairs(menu.onlineRows()) do labels[i] = row.id end
    h.assertEq(table.concat(labels, ","), "cancel,changeCar,back", "an older relay")
    network.match = network.unpackMatch("quick|oasis|2|dusk|-1|3||1:boat|1")
    local rows = menu.onlineRows()
    h.assertEq(rows[2].id, "track")
    h.assertTrue(not rows[2].disabled)
    h.assertEq(rows[2].value(), "ANY")
    network.match = network.unpackMatch("quick|oasis|2|dusk|-1|3||1:boat|0")
    rows = menu.onlineRows()
    h.assertTrue(rows[2].id == "track" and rows[2].disabled, "greyed, not gone, once picks close")
    -- START NOW, with one other driver waiting who already wants to.
    local peers, slot = network.peers, network.slot
    network.peers, network.slot = { [2] = {} }, 1
    network.match = network.unpackMatch("quick|oasis|2|dusk|10|3||1:boat|1|2")
    rows = menu.onlineRows()
    h.assertEq(rows[3].id, "startNow")
    h.assertEq(rows[3].value(), "NO 1/2")
    rows[3].activate()
    h.assertTrue(network.myReady, "pressing it says so")
    network.match = network.unpackMatch("quick|oasis|2|dusk|3|3||1:boat|0|1,2")
    rows = menu.onlineRows()
    h.assertTrue(rows[3].disabled and rows[3].value() == "YES 2/2", "and it closes with the picks")
    network.peers, network.slot, network.myReady = peers, slot, false
    network.status, network.role, network.match, network.myPick = saved[1], saved[2], saved[3], saved[4]
  end)

  h.it("quick match is one press, with the handling and gearbox that count online", function()
    local menu = require("src.menu")
    local function labels(rows)
      local found = {}
      for _, row in ipairs(rows) do found[row.id] = row end
      return found
    end
    network.status = "idle"
    local online = labels(menu.onlineRows())
    for _, id in ipairs({ "quickMatch", "handling", "gearbox" }) do
      h.assertTrue(online[id], id .. " is missing")
    end
    -- In a room the server made, the start is the server's.
    network.status, network.slot, network.leader = "lobby", 1, 1
    network.match = network.unpackMatch("quick|oasis|2|dusk|15|3|")
    network.peers = { [2] = { have = true } }
    local queued = labels(menu.onlineRows())
    h.assertTrue(queued.cancel and not queued.startRace and not queued.roomCode, "only CANCEL and BACK")
    h.assertTrue(network.statusText():find("Looking for drivers"), network.statusText())
    network.peers, network.slot, network.leader, network.match = {}, nil, nil, nil
    network.status = "idle"
  end)

  h.it("a server that doesn't answer a quick match says it may not have one", function()
    local quiet = socket.udp()
    quiet:setsockname("127.0.0.1", 0)
    local _, port = quiet:getsockname()
    local c = freshClient()
    c.queue("127.0.0.1", port, { car = "rocket", paint = 1, handling = "arcade", gearbox = "auto" })
    h.assertEq(c.status, "connecting")
    h.assertTrue(c.statusText():find("Looking for a race"), c.statusText())
    local asked = quiet:receive()
    h.assertTrue(asked and asked:find("^event|queue|5||||" .. network.FEATURES .. "|||quick||") and #asked >= 64, tostring(asked))
    c.lastHeard = love.timer.getTime() - 7
    c.update(0.02)
    h.assertEq(c.status, "error")
    h.assertTrue(c.message:find("quick match"), c.message)
    quiet:close()
  end)

  h.it("warns players about what online can't do", function()
    local notes = table.concat(require("src.text").list("onlineNotes"), " ")
    for _, word in ipairs({ "new", "way back in", "cheat", "connection", "same version", "IP address", "own handling" }) do
      h.assertTrue(notes:find(word, 1, true), "the notes should mention " .. word)
    end
  end)

  h.it("online doesn't touch the player's saved race", function()
    local menu = require("src.menu")
    local settings = require("src.settings")
    local rm = require("src.race_manager")
    local before = { settings.track, settings.laps, settings.time, settings.mode }
    local start, raceConfig, loaded = rm.start, network.raceConfig, network.raceLoaded
    local got
    rm.start = function(opts) got = opts end
    network.raceLoaded = function() end
    network.raceConfig = function()
      return { def = catalog.builtin()[2].def, title = "HIGHLANDS", laps = 9, time = "midnight", slot = 2,
        peers = { { slot = 1, car = "no-such-car", paint = 99 } } }
    end
    settings.mode = "freestyle"
    menu.startOnline()
    rm.start, network.raceConfig, network.raceLoaded = start, raceConfig, loaded
    h.assertEq(got.mode, "race", "an online race is a race, whatever the menu last showed")
    h.assertEq(got.laps, 9)
    h.assertEq(got.time, "midnight")
    h.assertEq(settings.track, before[1])
    h.assertEq(settings.laps, before[2])
    h.assertEq(settings.time, before[3])
    h.assertEq(got.online.peers[1].spec, garage[1], "an unknown car falls back rather than crashing")
    settings.mode = before[4]
  end)

  h.it("a track that won't build reports it rather than throwing", function()
    local menu = require("src.menu")
    local raceConfig = network.raceConfig
    local message
    local fail = network.fail
    network.fail = function(text) message = text end
    network.raceConfig = function() return { def = { nodes = {} }, title = "X", laps = 1, time = "day", slot = 2, peers = {} } end
    menu.startOnline()
    network.raceConfig, network.fail = raceConfig, fail
    h.assertTrue(message and message:find("couldn't be built"), tostring(message))
  end)

  h.it("a remote car follows its packets without running its own physics", function()
    local track = Track.new(catalog.builtin()[1].def)
    local s = track.samples[20]
    local state = { x = s.x, y = s.y, a = 0.5, vx = 50, vy = 0, steer = 0.1, rpm = 4000, throttle = 1, brake = 0, gear = 2 }
    local race = Race.new({
      mode = "race", track = track, laps = 2, seed = 1, startDelay = 0.05,
      online = { slot = 1, peers = { { slot = 2, spec = garage[2], color = { 1, 0, 0 }, state = function() return state, 0.05 end } } },
    })
    local peer = race.cars[2]
    h.assertTrue(peer.remote and #race.cars == 2, "two cars")
    for _ = 1, 120 do race:step(1 / 120) end
    h.assertNear(peer.curX, s.x + 2.5, 8, "tracked the packet")
    h.assertNear(peer.body:getAngle(), 0.5, 0.05, "tracked the angle")
    h.assertEq(peer.model.gear, 2)
    race:destroy()
  end)

  -- Side by side down a straight, the rival leaning in as rubbing does: their
  -- game has them touching us, and their packets come 20 a second, 0.1 s late.
  -- How hard our own car is jerked about says how rough the contact feels.
  local function rub(seconds)
    local M = config.METER
    local track = Track.new(catalog.builtin()[1].def)
    local stream = {}
    local state, age
    local race = Race.new({ mode = "race", track = track, laps = 2, seed = 1, startDelay = 0.01,
      online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = function() return state, age end } } } })
    local me, rival = race.player, race.cars[2]
    me.driver = { update = function(_, c) c.input.throttle, c.input.brake, c.input.steer = 0.5, 0, 0 end }
    for _ = 1, 30 do race:step(1 / 120) end
    local a = me.body:getAngle()
    local fx, fy = math.cos(a), math.sin(a)        -- forward
    local lx, ly = -fy, fx                          -- left
    local gap = (me.width + rival.width) / 2 - 0.15 * M  -- 15 cm into us
    local t, sendT, jerk, peak, hits, lastLat = 0, 0, 0, 0, 0, nil
    while t < seconds do
      sendT = sendT - 1 / 120
      if sendT <= 0 then
        sendT = 1 / 20
        local x, y = me.body:getPosition()
        local vx, vy = me.body:getLinearVelocity()
        stream[#stream + 1] = { at = t + 0.1, s = { x = x + lx * gap, y = y + ly * gap, a = me.body:getAngle(),
          vx = vx - lx * 0.5 * M, vy = vy - ly * 0.5 * M, steer = 0, rpm = 4000, throttle = 1, brake = 0, gear = 3 } }
      end
      while stream[1] and stream[1].at <= t do
        state, age = stream[1].s, 0
        table.remove(stream, 1)
      end
      if age then age = age + 1 / 120 end
      world.events = {}
      race:step(1 / 120)
      for _, e in ipairs(world.events) do if e.carA and e.carB and t > 0.5 then hits = hits + 1 end end
      local vx, vy = me.body:getLinearVelocity()
      local lat = (vx * lx + vy * ly) / M
      if lastLat and t > 0.5 then
        jerk = jerk + math.abs(lat - lastLat)
        peak = math.max(peak, math.abs(lat - lastLat))
      end
      lastLat = lat
      t = t + 1 / 120
    end
    race:destroy()
    return jerk / (seconds - 0.5), peak, hits
  end

  h.it("a rival leaning on us rubs rather than hammers", function()
    local jerk, peak, hits = rub(2)
    print(string.format("        rubbing: %.2f m/s of shove a second, worst step %.3f m/s, %d hits", jerk, peak, hits))
    -- Putting the rival where its packets say every step gave 10.2, 0.60 and 64.
    h.assertTrue(jerk < 5, "shoved about")
    h.assertTrue(peak < 0.5, "jolted")
    h.assertTrue(hits < 40, "hammered")
  end)

  h.it("a remote car shows what its driver is doing", function()
    local track = Track.new(catalog.builtin()[1].def)
    local state = { x = 0, y = 0, a = 0, vx = 0, vy = 0, steer = 0, rpm = 4000, throttle = 1, brake = 0, gear = 2,
      boost = true, reverse = true, slide = 0.6, lowBeam = false, highBeam = true, horn = true }
    local race = Race.new({ mode = "race", track = track, laps = 2, seed = 1, startDelay = 0.01,
      online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = function() return state, 0 end } } } })
    local peer = race.cars[2]
    state.x, state.y = peer.curX, peer.curY
    for _ = 1, 4 do race:step(1 / 120) end
    h.assertEq(peer.model.boostState, "active", "boost")
    h.assertTrue(peer.model.reverse, "reverse lamps")
    h.assertEq(peer.model.wheels[1].slide, 0.6, "tyre smoke")
    h.assertTrue(peer.highBeam and not peer.lowBeam, "their choice of headlights")
    h.assertTrue(peer.horn)
    race:destroy()
  end)

  h.it("a driver who loses their connection is a ghost, not a wall", function()
    local track = Track.new(catalog.builtin()[1].def)
    local state = { x = 0, y = 0, a = 0, vx = 0, vy = 0, steer = 0, rpm = 4000, throttle = 0, brake = 0, gear = 1 }
    local age = 0
    local race = Race.new({ mode = "race", track = track, laps = 2, seed = 1, startDelay = 0.01,
      online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = function() return state, age end } } } })
    local peer = race.cars[2]
    state.x, state.y = peer.curX, peer.curY
    for _ = 1, 4 do race:step(1 / 120) end
    h.assertEq(peer.ghostTimer, 0, "solid while it's sending")
    age = 0.5
    race:step(1 / 120)
    h.assertEq(peer.ghostTimer, 0, "and through a short gap")
    age = 0.55
    race:step(1 / 120)
    h.assertTrue(peer.ghostTimer > 0, "a ghost once it has gone quiet")
    race:destroy()
  end)

  h.it("a driver who stops sending stops moving", function()
    local track = Track.new(catalog.builtin()[1].def)
    local state = { x = 0, y = 0, a = 0, vx = 500, vy = 0, steer = 0, rpm = 4000, throttle = 1, brake = 0, gear = 2 }
    local age = 0
    local race = Race.new({ mode = "race", track = track, laps = 2, seed = 1, startDelay = 0.01,
      online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = function() return state, age end } } } })
    local peer = race.cars[2]
    state.x, state.y = peer.curX, peer.curY
    for _ = 1, 4 do race:step(1 / 120) end
    age = 3
    for _ = 1, 120 do race:step(1 / 120) end
    local vx = peer.body:getLinearVelocity()
    h.assertNear(vx, 0, 1, "it isn't still doing their last speed")
    h.assertTrue(peer.curX > state.x - 1 and peer.curX < state.x + 500 * 0.8,
      "or carried off down the road, or pulled back to where it was last heard from")
    race:destroy()
  end)

  -- Everything below talks to a real relay.

  h.it("two clients pair through the real relay", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 2)
    local a, b = c[1], c[2]
    h.assertEq(a.slot, 1)
    h.assertEq(b.slot, 2)
    h.assertTrue(a.isLeader() and not b.isLeader(), "the host leads")
    h.assertEq(b.setup.title, "TEST", "the joiner hears the host's race")
    h.assertEq(b.setup.laps, 4)
    h.assertEq(a.peers[2].car, garage[2].id, "host sees the joiner's car")
    h.assertEq(b.peers[1].car, "rocket", "joiner sees the host's car")
    h.assertTrue(b.def == catalog.builtin()[1].def, "a track both have needs no download")
    a.disconnect()
    h.assertTrue(pump({ b }, 3, function() return b.status == "error" end), "joiner should hear the host left")
    h.assertTrue(b.message:find("host left"), b.message)
  end)

  h.it("the lights go out together across two very different clocks", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 2)
    local a, b = c[1], c[2]
    -- love.timer is shared in this process, so give b a clock of its own.
    local skew = 1234.5
    local timer = love.timer.getTime
    local aStartIn = a.startIn
    love.timer.getTime = function() return timer() + (rawget(_G, "__onB") and skew or 0) end
    local function asB(fn, ...)
      _G.__onB = true
      local out = fn(...)
      _G.__onB = false
      return out
    end
    b.clock = {}
    b.lastHeard = b.lastHeard + skew
    local update = b.update
    b.update = function(dt) asB(update, dt) end
    local bStartIn = function() return asB(b.startIn) end

    h.assertTrue(pump(c, 3, function() return #b.clock >= 3 end), "b should have a clock")
    a.startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 4, function() return a.startIn() and bStartIn() end, loaded), "both should be told the start")
    love.timer.getTime = timer
    b.update = update
    local gap = math.abs(aStartIn() - (b.startLocal - skew - timer()))
    h.assertTrue(gap < 0.03, string.format("the starts should agree, off by %.3f s", gap))
    h.assertTrue(aStartIn() > 3.6, "with time for everyone to get ready")
    a.disconnect()
    b.disconnect()
  end)

  h.it("over a slow line, a race starts together and a car is where its driver has it", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 2)
    local a, b = c[1], c[2]
    badLine(a, 0.05)
    badLine(b, 0.05)
    a.startRace()
    h.assertTrue(pump(c, 8, function() return a.startIn() and b.startIn() end, loadWhenReady(c)), "both should get the start")
    h.assertTrue(math.abs(a.startIn() - b.startIn()) < 0.04, string.format("starts %.3f s apart", a.startIn() - b.startIn()))
    -- No need to sit through the lights: both clocks jump the same way.
    a.startLocal, b.startLocal = a.startLocal - 20, b.startLocal - 20
    -- A car going round in a circle at 40 m/s, sent 20 times a second.
    local M, r, w = config.METER, 80 * config.METER, 0.5
    local function at(t) return math.cos(w * t) * r, math.sin(w * t) * r end
    local car, due, errs = fakeCar(0), 0, {}
    local follow = b.stateOf(1)
    pump(c, 2, function() return #errs >= 100 end, function()
      local t = -a.startIn()
      if t >= due then
        due = t + 1 / 20
        car.curX, car.curY = at(t)
        car.curA = w * t + math.pi / 2
        local vx, vy = -math.sin(w * t) * r * w, math.cos(w * t) * r * w
        car.body.getLinearVelocity = function() return vx, vy end
        a.sendCar(car, t)
      end
      local s, age = follow()
      if s and s.ax then
        local ahead = s.travel + age
        local x, y = at(-a.startIn())
        errs[#errs + 1] = math.sqrt((s.x + s.vx * ahead - x) ^ 2 + (s.y + s.vy * ahead - y) ^ 2) / M
      end
    end)
    table.sort(errs)
    local middle = errs[math.ceil(#errs / 2)]
    h.assertTrue(#errs > 20, "the car should be heard from")
    -- 120 ms and more on the way is 5 m at this speed.
    h.assertTrue(middle < 2, string.format("%.1f m from where it is", middle))
    a.disconnect()
    b.disconnect()
  end)

  h.it("a track only the host has reaches everyone intact, over a bad line", function()
    local host, port = relayAddress()
    if not host then return end
    local own = ownTrack()
    local code = codeFor("T")
    local a, b, c = freshClient(), freshClient(), freshClient()
    a.connect(host, port, "host", code, { car = "rocket", paint = 2 }, { def = own, title = "My Own Oval", laps = 2, time = "day" })
    h.assertTrue(pump({ a }, 2, function() return a.status == "lobby" end), "host should get a room")
    b.connect(host, port, "join", code, { car = "samurai", paint = 5 }, nil)
    c.connect(host, port, "join", code, { car = "cyber", paint = 1 }, nil)
    h.assertTrue(pump({ a, b, c }, 2, function() return b.status == "lobby" and c.status == "lobby" end), "joiners should arrive")
    for _, client in ipairs({ a, b, c }) do badLine(client, 0.15) end
    h.assertTrue(pump({ a, b, c }, 20, function() return b.def and c.def end), "the track should get through")
    local text = catalog.fingerprint(own)
    h.assertEq(wire.encode(b.def), text:gsub("title [^\n]*", "title My Own Oval"), "and arrive whole")
    h.assertEq(b.def.title, "My Own Oval")
    h.assertTrue(Track.new(b.def).count > 100, "and build")
    h.assertTrue(pump({ a, b, c }, 5, function() return a.canStart() end), "then the host can start")
    a.disconnect()
    b.disconnect()
    c.disconnect()
  end)

  h.it("four drivers start together, and one leaving doesn't stop the rest", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 4)
    h.assertEq(c[4].slot, 4)
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function()
      for _, client in ipairs(c) do
        if not client.startIn() then return false end
      end
      return true
    end, loaded), "everyone should get the start")

    local fifth = freshClient()
    fifth.connect(host, port, "join", c[1].roomCode, { car = "rocket", paint = 1 }, nil)
    h.assertTrue(pump({ fifth }, 2, function() return fifth.status == "error" end), "a started race takes nobody")
    h.assertTrue(fifth.message:find("started"), fifth.message)

    local car = fakeCar(5000)
    car.wreck = 0.8
    h.assertTrue(pump(c, 2, function()
      c[1].sendCar(car)
      return c[2].peers[1].state and c[3].peers[1].state and c[4].peers[1].state
    end), "a car should reach everyone")
    h.assertEq(c[4].peers[1].state.distance, 5000)
    h.assertTrue(c[4].peers[1].state.boost and c[4].peers[1].state.wreck, "flags and all")
    h.assertEq(c[4].peers[1].state.slide, 0.5)

    c[3].disconnect()
    h.assertTrue(pump({ c[1], c[2], c[4] }, 3, function() return c[1].peers[3] == nil and c[4].peers[3] == nil end),
      "the others should hear")
    local gone = c[1].takeDepartures()
    h.assertEq(#gone, 1)
    h.assertEq(gone[1], 3)

    -- The host leaving a race passes the room to the next seat.
    c[1].disconnect()
    h.assertTrue(pump({ c[2], c[4] }, 3, function() return c[2].isLeader() and c[4].leader == 2 end), "the next seat takes over")
    c[2].disconnect()
    c[4].disconnect()
  end)

  h.it("an ELIMINATION room: everyone races it, an older game can't hold it up, and crossings arrive", function()
    local host, port = relayAddress()
    if not host then return end
    local race = hostRace()
    race.mode = "elimination"
    local c = fillRoom(host, port, 3, race)
    h.assertEq(c[1].setup.needs, 4, "the setup asks for FEATURES 4")
    h.assertEq(c[3].setup.mode, "elimination", "and the joiners hear the mode")
    -- A 4.6 game in the room stops the start, and the host is told why.
    c[1].peers[2].features = 3
    h.assertTrue(not c[1].canStart())
    h.assertTrue(c[1].statusText():find("too old"), c[1].statusText())
    c[1].peers[2].features = network.FEATURES
    h.assertTrue(c[1].canStart())
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function() return c[1].startIn() and c[2].startIn() and c[3].startIn() end, loaded),
      "everyone should get the start")
    for _, client in ipairs(c) do h.assertEq(client.raceConfig().mode, "elimination") end

    local car = fakeCar(5000)
    car.lapsDone, car.lapStart = 1, 61.5
    h.assertTrue(pump(c, 2, function()
      c[1].sendCar(car, 62.25)
      return c[2].peers[1].state and c[3].peers[1].state
    end), "a car should reach everyone")
    local s = c[3].peers[1].state
    h.assertEq(s.lap, 1)
    h.assertEq(s.lapAt, 61.5)
    h.assertEq(s.seen, 62.25)
    for _, client in ipairs(c) do client.disconnect() end
  end)

  h.it("a rematch runs when everyone has asked, on the same room", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 3)
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function() return c[1].startIn() and c[2].startIn() and c[3].startIn() end, loaded), "first race")
    local firstStart = c[2].startLocal

    c[2].voteRematch()
    h.assertTrue(c[2].hasVoted())
    c[3].voteRematch()
    h.assertTrue(pump(c, 1, function() return select(1, c[1].rematchCount()) == 2 end, loaded), "the host hears the votes")
    h.assertEq(c[1].round, 1, "but one driver still hasn't asked")
    c[1].voteRematch()
    h.assertTrue(pump(c, 5, function()
      return c[2].round == 2 and c[3].round == 2 and c[1].startIn() and c[2].startIn() and c[3].startIn()
    end, loaded), "the second race should start")
    h.assertTrue(c[2].startLocal > firstStart, "on a new start time")
    h.assertTrue(not c[2].hasVoted(), "with the votes used up")
    h.assertEq(c[2].status, "racing")

    -- A packet from the race before doesn't count in this one.
    local old = network.packState(stateOf({ round = 1, seq = 999999 }))
    c[1].udp:send(old)
    socket.sleep(0.05)
    pump(c, 0.2, function() return false end)
    h.assertEq(c[2].peers[1].state, nil, "a stale round is ignored")
    for _, client in ipairs(c) do client.disconnect() end
  end)

  h.it("between races a driver changes car and the host changes track, and old votes don't count", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 2)
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function() return c[1].startIn() and c[2].startIn() end, loaded), "first race")

    c[2].voteRematch()
    h.assertTrue(c[2].setMe({ car = "cyber", paint = 5 }), "a driver can change car between races")
    h.assertTrue(not c[2].hasVoted(), "which takes their vote back")
    h.assertTrue(pump(c, 2, function() return c[1].peers[2].car == "cyber" end, loaded), "the host hears the car")

    c[2].voteRematch()
    h.assertTrue(pump(c, 2, function() return select(1, c[1].rematchCount()) == 1 end, loaded), "vote heard")
    local other = catalog.builtin()[4]
    h.assertTrue(c[1].changeRace({ def = other.def, title = other.title, laps = 2, time = "day" }))
    h.assertEq(select(1, c[1].rematchCount()), 0, "a vote for the old track doesn't count")
    h.assertTrue(pump(c, 3, function() return c[2].setup.title == other.title and not c[2].hasVoted() end, loaded),
      "the joiner gets the new track, and asks again")
    local told = false
    for _, n in ipairs(c[2].takeNotices()) do told = told or n.kind == "race" end
    h.assertTrue(told, "and is told")
    h.assertTrue(not c[2].changeRace({ def = other.def, title = "X", laps = 1, time = "day" }), "only the host")

    c[1].voteRematch()
    c[2].voteRematch()
    h.assertTrue(pump(c, 5, function()
      return c[2].round == 2 and c[1].startIn() and c[2].startIn()
    end, loaded), "the rematch runs on the new track")
    h.assertEq(c[2].raceConfig().title, other.title)
    h.assertEq(c[1].raceConfig().peers[1].car, "cyber", "and the new car")
    for _, client in ipairs(c) do client.disconnect() end
  end)

  h.it("the host leaving between races doesn't strand a rematch", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 3)
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function() return c[2].startIn() and c[3].startIn() end, loaded), "first race")
    c[1].disconnect()
    local rest = { c[2], c[3] }
    h.assertTrue(pump(rest, 3, function() return c[2].isLeader() end), "seat 2 takes over")

    -- A driver still fetching the track gets it from whoever leads now.
    local setup = c[2].setup
    c[3].def = nil
    c[3].download = { hash = setup.hash, count = setup.chunks, got = 0, parts = {} }
    h.assertTrue(pump(rest, 4, function() return c[3].def ~= nil end), "the new leader can hand out the track")
    h.assertEq(select(2, catalog.fingerprint(c[3].def)), setup.hash, "and it's the same one")

    c[2].voteRematch()
    c[3].voteRematch()
    h.assertTrue(pump(rest, 6, function() return c[3].round == 2 and c[2].startIn() and c[3].startIn() end, loadWhenReady(rest)),
      "and calls the next start")
    c[2].disconnect()
    c[3].disconnect()
  end)

  h.it("a late packet doesn't move a car backwards", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 2)
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function() return c[2].startIn() end, loaded), "race")
    c[1].udp:send(network.packState(stateOf({ round = 1, seq = 10, x = 500 })))
    h.assertTrue(pump(c, 1, function() return c[2].peers[1].state end), "first packet")
    c[1].udp:send(network.packState(stateOf({ round = 1, seq = 9, x = 400 })))
    c[1].udp:send(network.packState(stateOf({ round = 1, seq = 11, x = 600 })))
    h.assertTrue(pump(c, 1, function() return c[2].peers[1].state.x == 600 end), "a newer packet")
    c[1].udp:send(network.packState(stateOf({ round = 1, seq = 10, x = 500 })))
    pump(c, 0.15, function() return false end)
    h.assertEq(c[2].peers[1].state.x, 600, "an older one is ignored")
    c[1].disconnect()
    c[2].disconnect()
  end)

  h.it("reports a bad room code", function()
    local host, port = relayAddress()
    if not host then return end
    local c = freshClient()
    c.connect(host, port, "join", "ZZZZ", { car = "rocket", paint = 1 }, nil)
    h.assertTrue(pump({ c }, 2, function() return c.status == "error" end), "should be refused")
    h.assertTrue(c.message:find("No room"), c.message)
  end)

  h.it("tells a driver when their version doesn't match the room", function()
    local host, port = relayAddress()
    if not host then return end
    local a, b = freshClient(), freshClient()
    local code = codeFor("V")
    a.connect(host, port, "host", code, { car = "rocket", paint = 1 }, hostRace())
    h.assertTrue(pump({ a }, 2, function() return a.status == "lobby" end), "room")
    b.PROTOCOL = 99
    b.connect(host, port, "join", code, { car = "rocket", paint = 1 }, nil)
    h.assertTrue(pump({ a, b }, 2, function() return b.status == "error" end), "should be refused")
    h.assertTrue(b.message:find("different version"), b.message)
    a.disconnect()
  end)

  -- Cuts a client off as a dead network would: nothing in or out, and the
  -- relay's last news of it a while ago.
  local function cutOff(client, seconds)
    client.udp:close()
    client.udp = { send = function() end, receive = function() return nil end, close = function() end }
    client.lastHeard = love.timer.getTime() - seconds
  end

  h.it("asks for a seat the way the relay wants", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 2)
    h.assertTrue(c[1].cookie and c[2].cookie, "each got a cookie first")
    h.assertTrue(c[1].token and c[2].token and c[1].token ~= c[2].token, "and a token of its own")
    c[1].disconnect()
    c[2].disconnect()
  end)

  h.it("a driver who loses the connection gets back into the race", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 3)
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function() return c[1].startIn() and c[2].startIn() and c[3].startIn() end, loaded), "race")
    local seat = c[2].slot
    cutOff(c[2], 3)
    c[2].update(0.02)
    h.assertTrue(c[2].reconnecting(), "it should start getting back in")
    h.assertTrue(c[2].statusText():find("back in"), c[2].statusText())
    h.assertEq(c[2].takeNotices()[1].kind, "away", "and say so")

    h.assertTrue(pump(c, 5, function() return not c[2].reconnecting() end), "and get back in")
    h.assertEq(c[2].slot, seat, "in its own seat")
    h.assertEq(c[2].takeNotices()[1].kind, "back")
    h.assertEq(c[2].status, "racing", "with the race still on")
    h.assertTrue(c[2].lost == nil and c[2].peers[1] and c[2].peers[3], "and everyone still there")

    local car = fakeCar(4321)
    h.assertTrue(pump(c, 2, function()
      c[2].sendCar(car)
      c[1].sendCar(fakeCar(1234))
      local mine, theirs = c[1].peers[seat].state, c[2].peers[1].state
      return mine and mine.distance == 4321 and theirs and theirs.distance == 1234
    end), "cars should reach it and come from it again")
    for _, client in ipairs(c) do client.disconnect() end
  end)

  h.it("a driver whose seat has gone finds out", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 2)
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function() return c[2].startIn() end, loaded), "race")
    cutOff(c[2], 3)
    c[2].token = "not" .. c[2].token
    h.assertTrue(pump(c, 3, function() return c[2].lost ~= nil end), "should be told")
    h.assertTrue(c[2].lost:find("gone"), c[2].lost)
    h.assertTrue(not c[2].reconnecting(), "and stop trying")
    h.assertEq(next(c[2].peers), nil, "the others are gone")
    h.assertEq(#c[2].takeDepartures(), 1, "and the race is told")
    h.assertTrue(not c[2].canRematch(), "and there's nobody to rematch")
    c[1].disconnect()
    c[2].disconnect()
  end)

  h.it("a driver gives up once the relay would have", function()
    local host, port = relayAddress()
    if not host then return end
    local c = fillRoom(host, port, 2)
    c[1].startRace()
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 5, function() return c[2].startIn() end, loaded), "race")
    cutOff(c[2], 3)
    c[2].address = { "127.0.0.1", 9 }  -- the network still down
    c[2].update(0.02)
    h.assertTrue(c[2].reconnecting())
    c[2].backSince = love.timer.getTime() - 36
    c[2].update(0.02)
    h.assertTrue(c[2].lost and c[2].lost:find("Lost"), tostring(c[2].lost))
    h.assertTrue(not c[2].reconnecting() and c[2].udp == nil, "and stops")
    c[1].disconnect()
    c[2].disconnect()
  end)

  h.it("a race that needs a newer game says so", function()
    local host, port = relayAddress()
    if not host then return end
    local race = hostRace()
    race.needs = network.FEATURES + 1
    local a, b = freshClient(), freshClient()
    local code = codeFor("N")
    a.FEATURES = network.FEATURES + 1
    a.connect(host, port, "host", code, { car = "rocket", paint = 1 }, race)
    h.assertTrue(pump({ a }, 2, function() return a.status == "lobby" end), "room")
    b.connect(host, port, "join", code, { car = "rocket", paint = 2 }, nil)
    h.assertTrue(pump({ a, b }, 4, function() return b.status == "error" end), "the older game should be told")
    h.assertTrue(b.message:find("newer version"), b.message)
    a.disconnect()

    -- And the host can't start it with someone who couldn't follow.
    local c = fillRoom(host, port, 2)
    c[1].setup.needs = 1
    c[2].peers[1].features = 0
    c[1].peers[2].features = 0
    h.assertTrue(not c[1].canStart(), "not with an older game in the room")
    c[1].peers[2].features = 1
    h.assertTrue(c[1].canStart(), "fine once everyone can")
    c[1].disconnect()
    c[2].disconnect()
  end)
  -- Queues clients one after another, as drivers who press QUICK MATCH would.
  local function queueUp(host, port, count)
    local clients = {}
    for i = 1, count do
      clients[i] = freshClient()
      clients[i].queue(host, port, { car = garage[i].id, paint = i, handling = i == 1 and "sim" or "arcade",
        gearbox = "manual" })
      h.assertTrue(pump(clients, 3, function() return clients[i].status == "lobby" and clients[i].match end),
        "driver " .. i .. " should get a room")
    end
    return clients
  end

  h.it("drivers who queue share a room, and the leader starts it when the countdown ends", function()
    local host, port = relayAddress()
    if not host then return end
    local c = queueUp(host, port, 3)
    for i = 2, 3 do h.assertEq(c[i].roomCode, c[1].roomCode, "one room") end
    h.assertEq(#c[1].roomCode, 8, "with a code of the relay's")
    h.assertTrue(c[1].isLeader() and c[1].match.startAt, "counting down")
    h.assertTrue(pump(c, 2, function()
      return c[1].peers[2].handling and c[2].peers[1].handling and c[3].setup
    end), "everyone hears the others' setup")
    h.assertEq(c[2].peers[1].handling, "sim")
    h.assertEq(c[2].peers[1].gearbox, "manual")
    h.assertEq(c[3].setup.hash, c[3].matchHash, "the track is the relay's")
    h.assertTrue(not c[3].download, "and nobody downloads a built-in")
    h.assertEq(c[3].setup.title, c[3].matchTitle())
    h.assertEq(c[3].setup.laps, c[3].match.laps)
    h.assertEq(c[1].status, "lobby", "nobody starts early")

    -- A setup with another track is ignored.
    local fake = network.packSetup({ round = 0, hash = "deadbeefdeadbeef", chunks = 2, laps = 9, time = "day",
      title = "SWAP", needs = 0 })
    h.assertTrue(not pump(c, 0.5, function()
      return c[2].download ~= nil or c[2].setup.hash ~= c[2].matchHash
    end, function() c[1].udp:send(fake) end), "a swapped track was taken")

    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 6, function()
      return c[1].startIn() and c[2].startIn() and c[3].startIn()
    end, loaded), "the race should start by itself")
    h.assertTrue(pump(c, 2, function() return c[1].locked end), "and the room lock")

    local late = freshClient()
    late.queue(host, port, { car = "rocket", paint = 1, handling = "arcade", gearbox = "auto" })
    h.assertTrue(pump({ late }, 3, function() return late.status == "lobby" end), "a late driver gets a room")
    h.assertTrue(late.roomCode ~= c[1].roomCode, "of their own")

    -- FIND ANOTHER leaves and looks again in one go.
    c[3].findAnother()
    h.assertTrue(pump({ c[1], c[2], c[3], late }, 4, function()
      return c[3].status == "lobby" and c[3].roomCode == late.roomCode and c[1].peers[3] == nil
    end), "the one who left joins whoever is looking")
    for _, client in ipairs({ c[1], c[2], c[3], late }) do client.disconnect() end
  end)

  -- A driver made on the relay from an address of its own, so the sign-up limit
  -- an address has isn't spent, and a client that races as them.
  local function rankedClient(host, port, n)
    local account = require("src.account")
    local raw = love.data.encode("string", "hex", love.math.random(1, 1e9) .. "k")
    local key = raw:sub(1, 16)
    local sock = socket.udp()
    sock:setsockname("127.0.0." .. (10 + n), 0)
    sock:settimeout(1)
    local name = "RANKBOT" .. love.math.random(1000, 9999)
    local function ask(cookie)
      local text = string.format("event|signup|5|%s|%s|%s|%s|Linux|", cookie, name, account.base64url(key),
        account.base64url(raw:sub(17, 32) .. string.rep("r", 16)):sub(1, 22))
      sock:sendto(text .. string.rep(".", math.max(0, 64 - #text)), host, port)
      return sock:receive()
    end
    local cookie = (ask("") or ""):match("^event|cookie|(.+)$")
    local answer = cookie and ask(cookie) or ""
    sock:close()
    local id = tonumber(answer:match("^event|driver|(%d+)|"))
    h.assertTrue(id, "signed up: " .. tostring(answer))
    local fake = setmetatable({
      seatFields = function(intent, c)
        if not c then return "", "" end
        return tostring(id), account.proofOf(key, intent .. "|" .. c)
      end,
      renamedTo = function() end,
    }, { __index = account })
    package.loaded["src.account"] = fake
    local client = freshClient()
    package.loaded["src.account"] = account
    return client, name
  end

  h.it("two drivers race ranked, and the relay's referee gives its verdict", function()
    local host, port = relayAddress()
    if not host then return end
    local c = {}
    for i = 1, 2 do
      c[i] = rankedClient(host, port, i)
      c[i].queue(host, port, { car = garage[i].id, paint = i, handling = "arcade", gearbox = "auto" }, "ranked")
      h.assertTrue(pump(c, 3, function() return c[i].status == "lobby" and c[i].match end),
        "driver " .. i .. " should get a ranked room: " .. tostring(c[i].message))
    end
    h.assertEq(c[2].roomCode, c[1].roomCode, "one room")
    h.assertTrue(c[1].isRanked() and c[2].isRanked(), "a ranked one")
    h.assertTrue(not c[1].canRematch(), "with no rematch")

    -- START NOW brings the start forward to when picks close.
    h.assertTrue(pump(c, 2, function() return c[1].canReady() and c[2].canReady() end), "both can say ready")
    c[1].setReady(true)
    c[2].setReady(true)
    local loaded = loadWhenReady(c)
    h.assertTrue(pump(c, 8, function() return c[1].startIn() and c[2].startIn() and c[1].locked end, loaded),
      "the race should start")

    -- Drive into the race, then one leaves and the other claims a finish it didn't drive.
    local distance = 0
    h.assertTrue(pump(c, 10, function() return c[1].startIn() < -1.5 end, function()
      if c[1].startIn() < 0 then distance = distance + 10 end
      c[1].sendCar(fakeCar(distance))
      c[2].sendCar(fakeCar(distance))
    end), "the lights went out")
    c[2].disconnect()
    local finish = -c[1].startIn()
    h.assertTrue(pump({ c[1] }, 5, function() return c[1].rated end, function()
      c[1].sendCar(fakeCar(distance, finish))
    end), "the relay should give its verdict")
    local rated = c[1].rated
    h.assertEq(rated.seats[1].outcome, "flagged", "a finish far short of the race's distance")
    h.assertEq(rated.seats[2].outcome, "dnf", "leaving is a dnf")
    h.assertEq(rated.note, "Not enough drivers finished")
    c[1].disconnect()
  end)

  -- Last: it leaves this address unable to queue for two minutes.
  h.it("a driver waiting alone picks the quick match's track, and it carries on", function()
    local host, port = relayAddress()
    if not host then return end
    local c = queueUp(host, port, 1)
    local a = c[1]
    h.assertTrue(pump(c, 2, function() return a.match and a.match.canPick end), "the relay takes picks")
    h.assertTrue(a.picksOpen())
    local other = a.match.track == "touge" and "oasis" or "touge"
    a.pickTrack(other)
    h.assertTrue(pump(c, 2, function() return a.match.track == other end), "the race moves to the pick")
    h.assertEq(a.match.picks[a.slot], other)
    h.assertEq(a.pickCounts()[other], 1)
    h.assertEq(a.setup.title, catalog.find(other).title, "and the leader's setup with it")
    a.findAnother()
    h.assertTrue(pump(c, 2, function() return a.match and a.match.track == other end), "the pick goes along")
    a.pickTrack(nil)
    h.assertTrue(pump(c, 2, function() return a.match.picks[a.slot] == nil end), "ANY takes it back")
    a.disconnect()
  end)

  h.it("two votes remove a driver from a quick match, and everyone hears them coming", function()
    local host, port = relayAddress()
    if not host then return end
    local c = queueUp(host, port, 3)
    h.assertTrue(c[1].canVoteOut(), "three can vote")
    c[1].voteOut(3)
    h.assertTrue(c[1].hasVotedOut(3))
    local heard = function(client)
      for _, n in ipairs(client.takeNotices()) do
        if n.kind == "vote" and n.slot == 3 and n.count == 1 then return true end
      end
      return false
    end
    local saw = {}
    h.assertTrue(pump(c, 3, function()
      for i = 1, 3 do saw[i] = saw[i] or heard(c[i]) end
      return saw[1] and saw[2] and saw[3]
    end), "everyone, the driver it's about too, hears about the vote")
    h.assertEq(c[3].status, "lobby", "one vote isn't enough")
    c[2].voteOut(3)
    h.assertTrue(pump(c, 3, function() return c[3].status == "error" and c[1].peers[3] == nil end), "two are")
    h.assertTrue(c[3].message:find("voted you out"), c[3].message)
    h.assertTrue(not c[1].canVoteOut(), "and two can't vote")

    c[3].queue(host, port, { car = "rocket", paint = 1, handling = "arcade", gearbox = "auto" })
    h.assertTrue(pump({ c[3] }, 3, function() return c[3].status == "error" end), "they can't queue straight away")
    h.assertTrue(c[3].message:find("again in 2 minutes"), c[3].message)
    c[1].disconnect()
    c[2].disconnect()
  end)
end)
