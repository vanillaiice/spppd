-- `love . --board-maps <dir> <json>` draws each built-in track from above with its
-- sponsor boards numbered, one SVG a track in dir, for spppd.xyz/support, and
-- writes json: each track's boards and which of them are start boards. make
-- board-maps. The numbers are the addresses a supporter buys (src/sponsors.lua).
local config = require("src.config")
local Track = require("src.sim.track")
local catalog = require("src.tracks.catalog")
local renderer = require("src.render.track_renderer")
local json = require("src.lib.json")

local M = config.METER
-- A board this near the start line, either way round, is on the start straight.
local START_METRES = 150

local fmt = string.format

local function num(v) return fmt("%.1f", v / M) end

-- The numbers of the boards near the start line.
local function startBoards(track, list)
  local out = {}
  for _, b in ipairs(list) do
    local _, s = track:locate(b.x, b.y)
    local along = math.min(s, track.length - s) / M
    if along <= START_METRES then out[#out + 1] = b.n end
  end
  return out
end

local function svg(track, list, start)
  local isStart = {}
  for _, n in ipairs(start) do isStart[n] = true end
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  local function grow(x, y)
    minX, minY, maxX, maxY = math.min(minX, x), math.min(minY, y), math.max(maxX, x), math.max(maxY, y)
  end
  for _, s in ipairs(track.samples) do
    grow(s.lx, s.ly)
    grow(s.rx, s.ry)
  end
  for _, b in ipairs(list) do grow(b.x, b.y) end
  local pad = 40 * M
  minX, minY, maxX, maxY = minX - pad, minY - pad, maxX + pad, maxY + pad

  local out = {}
  local function add(...) out[#out + 1] = fmt(...) end
  add('<svg xmlns="http://www.w3.org/2000/svg" viewBox="%s %s %s %s" font-family="ui-monospace, monospace">\n',
    num(minX), num(minY), num(maxX - minX), num(maxY - minY))
  add('<title>%s: %d boards</title>\n', track.title or "", #list)
  -- The road: its left edge round, then its right edge, the hole between them left out.
  local left, right = {}, {}
  for i, s in ipairs(track.samples) do
    left[i] = num(s.lx) .. "," .. num(s.ly)
    right[i] = num(s.rx) .. "," .. num(s.ry)
  end
  add('<path fill="#47465f" fill-rule="evenodd" d="M%sZ M%sZ"/>\n', table.concat(left, " L"), table.concat(right, " L"))
  local first = track.samples[1]
  add('<line x1="%s" y1="%s" x2="%s" y2="%s" stroke="#f2efe6" stroke-width="3" stroke-dasharray="2 2"/>\n',
    num(first.lx), num(first.ly), num(first.rx), num(first.ry))
  for _, b in ipairs(list) do
    local colour = isStart[b.n] and "#f5c518" or "#f2efe6"
    add('<rect x="%s" y="%s" width="%s" height="%s" fill="%s" transform="translate(%s %s) rotate(%.1f)"/>\n',
      num(-b.len / 2), num(-b.depth / 2), num(b.len), num(b.depth), colour, num(b.x), num(b.y), math.deg(b.angle))
  end
  -- The numbers, each out beyond its board, away from the road, and further out
  -- where it would sit on one already placed.
  local placed = {}
  local function clear(x, y)
    for _, p in ipairs(placed) do
      if math.abs(p[1] - x) < 16 * M and math.abs(p[2] - y) < 12 * M then return false end
    end
    return true
  end
  for _, b in ipairs(list) do
    local nx, ny = -math.sin(b.angle), math.cos(b.angle)
    local _, _, _, offNear = track:locate(b.x + nx * b.depth, b.y + ny * b.depth)
    local _, _, _, offFar = track:locate(b.x - nx * b.depth, b.y - ny * b.depth)
    if offNear < offFar then nx, ny = -nx, -ny end
    local away = b.depth / 2 + 7 * M
    local x, y = b.x + nx * away, b.y + ny * away
    for _ = 1, 3 do
      if clear(x, y) then break end
      away = away + 8 * M
      x, y = b.x + nx * away, b.y + ny * away
    end
    placed[#placed + 1] = { x, y }
    local colour = isStart[b.n] and "#f5c518" or "#f2efe6"
    add('<text x="%s" y="%s" fill="%s" font-size="12" font-weight="700" text-anchor="middle" dominant-baseline="central">%d</text>\n',
      num(x), num(y), colour, b.n)
  end
  add("</svg>\n")
  return table.concat(out)
end

return function(dir, jsonPath)
  local index = {}
  for _, entry in ipairs(catalog.builtin()) do
    local track = Track.new(entry.def)
    track.title = entry.title
    local list = renderer.boardSpots(track)
    local start = startBoards(track, list)
    local f = assert(io.open(dir .. "/" .. entry.name .. ".svg", "w"))
    f:write(svg(track, list, start))
    f:close()
    index[#index + 1] = { id = entry.name, title = entry.title, boards = #list, start = start }
    print(fmt("%-10s %2d boards, start boards %s", entry.name, #list, table.concat(start, " ")))
  end
  local lines = {}
  for i, t in ipairs(index) do
    lines[i] = fmt('    {"id": %s, "title": %s, "boards": %d, "start": %s}', json.encode(t.id), json.encode(t.title),
      t.boards, json.encode(t.start))
  end
  local f = assert(io.open(jsonPath, "w"))
  f:write('{\n  "tracks": [\n' .. table.concat(lines, ",\n") .. '\n  ],\n  "poolPlaces": '
    .. #require("src.sponsors").madeUp .. '\n}\n')
  f:close()
end
