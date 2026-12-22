-- City maps: a grid of 40 m cells, each road, building, park, plaza or water. Road
-- cells join up by themselves: each one's shape (dead end, straight, corner, T
-- or crossing) comes from which of its four neighbours are road too, so a map
-- is painted, never pieced together, and nothing has to close into a lap.
--
-- Pure, like src/sim/track: no LÖVE here, so it runs under plain LuaJIT. Maps
-- are plain text (see map.parse); positions in a map file are metres from the
-- map's top left corner, and map.build turns them into world px.
local config = require("src.config")
local t = require("src.text")
local props = require("src.sim.props")

local map = {}

local M = config.METER
local floor, max, min, pi = math.floor, math.max, math.min, math.pi

map.CELL = 40            -- metres
map.ROAD_HALF = 10       -- metres either side of a road's middle: two lanes each way
map.MIN_SIZE = 4
map.MAX_SIZE = 64
map.NEW_SIZE = 24
map.MAX_TITLE = 24

map.ROAD, map.BUILDING, map.PARK, map.PLAZA = "#", "B", ".", "="
local KINDS = { ["#"] = "road", B = "building", ["."] = "park", ["="] = "plaza" }
map.LAKE, map.QUAY, map.COAST = "L", "Q", "C"
map.WATER = { L = "lake", Q = "quay", C = "coast" }
for cell, name in pairs(map.WATER) do KINDS[cell] = name end
map.KINDS = KINDS

-- Neighbour bits, for a road cell's shape.
map.N, map.E, map.S, map.W = 1, 2, 4, 8
-- Headings count quarter turns clockwise from east, as y grows down the screen.
local HEADING_BIT = { [0] = map.E, map.S, map.W, map.N }

local function index(def, cx, cy)
  return cy * def.w + cx + 1
end

function map.at(def, cx, cy)
  if cx < 0 or cy < 0 or cx >= def.w or cy >= def.h then return nil end
  return def.cells[index(def, cx, cy)]
end

function map.set(def, cx, cy, kind)
  if cx < 0 or cy < 0 or cx >= def.w or cy >= def.h or not KINDS[kind] then return false end
  local i = index(def, cx, cy)
  if def.cells[i] == kind then return false end
  def.cells[i] = kind
  return true
end

function map.isRoad(def, cx, cy)
  return map.at(def, cx, cy) == map.ROAD
end

-- Which neighbours of a road cell are road: N 1, E 2, S 4, W 8.
function map.mask(def, cx, cy)
  local m = 0
  if map.isRoad(def, cx, cy - 1) then m = m + map.N end
  if map.isRoad(def, cx + 1, cy) then m = m + map.E end
  if map.isRoad(def, cx, cy + 1) then m = m + map.S end
  if map.isRoad(def, cx - 1, cy) then m = m + map.W end
  return m
end

-- What a mask makes: none, deadend, straight, corner, tee or cross.
function map.shape(mask)
  local n = 0
  for _, bit in ipairs({ 1, 2, 4, 8 }) do
    if mask % (bit * 2) >= bit then n = n + 1 end
  end
  if n == 0 then return "none" end
  if n == 1 then return "deadend" end
  if n == 2 then return (mask == 5 or mask == 10) and "straight" or "corner" end
  if n == 3 then return "tee" end
  return "cross"
end

function map.hasBit(mask, bit)
  return mask % (bit * 2) >= bit
end

-- A new map: a grid of city blocks three cells across, ringed by road, so it's
-- something to drive from the start and the painting is in the changing of it.
function map.new(w, h, title)
  w, h = w or map.NEW_SIZE, h or map.NEW_SIZE
  local def = { title = title or "MY MAP", w = w, h = h, cells = {}, props = {} }
  for cy = 0, h - 1 do
    for cx = 0, w - 1 do
      local road = cx % 4 == 0 or cy % 4 == 0 or cx == w - 1 or cy == h - 1
      def.cells[index(def, cx, cy)] = road and map.ROAD or map.BUILDING
    end
  end
  def.start = { cx = 0, cy = 2, heading = 3 }
  return def
end

-- A copy to change: undo keeps these.
function map.copy(def)
  local out = { title = def.title, w = def.w, h = def.h, cells = {}, props = {} }
  for i, c in ipairs(def.cells) do out.cells[i] = c end
  for i, p in ipairs(def.props) do out.props[i] = { kind = p.kind, x = p.x, y = p.y, rot = p.rot } end
  out.start = { cx = def.start.cx, cy = def.start.cy, heading = def.start.heading }
  return out
end

