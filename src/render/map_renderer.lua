-- Turns a built city map (src/maps/map.lua) into meshes: the same flat toy look
-- as a circuit. Everything is baked once, in chunks of 8 by 8 cells, and only the
-- chunks the camera can see are drawn. The ground, then every building's shadow,
-- then the roofs, each across all the chunks on screen, so a shadow is never cut
-- off where one chunk meets the next.
local config = require("src.config")
local textures = require("src.render.textures")
local environment = require("src.render.environment")
local map = require("src.maps.map")
local track_renderer = require("src.render.track_renderer")
local carLight = require("src.render.car_light")
local props = require("src.render.props")

local mr = {}

local M = config.METER
local pi, cos, sin, floor, max, min = math.pi, math.cos, math.sin, math.floor, math.max, math.min
local INK = track_renderer.INK

local CHUNK = 8                          -- cells a chunk is across
local HALF = map.ROAD_HALF * M           -- half a road's width, px
local EDGE = 0.45 * M                    -- the dark outline down a road's sides
local DASH, GAP = 3 * M, 2 * M           -- the dashes down a road's middle
local PAINT_W = 0.22 * M                 -- half a dash's width
local LAMP_POOL = 34                     -- metres across, a street lamp's light
local LAMP_RANGE = 20                    -- metres from one a car still throws its shadow

local COLORS = {
  outside = { 0.27, 0.5, 0.25 },
  pavement = { 0.66, 0.68, 0.74 },
  kerbline = { 0.56, 0.58, 0.64 },
  asphalt = { 0.30, 0.31, 0.40 },
  paint = { 0.96, 0.96, 0.92 },
  centre = { 0.98, 0.82, 0.2 },
  grassA = { 0.36, 0.74, 0.3 },
  grassB = { 0.32, 0.68, 0.27 },
  slabA = { 0.74, 0.7, 0.64 },
  slabB = { 0.69, 0.65, 0.6 },
  lot = { 0.22, 0.23, 0.29 },
  post = { 0.16, 0.17, 0.21 },
}
local ROOFS = {
  { 0.86, 0.84, 0.78 }, { 0.72, 0.76, 0.86 }, { 0.93, 0.78, 0.62 }, { 0.66, 0.72, 0.62 },
  { 0.84, 0.66, 0.66 }, { 0.62, 0.64, 0.74 }, { 0.95, 0.9, 0.7 },
}
local ROOF_PLANT = { "roof_ac", "roof_fans", "roof_hut", "roof_tank", "roof_glass", "roof_solar", "roof_vents", "roof_ac" }
local BOXES = { { 0.93, 0.2, 0.2 }, { 0.1, 0.5, 0.92 }, { 0.98, 0.72, 0.1 }, { 0.12, 0.72, 0.5 }, { 0.95, 0.95, 0.97 } }

-- Triangles ------------------------------------------------------------------------

