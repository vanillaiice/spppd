-- A crashed car breaks up: bits of its body tear off along jagged lines and fly
-- (src/render/wreckage.lua), and what's left folds in where it hit. Behind a
-- torn-off piece the chassis shows: rails, the engine, an axle.
--
-- The sprite is drawn through a grid mesh. Each cell of the grid belongs to the
-- body or to a piece that has come off; a piece is the cells of its region not
-- already gone. Positions here are metres in the car's own frame, x forward, y
-- across, unless they say canvas px.
local damage = {}

damage.MAX_DENTS = 3
damage.MAX_PUSH = 0.6    -- metres the body can fold in at one spot
local REACH = 0.9        -- metres a full-depth dent spreads across the body
local MERGE = 0.6        -- metres: a hit this close to a dent deepens that one
local CELL = 0.2         -- metres between the mesh's vertices
local WRINKLE = 0.12     -- of a dent's push, crumpling it across
local TEAR = 0.07        -- metres a torn edge's points wander
local RIM = 0.6          -- shade of the metal along a torn edge
local WEAR = 0.28        -- shade lost where a dent is deepest; no more, or it reads as paint

-- How deep a wreck folds the car, from the speed it lost to the fence in m/s.
function damage.wreckDepth(hit)
  return math.max(0.38, math.min(damage.MAX_PUSH, 0.38 + ((hit or 15) - 15) * 0.012))
end

