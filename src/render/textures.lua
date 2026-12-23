-- Procedural textures: nothing here needs an asset file, but one in assets/ takes a
-- texture's place (src/assets.lua). They're made once and kept as PNGs
-- (src/image_cache.lua), which the builds ship already made.
local textures = {}
local compat = require("src.compat")
local imageCache = require("src.image_cache")
local assets = require("src.assets")

-- WebGL 1 (the browser build) can't mipmap a texture whose sides aren't powers of
-- two. Such a texture goes without there.
function textures.canMipmap(w, h)
  local function pot(n) return n >= 1 and 2 ^ math.floor(math.log(n) / math.log(2) + 0.5) == n end
  return compat.fullnpot() or (pot(w) and pot(h))
end

local function mipmapped(data)
  local mipmaps = textures.canMipmap(data:getDimensions())
  local image = love.graphics.newImage(data, { mipmaps = mipmaps })
  if mipmaps then image:setMipmapFilter("linear") end
  return image
end

local function soft(size, falloff)
  local data = love.image.newImageData(size, size)
  local c = (size - 1) / 2
  data:mapPixel(function(x, y)
    local d = math.sqrt((x - c) ^ 2 + (y - c) ^ 2) / c
    local a = math.max(0, 1 - d)
    a = a ^ falloff
    return 1, 1, 1, a
  end)
  return data
end

-- A hot leading edge and a tapering wake, aligned by the particle system.
local function spark()
  local data = love.image.newImageData(32, 8)
  data:mapPixel(function(x, y)
    local t = x / 31
    local edge = math.max(0, 1 - math.abs(y - 3.5) / (1 + 3*t))
    return 1, .6 + .4*t, .35 + .65*t, edge * math.min(t*1.4, (1-t)*6)
  end)
  return data
end

-- Periodic value noise so it tiles across the whole circuit.
local function tilingNoise(size, baseCells, octaves)
  local data = love.image.newImageData(size, size)
  local lattices = {}
  for o = 1, octaves do
    local cells = baseCells * 2 ^ (o - 1)
    local grid = {}
    for i = 0, cells * cells - 1 do grid[i] = love.math.random() end
    lattices[o] = { cells = cells, grid = grid }
  end
  local function sample(l, x, y)
    local cells = l.cells
    local fx, fy = x * cells, y * cells
    local x0, y0 = math.floor(fx), math.floor(fy)
    local tx, ty = fx - x0, fy - y0
    tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
    local function g(ix, iy) return l.grid[(ix % cells) + (iy % cells) * cells] end
    local a = g(x0, y0) + (g(x0 + 1, y0) - g(x0, y0)) * tx
    local b = g(x0, y0 + 1) + (g(x0 + 1, y0 + 1) - g(x0, y0 + 1)) * tx
    return a + (b - a) * ty
  end
  data:mapPixel(function(x, y)
    local u, v = x / size, y / size
    local total, amp, norm = 0, 1, 0
    for o = 1, octaves do
      total = total + sample(lattices[o], u, v) * amp
      norm = norm + amp
      amp = amp * 0.55
    end
    local n = total / norm
    -- R: broad fbm, G: fine grain, B: blotches
    local grain = love.math.random()
    local blotch = sample(lattices[math.min(2, octaves)], u, v)
    return n, grain, blotch, 1
  end)
  return data
end

