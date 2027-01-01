-- Track editing without any drawing: a document of spline nodes plus undo.
-- Keeping this apart from the screen code means it can be tested directly.
local Track = require("src.sim.track")
local t = require("src.text")
local config = require("src.config")
local map = require("src.maps.map")
local props = require("src.sim.props")
local environment = require("src.render.environment")

local model = {}

model.MIN_WIDTH = 18
model.MAX_WIDTH = 140
model.THEMES = { "meadow", "desert", "marina", "riviera", "moor", "forest", "woods", "lake", "quay", "coast" }
local MAX_UNDO = 100

local function copyNodes(nodes)
  local out = {}
  for i, n in ipairs(nodes) do out[i] = { x = n.x, y = n.y, wl = n.wl, wr = n.wr } end
  return out
end

local function copyStand(stand)
  return stand and { x = stand.x, y = stand.y, side = stand.side } or nil
end

local function snapshot(doc)
  if doc.map then return { def = map.copy(doc.def) } end
  local start = doc.startPoint
  return {
    nodes = copyNodes(doc.nodes),
    startPoint = start and { x = start.x, y = start.y, angle = start.angle } or nil,
    stand = copyStand(doc.stand),
  }
end

local function restore(doc, snap)
  if doc.map then
    doc.def = map.copy(snap.def)
    return
  end
  doc.nodes = copyNodes(snap.nodes)
  local start = snap.startPoint
  doc.startPoint = start and { x = start.x, y = start.y, angle = start.angle } or nil
  doc.stand = copyStand(snap.stand)
end

