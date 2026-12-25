-- Shared static shoreline geometry. Coordinates are metres along the bank and
-- metres into the water. A circuit curves that frame, a map cell rotates it.
local unpack = table.unpack or unpack
local M = require("src.config").METER
local settings = require("src.settings")
local art = require("src.render.waterfront")
local props = require("src.render.props")
local water = {}
-- The pictures each kind of shore is dressed with (src/render/props.lua).
local TREES = { "tree1", "tree2", "tree3" }
water.PROPS = {
  lake = { "tent_red", "tent_blue", "lodge", "hut", "table", "jetty", "lilies", "buoy", unpack(TREES) },
  quay = { "container", "crane", "shed", "tank", "bollard" },
  coast = { "villa", "fountain", "searock", "lounger", "parasol_red", "parasol_orange", "parasol_blue", "parasol_pink", unpack(TREES) },
}
local styles = {
  lake = { base = 0x218f9e, glint = 0x70d7c6 },
  quay = { base = 0x244e6b, glint = 0x518598 },
  coast = { base = 0x0b94c3, glint = 0x81e5df },
}

local function noProp() return false end

local function painter(vertices, point, list)
  local u, v = 0, 0
  local function vertex(x, y, color)
    local a, b = point(x, y)
    vertices[#vertices + 1] = { a, b, u, v, math.floor(color / 65536) / 255,
      math.floor(color / 256) % 256 / 255, color % 256 / 255, 1 }
  end
  local function strip(x, endX, y, endY, depth, color)
    vertex(x, y, color)
    vertex(endX, endY, color)
    vertex(endX, endY + depth, color)
    vertex(x, y, color)
    vertex(endX, endY + depth, color)
    vertex(x, y + depth, color)
  end
  local function rect(x, y, w, h, color)
    strip(x, x + w, y, y, h, color)
  end
  local function disc(x, y, r, color)
    for i = 0, 7 do
      local a, b = i * math.pi / 4, (i + 1) * math.pi / 4
      vertex(x, y, color)
      vertex(x + math.cos(a) * r, y + math.sin(a) * r, color)
      vertex(x + math.cos(b) * r, y + math.sin(b) * r, color)
    end
  end
  local function tri(x, y, a, b, c, d, color)
    vertex(x, y, color)
    vertex(a, b, color)
    vertex(c, d, color)
  end
  -- Static vertices have zero UV. A wave carries its world-space motion
  -- vector there so even the foam follows the orientation of its bank.
  local function ripple(x, y, w, h, color, drift)
    local ax, ay = point(x, y)
    local bx, by = point(x, y + drift)
    u, v = bx - ax, by - ay
    rect(x, y, w, h, color)
    u, v = 0, 0
  end
  local prop, has = noProp, noProp
  if list then
    prop = function(...) return list.along(point, ...) end
    has = list.has
  end
  return { rect = rect, strip = strip, disc = disc, tri = tri, ripple = ripple, prop = prop, has = has }
end

local function surface(vertices, point, style, size, seed, step)
  local p = painter(vertices, point)
  local rect = p.rect
  for x = 0, size - 1, step do
    if step == size then
      rect(x, 0, step, size, style.base)
    else
      rect(x, 0, step, 8, style.base)
      rect(x, 8, step, size - 8, style.base)
    end
  end
  local rng = love.math.newRandomGenerator(seed + 713)
  for _ = 1, 48 do
    local x, y = rng:random() * (size - 3), 1 + rng:random() * (size - 2)
    local w = 0.6 + rng:random() * 2
    p.ripple(x, y, w, 0.14, style.glint, 0.5)
    if w > 2 then p.ripple(x + 0.6, y + 0.37, w * 0.55, 0.1, style.glint, 0.5) end
  end
end

