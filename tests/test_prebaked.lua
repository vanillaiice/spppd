local h = require("tests.harness")
local Track = require("src.sim.track")
local store = require("src.sim.track_store")
local catalog = require("src.tracks.catalog")
local imageCache = require("src.image_cache")

-- Where two values first differ, or nil when they're the same.
local function diff(a, b, path)
  if type(a) ~= type(b) then return path .. ": " .. type(a) .. " against " .. type(b) end
  if type(a) ~= "table" then
    if a ~= b and not (a ~= a and b ~= b) then return path .. ": " .. tostring(a) .. " against " .. tostring(b) end
    return nil
  end
  for k, v in pairs(a) do
    local d = diff(v, b[k], path .. "." .. tostring(k))
    if d then return d end
  end
  for k in pairs(b) do
    if a[k] == nil then return path .. "." .. tostring(k) .. " is new" end
  end
  return nil
end

h.describe("prebaked", function()
  for _, entry in ipairs(catalog.builtin()) do
    h.it(entry.name .. " comes back from its file exactly as built", function()
      local built = Track.new(entry.def)
      local text = assert(store.serialize(built))
      local back = assert(store.deserialize(text), "loads")
      setmetatable(back, Track)
      h.assertEq(diff(built, back, entry.name), nil)
      h.assertEq(store.serialize(back), text, "and writes the same text again")
    end)
  end

  h.it("scenery kept with a track stands where it would be placed afresh", function()
    local renderer = require("src.render.track_renderer")
    for _, entry in ipairs(catalog.builtin()) do
      local fresh = Track.new(entry.def)
      local placed = renderer.placeScenery(fresh)
      local back = setmetatable(assert(store.deserialize(assert(store.serialize(fresh)))), Track)
      h.assertEq(diff(placed, back.scenery, entry.name), nil)
      h.assertTrue(#placed.items > 0, entry.name .. " has scenery")
      -- And placing it again leaves it as it is.
      h.assertTrue(renderer.placeScenery(back) == back.scenery, entry.name .. " placed once")
    end
  end)

  h.it("a track kept is read back, not built", function()
    local entry = catalog.builtin()[1]
    local first = store.entry(entry)
    local count = 0
    local new = Track.new
    Track.new = function(...) count = count + 1 return new(...) end
    local again = store.entry(entry)
    Track.new = new
    h.assertEq(count, 0, "not built again")
    h.assertEq(again.length, first.length, "the same track")
    h.assertTrue(again.locate ~= nil, "a Track, with its methods")
  end)

  h.it("a track changed by even one node is a different file", function()
    local def = catalog.builtin()[1].def
    local moved = store.serialize(def):gsub("%d", "7", 1)
    h.assertTrue(store.nameOf(def) ~= require("src.sound_cache").key({ moved }), "named apart")
  end)

  h.it("what can't be written back exactly isn't written", function()
    h.assertEq(store.serialize({ f = print }), nil, "a function")
    local shared = {}
    h.assertEq(store.serialize({ a = shared, b = shared }), nil, "one table in two places")
    local text = assert(store.serialize({ 0.1, 1 / 3, -0.0, 1e300, math.huge, true, "a\nb" }))
    local back = store.deserialize(text)
    h.assertEq(back[1], 0.1)
    h.assertEq(back[2], 1 / 3)
    h.assertEq(back[4], 1e300)
    h.assertEq(back[5], math.huge)
    h.assertEq(back[7], "a\nb")
  end)

  h.it("an image kept is the same image read back", function()
    local cache = imageCache.open("test", { "src/image_cache.lua" })
    local data = love.image.newImageData(5, 3)
    data:mapPixel(function(x, y) return x / 4, y / 2, 0.5, (x + y) / 6 end)
    h.assertTrue(cache:save("probe", data), "saved")
    local back = cache:load("probe")
    h.assertEq(back:getString(), data:getString(), "the same pixels")
    h.assertEq(cache:load("missing"), nil, "nothing for what was never kept")
  end)
end)