-- Grows or shrinks a map from its bottom right. New cells are buildings; props
-- and the start that fall off are dropped and moved.
function map.resize(def, w, h)
  w, h = max(map.MIN_SIZE, min(map.MAX_SIZE, w)), max(map.MIN_SIZE, min(map.MAX_SIZE, h))
  local cells = {}
  for cy = 0, h - 1 do
    for cx = 0, w - 1 do
      cells[cy * w + cx + 1] = map.at(def, cx, cy) or map.BUILDING
    end
  end
  def.w, def.h, def.cells = w, h, cells
  local kept = {}
  for _, p in ipairs(def.props) do
    if p.x < w * map.CELL and p.y < h * map.CELL then kept[#kept + 1] = p end
  end
  def.props = kept
  local s = def.start
  s.cx, s.cy = min(s.cx, w - 1), min(s.cy, h - 1)
end

function map.onWater(def, x, y)
  return map.WATER[map.at(def, floor(x / map.CELL), floor(y / map.CELL))] ~= nil
end

-- Problems that stop a map being driven, or nil. The start must be on a road.
function map.check(def)
  if not map.isRoad(def, def.start.cx, def.start.cy) then return t("editor.startOffRoad") end
  return nil
end

-- The start's heading, turned to the next way the road goes from that cell.
-- With nowhere to go it turns a quarter.
function map.nextHeading(def, cx, cy, heading)
  local mask = map.mask(def, cx, cy)
  for k = 1, 4 do
    local h = (heading + k) % 4
    if map.hasBit(mask, HEADING_BIT[h]) then return h end
  end
  return (heading + 1) % 4
end

-- The way a road from this cell most naturally points, for a new start.
function map.roadHeading(def, cx, cy)
  local mask = map.mask(def, cx, cy)
  for _, h in ipairs({ 3, 0, 1, 2 }) do
    if map.hasBit(mask, HEADING_BIT[h]) then return h end
  end
  return 3
end

-- Text ---------------------------------------------------------------------------

function map.encode(def)
  local lines = {
    "map 1",
    "title " .. def.title,
    string.format("size %d %d", def.w, def.h),
    string.format("start %d %d %d", def.start.cx, def.start.cy, def.start.heading),
  }
  for cy = 0, def.h - 1 do
    local row = {}
    for cx = 0, def.w - 1 do row[#row + 1] = def.cells[index(def, cx, cy)] end
    lines[#lines + 1] = "row " .. table.concat(row)
  end
  for _, p in ipairs(def.props) do
    lines[#lines + 1] = string.format("prop %s %.1f %.1f %d", p.kind, p.x, p.y, p.rot or 0)
  end
  return table.concat(lines, "\n") .. "\n"
end

map.MAX_BYTES = 80000

local function cleanTitle(text)
  text = (text or ""):upper():gsub("[^%w ]", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return text:sub(1, map.MAX_TITLE)
end
map.cleanTitle = cleanTitle

-- Reads a map's text. Returns the map, or nil and why. Lines it doesn't know are
-- skipped, so a later game's maps still open here.
function map.parse(text)
  if type(text) ~= "string" or #text > map.MAX_BYTES then return nil, "too big" end
  local def = { props = {}, cells = {} }
  local rows = {}
  local version
  for line in text:gmatch("[^\r\n]+") do
    local key, rest = line:match("^(%a+)%s*(.-)%s*$")
    if key == "map" then
      version = tonumber(rest)
    elseif key == "title" then
      def.title = cleanTitle(rest)
    elseif key == "size" then
      local w, h = rest:match("^(%d+) (%d+)$")
      def.w, def.h = tonumber(w), tonumber(h)
    elseif key == "start" then
      local cx, cy, h = rest:match("^(%d+) (%d+) (%d)$")
      if not cx or tonumber(h) > 3 then return nil, "bad start" end
      def.start = { cx = tonumber(cx), cy = tonumber(cy), heading = tonumber(h) }
    elseif key == "row" then
      rows[#rows + 1] = rest
    elseif key == "prop" then
      local p, why = props.decode(rest)
      if not p then return nil, why end
      if #def.props >= props.MAX then return nil, "too many props" end
      def.props[#def.props + 1] = p
    end
  end
  if version ~= 1 then return nil, "not a map" end
  local w, h = def.w, def.h
  if not w or w < map.MIN_SIZE or h < map.MIN_SIZE or w > map.MAX_SIZE or h > map.MAX_SIZE then
    return nil, "bad size"
  end
  if #rows ~= h then return nil, "wrong number of rows" end
  for cy, row in ipairs(rows) do
    if #row ~= w then return nil, "row " .. cy .. " is the wrong length" end
    for cx = 1, w do
      local c = row:sub(cx, cx)
      if not KINDS[c] then return nil, "unknown cell '" .. c .. "'" end
      def.cells[(cy - 1) * w + cx] = c
    end
  end
  if not def.start or def.start.cx >= w or def.start.cy >= h then return nil, "bad start" end
  for _, p in ipairs(def.props) do
    if p.x < 0 or p.y < 0 or p.x > w * map.CELL or p.y > h * map.CELL then return nil, "prop off the map" end
  end
  if not def.title or def.title == "" then def.title = "MAP" end
  return def
end

-- Building ------------------------------------------------------------------------

-- A small, fixed hash, so a map looks the same every time it's built.
local function hash(a, b, c)
  local h = (a * 73856093 + b * 19349663 + (c or 0) * 83492791) % 2147483647
  h = (h * 1103515245 + 12345) % 2147483648
  return h / 2147483648
end
map.hash = hash

local function solid(cell)
  return cell == map.BUILDING or map.WATER[cell] ~= nil
end

-- Buildings and water merged into as few rectangles as it takes, for the physics: in cells.
function map.blocks(def)
  local done, out = {}, {}
  for cy = 0, def.h - 1 do
    for cx = 0, def.w - 1 do
      local i = index(def, cx, cy)
      if solid(def.cells[i]) and not done[i] then
        local w = 1
        while cx + w < def.w and solid(def.cells[index(def, cx + w, cy)])
          and not done[index(def, cx + w, cy)] do
          w = w + 1
        end
        local h = 1
        while cy + h < def.h do
          local full = true
          for k = 0, w - 1 do
            local j = index(def, cx + k, cy + h)
            if not solid(def.cells[j]) or done[j] then full = false break end
          end
          if not full then break end
          h = h + 1
        end
        for y = cy, cy + h - 1 do
          for x = cx, cx + w - 1 do done[index(def, x, y)] = true end
        end
        out[#out + 1] = { cx = cx, cy = cy, w = w, h = h }
      end
    end
  end
  return out
end

local Built = {}
Built.__index = Built

-- What the tyres are on: grass in a park, asphalt anywhere else (road and
-- pavement drive alike). Matches Track:surfaceAt, so a car can't tell them apart.
function Built:surfaceAt(x, y)
  local c = map.at(self.def, floor(x / self.cell), floor(y / self.cell))
  if c == map.PARK then return "grass", nil end
  return "asphalt", nil
end

function Built:cellAt(x, y)
  local cx, cy = floor(x / self.cell), floor(y / self.cell)
  return cx, cy, map.at(self.def, cx, cy)
end

-- Where a car starts: the middle of the start cell, on the right of the road,
-- pointing the way the start says.
local function spawnOf(def, cell)
  local s = def.start
  local a = s.heading * pi / 2
  local x, y = (s.cx + 0.5) * cell, (s.cy + 0.5) * cell
  -- Keep right: a lane's width off the middle.
  local lane = map.ROAD_HALF / 2 * M
  return { x = x - math.sin(a) * lane, y = y + math.cos(a) * lane, angle = a }
end
map.spawnOf = spawnOf

-- Trees in a park: a few to a cell, kept off its middle, the same every time.
local function parkTrees(cx, cy, cell)
  local out = {}
  local n = 2 + floor(hash(cx, cy, 1) * 3)
  for k = 1, n do
    local u, v = hash(cx, cy, k * 2), hash(cx, cy, k * 2 + 1)
    out[#out + 1] = { x = (cx + 0.12 + u * 0.76) * cell, y = (cy + 0.12 + v * 0.76) * cell, s = 0.8 + hash(cx, k, cy) * 0.5 }
  end
  return out
end

-- Street lamps: one per road cell, on the pavement, sides taking turns.
local function lampOf(def, cx, cy, cell)
  local mask = map.mask(def, cx, cy)
  local x, y = (cx + 0.5) * cell, (cy + 0.5) * cell
  local off = (map.ROAD_HALF + 2.5) * M
  local flip = (cx + cy) % 2 == 0 and 1 or -1
  local shape = map.shape(mask)
  if shape == "straight" and map.hasBit(mask, map.N) then return { x = x + off * flip, y = y } end
  if shape == "straight" then return { x = x, y = y + off * flip } end
  -- A junction or a bend: at a corner of the crossing.
  return { x = x + off * flip, y = y + off * flip }
end

-- Everything a race and a renderer need from a map, in world px.
function map.build(def)
  local cell = map.CELL * M
  local self = setmetatable({ def = def, title = def.title, cell = cell, w = def.w, h = def.h }, Built)
  self.trunk = props.TRUNK * M
  self.bounds = { minX = 0, minY = 0, maxX = def.w * cell, maxY = def.h * cell }
  self.spawn = spawnOf(def, cell)
  self.blocks = {}
  for _, b in ipairs(map.blocks(def)) do
    self.blocks[#self.blocks + 1] = { x = b.cx * cell, y = b.cy * cell, w = b.w * cell, h = b.h * cell }
  end
  self.roads, self.trees, self.lamps = {}, {}, {}
  for cy = 0, def.h - 1 do
    for cx = 0, def.w - 1 do
      local c = map.at(def, cx, cy)
      if c == map.ROAD then
        local mask = map.mask(def, cx, cy)
        self.roads[#self.roads + 1] = { cx = cx, cy = cy, mask = mask, shape = map.shape(mask) }
        self.lamps[#self.lamps + 1] = lampOf(def, cx, cy, cell)
      elseif c == map.PARK then
        for _, t in ipairs(parkTrees(cx, cy, cell)) do self.trees[#self.trees + 1] = t end
      end
    end
  end
  local dry = {}
  for _, p in ipairs(def.props) do
    if not map.onWater(def, p.x, p.y) then dry[#dry + 1] = p end
  end
  self.props = props.layout(dry, M)
  -- A placed tree is a park tree like any other.
  for _, t in ipairs(self.props.trees) do self.trees[#self.trees + 1] = { x = t.x, y = t.y, s = 1 } end
  return self
end

return map
