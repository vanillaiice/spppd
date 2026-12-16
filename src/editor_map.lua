-- The editor's MAP mode: a city painted on a grid (src/maps/map.lua). Pick a
-- brush from the bar along the bottom, then click or drag on the map: ROAD,
-- BLOCK, PARK and PLAZA paint cells, and roads join up by themselves. The prop
-- brushes place cones, tyres, containers and trees; clicking one already there
-- turns it. START puts the start on a road; clicking it again turns it. Right
-- click removes a prop, or drags the map. src/editor.lua owns the screen, the
-- side panel and the dialogs; edits go through src/editor_model.
local ui = require("src.ui")
local colors = require("src.colors")
local map = require("src.maps.map")
local props = require("src.sim.props")
local model = require("src.editor_model")

local E = {}

local CELL = map.CELL
local PROP_REACH = 5   -- metres: how near a click must be to take a prop

E.BRUSHES = {
  { id = "road", label = "ROAD", cell = map.ROAD },
  { id = "building", label = "BLOCK", cell = map.BUILDING },
  { id = "park", label = "PARK", cell = map.PARK },
  { id = "plaza", label = "PLAZA", cell = map.PLAZA },
  { id = "cones", label = "CONES", prop = "cones" },
  { id = "tyres", label = "TYRES", prop = "tyres" },
  { id = "containers", label = "BOXES", prop = "containers" },
  { id = "tree", label = "TREE", prop = "tree" },
  { id = "start", label = "START" },
  { id = "lake", label = "LAKE", cell = map.LAKE },
  { id = "quay", label = "QUAY", cell = map.QUAY },
  { id = "coast", label = "COAST", cell = map.COAST },
}
local BY_ID = {}
for _, b in ipairs(E.BRUSHES) do BY_ID[b.id] = b end

E.brush = "road"
local stroke   -- the cell kind being painted while the button is held

function E.reset()
  E.brush, stroke = "road", nil
end

function E.select(id)
  if BY_ID[id] then E.brush = id end
end

local function cellOf(wx, wy)
  return math.floor(wx / CELL), math.floor(wy / CELL)
end