local function tri(list, x1, y1, x2, y2, x3, y3, c, a)
  a = a or 1
  list[#list + 1] = { x1, y1, 0, 0, c[1], c[2], c[3], a }
  list[#list + 1] = { x2, y2, 0, 0, c[1], c[2], c[3], a }
  list[#list + 1] = { x3, y3, 0, 0, c[1], c[2], c[3], a }
end

local function rect(list, x, y, w, h, c, a)
  if w <= 0 or h <= 0 then return end
  tri(list, x, y, x + w, y, x + w, y + h, c, a)
  tri(list, x, y, x + w, y + h, x, y + h, c, a)
end

-- A band round (cx, cy) from radius r0 to r1, angle a0 to a1.
local function arc(list, cx, cy, r0, r1, a0, a1, c, steps)
  steps = steps or 12
  for k = 0, steps - 1 do
    local t0, t1 = a0 + (a1 - a0) * k / steps, a0 + (a1 - a0) * (k + 1) / steps
    local c0, s0, c1, s1 = cos(t0), sin(t0), cos(t1), sin(t1)
    local ax, ay, bx, by = cx + c0 * r0, cy + s0 * r0, cx + c0 * r1, cy + s0 * r1
    local dx, dy, ex, ey = cx + c1 * r1, cy + s1 * r1, cx + c1 * r0, cy + s1 * r0
    tri(list, ax, ay, bx, by, dx, dy, c)
    tri(list, ax, ay, dx, dy, ex, ey, c)
  end
end

local function disc(list, cx, cy, r, c, steps)
  steps = steps or 16
  for k = 0, steps - 1 do
    local t0, t1 = 2 * pi * k / steps, 2 * pi * (k + 1) / steps
    tri(list, cx, cy, cx + cos(t0) * r, cy + sin(t0) * r, cx + cos(t1) * r, cy + sin(t1) * r, c)
  end
end

local function mesh(list)
  if #list == 0 then return nil end
  return love.graphics.newMesh(list, "triangles", "static")
end

-- Roads ----------------------------------------------------------------------------

-- Each side's arm runs from the cell's edge in to the middle: { bit, dx, dy }, the
-- way out from the middle to that edge.
local ARMS = { { map.N, 0, -1 }, { map.E, 1, 0 }, { map.S, 0, 1 }, { map.W, -1, 0 } }

-- The road's surface out from the middle (mx, my) to the cell's edge, in reach px,
-- widened by grow on each side.
local function arm(list, mx, my, dx, dy, from, to, grow, c)
  local w = HALF + grow
  if dx ~= 0 then
    local x0, x1 = mx + dx * from, mx + dx * to
    rect(list, min(x0, x1), my - w, math.abs(x1 - x0), w * 2, c)
  else
    local y0, y1 = my + dy * from, my + dy * to
    rect(list, mx - w, min(y0, y1), w * 2, math.abs(y1 - y0), c)
  end
end

-- Dashes down an arm, from..to px out from the middle. Half a cell is four
-- beats of dash and gap, so the dashes run on unbroken from one cell to the next.
local function dashes(list, mx, my, dx, dy, from, to)
  local b = to - GAP / 2
  while b - DASH >= from - 0.01 do
    local a = b - DASH
    if dx ~= 0 then
      local x0, x1 = mx + dx * a, mx + dx * b
      rect(list, min(x0, x1), my - PAINT_W, DASH, PAINT_W * 2, COLORS.centre)
    else
      local y0, y1 = my + dy * a, my + dy * b
      rect(list, mx - PAINT_W, min(y0, y1), PAINT_W * 2, DASH, COLORS.centre)
    end
    b = b - DASH - GAP
  end
end

-- The corner a bend turns round, and the angles it sweeps, for each pair of arms.
local BENDS = {
  [map.N + map.E] = { 1, 0, pi / 2, pi },
  [map.E + map.S] = { 1, 1, pi, 3 * pi / 2 },
  [map.S + map.W] = { 0, 1, 3 * pi / 2, 2 * pi },
  [map.W + map.N] = { 0, 0, 0, pi / 2 },
}

-- A road cell into the ink, asphalt and paint layers.
local function roadCell(layers, road, cell)
  local ox, oy = road.cx * cell, road.cy * cell
  local mx, my = ox + cell / 2, oy + cell / 2
  local half = cell / 2
  local mask, shape = road.mask, road.shape
  local ink, tar, paint = layers.ink, layers.tar, layers.paint

  if shape == "corner" then
    local b = BENDS[mask]
    local px, py = ox + b[1] * cell, oy + b[2] * cell
    arc(ink, px, py, half - HALF - EDGE, half + HALF + EDGE, b[3], b[4], INK, 14)
    arc(tar, px, py, half - HALF, half + HALF, b[3], b[4], COLORS.asphalt, 14)
    -- Dashes round the middle of the bend: every other step of eight.
    for k = 0, 7, 2 do
      local t0 = b[3] + (b[4] - b[3]) * (k + 0.5) / 8
      local t1 = b[3] + (b[4] - b[3]) * (k + 1.5) / 8
      arc(paint, px, py, half - PAINT_W, half + PAINT_W, t0, t1, COLORS.centre, 2)
    end
    return
  end

  if shape == "straight" then
    local dx, dy = mask == 10 and 1 or 0, mask == 5 and 1 or 0
    arm(ink, mx, my, dx, dy, -half, half, EDGE, INK)
    arm(tar, mx, my, dx, dy, -half, half, 0, COLORS.asphalt)
    dashes(paint, mx, my, dx, dy, 0, half)
    dashes(paint, mx, my, -dx, -dy, 0, half)
    return
  end

  -- Dead ends, junctions and a lone cell: arms out from a middle.
  local core = HALF
  if shape == "deadend" or shape == "none" then
    disc(ink, mx, my, HALF + EDGE, INK, 20)
    disc(tar, mx, my, HALF, COLORS.asphalt, 20)
  else
    rect(ink, mx - HALF - EDGE, my - HALF - EDGE, (HALF + EDGE) * 2, (HALF + EDGE) * 2, INK)
    rect(tar, mx - HALF, my - HALF, HALF * 2, HALF * 2, COLORS.asphalt)
  end
  for _, a in ipairs(ARMS) do
    if map.hasBit(mask, a[1]) then
      arm(ink, mx, my, a[2], a[3], 0, half, EDGE, INK)
      arm(tar, mx, my, a[2], a[3], 0, half, 0, COLORS.asphalt)
      if shape == "deadend" then
        dashes(paint, mx, my, a[2], a[3], 0, half)
      else
        dashes(paint, mx, my, a[2], a[3], core + 2 * M, half)
        -- A stop line across the lane coming in, at the edge of the crossing.
        local dx, dy, line = a[2], a[3], 0.7 * M
        if dx == 0 then
          local y = dy < 0 and my - core - line or my + core
          local x = dy < 0 and mx - HALF or mx
          rect(paint, x + 0.6 * M, y, HALF - 1.2 * M, line, COLORS.paint)
        else
          local x = dx > 0 and mx + core or mx - core - line
          local y = dx > 0 and my - HALF or my
          rect(paint, x, y + 0.6 * M, line, HALF - 1.2 * M, COLORS.paint)
        end
      end
    end
  end
end

-- The ground of one cell that isn't road: grass mown in stripes, or paving slabs.
local function groundCell(list, kind, cx, cy, cell)
  local ox, oy = cx * cell, cy * cell
  if kind == map.ROAD then
    rect(list, ox, oy, cell, cell, COLORS.pavement)
  elseif kind == map.PARK then
    local n = 5
    for k = 0, n - 1 do
      rect(list, ox, oy + k * cell / n, cell, cell / n, k % 2 == 0 and COLORS.grassA or COLORS.grassB)
    end
  elseif kind == map.PLAZA then
    local n = 5
    local s = cell / n
    for i = 0, n - 1 do
      for j = 0, n - 1 do
        rect(list, ox + i * s, oy + j * s, s, s, (i + j) % 2 == 0 and COLORS.slabA or COLORS.slabB)
      end
    end
  end
end

-- A building cell: lots of different heights, each a roof with an edge, a
-- parapet and a box or two on top. The shadow goes the sun's way, longer for a
-- taller building.
local function buildingCell(shadows, roofs, def, cx, cy, cell, env, list)
  local ox, oy = cx * cell, cy * cell
  local split = floor(map.hash(cx, cy, 7) * 4)    -- 0 whole, 1 across, 2 down, 3 quarters
  local lots = {}
  local g = 1.1 * M
  if split == 0 then
    lots[1] = { ox + g, oy + g, cell - 2 * g, cell - 2 * g }
  elseif split == 1 then
    local h = cell / 2
    lots[1] = { ox + g, oy + g, cell - 2 * g, h - 1.5 * g }
    lots[2] = { ox + g, oy + h + g / 2, cell - 2 * g, h - 1.5 * g }
  elseif split == 2 then
    local w = cell / 2
    lots[1] = { ox + g, oy + g, w - 1.5 * g, cell - 2 * g }
    lots[2] = { ox + w + g / 2, oy + g, w - 1.5 * g, cell - 2 * g }
  else
    local s = cell / 2
    for i = 0, 1 do
      for j = 0, 1 do
        lots[#lots + 1] = { ox + i * s + (i == 0 and g or g / 2), oy + j * s + (j == 0 and g or g / 2), s - 1.5 * g, s - 1.5 * g }
      end
    end
  end
  local sun = env.sun
  for k, l in ipairs(lots) do
    local height = 1 + floor(map.hash(cx * 4 + k, cy, 3) * 5)
    local reach = env.shadowLength * height * 1.4
    rect(shadows, l[1] + sun[1] * reach, l[2] + sun[2] * reach, l[3], l[4], { 0, 0, 0 }, env.shadowAlpha)
    local colour = ROOFS[floor(map.hash(cx, cy * 4 + k, 5) * #ROOFS) + 1]
    rect(roofs, l[1] - 2, l[2] - 2, l[3] + 4, l[4] + 4, INK)
    rect(roofs, l[1], l[2], l[3], l[4], { colour[1] * 0.86, colour[2] * 0.86, colour[3] * 0.86 })
    local p = 0.7 * M
    rect(roofs, l[1] + p, l[2] + p, l[3] - 2 * p, l[4] - 2 * p, colour)
    -- The parapet's own shadow along the two sides nearer the sun.
    rect(roofs, l[1] + p, l[2] + p, l[3] - 2 * p, 0.45 * M, { 0, 0, 0 }, 0.16)
    rect(roofs, l[1] + p, l[2] + p + 0.45 * M, 0.45 * M, l[4] - 2 * p - 0.45 * M, { 0, 0, 0 }, 0.16)
    -- Plant on the roof: something in two of its bays out of three, 8 m or so across.
    local plant = list.has("roof_hut")
    if plant then
      local across, down = max(1, floor(l[3] / (8.5 * M))), max(1, floor(l[4] / (8.5 * M)))
      local bw, bh = (l[3] - 2 * p) / across, (l[4] - 2 * p) / down
      for i = 0, across - 1 do
        for j = 0, down - 1 do
          local seed = cx * 5 + i + k * 17
          if map.hash(seed, cy * 5 + j, 21) < 0.65 then
            local name = ROOF_PLANT[floor(map.hash(cy * 5 + j, seed, 23) * #ROOF_PLANT) + 1]
            local dx, dy = map.hash(seed, cy + j, 25) - 0.5, map.hash(seed, cy + j, 27) - 0.5
            list.add(name, l[1] + p + (i + 0.5) * bw + dx * 1.2 * M, l[2] + p + (j + 0.5) * bh + dy * 2 * M)
          end
        end
      end
    end
    local boxes = plant and 0 or 1 + floor(map.hash(cx, cy, k * 11) * 2)
    for b = 1, boxes do
      local bw, bh = (2 + map.hash(k, b, cx) * 3) * M, (2 + map.hash(cy, b, k) * 2) * M
      local bx = l[1] + 2 * p + map.hash(cx + b, cy, k) * max(0, l[3] - 4 * p - bw)
      local by = l[2] + 2 * p + map.hash(cy + b, cx, k) * max(0, l[4] - 4 * p - bh)
      rect(roofs, bx + 0.5 * M, by + 0.5 * M, bw, bh, { 0, 0, 0 }, 0.18)
      rect(roofs, bx, by, bw, bh, { colour[1] * 0.75, colour[2] * 0.75, colour[3] * 0.78 })
    end
  end
end

-- The props that stand still: tyre stacks are drawn as the lot's are; the
-- containers bake into one mesh.
local function containerMesh(blocks, env)
  local list = {}
  local sx, sy = env.sun[1] * env.shadowLength * 3, env.sun[2] * env.shadowLength * 3
  local edge = 1.5
  for n, b in ipairs(blocks) do
    rect(list, b.x + sx, b.y + sy, b.w, b.h, { 0, 0, 0 }, env.shadowAlpha)
    rect(list, b.x - edge, b.y - edge, b.w + edge * 2, b.h + edge * 2, INK)
    local cw, ch = b.w / b.cols, b.h / b.rows
    for c = 0, b.cols - 1 do
      for r = 0, b.rows - 1 do
        rect(list, b.x + c * cw + edge, b.y + r * ch + edge, cw - edge * 2, ch - edge * 2, BOXES[(n * 3 + c + r) % #BOXES + 1])
      end
    end
  end
  return mesh(list)
end

-- The fence round the map's edge: red and white blocks, on an ink line.
local function fenceMesh(bounds)
  local list = {}
  local t = 0.9 * M
  local block = 4 * M
  local function run(x0, y0, x1, y1)
    local len = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
    local dx, dy = (x1 - x0) / len, (y1 - y0) / len
    local n = math.ceil(len / block)
    for k = 0, n - 1 do
      local a, b = k * len / n, (k + 1) * len / n
      local c = k % 2 == 0 and { 0.98, 0.98, 0.96 } or { 0.93, 0.13, 0.18 }
      local ax, ay, bx, by = x0 + dx * a, y0 + dy * a, x0 + dx * b, y0 + dy * b
      local nx, ny = -dy * t / 2, dx * t / 2
      tri(list, ax - nx * 1.6, ay - ny * 1.6, bx - nx * 1.6, by - ny * 1.6, bx + nx * 1.6, by + ny * 1.6, INK)
      tri(list, ax - nx * 1.6, ay - ny * 1.6, bx + nx * 1.6, by + ny * 1.6, ax + nx * 1.6, ay + ny * 1.6, INK)
      tri(list, ax - nx, ay - ny, bx - nx, by - ny, bx + nx, by + ny, c)
      tri(list, ax - nx, ay - ny, bx + nx, by + ny, ax + nx, ay + ny, c)
    end
  end
  local b = bounds
  run(b.minX, b.minY, b.maxX, b.minY)
  run(b.maxX, b.minY, b.maxX, b.maxY)
  run(b.maxX, b.maxY, b.minX, b.maxY)
  run(b.minX, b.maxY, b.minX, b.minY)
  return mesh(list)
end

-- Loading -------------------------------------------------------------------------

local water = require("src.render.water")

-- The pictures a map needs: what its water is dressed with, if it has any.
local function propNames(built)
  local names, seen = { "container", "tyres", "cone" }, {}
  for _, name in ipairs(ROOF_PLANT) do
    if not seen[name] then names[#names + 1] = name end
    seen[name] = true
  end
  for cy = 0, built.def.h - 1 do
    for cx = 0, built.def.w - 1 do
      local kind = map.WATER[map.at(built.def, cx, cy)]
      if kind and not seen[kind] then
        seen[kind] = true
        for _, name in ipairs(water.PROPS[kind]) do
          if not seen[name] and name ~= "container" then names[#names + 1] = name end
          seen[name] = true
        end
      end
    end
  end
  return names
end

local function buildChunks(built, env, atlas)
  local def, cell = built.def, built.cell
  local chunks = {}
  local cw, ch = math.ceil(def.w / CHUNK), math.ceil(def.h / CHUNK)
  local roadsAt = {}
  for _, road in ipairs(built.roads) do roadsAt[road.cy * def.w + road.cx] = road end
  for ky = 0, ch - 1 do
    for kx = 0, cw - 1 do
      local hasWater = false
      local ground, layers, shadows, roofs = {}, { ink = {}, tar = {}, paint = {} }, {}, {}
      local list = props.list(atlas, env)
      for cy = ky * CHUNK, min(def.h, (ky + 1) * CHUNK) - 1 do
        for cx = kx * CHUNK, min(def.w, (kx + 1) * CHUNK) - 1 do
          local kind = map.at(def, cx, cy)
          groundCell(ground, kind, cx, cy, cell)
          if kind == map.ROAD then
            roadCell(layers, roadsAt[cy * def.w + cx], cell)
          elseif map.WATER[kind] then
            hasWater = true
            water.cell(ground, map, def, cx, cy, map.WATER[kind], list)
          elseif kind == map.BUILDING then
            rect(ground, cx * cell, cy * cell, cell, cell, COLORS.lot)
            buildingCell(shadows, roofs, def, cx, cy, cell, env, list)
          end
        end
      end
      -- Lamp posts stand on the pavement.
      for _, l in ipairs(built.lamps) do
        if floor(l.x / cell / CHUNK) == kx and floor(l.y / cell / CHUNK) == ky then
          disc(layers.paint, l.x, l.y, 0.5 * M, COLORS.post, 8)
        end
      end
      for _, v in ipairs(layers.ink) do ground[#ground + 1] = v end
      for _, v in ipairs(layers.tar) do ground[#ground + 1] = v end
      for _, v in ipairs(layers.paint) do ground[#ground + 1] = v end
      chunks[#chunks + 1] = {
        x0 = kx * CHUNK * cell, y0 = ky * CHUNK * cell,
        x1 = (kx + 1) * CHUNK * cell, y1 = (ky + 1) * CHUNK * cell,
        hasWater = hasWater, ground = mesh(ground), shadows = mesh(shadows), roofs = mesh(roofs), props = list.mesh(),
      }
    end
  end
  return chunks
end

local function treeBatches(trees)
  local batches = {}
  for i, t in ipairs(trees) do
    local image = textures.tree[i % 3 + 1]
    batches[image] = batches[image] or love.graphics.newSpriteBatch(image, #trees, "static")
    local w, h = image:getDimensions()
    local scale = 9 * M * (t.s or 1) / w
    batches[image]:add(t.x, t.y, 0, scale, scale, w / 2, h / 2)
  end
  return batches
end

-- What's on screen, in world px, padded so a shadow or a tree reaching in shows.
local function viewBox(pad)
  local sw, sh = track_renderer.viewSize()
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in ipairs({ { 0, 0 }, { sw, 0 }, { sw, sh }, { 0, sh } }) do
    local x, y = love.graphics.inverseTransformPoint(p[1], p[2])
    x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
  end
  return x0 - pad, y0 - pad, x1 + pad, y1 + pad
end

function mr.load(built, timeName)
  textures.load()
  local self = {}
  self.map = built
  self.theme = { dust = { 0.8, 0.82, 0.86 } }
  self.env = environment.time(timeName)
  self.atlas = props.atlas(propNames(built))
  self.chunks = buildChunks(built, self.env, self.atlas)
  self.fence = fenceMesh(built.bounds)
  self.props = track_renderer.standing(self.atlas, built.props, self.env, BOXES)
  if not self.props then self.containers = containerMesh(built.props.blocks, self.env) end
  self.trees = treeBatches(built.trees)
  self.layout = built.props
  if self.env.lights and not self.env.sunHeight then
    self.lamplight = carLight.lamps(built.lamps, LAMP_RANGE * M)
  end
  local b, far = built.bounds, 4000 * M
  local o = COLORS.outside
  self.outside = love.graphics.newMesh({
    { b.minX - far, b.minY - far, 0, 0, o[1], o[2], o[3], 1 },
    { b.maxX + far, b.minY - far, 0, 0, o[1], o[2], o[3], 1 },
    { b.maxX + far, b.maxY + far, 0, 0, o[1], o[2], o[3], 1 },
    { b.minX - far, b.maxY + far, 0, 0, o[1], o[2], o[3], 1 },
  }, "fan", "static")

  local pad = 30 * M
  local function visible(fn)
    local x0, y0, x1, y1 = viewBox(pad)
    for _, c in ipairs(self.chunks) do
      if c.x1 > x0 and c.x0 < x1 and c.y1 > y0 and c.y0 < y1 then fn(c) end
    end
  end

  function self:drawGround()
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.outside)
    visible(function(c)
      if c.hasWater then water.begin() end
      if c.ground then love.graphics.draw(c.ground) end
      if c.hasWater then love.graphics.setShader() end
    end)
    visible(function(c) if c.shadows then love.graphics.draw(c.shadows) end end)
    visible(function(c) if c.roofs then love.graphics.draw(c.roofs) end end)
    visible(function(c) if c.props then love.graphics.draw(c.props) end end)
    if self.fence then love.graphics.draw(self.fence) end
    if self.props then love.graphics.draw(self.props)
    else
      if self.containers then love.graphics.draw(self.containers) end
      track_renderer.drawPillars(self.layout, self.env)
    end
  end

  self.drawCones = track_renderer.drawCones

  -- Trees spread over the cars that pass under them.
  function self:drawOverhead()
    love.graphics.setColor(1, 1, 1)
    for _, batch in pairs(self.trees) do love.graphics.draw(batch) end
  end

  -- A street lamp's head glows at night.
  function self:drawGlow()
    if not self.env.lights then return end
    self.heads = self.heads or (function()
      local blob = textures.blob
      local batch = love.graphics.newSpriteBatch(blob, max(1, #built.lamps), "static")
      local scale = 3 * M / blob:getWidth()
      batch:setColor(1, 0.86, 0.6, 1)
      for _, l in ipairs(built.lamps) do batch:add(l.x, l.y, 0, scale, scale, 32, 32) end
      return batch
    end)()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.heads)
  end

  -- Pools of light under the street lamps, baked on the first night frame.
  function self:drawLights()
    if not self.pools then
      local blob = textures.blob
      local batch = love.graphics.newSpriteBatch(blob, max(1, #built.lamps), "static")
      local scale = LAMP_POOL * M / blob:getWidth()
      local dim = self.env.floodlit and 1 or 0.75
      batch:setColor(0.7 * dim, 0.64 * dim, 0.5 * dim, 1)
      for _, l in ipairs(built.lamps) do batch:add(l.x, l.y, 0, scale, scale, 32, 32) end
      self.pools = batch
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.pools)
  end

  return self
end

return mr