local function bank(vertices, point, kind, size, jetty, zone, n, list)
  local p = painter(vertices, point, list)
  local rect, strip, disc = p.rect, p.strip, p.disc
  n = n or 0
  if kind == "lake" then
    local function wave(x) return 1 + 0.7 * math.sin(x * math.pi * 2 / size) + 0.3 * math.sin(x * math.pi / 5) end
    for x = 0, size - 1 do
      local a, b = wave(x), wave(x + 1)
      strip(x, x + 1, 0, 0, 2, 0x659834)
      strip(x, x + 1, a, b, 0.7, 0xd3c576)
      strip(x, x + 1, a + 0.7, b + 0.7, 1.3, 0x70d7b6)
      strip(x, x + 1, a + 2, b + 2, 2.5, 0x32b6ac)
    end
    for x = 3, size - 3, 7 do
      for k = 0, 2 do
        local a, b = x + k * 0.63, wave(x) + (k % 3) * 0.45
        disc(a, b, 0.45, 0x346337)
        disc(a + 0.1, b + 0.1, 0.34, k % 2 == 0 and 0x8cbc34 or 0x56a53c)
      end
    end
    for x = 1, size - 4, 5 do
      p.ripple(x, wave(x) + 2.6, 2.3, 0.16, 0xa3f8d8, 0.48)
    end
    art.lake(p, n, zone)
    if jetty and not p.prop("jetty", size / 2 + 1.8, 6.2) then
      local mid = size / 2
      rect(mid - 1.8, 2, 3.3, 11, 0x195664)
      rect(mid - 1.5, 0, 3, 12, 0x613b2d)
      for n = 0, 23 do rect(mid - 1.38, n * 0.5, 2.76, 0.44, n % 2 == 0 and 0xd69253 or 0xe6a565) end
      for y = 1, 11, 5 do
        for _, x in ipairs({ mid - 1.45, mid + 1.45 }) do
          disc(x, y, 0.41, 0x513329)
          disc(x, y, 0.26, 0xf8c57f)
        end
      end
    end
  elseif kind == "quay" then
    for x = 0, size - 1 do
      rect(x, 0, 1, 1, x % 2 == 0 and 0xffc434 or 0x293041)
      rect(x, 1, 1, 1, 0x253747)
      rect(x, 2, 1, 3, 0x316980)
    end
    for x = 4, size - 3, 8 do
      if not p.prop("bollard", x, 2, { upright = true }) then
        disc(x, 2, 0.85, 0x111c2b)
        disc(x, 2, 0.55, 0x455465)
        disc(x, 2, 0.35, 0x162c3a)
      end
      disc(x, 0.5, 0.45, 0x172437)
      disc(x, 0.5, 0.29, 0xee8236)
    end
    for x = 1, size - 4, 4 do
      p.ripple(x, 3 + (x % 3) / 2, 2.5, 0.17, 0x6992a6, 0.4)
    end
    if zone == "cranes" and n % 2 == 0 then art.crane(p) end
  elseif zone == "beach" then
    for x = 0, size - 1 do
      local a = 8 + math.sin(x * math.pi / 10)
      local b = 8 + math.sin((x + 1) * math.pi / 10)
      rect(x, 0, 1, 9, 0xffd88c)
      strip(x, x + 1, a, b, 1.2, 0xe9ba72)
      strip(x, x + 1, a + 1.2, b + 1.2, 2, 0x92f6df)
      strip(x, x + 1, a + 3.2, b + 3.2, 4, 0x35d7dd)
      p.ripple(x, a + 1.2, 1.02, 0.48, 0xfaffed, 0.8)
    end
    art.beach(p, n)
  else
    for x = 0, size - 1 do
      rect(x, 0, 1, 1, 0xffe3ab)
      rect(x, 1, 1, 0.6, 0x237da7)
      rect(x, 1.6, 1, 0.7, 0xa6f8ec)
      rect(x, 2.3, 1, 2, 0x39dad7)
      rect(x, 4.3, 1, 4, 0x12bcd4)
    end
    for x = 1, size - 3, 4 do
      p.ripple(x, 2.4, 2.7, 0.24, 0xe0fff7, 0.65)
      p.ripple(x + 1, 5, 1.5, 0.17, 0xaffff2, 0.85)
    end
    if zone == "rocks" then art.rocks(p, n) end
    for x = 2, size - 1, 5 do
      rect(x - 0.6, 0, 1.2, 1.2, 0xc99473)
      rect(x - 0.48, 0.1, 0.96, 0.96, 0xfff1ca)
    end
  end
end

-- list collects the props, if there are any (props.list).
function water.cell(vertices, map, def, cx, cy, kind, list)
  local size = map.CELL
  local function point(x, y) return (cx * size + x) * M, (cy * size + y) * M end
  surface(vertices, point, styles[kind], size, cy * def.w + cx, size)
  local jetty = true
  local seed = cx + cy * 3
  for _, side in ipairs({ {0,-1,0,0}, {1,0,size,0}, {0,1,size,size}, {-1,0,0,size} }) do
    local dx, dy, x, y = unpack(side)
    local neighbor = map.at(def, cx + dx, cy + dy)
    if neighbor and not map.WATER[neighbor] then
      local zone
      if jetty and kind == "quay" and seed % 4 == 0 then zone = "cranes" end
      if jetty and kind == "coast" and seed % 3 == 0 then zone = "beach" end
      bank(vertices, function(u, v) return point(x - dy * u - dx * v, y + dx * u - dy * v) end,
        kind, size, jetty, zone, seed, list)
      jetty = false
    end
  end
end

