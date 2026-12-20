local h = require("tests.harness")
local Track = require("src.sim.track")
local config = require("src.config")
local catalog = require("src.tracks.catalog")
local sponsors = require("src.sponsors")
local renderer = require("src.render.track_renderer")

local M = config.METER

h.describe("sponsors", function()
  h.it("every sponsor has text the font can show and colours that parse", function()
    for i, entry in ipairs(sponsors.pool) do
      h.assertEq(sponsors.check(entry), nil, "pool " .. i)
    end
    for track, spots in pairs(sponsors.spots) do
      for n, entry in pairs(spots) do
        h.assertEq(sponsors.check(entry), nil, track .. " " .. tostring(n))
      end
    end
  end)

  h.it("check turns away what a board can't show", function()
    h.assertTrue(sponsors.check({ text = "lower case", board = "#FFFFFF" }))
    h.assertTrue(sponsors.check({ text = "A VERY LONG SPONSOR NAME", board = "#FFFFFF" }))
    h.assertTrue(sponsors.check({ text = "OK", board = "red" }))
    h.assertTrue(sponsors.check({ text = "OK", board = "#FFFFFF", ink = "#FFF" }))
    h.assertEq(sponsors.check({ text = "OK & GO!", board = "#ffffff" }), nil)
  end)

  h.it("the pool never puts one sponsor on two boards in a row", function()
    for n = 1, 60 do
      local a, b = sponsors.forBoard("mirage", n), sponsors.forBoard("mirage", n + 1)
      h.assertTrue(a.text ~= b.text, "boards " .. n .. " and " .. (n + 1))
    end
  end)

  h.it("a sold board shows its buyer, and the rest the pool", function()
    local saved = sponsors.spots
    local buyer = { text = "BUYER", board = "#123456" }
    sponsors.spots = { mirage = { [3] = buyer } }
    local ok, err = pcall(function()
      h.assertEq(sponsors.forBoard("mirage", 3), buyer)
      h.assertTrue(sponsors.forBoard("mirage", 4) ~= buyer)
      h.assertTrue(sponsors.forBoard("highlands", 3) ~= buyer)
      h.assertTrue(sponsors.forBoard(nil, 3) ~= buyer)
    end)
    sponsors.spots = saved
    if not ok then error(err, 0) end
  end)

  h.it("ink left out reads on the board", function()
    h.assertEq(sponsors.paint({ text = "A", board = "#FFFFFF" }).ink[1] < 0.5, true)
    h.assertEq(sponsors.paint({ text = "A", board = "#000000" }).ink[1] > 0.5, true)
  end)

  -- Every board where it was when the first was sold. A sold board is a number,
  -- so if one moves, a supporter's board is somewhere else: change nothing in
  -- src/render/boards.lua's walk or sizes, or the fences, that moves these.
  local FROZEN = {
    mirage = { 53, 519259144 }, highlands = { 100, 48265031 }, harbour = { 75, 166493154 },
    boat = { 78, 296649370 }, speedway = { 24, 505061704 }, temple = { 51, 700879051 },
    riviera = { 93, 683969286 }, ardennes = { 53, 791094038 }, touge = { 66, 278118508 },
    oasis = { 58, 866883537 }, marathon = { 184, 693382663 }, proving = { 30, 224167687 },
  }

  -- Each board's place to the metre, and its number, summed up.
  local function fingerprint(list)
    local sum = 0
    for _, b in ipairs(list) do
      sum = (sum * 31 + b.n * 7 + math.floor(b.x / M + 0.5) * 3 + math.floor(b.y / M + 0.5)) % 1000000007
    end
    return sum
  end

  local counts = {}
  for _, entry in ipairs(catalog.builtin()) do
    h.it(entry.name .. " has boards behind its fences, numbered the same every time", function()
      local t = Track.new(entry.def)
      local list = renderer.boardSpots(t)
      local again = renderer.boardSpots(Track.new(entry.def))
      print(string.format("        %s: %d boards, %d", entry.name, #list, fingerprint(list)))
      counts[entry.name] = #list
      h.assertTrue(#list >= 15, "only " .. #list .. " boards")
      h.assertEq(#again, #list, "a second build numbers differently")
      local frozen = FROZEN[entry.name]
      h.assertTrue(frozen, "a new track: add it to FROZEN, and make board-maps")
      h.assertEq(#list, frozen[1], "boards renumbered")
      h.assertEq(fingerprint(list), frozen[2], "boards moved")
      for i, b in ipairs(list) do
        h.assertEq(b.n, i)
        h.assertTrue(math.abs(again[i].x - b.x) < 0.01 and math.abs(again[i].y - b.y) < 0.01, "board " .. i .. " moved")
        -- Nowhere on a board is on the road.
        local ca, sa = math.cos(b.angle), math.sin(b.angle)
        for _, k in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 }, { 0, 0 } }) do
          local u, v = k[1] * b.len / 2, k[2] * b.depth / 2
          local _, _, _, off = t:locate(b.x + u * ca - v * sa, b.y + u * sa + v * ca)
          h.assertTrue(off > 0, "board " .. i .. " is on the road")
        end
        -- The lettering's bottom faces the road.
        local downX, downY = -sa, ca
        local _, _, _, offNear = t:locate(b.x + downX * b.depth, b.y + downY * b.depth)
        local _, _, _, offFar = t:locate(b.x - downX * b.depth, b.y - downY * b.depth)
        h.assertTrue(offNear < offFar, "board " .. i .. " is lettered away from the road")
      end
    end)
  end

  h.it("spppd.xyz/support's maps are of these boards (make board-maps)", function()
    local json = require("src.lib.json")
    local site = json.decode(love.filesystem.read("site/src/boards.json"))
    h.assertEq(#site.tracks, #catalog.builtin())
    for _, t in ipairs(site.tracks) do
      h.assertEq(t.boards, FROZEN[t.id] and FROZEN[t.id][1], t.id)
    end
  end)

  h.it("the server's list goes up, each supporter until their last day", function()
    local savedPool, savedSpots = sponsors.pool, sponsors.spots
    local ok, err = pcall(function()
      sponsors.use({
        pool = {
          { text = "ALICE", board = "#123456", ["until"] = "2027-01-06" },
          { text = "GONE", board = "#123456", ["until"] = "2026-12-01" },
          { text = "no good", board = "#123456", ["until"] = "2027-01-06" },
          { text = "FOREVER", board = "#123456" },
        },
        spots = { mirage = { ["3"] = { text = "BOB", board = "#FFFFFF", ["until"] = "2026-12-06" },
          ["x"] = { text = "ODD", board = "#FFFFFF", ["until"] = "2027-01-01" } } },
      }, "2026-12-06")
      -- A supporter takes a made-up sponsor's place; the rest stay.
      h.assertEq(#sponsors.pool, #sponsors.madeUp)
      h.assertEq(sponsors.pool[1].text, "ALICE")
      h.assertEq(sponsors.pool[2], sponsors.madeUp[2])
      h.assertEq(sponsors.forBoard("mirage", 3).text, "BOB")
      h.assertEq(sponsors.spots.mirage.x, nil)
      -- The next day BOB's month is over.
      sponsors.use({ spots = { mirage = { ["3"] = { text = "BOB", board = "#FFFFFF", ["until"] = "2026-12-06" } } } },
        "2026-12-07")
      h.assertTrue(sponsors.forBoard("mirage", 3).text ~= "BOB")
      h.assertEq(sponsors.pool[1], sponsors.madeUp[1])
      -- Nothing, or nonsense, leaves the made-up sponsors.
      sponsors.use("nonsense", "2026-12-07")
      h.assertEq(#sponsors.pool, #sponsors.madeUp)
      h.assertEq(next(sponsors.spots), nil)
    end)
    sponsors.pool, sponsors.spots = savedPool, savedSpots
    if not ok then error(err, 0) end
  end)

  h.it("a newer version is one with a higher number, read as numbers", function()
    local live = require("src.live")
    h.assertTrue(live.isNewer("4.5.0", "4.4.0"))
    h.assertTrue(live.isNewer("4.10.0", "4.9.3"))
    h.assertTrue(live.isNewer("5.0.0", "4.40.40"))
    h.assertEq(live.isNewer("4.4.0", "4.4.0"), false)
    h.assertEq(live.isNewer("4.3.9", "4.4.0"), false)
    h.assertEq(live.isNewer("nonsense", "4.4.0"), false)
    h.assertEq(live.isNewer(nil, "4.4.0"), false)
  end)

  h.it("a major's codename goes beside its version: 5 is COYOTE", function()
    h.assertEq(config.codename("5.0.0"), "COYOTE")
    h.assertEq(config.codename("5.12.3"), "COYOTE")
    h.assertEq(config.codename("4.6.0"), nil)
    h.assertEq(config.versionName("5.1.0"), "5.1.0 COYOTE")
    h.assertEq(config.versionName("4.6.0"), "4.6.0")
    h.assertEq(config.codename("nonsense"), nil)
  end)

  h.it("every sold board is on a built-in track and exists", function()
    for name, spots in pairs(sponsors.spots) do
      local entry = catalog.find(name)
      h.assertTrue(entry and entry.builtin, "no built-in track " .. name)
      local count = counts[name] or #renderer.boardSpots(Track.new(entry.def))
      for n in pairs(spots) do
        h.assertTrue(type(n) == "number" and n >= 1 and n <= count, name .. " has no board " .. tostring(n))
      end
    end
  end)
end)

