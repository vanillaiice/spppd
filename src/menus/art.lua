-- The main menu's pictures: what each tile leads to, drawn live and moving a
-- little, so they're sharp at any size and need no image files. Each takes the
-- box it may draw in and the time, and keeps inside the box.
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local garage = require("src.entities.garage")
local catalog = require("src.tracks.catalog")
local minimap = require("src.minimap")

local art = {}

local function now()
  return love.timer.getTime()
end

-- Lengths along a cached track's outline, worked out once.
local function path(data)
  if data.path then return data.path end
  local line, along, total = data.line, { 0 }, 0
  for i = 3, #line - 1, 2 do
    total = total + math.sqrt((line[i] - line[i - 2]) ^ 2 + (line[i + 1] - line[i - 1]) ^ 2)
    along[#along + 1] = total
  end
  data.path = { along = along, total = total }
  return data.path
end

-- Where a lap fraction f puts a car on the outline: x, y and heading, in the
-- track's own units.
local function pointAt(data, f)
  local p, line = path(data), data.line
  local want = (f % 1) * p.total
  local lo, hi = 1, #p.along
  while hi - lo > 1 do
    local mid = math.floor((lo + hi) / 2)
    if p.along[mid] <= want then lo = mid else hi = mid end
  end
  local i = lo * 2 - 1
  local x1, y1, x2, y2 = line[i], line[i + 1], line[i + 2] or line[1], line[i + 3] or line[2]
  local seg = p.along[hi] - p.along[lo]
  local k = seg > 0 and (want - p.along[lo]) / seg or 0
  return x1 + (x2 - x1) * k, y1 + (y2 - y1) * k, math.atan2(y2 - y1, x2 - x1)
end

-- Draws a track's outline (or line, part of it) as big as fits in the box, with
-- its middle at the box's (or at ax across it, 0 to 1). Returns where the track's
-- own units land: ox, oy and scale, as minimap.drawOutline does.
local function fit(data, x, y, w, h, s, color, line, ax)
  local b = data.track.bounds
  local bw, bh = b.maxX - b.minX, b.maxY - b.minY
  local scale = math.min(w / bw, h / bh)
  local size = scale * math.max(bw, bh)
  local cx = x + (w - bw * scale) * (ax or 0.5) + bw * scale / 2
  local ox, oy, sc = minimap.drawOutline(data.track, line or data.line, cx - size / 2, y + h / 2 - size / 2, size,
    math.max(2, 2.5 * s), color)
  love.graphics.setLineWidth(1)
  return ox, oy, sc
end

-- A track's outline fitted in a box, and a car lapping it. Returns nothing.
function art.lap(data, spec, color, x, y, w, h, s, lapTime)
  -- Room round the edge, so the car can go past the outline.
  local carSize = math.max(16 * s, math.min(math.min(w, h) * 0.11, 40 * s))
  local inset = carSize * 0.35
  local ox, oy, scale = fit(data, x + inset, y + inset, w - 2 * inset, h - 2 * inset, s, { 1, 1, 1, 0.55 })
  local b = data.track.bounds
  local function screen(px, py) return ox + (px - b.minX) * scale, oy + (py - b.minY) * scale end
  -- The line, as two chequers across the start.
  local sx, sy, sa = pointAt(data, 0)
  sx, sy = screen(sx, sy)
  love.graphics.push()
  love.graphics.translate(sx, sy)
  love.graphics.rotate(sa + math.pi / 2)
  local q = math.max(2, 2 * s)
  for i = -2, 1 do
    love.graphics.setColor((i % 2 == 0) and { 1, 1, 1, 0.9 } or { 0, 0, 0, 0.9 })
    love.graphics.rectangle("fill", i * q, -q, q, q)
    love.graphics.setColor((i % 2 == 0) and { 0, 0, 0, 0.9 } or { 1, 1, 1, 0.9 })
    love.graphics.rectangle("fill", i * q, 0, q, q)
  end
  love.graphics.pop()
  local cx, cy, heading = pointAt(data, now() / (lapTime or 9))
  cx, cy = screen(cx, cy)
  common.car(spec, color, cx, cy, carSize, heading)
end

-- RACE: three cars nose to tail on a grid, edging forward, and the flag.
function art.race(x, y, w, h, s)
  local t = now()
  local size = math.min(h * 0.42, w * 0.3, 60 * s)
  local flagW = size * 0.3
  local q = flagW / 3
  local fx = x + w - flagW
  for row = 0, math.floor(h / q) - 1 do
    for col = 0, 2 do
      theme.set((row + col) % 2 == 0 and "text" or "bg", 0.8)
      love.graphics.rectangle("fill", fx + col * q, y + row * q, q, q)
    end
  end
  local picks = { 1, 3, 5 }
  for i, pick in ipairs(picks) do
    local spec = garage[(pick - 1) % #garage + 1]
    local lane = (i - 1) % 2
    local cx = fx - size * 0.7 - (i - 1) * size * 0.75 + math.sin(t * 2 + i) * 2 * s
    local cy = y + h * (lane == 0 and 0.35 or 0.7)
    if cx - size / 2 > x then common.car(spec, spec.color, cx, cy, size, 0) end
  end
end

-- ELIMINATION: four cars in a line, and the last one fading off the road, red.
function art.elimination(x, y, w, h, s)
  local t = now()
  local size = math.min(h * 0.4, w * 0.24, 56 * s)
  local fade = (t % 3) / 3
  for i = 1, 4 do
    local spec = garage[(i * 2 - 1) % #garage + 1]
    local cx = x + w - size * 0.7 - (i - 1) * size * 1.05 + math.sin(t * 2 + i) * 2 * s
    local cy = y + h * 0.58
    if cx - size / 2 > x then
      if i == 4 then
        local c = spec.color
        common.car(spec, { c[1], c[2], c[3], 1 - fade }, cx, cy + fade * size * 0.6, size, fade * 0.6)
        theme.set("danger", 0.9 * (1 - fade))
        love.graphics.setLineWidth(math.max(2, 3 * s))
        local r = size * 0.28
        love.graphics.line(cx - r, cy - size * 0.55 - r, cx + r, cy - size * 0.55 + r)
        love.graphics.line(cx - r, cy - size * 0.55 + r, cx + r, cy - size * 0.55 - r)
      else
        common.car(spec, spec.color, cx, cy, size, 0)
      end
    end
  end
end

-- TIME TRIAL: a stopwatch, its hand going round.
function art.trial(x, y, w, h, s)
  local r = math.min(w, h) * 0.38
  local cx, cy = x + w - r - 4 * s, y + h / 2 + r * 0.1
  love.graphics.setLineWidth(math.max(2, 3 * s))
  theme.set("text", 0.85)
  love.graphics.circle("line", cx, cy, r)
  love.graphics.rectangle("fill", cx - r * 0.15, cy - r * 1.3, r * 0.3, r * 0.2)
  love.graphics.line(cx, cy - r * 1.1, cx, cy - r)
  for i = 0, 11 do
    local a = i / 12 * math.pi * 2
    local inner = i % 3 == 0 and 0.78 or 0.87
    love.graphics.line(cx + math.cos(a) * r * inner, cy + math.sin(a) * r * inner, cx + math.cos(a) * r * 0.95,
      cy + math.sin(a) * r * 0.95)
  end
  local a = (now() % 4) / 4 * math.pi * 2 - math.pi / 2
  -- The sector it has swept, in the record colour.
  theme.set("record", 0.35)
  love.graphics.arc("fill", cx, cy, r * 0.75, -math.pi / 2, a)
  theme.set("accent")
  love.graphics.line(cx, cy, cx + math.cos(a) * r * 0.8, cy + math.sin(a) * r * 0.8)
  love.graphics.circle("fill", cx, cy, math.max(2, 2.5 * s))
end

-- FREESTYLE: a car doing doughnuts in its own tyre marks.
function art.freestyle(x, y, w, h, s)
  local r = math.min(w * 0.4, h * 0.36)
  local cx, cy = x + w - r - math.min(w, h) * 0.2, y + h / 2
  love.graphics.setLineWidth(math.max(2, 4 * s))
  love.graphics.setColor(0, 0, 0, 0.35)
  love.graphics.circle("line", cx, cy, r)
  love.graphics.circle("line", cx, cy, r * 0.82)
  local a = now() * 2.2
  local spec = garage[2] or garage[1]
  -- Tangent to the circle, then turned in: the slide.
  common.car(spec, spec.color, cx + math.cos(a) * r * 0.91, cy + math.sin(a) * r * 0.91,
    math.min(r * 0.95, 56 * s), a + math.pi / 2 + 0.7)
end

-- DRIFT ATTACK: a car snaking side to side, the multiplier climbing over it.
function art.drift(x, y, w, h, s)
  local t = now()
  local size = math.min(h * 0.42, w * 0.3, 56 * s)
  local cx, cy = x + w - size * 1.3, y + h * 0.6
  local swing = math.sin(t * 2.4)
  local spec = garage[5] or garage[1]
  -- Its tracks: a wave trailing behind.
  love.graphics.setLineWidth(math.max(2, 3 * s))
  love.graphics.setColor(0, 0, 0, 0.35)
  local points = {}
  for i = 0, 12 do
    local k = i / 12
    points[#points + 1] = cx + math.sin(t * 2.4 - k * 3) * size * 0.45
    points[#points + 1] = cy + k * h * 0.4
  end
  love.graphics.line(points)
  common.car(spec, spec.color, cx + swing * size * 0.45, cy, size, -math.pi / 2 - swing * 0.6)
  local chain = 1 + math.floor(t * 0.8) % 5
  local kit = require("src.ui.kit")
  kit.text("number", s, "X" .. chain, cx - size, cy - size * 1.15, chain > 1 and "record" or "accent", "center", size * 2)
end

-- ONLINE: a signal going out, and drivers around it picking it up.
function art.online(x, y, w, h, s)
  local r = math.min(w, h) * 0.45
  local cx, cy = x + w - r - 4 * s, y + h / 2
  local t = now()
  love.graphics.setLineWidth(math.max(1.5, 2 * s))
  for i = 0, 2 do
    local k = ((t * 0.6 + i / 3) % 1)
    theme.set("accent", 0.8 * (1 - k))
    love.graphics.circle("line", cx, cy, r * k)
  end
  theme.set("accent")
  love.graphics.circle("fill", cx, cy, math.max(3, 3 * s))
  local dots = { { -0.75, -0.45, "danger" }, { 0.7, -0.6, "good" }, { 0.2, 0.8, "record" }, { -0.6, 0.6, "text" } }
  for i, d in ipairs(dots) do
    local lit = math.sin(t * 3 + i * 1.7) > -0.2
    theme.set(d[3], lit and 1 or 0.4)
    love.graphics.circle("fill", cx + d[1] * r, cy + d[2] * r, math.max(3, 3.5 * s))
  end
end

-- A built-in track by its place in the list, from the menu's cache.
local function builtinTrack(menu, i)
  local list = catalog.builtin()
  local entry = list[(i - 1) % #list + 1]
  local ok, data = pcall(menu.cachedTrack, entry)
  return ok and data or nil
end

-- TRACKS ONLINE: one track after another, fading through.
function art.tracks(menu, x, y, w, h, s)
  local hold = 3
  local t = now() / hold
  local data = builtinTrack(menu, math.floor(t) + 2)
  if not data then return end
  local fade = math.min(1, (t % 1) * 5, (1 - t % 1) * 5)
  fit(data, x, y, w, h, s, { 1, 1, 1, 0.6 * fade }, nil, 1)
end

-- TRACK EDITOR: a track being drawn, a point at a time.
function art.editor(menu, x, y, w, h, s)
  local data = builtinTrack(menu, 3)
  if not data then return end
  local f = math.min(1, (now() % 5) / 4)
  local line, upto = data.line, {}
  local last = math.max(4, math.floor(#line / 2 * f) * 2)
  for i = 1, last do upto[i] = line[i] end
  local ox, oy, scale = fit(data, x, y, w, h, s, { 1, 1, 1, 0.6 }, upto, 1)
  love.graphics.setLineWidth(math.max(1.5, 2 * s))
  local b = data.track.bounds
  theme.set("accent")
  for i = 1, last - 1, 24 do
    love.graphics.circle("fill", ox + (line[i] - b.minX) * scale, oy + (line[i + 1] - b.minY) * scale,
      math.max(2, 2.5 * s))
  end
  love.graphics.circle("line", ox + (upto[last - 1] - b.minX) * scale, oy + (upto[last] - b.minY) * scale,
    math.max(4, 5 * s))
end

return art
