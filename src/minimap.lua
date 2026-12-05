-- North-up map of the lap, with every car on it.
local colors = require("src.colors")
local config = require("src.config")

local minimap = {}

function minimap.load(track)
  minimap.track, minimap.map = track, nil
  local b = track.bounds
  local pts = {}
  for i = 1, track.count, 2 do
    local s = track.samples[i]
    pts[#pts + 1] = s.x
    pts[#pts + 1] = s.y
  end
  pts[#pts + 1] = track.samples[1].x
  pts[#pts + 1] = track.samples[1].y
  minimap.line = pts
  minimap.bounds = b
end

-- Fits the circuit in a box; also used by the track picker.
function minimap.drawOutline(track, line, x, y, size, width, color)
  local b = track.bounds
  local span = math.max(b.maxX - b.minX, b.maxY - b.minY)
  local scale = size / span
  local ox = x + (size - (b.maxX - b.minX) * scale) / 2
  local oy = y + (size - (b.maxY - b.minY) * scale) / 2
  love.graphics.push()
  love.graphics.translate(ox, oy)
  love.graphics.scale(scale)
  love.graphics.translate(-b.minX, -b.minY)
  love.graphics.setLineJoin("bevel")
  love.graphics.setColor(0, 0, 0, 0.7)
  love.graphics.setLineWidth((width + 2) / scale)
  love.graphics.line(line)
  love.graphics.setColor(color or colors.paint)
  love.graphics.setLineWidth(width / scale)
  love.graphics.line(line)
  love.graphics.pop()
  return ox, oy, scale
end

-- A city map has no lap to show: its streets are. One driver gets the streets
-- around them, north up, with the car in the middle; two get the whole map.
function minimap.loadMap(built)
  minimap.track, minimap.map = nil, built
end

local MAP_REACH = 260  -- metres from the car to the box's edge

local function drawCityMap(built, x, y, size, cars, players, one)
  local cell = built.cell
  local scale, cx, cy
  if one then
    scale = size / (MAP_REACH * 2 * config.METER)
    cx, cy = one.curX, one.curY
  else
    local b = built.bounds
    scale = size / math.max(b.maxX - b.minX, b.maxY - b.minY)
    cx, cy = (b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2
  end
  local function sx(wx) return x + size / 2 + (wx - cx) * scale end
  local function sy(wy) return y + size / 2 + (wy - cy) * scale end
  -- Road cells, clipped to the box by hand: the HUD may be under a scissor already.
  local x1, y1 = x + size, y + size
  local function box(px, py, pw, ph)
    local ax, ay = math.max(px, x), math.max(py, y)
    local bx, by = math.min(px + pw, x1), math.min(py + ph, y1)
    if bx > ax and by > ay then love.graphics.rectangle("fill", ax, ay, bx - ax, by - ay) end
  end
  local roadW = math.max(2, cell * 0.5 * scale)
  local ends = { { 1, 0, -1 }, { 2, 1, 0 }, { 4, 0, 1 }, { 8, -1, 0 } }
  love.graphics.setColor(colors.paint)
  for _, road in ipairs(built.roads) do
    local mx, my = sx((road.cx + 0.5) * cell), sy((road.cy + 0.5) * cell)
    local half = cell * scale / 2
    if mx > x - half and mx < x1 + half and my > y - half and my < y1 + half then
      box(mx - roadW / 2, my - roadW / 2, roadW, roadW)
      for _, e in ipairs(ends) do
        if road.mask % (e[1] * 2) >= e[1] then
          if e[2] ~= 0 then
            box(e[2] > 0 and mx or mx - half, my - roadW / 2, half, roadW)
          else
            box(mx - roadW / 2, e[3] > 0 and my or my - half, roadW, half)
          end
        end
      end
    end
  end
  for i = #cars, 1, -1 do
    local car = cars[i]
    local px, py = sx(car.curX), sy(car.curY)
    if px >= x and px <= x1 and py >= y and py <= y1 then
      local mark = players[car]
      if mark then
        -- An arrow, the way the car points.
        local a = car.curA
        local ca, sa = math.cos(a), math.sin(a)
        local r = 5
        love.graphics.setColor(0, 0, 0)
        love.graphics.circle("fill", px, py, r + 1)
        love.graphics.setColor(mark == "paint" and car.color or colors.marshal)
        love.graphics.polygon("fill", px + ca * r * 1.4, py + sa * r * 1.4,
          px - ca * r + sa * r * 0.8, py - sa * r - ca * r * 0.8,
          px - ca * r - sa * r * 0.8, py - sa * r + ca * r * 0.8)
      else
        love.graphics.setColor(car.color)
        love.graphics.circle("fill", px, py, 3)
      end
    end
  end
end

-- A whole city map's streets in a box, for the race setup.
function minimap.drawCity(built, x, y, size)
  drawCityMap(built, x, y, size, {}, {}, nil)
end

-- player is the player's car, or a list of the drivers at this screen. Two get
-- their own paint in the middle of the marker, so each can find themselves.
function minimap.draw(x, y, size, cars, player)
  if minimap.map then
    local players = {}
    if player and player.model then
      players[player] = true
      return drawCityMap(minimap.map, x, y, size, cars, players, player)
    end
    for _, car in ipairs(player or {}) do players[car] = "paint" end
    return drawCityMap(minimap.map, x, y, size, cars, players, nil)
  end
  if not minimap.track then return end
  local players = {}
  if player and player.model then
    players[player] = true
  elseif player then
    for _, car in ipairs(player) do players[car] = "paint" end
  end
  local b = minimap.bounds
  local ox, oy, scale = minimap.drawOutline(minimap.track, minimap.line, x, y, size, 2.5)
  local start = minimap.track.samples[1]
  love.graphics.setColor(colors.kerb)
  love.graphics.circle("fill", ox + (start.x - b.minX) * scale, oy + (start.y - b.minY) * scale, 2.5)

  for i = #cars, 1, -1 do
    local car = cars[i]
    local cx = ox + (car.curX - b.minX) * scale
    local cy = oy + (car.curY - b.minY) * scale
    local mark = players[car]
    if mark then
      love.graphics.setColor(0, 0, 0)
      love.graphics.circle("fill", cx, cy, 5)
      love.graphics.setColor(colors.marshal)
      love.graphics.circle("fill", cx, cy, 3.5)
      if mark == "paint" then
        love.graphics.setColor(car.color)
        love.graphics.circle("fill", cx, cy, 2)
      end
    else
      love.graphics.setColor(car.color)
      love.graphics.circle("fill", cx, cy, 3)
    end
  end
end

return minimap