-- End fraction of each district. The start wraps across the finish line.
-- The tight infields get dry land, leaving room for the other side of the lap.
local districts = {
  lake = { { .14, "regatta" }, { .24, "park" }, { .44, "islands" }, { .61, "reeds" },
    { .78, "park" }, { .91, "islands" }, { 1, "regatta" } },
  quay = { { .16, "cranes" }, { .24, "yard" }, { .38, "docks" }, { .55, "cranes" },
    { .69, "sheds" }, { .82, "docks" }, { .92, "yard" }, { 1, "cranes" } },
  coast = { { .085, "promenade" }, { .20, "terrace" }, { .31, "rocks" }, { .405, "pool" },
    { .59, "beach" }, { .71, "promenade" }, { .82, "rocks" }, { .91, "terrace" }, { 1, "promenade" } },
}
local inland = { lake = art.park, quay = art.yard, coast = art.terrace }
local dry = { park = true, yard = true, sheds = true, terrace = true, pool = true }

-- Build an entire lap in 40 m sections. Renderers can consume one at a
-- time to keep the working set small. Geometry tests keep the whole list.
-- newList makes the list a section's props go in, handed to emit with it.
function water.circuitGeometry(track, emit, newList)
  local kind = track.theme
  local style = styles[kind]
  if not style then return end
  local turn = 0
  for _, s in ipairs(track.samples) do turn = turn + s.k end
  local outside = turn >= 0 and "l" or "r"
  local vertices, occupied = {}, { l = {}, r = {} }
  local list = newList and newList()
  local size, length = 40, track.length / M
  local count = math.max(1, math.floor(length / size + 0.5))
  local function index(m) return math.floor(m * track.count / length) % track.count + 1 end
  local function frame(base, side)
    local sign = side == "l" and -1 or 1
    local ex, ey, fence = side .. "x", side .. "y", "barrier" .. side
    local function point(x, d)
      local m = base + x * length / (count * size)
      local i = index(m)
      local a, b = track.samples[i], track.samples[i % track.count + 1]
      local f = (m * track.count / length) % 1
      -- A long chord keeps deep water from folding over at a bend.
      local depth = (3.5 + math.min(d, 8)) * M
      local da, db = sign * (a[fence] + depth), sign * (b[fence] + depth)
      local px = (a[ex] + a.nx * da) * (1 - f) + (b[ex] + b.nx * db) * f
      local py = (a[ey] + a.ny * da) * (1 - f) + (b[ey] + b.ny * db) * f
      if d <= 8 then return px, py end
      local before, after = track.samples[index(m - 55)], track.samples[index(m + 55)]
      local dx, dy = after.x - before.x, after.y - before.y
      local reach = -sign * math.max(0, d - 8) * M / math.max(1, math.sqrt(dx * dx + dy * dy))
      return px + dy * reach, py - dx * reach
    end
    local function clear(depth)
      for x = 0, size, 2 do
        local s = track.samples[index(base + x * length / (count * size))]
        if sign * s.k * (s.w / 2 + s[fence] + 12 * M) > 0.9 then return false end
        for d = 4, depth, 4 do
          local px, py = point(x, d)
          local i, _, _, off, bankSide = track:locate(px, py)
          if off < track.samples[i]["barrier" .. bankSide] + 3 * M then return false end
        end
      end
      return true
    end
    return point, clear
  end
  local function mark(base, side, depth)
    for m = base - 8, base + size + 9 do
      local i = index(m)
      occupied[side][i] = math.max(occupied[side][i] or 0, (depth + 11) * M)
    end
  end
  local inside = outside == "l" and "r" or "l"
  local function buildLand(point, n, zone)
    -- Fit a straight frontage to the bank, preserving the aspect ratio
    -- of each building. Use smaller, individually aligned props on turns.
    local function aligned(at, depth, offset)
      local x, y = point(at, depth)
      local ax, ay = point(at - 2, 0)
      local bx, by = point(at + 2, 0)
      local tx, ty = bx - ax, by - ay
      local len = math.max(1, math.sqrt(tx * tx + ty * ty))
      tx, ty = tx * M / len, ty * M / len
      local dx, dy = point(at, depth + 1)
      local sign = (dy - y) * tx - (dx - x) * ty > 0 and 1 or -1
      return function(u, v)
        return x + tx * (u - offset) - sign * ty * v, y + ty * (u - offset) + sign * tx * v
      end
    end
    local rigid = aligned(20, 0, 20)
    for a = 0, size, 5 do
      local px, py = point(a, 0)
      local rx, ry = rigid(a, 0)
      if (px - rx)^2 + (py - ry)^2 > (2 * M)^2 then
        local lastX, lastY
        for i = 0, 2 do
          local fixture = aligned(7 + i * 13, 6 + (n + i) % 3, 0)
          local x, y = fixture(0, 0)
          if not lastX or (x - lastX)^2 + (y - lastY)^2 > (11 * M)^2 then
            art.bend(painter(vertices, fixture, list), kind, n + i)
            lastX, lastY = x, y
          end
        end
        return
      end
    end
    inland[kind](painter(vertices, rigid, list), n, zone)
  end

  local section, plan = 1, {}
  for n = 0, count - 1 do
    local base = n * length / count - 30
    local zones = districts[kind]
    while n / count >= zones[section][1] do section = section + 1 end
    local zone = zones[section][2]
    local point, clear = frame(base, outside)
    plan[n] = { point = point, base = base, zone = zone,
      wet = not dry[zone] and clear(size), clear = clear }
  end
  for n = 0, count - 1 do
    local piece = plan[n]
    local base, point, zone = piece.base, piece.point, piece.zone
    if piece.wet then
      surface(vertices, point, style, size, n, 2)
      bank(vertices, point, kind, size, n % 5 == 0, zone, n, list)
      for side = -1, 1, 2 do
        if not plan[(n + side) % count].wet then
          local edge = side < 0 and 0 or size
          art.endBank(painter(vertices, function(x, y) return point(edge - side * y, x) end, list), kind)
        end
      end
      mark(base, outside, size)
    elseif piece.clear(20) then
      buildLand(point, n, zone)
      mark(base, outside, 20)
    end
    -- Keep the grandstand, then punctuate the inland side with clusters
    -- separated by stretches of the original trees and open paving.
    if n > 0 and n < count - 1 and (n % 3 ~= 2 or dry[zone]) then
      local inner, room = frame(base, inside)
      if room(20) then
        buildLand(inner, n + 1, zone)
        mark(base, inside, 20)
      end
    end
    if emit and #vertices > 0 then
      emit(vertices, list)
      vertices, list = {}, newList and newList()
    end
  end
  local function submerged(item)
    local i, _, _, off, side = track:locate(item.x, item.y)
    local depth = occupied[side][i]
    return depth and off < track.samples[i]["barrier" .. side] + depth
  end
  return vertices, submerged