local function defaultNodes()
  local nodes = {}
  for i = 0, 11 do
    local a = i / 12 * math.pi * 2
    nodes[#nodes + 1] = { x = math.cos(a) * 800, y = math.sin(a) * 480, wl = 34, wr = 34 }
  end
  return nodes
end

function model.new(name)
  local doc = {
    name = name or "my_track",
    title = (name or "my track"):gsub("_", " "):upper(),
    theme = "meadow",
    scale = config.TRACK_SCALE,
    nodes = defaultNodes(),
    undo = {}, redo = {},
    dirty = false,
  }
  doc.startPoint = { x = 800, y = 0, angle = math.pi / 2 }
  return doc
end

-- Boundary tracks are converted to nodes, so any circuit can be opened.
function model.fromEntry(entry)
  local def = entry.def
  local doc = model.new(entry.name)
  doc.title = entry.title
  doc.author = entry.author or def.author
  doc.theme = def.theme or "meadow"
  doc.scale = def.scale or config.TRACK_SCALE
  doc.runoff = def.runoff
  doc.gutters = def.gutters
  doc.road = def.road
  doc.builtin = entry.builtin
  if def.nodes then
    doc.nodes = copyNodes(def.nodes)
  else
    doc.nodes = Track.new(def):toNodes(26)
  end
  local start = def.startPoint
  doc.startPoint = start and { x = start.x, y = start.y, angle = start.angle } or nil
  doc.stand = copyStand(def.stand)
  return doc
end

function model.definition(doc)
  return {
    title = doc.title, author = doc.author, theme = doc.theme, scale = doc.scale, runoff = doc.runoff,
    gutters = doc.gutters, road = doc.road, nodes = doc.nodes, startPoint = doc.startPoint, stand = doc.stand,
  }
end

-- The road's look: the one picked, or the scenery's own.
function model.roadSkin(doc)
  return environment.roadSkin(doc.theme, doc.road)
end

-- Swaps it. Back on the scenery's own, the track follows the scenery again.
function model.cycleRoad(doc)
  local other = model.roadSkin(doc) == "circuit" and "street" or "circuit"
  doc.road = other ~= environment.roadSkin(doc.theme) and other or nil
  doc.dirty = true
end

-- Call before a change. Dragging calls this once, on mouse down.
function model.checkpoint(doc)
  doc.undo[#doc.undo + 1] = snapshot(doc)
  if #doc.undo > MAX_UNDO then table.remove(doc.undo, 1) end
  doc.redo = {}
  doc.dirty = true
end

function model.undo(doc)
  local snap = table.remove(doc.undo)
  if not snap then return false end
  doc.redo[#doc.redo + 1] = snapshot(doc)
  restore(doc, snap)
  doc.dirty = true
  return true
end

function model.redo(doc)
  local snap = table.remove(doc.redo)
  if not snap then return false end
  doc.undo[#doc.undo + 1] = snapshot(doc)
  restore(doc, snap)
  doc.dirty = true
  return true
end

local function pointSegment(px, py, a, b)
  local dx, dy = b.x - a.x, b.y - a.y
  local len2 = dx * dx + dy * dy
  local u = len2 > 0 and ((px - a.x) * dx + (py - a.y) * dy) / len2 or 0
  u = math.max(0, math.min(1, u))
  local qx, qy = a.x + dx * u, a.y + dy * u
  return math.sqrt((px - qx) ^ 2 + (py - qy) ^ 2)
end

-- Which gap between nodes is this point nearest to?
function model.nearestGap(doc, x, y)
  local best, bestD = 1, math.huge
  local n = #doc.nodes
  for i = 1, n do
    local d = pointSegment(x, y, doc.nodes[i], doc.nodes[i % n + 1])
    if d < bestD then bestD, best = d, i end
  end
  return best, bestD
end

function model.nodeAt(doc, x, y, radius)
  local best, bestD = nil, radius
  for i, n in ipairs(doc.nodes) do
    local d = math.sqrt((n.x - x) ^ 2 + (n.y - y) ^ 2)
    if d < bestD then bestD, best = d, i end
  end
  return best
end

-- New nodes go into the nearest gap, taking their width from its neighbours.
function model.insertNode(doc, x, y)
  model.checkpoint(doc)
  local gap = model.nearestGap(doc, x, y)
  local a, b = doc.nodes[gap], doc.nodes[gap % #doc.nodes + 1]
  table.insert(doc.nodes, gap + 1, { x = x, y = y, wl = (a.wl + b.wl) / 2, wr = (a.wr + b.wr) / 2 })
  return gap + 1
end

function model.removeNode(doc, index)
  if #doc.nodes <= 4 then return false end
  model.checkpoint(doc)
  table.remove(doc.nodes, index)
  return true
end

function model.moveNode(doc, index, x, y)
  local n = doc.nodes[index]
  -- A stand set at this node goes with it.
  local st = doc.stand
  if st and st.x == n.x and st.y == n.y then st.x, st.y = x, y end
  n.x, n.y = x, y
end

function model.setWidth(doc, index, side, value, both)
  local n = doc.nodes[index]
  value = math.max(model.MIN_WIDTH, math.min(model.MAX_WIDTH, value))
  if side == "l" or both then n.wl = value end
  if side == "r" or both then n.wr = value end
end

function model.reverse(doc)
  model.checkpoint(doc)
  local out = {}
  for i = #doc.nodes, 1, -1 do
    local n = doc.nodes[i]
    out[#out + 1] = { x = n.x, y = n.y, wl = n.wr, wr = n.wl }
  end
  doc.nodes = out
  if doc.startPoint then doc.startPoint.angle = doc.startPoint.angle + math.pi end
  -- Driven the other way, the stand's side swaps; it stays where it stood.
  if doc.stand then doc.stand.side = doc.stand.side == "l" and "r" or "l" end
end

function model.setStart(doc, index)
  model.checkpoint(doc)
  local n = #doc.nodes
  local a, b = doc.nodes[(index - 2) % n + 1], doc.nodes[index % n + 1]
  local node = doc.nodes[index]
  doc.startPoint = { x = node.x, y = node.y, angle = math.atan2(b.y - a.y, b.x - a.x) }
end

-- The grandstand goes beside this node. Asking again at the node it's already
-- at moves it across the road, and a third time takes it away. Returns the side
-- it's on now, or nil.
function model.setStand(doc, index)
  model.checkpoint(doc)
  local node = doc.nodes[index]
  local st = doc.stand
  if st and st.x == node.x and st.y == node.y then
    if st.side == "r" then
      st.side = "l"
    else
      doc.stand = nil
    end
  else
    doc.stand = { x = node.x, y = node.y, side = "r" }
  end
  return doc.stand and doc.stand.side or nil
end

-- City maps ------------------------------------------------------------------------
-- A map document holds a map definition (src/maps/map.lua) in place of nodes.
-- Positions are metres; cells are map.CELL across.

model.MAP_SIZES = { 16, 24, 32, 48, 64 }

function model.newMap(name)
  local title = (name or "my map"):gsub("_", " "):upper()
  return { map = true, name = name or "my_map", title = title, def = map.new(nil, nil, title),
    undo = {}, redo = {}, dirty = false }
end

function model.mapFromEntry(entry)
  return { map = true, name = entry.name, title = entry.title, def = map.copy(entry.def),
    builtin = entry.builtin, undo = {}, redo = {}, dirty = false }
end

-- Paints one cell. The caller checkpoints once for a whole stroke.
function model.paint(doc, cx, cy, kind)
  local changed = map.set(doc.def, cx, cy, kind)
  if changed then
    doc.dirty = true
    if map.WATER[kind] then
      for i = #doc.def.props, 1, -1 do
        local p = doc.def.props[i]
        if map.onWater(doc.def, p.x, p.y) then table.remove(doc.def.props, i) end
      end
    end
  end
  return changed
end

-- Puts the start in this cell; tapping the cell it's already in turns it to the
-- next way the road goes.
function model.setMapStart(doc, cx, cy)
  local def = doc.def
  if not map.isRoad(def, cx, cy) then return false end
  model.checkpoint(doc)
  local s = def.start
  if s.cx == cx and s.cy == cy then
    s.heading = map.nextHeading(def, cx, cy, s.heading)
  else
    def.start = { cx = cx, cy = cy, heading = map.roadHeading(def, cx, cy) }
  end
  return true
end

function model.addProp(doc, kind, x, y)
  local list = doc.def.props
  if #list >= props.MAX then return false end
  local def = doc.def
  if map.onWater(def, x, y) then return false end
  if x < 0 or y < 0 or x > def.w * map.CELL or y > def.h * map.CELL then return false end
  model.checkpoint(doc)
  list[#list + 1] = { kind = kind, x = math.floor(x * 10 + 0.5) / 10, y = math.floor(y * 10 + 0.5) / 10, rot = 0 }
  return true
end

function model.removeProp(doc, i)
  if not doc.def.props[i] then return false end
  model.checkpoint(doc)
  table.remove(doc.def.props, i)
  return true
end

function model.turnProp(doc, i)
  local p = doc.def.props[i]
  if not p then return false end
  model.checkpoint(doc)
  p.rot = ((p.rot or 0) + 1) % 4
  return true
end

-- The next size up, round to the smallest after the biggest.
function model.resizeMap(doc)
  local def = doc.def
  local next = model.MAP_SIZES[1]
  for _, size in ipairs(model.MAP_SIZES) do
    if size > def.w then next = size break end
  end
  model.checkpoint(doc)
  map.resize(def, next, next)
  return next
end

-- Returns a built Track and any problems. A failed build is reported, never thrown.
function model.build(doc)
  local ok, track = pcall(Track.new, model.definition(doc))
  if not ok then return nil, { t("editor.cantBuild") } end
  local issues, stats = track:validate()
  for i, issue in ipairs(issues) do issues[i] = t(issue.key, issue) end
  return track, issues, stats
end

return model
