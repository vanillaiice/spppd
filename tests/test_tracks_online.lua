local h = require("tests.harness")
local json = require("src.lib.json")
local model = require("src.editor_model")
local catalog = require("src.tracks.catalog")
local share = require("src.tracks.share")
local online = require("src.tracks.online")

-- A track as someone would send it in from the editor.
local function sent(title)
  local doc = model.new("sent")
  doc.title, doc.author = title, "BOB"
  model.insertNode(doc, 0, 640)
  return model.definition(doc)
end

local function reply(tracks)
  return json.encode({ tracks = tracks })
end

h.describe("tracks online", function()
  h.it("reads the list, and leaves out what isn't a track", function()
    local def = sent("ONLINE LOOP")
    local tracks = online.parse(reply({
      { id = 4, title = "ONLINE LOOP", author = "BOB", theme = "meadow", metres = 2140,
        outline = { { 0, 0 }, { 100, 50 }, { "x", 3 } }, code = share.export(def), added = "2026-11-18" },
      { id = 5, title = "BAD", code = "SPPPD-TRACK:nope" },
      { id = 6, title = "NO CODE" },
    }))
    h.assertEq(#tracks, 1, "only the real one")
    local t = tracks[1]
    h.assertEq(t.title, "ONLINE LOOP")
    h.assertEq(t.author, "BOB")
    h.assertEq(t.metres, 2140)
    h.assertEq(t.added, "2026-11-18")
    h.assertEq(#t.outline, 2, "a broken point is dropped")
    h.assertTrue(online.parse("not json") == nil, "not a list")
    h.assertTrue(online.parse(json.encode({ nope = true })) == nil, "no tracks field")
  end)

  h.it("saves a track once, as the same road, and knows it has it", function()
    local def = sent("TAKEN LOOP")
    local t = online.parse(reply({ { id = 1, code = share.export(def) } }))[1]
    h.assertTrue(not online.have(t), "not had yet")
    local name = online.take(t)
    h.assertTrue(name ~= nil, "saved")
    catalog.refresh()
    local entry = online.have(t)
    h.assertTrue(entry ~= nil, "found again by its shape, after a reload")
    h.assertEq(entry.name, name)
    h.assertEq(entry.author, "BOB", "the maker's name is kept")
    h.assertEq(online.take(t), name, "taking it again doesn't make a copy")
    catalog.remove(name)
  end)

  h.it("knows it has a track with runoff once it's taken (MONTE CARLO GP)", function()
    local def = sent("RUNOFF LOOP")
    def.runoff = 4.5
    def.scale = 2.5
    local t = online.parse(reply({ { id = 2, code = share.export(def) } }))[1]
    local name = online.take(t)
    catalog.refresh()
    h.assertTrue(online.have(t) ~= nil, "GOT after saving, not GET again")
    h.assertEq(catalog.find(name).def.runoff, 4.5, "the runoff is saved")
    h.assertEq(online.take(t), name, "no second copy")
    catalog.remove(name)
  end)

  h.it("keeps the runoff through the editor", function()
    local def = sent("EDITED RUNOFF")
    def.runoff = 6
    local doc = model.fromEntry({ name = "edited_runoff", title = def.title, def = def })
    h.assertEq(model.definition(doc).runoff, 6)
  end)

  h.it("keeps gutters through a code, a save and the editor", function()
    local def = sent("GUTTER LOOP")
    def.gutters = true
    local back = assert(share.import(share.export(def)))
    h.assertTrue(back.gutters, "lost in the code")
    local t = online.parse(reply({ { id = 4, code = share.export(def) } }))[1]
    local name = online.take(t)
    catalog.refresh()
    h.assertTrue(catalog.find(name).def.gutters, "lost in the save")
    catalog.remove(name)
    local doc = model.fromEntry({ name = "edited_gutters", title = def.title, def = def })
    h.assertTrue(model.definition(doc).gutters, "lost in the editor")
  end)

  h.it("keeps the stand through a code, a save and the editor, outside the fingerprint", function()
    local def = sent("STAND LOOP")
    local _, bare = catalog.fingerprint(sent("STAND LOOP"))
    def.stand = { x = 800, y = 0, side = "l" }
    local _, withStand = catalog.fingerprint(def)
    h.assertEq(withStand, bare, "a stand made it a different track")
    local back = assert(share.import(share.export(def)))
    h.assertTrue(back.stand and back.stand.x == 800 and back.stand.side == "l", "lost in the code")
    local t = online.parse(reply({ { id = 5, code = share.export(def) } }))[1]
    local name = online.take(t)
    catalog.refresh()
    local saved = catalog.find(name).def.stand
    h.assertTrue(saved and saved.y == 0 and saved.side == "l", "lost in the save")
    catalog.remove(name)
    local doc = model.fromEntry({ name = "edited_stand", title = def.title, def = def })
    h.assertEq(model.definition(doc).stand.side, "l", "lost in the editor")
  end)

  h.it("keeps the road's look through a code, a save and the editor, outside the fingerprint", function()
    local def = sent("ROAD LOOP")
    local _, bare = catalog.fingerprint(sent("ROAD LOOP"))
    def.road = "street"
    local _, withRoad = catalog.fingerprint(def)
    h.assertEq(withRoad, bare, "a look made it a different track")
    h.assertEq(assert(share.import(share.export(def))).road, "street", "lost in the code")
    local t = online.parse(reply({ { id = 6, code = share.export(def) } }))[1]
    local name = online.take(t)
    catalog.refresh()
    local saved = catalog.find(name).def.road
    catalog.remove(name)
    h.assertEq(saved, "street", "lost in the save")
    local doc = model.fromEntry({ name = "edited_road", title = def.title, def = def })
    h.assertEq(model.definition(doc).road, "street", "lost in the editor")
    def.road = "ice"
    h.assertEq(assert(share.import(share.export(def))).road, nil, "a road the game doesn't have")
  end)

  h.it("deletes saved tracks, never the built-ins", function()
    local t = online.parse(reply({ { id = 3, code = share.export(sent("GONE LOOP")) } }))[1]
    local name = online.take(t)
    h.assertTrue(catalog.find(name) ~= nil, "saved")
    h.assertTrue(catalog.remove(name), "deleted")
    h.assertTrue(catalog.find(name) == nil, "gone from the list")
    h.assertTrue(not online.have(t), "GET again")
    h.assertTrue(not catalog.remove("mirage"), "a built-in stays")
    h.assertTrue(catalog.find("mirage") ~= nil)
    h.assertTrue(not catalog.remove("../settings"), "only a track's own file")
  end)

  h.it("names a new track after its title, without taking a name in use", function()
    h.assertEq(catalog.uniqueName("Hill & Dale!"), "hill_dale")
    h.assertEq(catalog.uniqueName("MIRAGE"), "mirage_2", "a built-in's name is taken")
    h.assertEq(catalog.uniqueName("!!!"), "shared_track")
  end)

  h.it("finds the tracks where the relay says, or at https://HOST", function()
    h.assertEq(online.webBase("https://spppd.xyz/", "spppd.xyz"), "https://spppd.xyz")
    h.assertEq(online.webBase("http://:8081", "192.168.1.5"), "http://192.168.1.5:8081", "no host: the relay's")
    h.assertEq(online.webBase("http://:8081", "::1"), "http://[::1]:8081", "IPv6 in brackets")
    h.assertEq(online.webBase("http://", "home.lan"), "http://home.lan")
    h.assertEq(online.webBase("http://other.example:9/x", "a"), "http://other.example:9/x")
    h.assertTrue(online.webBase("ftp://x", "a") == nil, "only http and https")
    h.assertTrue(online.webBase("https://a b", "a") == nil, "one address only")
    h.assertEq(online.hostOf("http://[fd00::5]:8081/x"), "fd00::5")
    h.assertEq(online.hostOf("https://spppd.xyz:443"), "spppd.xyz")
  end)

  h.it("knows a home network from the internet", function()
    local net = require("src.net_http")
    for _, host in ipairs({ "localhost", "127.0.0.1", "10.100.0.1", "172.16.4.2", "192.168.1.5",
      "169.254.3.3", "100.101.2.3", "::1", "[::1]", "fd12:3456::1", "fe80::1", "box.local", "pi.lan" }) do
      h.assertTrue(net.isLocal(host), host .. " is local")
    end
    for _, host in ipairs({ "spppd.xyz", "8.8.8.8", "172.32.0.1", "100.128.0.1", "192.169.0.1",
      "2001:db8::1", "999.168.1.1", "local", "notlocal.xyz" }) do
      h.assertTrue(not net.isLocal(host), host .. " isn't local")
    end
  end)

  -- The relay's answer and the web reply, as the worker thread would give them.
  local function fake(answer, post)
    local net = require("src.net_http")
    local saved = { net.askWeb, net.get, net.post }
    local seen = {}
    net.askWeb = function(host, port, done) seen.asked = host .. ":" .. port done(answer) end
    net.get = function(url, done) seen.url = url done(reply({})) end
    net.post = function(url, body, done) seen.url, seen.body = url, body post(done) end
    return seen, function() net.askWeb, net.get, net.post = saved[1], saved[2], saved[3] end
  end

  h.it("reads the list from the server the settings name, where its relay says", function()
    local settings = require("src.settings")
    local before = settings.server
    settings.server = "old.example.org:9000"
    local seen, undo = fake(nil)
    online.fetch()
    h.assertEq(seen.asked, "old.example.org:9000", "the relay is asked")
    h.assertEq(seen.url, "https://old.example.org/api/tracks", "no answer: HTTPS at its host")
    h.assertEq(online.status, "ready")
    undo()
    settings.server = "192.168.1.5"
    seen, undo = fake("http://:8081")
    online.fetch()
    h.assertEq(seen.url, "http://192.168.1.5:8081/api/tracks", "a relay at home, in plain HTTP")
    undo()
    settings.server = "notracks.example.org"
    seen, undo = fake("")
    online.fetch()
    h.assertEq(online.status, "error")
    h.assertEq(online.message, "notracks.example.org has no tracks")
    undo()
    settings.server = before
  end)

  h.it("sends a track in, but not over plain HTTP past the home network", function()
    local settings = require("src.settings")
    local before = settings.server
    local def = sent("SENT LOOP")
    settings.server = "10.0.0.2"
    local seen, undo = fake("http://:8081", function(done)
      done(json.encode({ id = 3, message = "Thanks!" }), nil, 202)
    end)
    local ok, message
    online.send(def, "BOB", "bob@example.org", function(a, b) ok, message = a, b end)
    h.assertTrue(ok, "sent")
    h.assertEq(message, "Sent. It shows in TRACKS ONLINE once it's been checked")
    h.assertEq(seen.url, "http://10.0.0.2:8081/api/tracks")
    local body = json.decode(seen.body)
    h.assertEq(body.author, "BOB")
    h.assertEq(body.contact, "bob@example.org")
    h.assertEq(share.import(body.track).title, "SENT LOOP", "the track goes as its code")
    undo()

    settings.server = "203.0.113.7"
    seen, undo = fake("http://:8081", function() error("shouldn't post") end)
    online.send(def, "", "", function(a, b) ok, message = a, b end)
    h.assertTrue(not ok, "refused")
    h.assertEq(message, "203.0.113.7 has no HTTPS, so tracks can't be sent to it from here")
    undo()

    settings.server = "spppd.example.org"
    seen, undo = fake("https://spppd.example.org", function(done)
      done(nil, "HTTP 429", 429, json.encode({ error = "That's enough tracks for now" }))
    end)
    online.send(def, "", "", function(a, b) ok, message = a, b end)
    h.assertTrue(not ok)
    h.assertEq(message, "That's enough tracks for now", "the server's reason")
    undo()
    settings.server = before
  end)

  h.it("without HTTPS, says so instead of hanging on LOADING", function()
    local net = require("src.net_http")
    local ask = net.askWeb
    net.askWeb = function(_, _, done) done(nil, "no https") end
    online.fetch()
    net.askWeb = ask
    h.assertEq(online.status, "error")
    h.assertEq(online.message, "This version can't fetch tracks")
  end)
end)

h.describe("name lookups", function()
  local net = require("src.net_http")
  local network = require("src.network_manager")
  local socket = require("socket")

  local function pump(until_, seconds)
    local deadline = socket.gettime() + (seconds or 3)
    while not until_() and socket.gettime() < deadline do
      net.update()
      socket.sleep(0.005)
    end
  end

  h.it("an address answers at once, without the thread", function()
    local got
    net.lookup("127.0.0.1", 8080, function(ip) got = ip end)
    h.assertEq(got, "127.0.0.1")
  end)

  h.it("a name is looked up on the thread, so nothing waits for DNS", function()
    if not net.available() then return end
    local got, why
    net.lookup("localhost", 8080, function(ip, problem) got, why = ip, problem end)
    pump(function() return got or why end)
    h.assertTrue(got == "127.0.0.1" or got == "::1", "localhost: " .. tostring(got or why))
    local again
    net.lookup("localhost", 8080, function(ip) again = ip end)
    h.assertEq(again, got, "and kept for the next ask")
  end)

  h.it("joining by name opens the socket when the answer comes, and leaving drops it", function()
    if not net.available() then return end
    network.connect("localhost", 9, "join", "ABCD", { car = "rocket", paint = 1 })
    h.assertEq(network.status, "connecting")
    pump(function() return network.udp ~= nil or network.status == "error" end)
    h.assertTrue(network.udp ~= nil, "a socket once it's known: " .. tostring(network.message))
    h.assertTrue(network.address[1] == "127.0.0.1" or network.address[1] == "::1", "kept as a number")
    network.disconnect()
    -- A name not looked up yet, then leaving before the answer.
    network.connect("ip6-localhost.invalid", 9, "join", "ABCD", { car = "rocket", paint = 1 })
    network.disconnect()
    pump(function() return false end, 0.5)
    h.assertEq(network.status, "idle", "the late answer changes nothing")
    h.assertTrue(network.udp == nil)
  end)
end)