-- Returns true when it took the press; false leaves it to the editor (a drag).
function E.mousepressed(doc, wx, wy, button, changed, say)
  local brush = BY_ID[E.brush]
  local def = doc.def
  if button == 2 then
    local i = props.near(def.props, wx, wy, PROP_REACH)
    if i then
      model.removeProp(doc, i)
      changed()
      return true
    end
    return false
  end
  if button ~= 1 then return false end
  local cx, cy = cellOf(wx, wy)
  if brush.cell then
    if not map.at(def, cx, cy) then return false end
    model.checkpoint(doc)
    stroke = brush.cell
    if model.paint(doc, cx, cy, stroke) then changed() end
    return true
  elseif brush.prop then
    if map.onWater(def, wx, wy) then say("Props need dry land") return true end
    local i = props.near(def.props, wx, wy, PROP_REACH)
    if i then
      model.turnProp(doc, i)
    elseif not model.addProp(doc, brush.prop, wx, wy) then
      say(#def.props >= props.MAX and "That's as many props as a map can have" or "Props go on the map")
      return true
    end
    changed()
    return true
  else
    if model.setMapStart(doc, cx, cy) then changed() else say("The start goes on a road") end
    return true
  end
end

function E.mousemoved(doc, wx, wy, changed)
  if not stroke then return end
  local cx, cy = cellOf(wx, wy)
  if model.paint(doc, cx, cy, stroke) then changed() end
end

function E.mousereleased()
  stroke = nil
end

function E.painting()
  return stroke ~= nil
end

function E.keypressed(key)
  local n = ({ ["0"] = 10, ["-"] = 11, ["="] = 12 })[key] or tonumber(key)
  if n and E.BRUSHES[n] then
    E.brush = E.BRUSHES[n].id
    return true
  end
  return false
end

-- Drawing -----------------------------------------------------------------------

local FILL = {
  [map.ROAD] = { 0.44, 0.46, 0.52 },
  [map.BUILDING] = { 0.66, 0.52, 0.44 },
  [map.PARK] = { 0.3, 0.62, 0.28 },
  [map.LAKE] = { 0.13, 0.56, 0.62 },
  [map.QUAY] = { 0.14, 0.3, 0.42 },
  [map.COAST] = { 0.04, 0.7, 0.86 },
  [map.PLAZA] = { 0.78, 0.74, 0.66 },
}
local ASPHALT = { 0.16, 0.17, 0.22 }
local ARMS = { { map.N, 0, -1 }, { map.E, 1, 0 }, { map.S, 0, 1 }, { map.W, -1, 0 } }

local function drawProp(p, zoom)
  local x, y = p.x, p.y
  local a = (p.rot or 0) * math.pi / 2
  local ca, sa = math.cos(a), math.sin(a)
  -- Never so small a prop can't be seen or clicked.
  local unit = math.max(1, 1.6 / zoom)
  if p.kind == "cones" then
    love.graphics.setColor(1, 0.45, 0.08)
    for k = -2, 2 do love.graphics.circle("fill", x + ca * k * 2, y + sa * k * 2, 0.8 * unit) end
  elseif p.kind == "tyres" then
    love.graphics.setColor(0.12, 0.12, 0.14)
    love.graphics.circle("fill", x, y, 2 * unit)
    love.graphics.setColor(0.93, 0.13, 0.18)
    love.graphics.setLineWidth(1 / zoom)
    love.graphics.circle("line", x, y, 1.4 * unit)
  elseif p.kind == "containers" then
    local w, h = props.CONTAINER_W, props.CONTAINER_H * 2
    if (p.rot or 0) % 2 == 1 then w, h = h, w end
    love.graphics.setColor(0.1, 0.5, 0.92)
    love.graphics.rectangle("fill", x - w / 2, y - h / 2, w, h)
  elseif p.kind == "tree" then
    love.graphics.setColor(0.1, 0.5, 0.26)
    love.graphics.circle("fill", x, y, 4 * unit)
  end
end

-- The map, in the world transform the editor has set up (metres).
function E.drawWorld(doc, cam, mx, my)
  local def = doc.def
  local half = map.ROAD_HALF
  for cy = 0, def.h - 1 do
    for cx = 0, def.w - 1 do
      local c = map.at(def, cx, cy)
      local x, y = cx * CELL, cy * CELL
      love.graphics.setColor(FILL[c])
      love.graphics.rectangle("fill", x, y, CELL, CELL)
      if c == map.ROAD then
        -- The road as it will join up: arms out to each road neighbour.
        local mask = map.mask(def, cx, cy)
        local midX, midY = x + CELL / 2, y + CELL / 2
        love.graphics.setColor(ASPHALT)
        love.graphics.rectangle("fill", midX - half, midY - half, half * 2, half * 2)
        for _, a in ipairs(ARMS) do
          if map.hasBit(mask, a[1]) then
            if a[2] ~= 0 then
              love.graphics.rectangle("fill", a[2] > 0 and midX or x, midY - half, CELL / 2, half * 2)
            else
              love.graphics.rectangle("fill", midX - half, a[3] > 0 and midY or y, half * 2, CELL / 2)
            end
          end
        end
      end
    end
  end
  love.graphics.setColor(1, 1, 1, 0.07)
  love.graphics.setLineWidth(1 / cam.zoom)
  for cx = 0, def.w do love.graphics.line(cx * CELL, 0, cx * CELL, def.h * CELL) end
  for cy = 0, def.h do love.graphics.line(0, cy * CELL, def.w * CELL, cy * CELL) end
  love.graphics.setColor(colors.kerb)
  love.graphics.setLineWidth(3 / cam.zoom)
  love.graphics.rectangle("line", 0, 0, def.w * CELL, def.h * CELL)

  for _, p in ipairs(def.props) do drawProp(p, cam.zoom) end

  -- The start: an arrow the way it points.
  local s = def.start
  local sx, sy = (s.cx + 0.5) * CELL, (s.cy + 0.5) * CELL
  local a = s.heading * math.pi / 2
  local ca, sa = math.cos(a), math.sin(a)
  local ok = map.isRoad(def, s.cx, s.cy)
  love.graphics.setColor(ok and colors.marshal or colors.kerb)
  love.graphics.polygon("fill", sx + ca * 14, sy + sa * 14, sx - ca * 8 - sa * 9, sy - sa * 8 + ca * 9,
    sx - ca * 8 + sa * 9, sy - sa * 8 - ca * 9)

  -- The cell under the pointer, for the cell brushes.
  if mx and BY_ID[E.brush].cell then
    local cx, cy = cellOf(mx, my)
    if map.at(def, cx, cy) then
      love.graphics.setColor(1, 1, 1, 0.5)
      love.graphics.setLineWidth(2 / cam.zoom)
      love.graphics.rectangle("line", cx * CELL, cy * CELL, CELL, CELL)
    end
  end
end

-- The bar of brushes along the bottom. Returns the height it took.
function E.drawBar(x, sh, w, s)
  local h = 18 * s
  local gap = 3 * s
  local total = h + gap * 2
  local y = sh - total
  ui.panel(x, y, w, total, 0.9)
  local n = #E.BRUSHES
  local bw = (w - gap * (n + 1)) / n
  for i, b in ipairs(E.BRUSHES) do
    local bx = x + gap + (i - 1) * (bw + gap)
    if b.id == E.brush then
      love.graphics.setColor(colors.marshal[1], colors.marshal[2], colors.marshal[3], 0.35)
      love.graphics.rectangle("fill", bx, y + gap, bw, h)
    end
    if ui.button("mapbar" .. i, b.label, bx, y + gap, bw, h, 5 * s, s) then E.brush = b.id end
  end
  return total
end

return E