end

-- Only moving vertices carry a nonzero texture coordinate. No simulation,
-- extra render pass or per-frame mesh writes. Low effects use the stock shader.
local shader
function water.begin()
  if settings.quality == "low" then return end
  shader = shader or love.graphics.newShader([[
    uniform highp float phase;
    vec4 position(mat4 transform_projection, vec4 pos) {
      vec2 drift = VertexTexCoord.xy;
      if (dot(drift, drift) > 0.0) {
        float wave = sin(phase + dot(pos.xy, vec2(0.013, 0.009)));
        pos.xy += drift * wave;
      }
      return transform_projection * pos;
    }
  ]])
  shader:send("phase", (love.timer.getTime() * 1.8) % (2 * math.pi))
  love.graphics.setShader(shader)
end

function water.circuit(track, atlas, env)
  if not styles[track.theme] then return end
  local chunks = {}
  local _, submerged = water.circuitGeometry(track, function(vertices, list)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, v in ipairs(vertices) do
      x0, y0 = math.min(x0, v[1]), math.min(y0, v[2])
      x1, y1 = math.max(x1, v[1]), math.max(y1, v[2])
    end
    for _, v in ipairs(list.solid) do
      x0, y0 = math.min(x0, v[1]), math.min(y0, v[2])
      x1, y1 = math.max(x1, v[1]), math.max(y1, v[2])
    end
    chunks[#chunks + 1] = { props = list.mesh(), x0 = x0, y0 = y0, x1 = x1, y1 = y1,
      mesh = love.graphics.newMesh(vertices, "triangles", "static") }
  end, function() return props.list(atlas, env) end)
  return chunks, submerged
end

function water.draw(chunks, w, h)
  local g = love.graphics
  local x, y = g.inverseTransformPoint(w / 2, h / 2)
  local a, b = g.inverseTransformPoint(0, 0)
  local u, v = g.inverseTransformPoint(w, 0)
  local rx = math.max(math.abs(x - a), math.abs(x - u)) + M
  local ry = math.max(math.abs(y - b), math.abs(y - v)) + M
  local function seen(c) return c.x1 > x - rx and c.x0 < x + rx and c.y1 > y - ry and c.y0 < y + ry end
  water.begin()
  for _, c in ipairs(chunks) do
    if seen(c) then g.draw(c.mesh) end
  end
  g.setShader()
  for _, c in ipairs(chunks) do
    if c.props and seen(c) then g.draw(c.props) end
  end
end

return water