-- Adds a dent at lx, ly, pushed in towards the middle of the car.
function damage.dent(dents, lx, ly, depth)
  for _, d in ipairs(dents) do
    if (d.x - lx) ^ 2 + (d.y - ly) ^ 2 < MERGE * MERGE then
      d.depth = math.min(damage.MAX_PUSH, math.max(d.depth, depth) + math.min(d.depth, depth) * 0.4)
      return d
    end
  end
  local len = math.sqrt(lx * lx + ly * ly)
  local d = {
    x = lx, y = ly, depth = math.min(damage.MAX_PUSH, depth),
    dx = len > 1e-6 and -lx / len or -1, dy = len > 1e-6 and -ly / len or 0,
  }
  if #dents < damage.MAX_DENTS then
    dents[#dents + 1] = d
  else
    local shallowest = 1
    for i, other in ipairs(dents) do
      if other.depth < dents[shallowest].depth then shallowest = i end
    end
    if dents[shallowest].depth < depth then dents[shallowest] = d end
  end
  return d
end

-- How far a point of the body is pushed, in metres, and how worn it is, 0..1.
function damage.at(dents, px, py)
  local dx, dy, wear = 0, 0, 0
  for _, d in ipairs(dents) do
    local reach = REACH * (0.6 + 0.4 * d.depth / damage.MAX_PUSH)
    local f = math.exp(-((px - d.x) ^ 2 + (py - d.y) ^ 2) / (reach * reach))
    local push = d.depth * f
    dx, dy = dx + d.dx * push, dy + d.dy * push
    wear = wear + f * d.depth / damage.MAX_PUSH
  end
  local len = math.sqrt(dx * dx + dy * dy)
  if len > damage.MAX_PUSH then
    dx, dy = dx / len * damage.MAX_PUSH, dy / len * damage.MAX_PUSH
  end
  return dx, dy, math.min(1, wear)
end

-- The same small shake for a vertex every frame, so the crumple doesn't shimmer.
local function hash(i, j)
  local v = math.sin(i * 12.9898 + j * 78.233) * 43758.5453
  return v - math.floor(v) - 0.5
end

-- The pieces a car can lose. Each says whether the cell at u, v is in it, u and v
-- being shares of the half length (nose +1) and half width (y +1), r and c its
-- row and column; the hashes make the tears ragged. Corners are what a stagger
-- knocks off; an end or a half is what a wreck tears away.
local function corner(nose, side, seed)
  return function(u, v, r, c)
    local along = nose and u > 0.74 + hash(r, seed) * 0.14 or not nose and u < -0.76 + hash(r, seed) * 0.14
    local across = hash(c, seed + 1) * 0.25
    return along and (side < 0 and v < across or side > 0 and v >= across)
  end
end

damage.PIECES = {
  noseL = corner(true, -1, 1), noseR = corner(true, 1, 1),
  tailL = corner(false, -1, 3), tailR = corner(false, 1, 3),
  front = function(u, _, r) return u > 0.44 + hash(r, 5) * 0.16 end,
  rear = function(u, _, r) return u < -0.48 + hash(r, 6) * 0.16 end,
  frontHalf = function(u, _, r) return u > 0.02 + hash(r, 8) * 0.24 end,
  rearHalf = function(u, _, r) return u <= 0.02 + hash(r, 8) * 0.24 end,
}

-- The grid over a sprite for a car spec, made once per sprite.
function damage.grid(sprite, spec)
  sprite.grids = sprite.grids or {}
  local key = spec.length .. "x" .. spec.width
  if sprite.grids[key] then return sprite.grids[key] end
  local w, h = sprite.paint:getDimensions()
  local grid = {
    w = w, h = h, ppm = sprite.ppm, ox = sprite.ox, oy = sprite.oy,
    cols = math.max(4, math.ceil(w / (CELL * sprite.ppm))),
    rows = math.max(2, math.ceil(h / (CELL * sprite.ppm))),
    hl = spec.length / 2, hw = spec.width / 2,
  }
  sprite.grids[key] = grid
  return grid
end

local function cellIndex(grid, i, j)
  return j * grid.cols + i + 1
end

-- A cell's middle in car metres.
local function cellMiddle(grid, i, j)
  return ((i + 0.5) / grid.cols * grid.w - grid.ox) / grid.ppm, ((j + 0.5) / grid.rows * grid.h - grid.oy) / grid.ppm
end

-- Tears off the piece called name: every cell of its region still on the body is
-- given to it in owner (cell -> piece name). Returns those cells, and the piece's
-- middle in car metres, or nil when nothing of it was left to lose.
function damage.claim(grid, owner, name)
  local inside = damage.PIECES[name]
  local cells, sx, sy = {}, 0, 0
  for j = 0, grid.rows - 1 do
    for i = 0, grid.cols - 1 do
      local k = cellIndex(grid, i, j)
      if not owner[k] then
        local mx, my = cellMiddle(grid, i, j)
        if inside(mx / grid.hl, my / grid.hw, j, i) then
          owner[k] = name
          cells[#cells + 1] = { i = i, j = j }
          sx, sy = sx + mx, sy + my
        end
      end
    end
  end
  if not cells[1] then return nil end
  return cells, sx / #cells, sy / #cells
end

-- Whether a point in car metres sits in what has been torn off.
function damage.gone(grid, owner, x, y)
  local i = math.floor((x * grid.ppm + grid.ox) / grid.w * grid.cols)
  local j = math.floor((y * grid.ppm + grid.oy) / grid.h * grid.rows)
  if i < 0 or j < 0 or i >= grid.cols or j >= grid.rows then return false end
  return owner[cellIndex(grid, i, j)] ~= nil
end

-- One corner of the grid: where it's pushed to, in canvas px, and its colour.
-- A corner between the body and a torn-off piece is a torn edge: it wanders and
-- shows bare metal. The body and the piece work it out alike, so they match.
local function vertex(grid, dents, owner, i, j)
  local w, h, ppm = grid.w, grid.h, grid.ppm
  local u, v = i / grid.cols, j / grid.rows
  local px, py = u * w, v * h
  local dx, dy, wear = damage.at(dents, (px - grid.ox) / ppm, (py - grid.oy) / ppm)
  local shake = hash(i, j) * WRINKLE * 2
  dx, dy = dx - dy * shake, dy + dx * shake
  local shade = 1 - wear * (WEAR - shake * 1.2)
  local kept, torn = false, false
  for b = j - 1, j do
    for a = i - 1, i do
      if a >= 0 and b >= 0 and a < grid.cols and b < grid.rows then
        if owner[cellIndex(grid, a, b)] then torn = true else kept = true end
      end
    end
  end
  if kept and torn then
    dx, dy = dx + hash(i * 3, j) * TEAR * 2, dy + hash(i, j * 5) * TEAR * 2
    shade = shade * RIM
  end
  return px + dx * ppm, py + dy * ppm, u, v, shade
end

-- The grid's corners, bent by these dents.
local function vertices(grid, dents, owner)
  local verts = {}
  for j = 0, grid.rows do
    for i = 0, grid.cols do
      local x, y, u, v, shade = vertex(grid, dents, owner, i, j)
      verts[#verts + 1] = { x, y, u, v, shade, shade * 0.97, shade * 0.95, 1 }
    end
  end
  return verts
end

-- The body still on the car, bent by its dents: a mesh drawn with the sprite's
-- layers as its texture, or nil when the car is whole. An old one is reused.
function damage.mesh(grid, dents, owner, old)
  local cols = grid.cols
  local verts = vertices(grid, dents, owner)
  local map = {}
  for j = 0, grid.rows - 1 do
    for i = 0, cols - 1 do
      if not owner[cellIndex(grid, i, j)] then
        local a = j * (cols + 1) + i + 1
        local b, c, d = a + 1, a + cols + 1, a + cols + 2
        map[#map + 1], map[#map + 2], map[#map + 3] = a, b, c
        map[#map + 1], map[#map + 2], map[#map + 3] = b, d, c
      end
    end
  end
  if not map[1] then return nil end
  local mesh = old
  if not (old and old:getVertexCount() == #verts) then
    mesh = love.graphics.newMesh(verts, "triangles", "dynamic")
  else
    mesh:setVertices(verts)
  end
  mesh:setVertexMap(map)
  return mesh
end

-- A torn-off piece as its own mesh, its middle at the origin. Returns it and
-- that middle in canvas px.
function damage.pieceMesh(grid, dents, owner, cells)
  local corners = {}
  local function at(i, j)
    local k = j * (grid.cols + 1) + i + 1
    if not corners[k] then corners[k] = { vertex(grid, dents, owner, i, j) } end
    return corners[k]
  end
  local sx, sy = 0, 0
  for _, cell in ipairs(cells) do
    local p = at(cell.i, cell.j)
    sx, sy = sx + p[1], sy + p[2]
  end
  local cx, cy = sx / #cells + grid.w / grid.cols / 2, sy / #cells + grid.h / grid.rows / 2
  local verts = {}
  local function put(p)
    verts[#verts + 1] = { p[1] - cx, p[2] - cy, p[3], p[4], p[5], p[5] * 0.97, p[5] * 0.95, 1 }
  end
  for _, cell in ipairs(cells) do
    local a, b = at(cell.i, cell.j), at(cell.i + 1, cell.j)
    local c, d = at(cell.i, cell.j + 1), at(cell.i + 1, cell.j + 1)
    put(a); put(b); put(c)
    put(b); put(d); put(c)
  end
  return love.graphics.newMesh(verts, "triangles", "static"), cx, cy
end

-- Chassis metal, and the darker engine and axle castings.
local FRAME = { 0.46, 0.46, 0.5 }
local FRAME_EDGE = { 0.68, 0.68, 0.72 }
local CASTING = { 0.25, 0.24, 0.24 }

local function bar(x0, x1, y, width)
  love.graphics.rectangle("fill", math.min(x0, x1), y - width / 2, math.abs(x1 - x0), width)
end

local function rails(x0, x1, hw, M)
  local width = 0.13 * M
  for _, side in ipairs({ -1, 1 }) do
    love.graphics.setColor(FRAME)
    bar(x0, x1, side * hw * 0.45, width)
    love.graphics.setColor(FRAME_EDGE)
    bar(x0, x1, side * hw * 0.45 - width * 0.3, width * 0.25)
  end
end

local function block(x0, x1, hw, share, M)
  love.graphics.setColor(CASTING)
  love.graphics.rectangle("fill", math.min(x0, x1), -hw * share, math.abs(x1 - x0), hw * share * 2, 0.08 * M)
  love.graphics.setColor(FRAME)
  love.graphics.rectangle("line", math.min(x0, x1), -hw * share, math.abs(x1 - x0), hw * share * 2, 0.08 * M)
end

-- What shows behind the pieces that have gone (a list of names), drawn in world
-- px in the car's frame under its body, which hides all of it but the holes.
-- hl, hw are the car's half length and width in world px; M is px per metre.
function damage.drawFrame(missing, hl, hw, M)
  love.graphics.setLineWidth(0.05 * M)
  for _, name in ipairs(missing) do
    if name == "front" then
      rails(hl * 0.3, hl * 0.8, hw, M)
      block(hl * 0.48, hl * 0.76, hw, 0.34, M)
    elseif name == "rear" then
      rails(-hl * 0.34, -hl * 0.82, hw, M)
      love.graphics.setColor(CASTING)
      love.graphics.rectangle("fill", -hl * 0.68, -hw * 0.7, hl * 0.1, hw * 1.4)
      block(-hl * 0.56, -hl * 0.74, hw, 0.18, M)
    elseif name == "frontHalf" then
      rails(-hl * 0.1, hl * 0.32, hw, M)
    elseif name == "rearHalf" then
      rails(hl * 0.1, -hl * 0.32, hw, M)
    else
      -- A corner: the end of a rail, and the crash bar it held.
      local nose = name:sub(1, 4) == "nose"
      local side = name:sub(-1) == "L" and -1 or 1
      local x0, x1 = nose and hl * 0.66 or -hl * 0.68, nose and hl * 0.92 or -hl * 0.94
      love.graphics.setColor(FRAME)
      bar(x0, x1, side * hw * 0.45, 0.13 * M)
      love.graphics.rectangle("fill", x1 - 0.06 * M, side > 0 and 0 or -hw * 0.7, 0.12 * M, hw * 0.7)
    end
  end
end

return damage