-- A cartoon tree top: round lobes, three flat tones and a dark outline.
local function canopy(size, green, ink)
  local data = love.image.newImageData(size, size)
  local c = (size - 1) / 2
  local lobes = {}
  for i = 1, 7 do
    local a = i / 7 * math.pi * 2 + love.math.random() * 0.4
    local r = c * (0.46 + love.math.random() * 0.12)
    lobes[i] = { x = c + math.cos(a) * r, y = c + math.sin(a) * r, r = c * (0.36 + love.math.random() * 0.08) }
  end
  lobes[#lobes + 1] = { x = c, y = c, r = c * 0.66 }
  data:mapPixel(function(x, y)
    local h = 0
    for _, l in ipairs(lobes) do
      local d = math.sqrt((x - l.x) ^ 2 + (y - l.y) ^ 2) / l.r
      if d < 1 then h = math.max(h, 1 - d) end
    end
    if h <= 0 then return 0, 0, 0, 0 end
    if h < 0.1 then
      if ink then return ink[1], ink[2], ink[3], 1 end
      return 0.08, 0.2, 0.14, 1
    end
    local sun = ((c - x) + (c - y)) / (2 * c) -- light from the top left
    local light = h + sun * 0.7
    local tone = light > 0.62 and 1.3 or (light > 0.2 and 1 or 0.72)
    return green[1] * tone, green[2] * tone, green[3] * tone, 1
  end)
  return data
end

local function palm(size)
  local canvas = love.graphics.newCanvas(size, size)
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setBlendMode("alpha")
  local c = size / 2
  local function frond(a, len, width)
    for s = 0, 10 do
      local t = s / 10
      local r = len * t
      local w = c * width * math.sin(t * math.pi * 0.9 + 0.1) + 0.6
      love.graphics.circle("fill", c + math.cos(a + t * 0.3) * r, c + math.sin(a + t * 0.3) * r, w)
    end
  end
  for i = 1, 8 do
    local a = i / 8 * math.pi * 2
    love.graphics.setColor(0.04, 0.3, 0.2)
    frond(a, c * 0.96, 0.2)
  end
  for i = 1, 8 do
    local a = i / 8 * math.pi * 2
    love.graphics.setColor(i % 2 == 0 and { 0.1, 0.72, 0.36 } or { 0.2, 0.84, 0.36 })
    frond(a, c * 0.9, 0.15)
  end
  love.graphics.setColor(0.72, 0.42, 0.16)
  love.graphics.circle("fill", c, c, c * 0.11)
  love.graphics.setCanvas()
  love.graphics.setColor(1, 1, 1)
  local data = compat.readback(canvas)
  canvas:release()
  return data
end

-- Dots of a second colour over a bush: flowers on an oleander, gorse in bloom.
local function blossom(data, color, count, radius)
  local w, h = data:getDimensions()
  for _ = 1, count do
    local cx, cy = love.math.random(0, w - 1), love.math.random(0, h - 1)
    local r = radius * (0.7 + love.math.random() * 0.6)
    local _, _, _, a = data:getPixel(cx, cy)
    if a > 0 then
      for y = math.max(0, math.floor(cy - r)), math.min(h - 1, math.ceil(cy + r)) do
        for x = math.max(0, math.floor(cx - r)), math.min(w - 1, math.ceil(cx + r)) do
          local _, _, _, under = data:getPixel(x, y)
          local pr, pg = data:getPixel(x, y)
          -- Not over the outline, so the bush keeps its edge.
          if under > 0 and (x - cx) ^ 2 + (y - cy) ^ 2 <= r * r and pr + pg > 0.3 then
            data:setPixel(x, y, color[1], color[2], color[3], 1)
          end
        end
      end
    end
  end
  return data
end

-- A spruce seen from above: a star of drooping branches in rings, darkest at the
-- tips and lighter up to the leader at the middle.
local function conifer(size)
  local canvas = love.graphics.newCanvas(size, size)
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setBlendMode("alpha")
  local c = size / 2
  local rings = {
    { r = 0.98, n = 11, color = { 0.03, 0.17, 0.12 } },
    { r = 0.9, n = 11, color = { 0.06, 0.32, 0.2 } },
    { r = 0.66, n = 9, color = { 0.1, 0.42, 0.24 } },
    { r = 0.42, n = 7, color = { 0.16, 0.52, 0.28 } },
    { r = 0.2, n = 5, color = { 0.24, 0.6, 0.3 } },
  }
  for k, ring in ipairs(rings) do
    local twist = k * 0.37 + love.math.random() * 0.3
    local points = {}
    for i = 0, ring.n * 2 - 1 do
      local a = i / (ring.n * 2) * math.pi * 2 + twist
      local r = c * ring.r * (i % 2 == 0 and 1 or 0.55) * (i % 2 == 0 and (0.88 + love.math.random() * 0.12) or 1)
      points[#points + 1] = c + math.cos(a) * r
      points[#points + 1] = c + math.sin(a) * r
    end
    love.graphics.setColor(ring.color)
    for _, tri in ipairs(love.math.triangulate(points)) do love.graphics.polygon("fill", tri) end
  end
  love.graphics.setCanvas()
  love.graphics.setColor(1, 1, 1)
  local data = compat.readback(canvas)
  canvas:release()
  return data
end

-- Headlight pool: bright near the car, spreading and fading with distance.
local function beam(w, h)
  local data = love.image.newImageData(w, h)
  local cy = (h - 1) / 2
  data:mapPixel(function(x, y)
    local t = x / (w - 1)
    local spread = (y - cy) / cy
    local cone = 1 - math.min(1, math.abs(spread) / (0.1 + t * 0.9))
    local a = (cone ^ 1.4) * (1 - t) ^ 1.3 * math.min(1, t * 9 + 0.2)
    return 1, 1, 1, a
  end)
  return data
end

local function plain(data)
  return love.graphics.newImage(data)
end

local function tiled(data)
  local image = mipmapped(data)
  image:setWrap("repeat", "repeat")
  image:setFilter("linear", "linear")
  return image
end

local function smooth(data)
  local image = mipmapped(data)
  image:setFilter("linear", "linear")
  return image
end

-- In the order they've always been made, from one random seed, so the noise and
-- the trees come out the same every time: all made, or all from the cache.
local LIST = {
  { "blob", plain, function() return soft(64, 2.0) end },
  { "smoke", plain, function() return soft(64, 1.1) end },
  { "spark", plain, spark },
  { "noise", tiled, function() return tilingNoise(256, 8, 4) end },
  { "tree1", smooth, function() return canopy(128, { 0.1, 0.58, 0.3 }) end },
  { "tree2", smooth, function() return canopy(128, { 0.08, 0.5, 0.36 }) end },
  { "tree3", smooth, function() return canopy(128, { 0.26, 0.62, 0.2 }) end },
  { "shrub", smooth, function() return canopy(96, { 0.5, 0.68, 0.2 }) end },
  { "palm", smooth, function() return palm(128) end },
  { "beam", plain, function() return beam(256, 128) end },
  -- Added later, so the ones above still come out as they always have.
  { "pine", smooth, function() return canopy(128, { 0.32, 0.56, 0.24 }) end },
  { "cypress", smooth, function() return canopy(64, { 0.06, 0.36, 0.26 }) end },
  { "oleander", smooth, function() return blossom(canopy(96, { 0.18, 0.5, 0.3 }), { 0.98, 0.45, 0.62 }, 22, 4) end },
  { "heather", smooth, function() return canopy(96, { 0.6, 0.34, 0.62 }, { 0.22, 0.1, 0.24 }) end },
  { "gorse", smooth, function() return blossom(canopy(96, { 0.3, 0.5, 0.18 }), { 1, 0.84, 0.16 }, 26, 4) end },
  { "rock", smooth, function() return canopy(96, { 0.62, 0.62, 0.64 }, { 0.2, 0.2, 0.23 }) end },
  { "conifer", smooth, function() return conifer(128) end },
}

-- Every texture's ImageData, by name, from the cache when it holds them all.
function textures.datas()
  local store = imageCache.open("textures", { "src/render/textures.lua" })
  local datas = {}
  for _, t in ipairs(LIST) do
    datas[t[1]] = store:load(t[1])
    if not datas[t[1]] then
      datas = nil
      break
    end
  end
  if not datas then
    datas = {}
    love.math.setRandomSeed(1234)
    for _, t in ipairs(LIST) do
      datas[t[1]] = t[3]()
      store:save(t[1], datas[t[1]])
    end
  end
  love.math.setRandomSeed(os.time())
  return datas
end

function textures.load()
  if textures.loaded then return end
  textures.loaded = true
  local datas = textures.datas()
  local images = {}
  for _, t in ipairs(LIST) do images[t[1]] = t[2](assets.texture(t[1]) or datas[t[1]]) end
  textures.blob, textures.smoke, textures.spark = images.blob, images.smoke, images.spark
  textures.noise = images.noise
  textures.tree = { images.tree1, images.tree2, images.tree3 }
  textures.shrub, textures.palm, textures.beam = images.shrub, images.palm, images.beam
  for _, name in ipairs({ "pine", "cypress", "oleander", "heather", "gorse", "rock", "conifer" }) do
    textures[name] = images[name]
  end
end

return textures
