-- Draws the app icon with the game's own car art: `love . --icon <take> <out.png>
-- [size] [zoom] [mono]`. bin/icons makes every size the platforms need from it.
-- A car drifts out of a right-hander on boost: the nose points out of the turn,
-- the tail hangs out, the fronts countersteer, smoke and rubber trail behind.
local garage = require("src.entities.garage")
local sprites = require("src.render.car_sprites")
local textures = require("src.render.textures")
local config = require("src.config")

local M = config.METER

local TAKES = {
  -- APEX, white on a hot red-orange, black road.
  apex = { car = "apex", bgA = { 0.99, 0.36, 0.12 }, bgB = { 0.86, 0.10, 0.20 }, road = { 0.13, 0.12, 0.17 },
    kerbA = { 0.98, 0.98, 0.96 }, kerbB = { 0.08, 0.08, 0.10 } },
  -- ROCKET, yellow on electric blue.
  rocket = { car = "rocket", bgA = { 0.12, 0.42, 0.98 }, bgB = { 0.18, 0.12, 0.62 }, road = { 0.12, 0.12, 0.2 },
    kerbA = { 0.98, 0.98, 0.96 }, kerbB = { 0.93, 0.13, 0.18 } },
  -- SMILEY, red on mint.
  smiley = { car = "smiley", bgA = { 0.25, 0.92, 0.72 }, bgB = { 0.05, 0.62, 0.55 }, road = { 0.16, 0.17, 0.24 },
    kerbA = { 0.98, 0.98, 0.96 }, kerbB = { 0.93, 0.13, 0.18 } },
  -- WEDGE, red on night violet.
  wedge = { car = "wedge", bgA = { 0.42, 0.16, 0.86 }, bgB = { 0.12, 0.05, 0.32 }, road = { 0.08, 0.07, 0.14 },
    kerbA = { 0.98, 0.82, 0.12 }, kerbB = { 0.08, 0.08, 0.10 } },
}

local CAR_ANGLE = -0.45   -- radians: the nose, up and to the right
local TRAVEL = -1.0       -- where the car is actually going
local STEER = TRAVEL - CAR_ANGLE + 0.15  -- fronts pointed into the slide
local CAR_X, CAR_Y = 0.35, 0.2  -- metres from the middle

local function rotate(x, y, a)
  local c, s = math.cos(a), math.sin(a)
  return x * c - y * s, x * s + y * c
end

-- A wheel's path back through the corner: heading turns the other way going back.
local function trail(x, y, length)
  local pts = { x, y }
  local heading = TRAVEL
  local step = 0.12
  for _ = 1, math.floor(length / step) do
    heading = heading - 0.013
    x, y = x - math.cos(heading) * step, y - math.sin(heading) * step
    pts[#pts + 1], pts[#pts + 2] = x, y
  end
  return pts
end

local function wheels(spec)
  local shift = sprites.layout(spec)
  local front = spec.wheelbase * (1 - spec.weightFront)
  local rear = -spec.wheelbase * spec.weightFront
  local t = spec.track / 2
  return {
    { x = front + shift, y = -t, front = true }, { x = front + shift, y = t, front = true },
    { x = rear + shift, y = -t }, { x = rear + shift, y = t },
  }
end

local function toWorld(lx, ly)
  local x, y = rotate(lx, ly, CAR_ANGLE)
  return CAR_X + x, CAR_Y + y
end

local function drawBackground(take, half)
  -- A soft diagonal fade between the two colours.
  local mesh = love.graphics.newMesh({
    { -half, -half, 0, 0, take.bgA[1], take.bgA[2], take.bgA[3], 1 },
    { half, -half, 0, 0, take.bgA[1], take.bgA[2], take.bgA[3], 1 },
    { half, half, 0, 0, take.bgB[1], take.bgB[2], take.bgB[3], 1 },
    { -half, half, 0, 0, take.bgB[1], take.bgB[2], take.bgB[3], 1 },
  }, "fan", "static")
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(mesh)
end

-- The road the car is on: a band along its path through the corner, kerbed on
-- both edges, running off the icon both ways.
local ROAD, KERB = 5.2, 0.8  -- m

local function roadLine()
  -- Back to where it starts, then forward along the same curve, in one go.
  local back = trail(CAR_X, CAR_Y, 12)
  local x, y = back[#back - 1], back[#back]
  local heading = TRAVEL - 0.013 * 100
  local line = { x, y }
  for _ = 1, 200 do
    heading = heading + 0.013
    x, y = x + math.cos(heading) * 0.12, y + math.sin(heading) * 0.12
    line[#line + 1], line[#line + 2] = x, y
  end
  return line
end

-- Quads between two offsets from the line, every other block in the second colour
-- when `alt` is given.
local function band(line, from, to, colour, alt, block)
  local verts = {}
  local n = #line / 2
  local run, total = true, 0
  for i = 1, n - 1 do
    local x1, y1, x2, y2 = line[i * 2 - 1], line[i * 2], line[i * 2 + 1], line[i * 2 + 2]
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0 then
      local nx, ny = -dy / len, dx / len
      total = total + len
      if block and total > block then total, run = 0, not run end
      local c = (alt and not run) and alt or colour
      local function v(x, y) verts[#verts + 1] = { x, y, 0, 0, c[1], c[2], c[3], 1 } end
      -- A little overlap so the joins don't show.
      local ex, ey = dx / len * 0.02, dy / len * 0.02
      local a1x, a1y = x1 + nx * from - ex, y1 + ny * from - ey
      local b1x, b1y = x1 + nx * to - ex, y1 + ny * to - ey
      local a2x, a2y = x2 + nx * from + ex, y2 + ny * from + ey
      local b2x, b2y = x2 + nx * to + ex, y2 + ny * to + ey
      v(a1x, a1y) v(b1x, b1y) v(b2x, b2y)
      v(a1x, a1y) v(b2x, b2y) v(a2x, a2y)
    end
  end
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(love.graphics.newMesh(verts, "triangles", "static"))
end

local function drawRoad(take)
  local line = roadLine()
  local h = ROAD / 2
  band(line, -h, h, take.road)
  band(line, -h - KERB, -h, take.kerbA, take.kerbB, 1.1)
  band(line, h, h + KERB, take.kerbA, take.kerbB, 1.1)
end

local function drawSkids(spec)
  love.graphics.setColor(0.02, 0.02, 0.03, 0.55)
  love.graphics.setLineWidth(0.26)
  love.graphics.setLineJoin("bevel")
  for _, w in ipairs(wheels(spec)) do
    local x, y = toWorld(w.x, w.y)
    love.graphics.line(trail(x, y, w.front and 5 or 8))
  end
end

local function drawSmoke(spec, alpha)
  local blob = textures.smoke
  local size = blob:getWidth()
  local rng = love.math.newRandomGenerator(7)
  for _, w in ipairs(wheels(spec)) do
    if not w.front then
      local x, y = toWorld(w.x, w.y)
      local pts = trail(x, y, 6)
      for i = 1, #pts / 2, 3 do
        local px, py = pts[i * 2 - 1], pts[i * 2]
        local t = i / (#pts / 2)
        local r = 0.7 + t * 2.4
        -- Thrown out wide of the corner and back, as it slows.
        px, py = px - t * 1.2 + rng:random() * 0.4, py + t * 0.5 + rng:random() * 0.4
        love.graphics.setColor(1, 1, 1, alpha * (0.42 - t * 0.34))
        love.graphics.draw(blob, px, py, rng:random() * 6, r * 2 / size, r * 2 / size, size / 2, size / 2)
      end
    end
  end
end

local TIPS = { none = {}, center = { 0 }, corner = { 0.55 }, split = { -0.6, 0.6 }, quad = { -0.74, -0.5, 0.5, 0.74 } }

-- Boost as the game shows it (src/vfx_manager.lua's air): a short jet of pale
-- air from each tailpipe, swelling and fading as it leaves. No fire: that's a
-- cheat, and the icon shows what every player sees.
local function drawAir(spec)
  local tips = TIPS[spec.exhaust] or TIPS.split
  local blob = textures.smoke
  local size = blob:getWidth()
  local back = CAR_ANGLE + math.pi
  local rng = love.math.newRandomGenerator(11)
  for _, share in ipairs(tips) do
    local x, y = toWorld(-spec.length / 2 + 0.1, share * spec.width / 2)
    for k = 0, 6 do
      local t = k / 6
      local d = 0.1 + t * 1.6
      local r = 0.14 + t * 0.4
      local side = (rng:random() - 0.5) * 0.25 * t
      local px = x + math.cos(back) * d - math.sin(back) * side
      local py = y + math.sin(back) * d + math.cos(back) * side
      love.graphics.setColor(0.9, 0.94, 1, 0.55 * (1 - t) + 0.06)
      love.graphics.draw(blob, px, py, rng:random() * 6, r * 2 / size, r * 2 / size, size / 2, size / 2)
    end
  end
end

local function drawCar(spec, mono)
  local sprite = sprites.get(spec, 8)
  local scale = sprite.scale / M
  love.graphics.push()
  love.graphics.translate(CAR_X, CAR_Y)
  love.graphics.rotate(CAR_ANGLE)
  if not mono then
    -- Shadow thrown down and right, as by the game's day sun.
    love.graphics.setColor(0, 0, 0, 0.38)
    love.graphics.draw(sprite.shadow, 0.28, 0.42, 0, scale * 1.05, scale * 1.05, sprite.ox, sprite.oy)
  end
  for _, w in ipairs(wheels(spec)) do
    love.graphics.push()
    love.graphics.translate(w.x, w.y)
    if w.front then love.graphics.rotate(STEER) end
    if mono then love.graphics.setColor(1, 1, 1) else love.graphics.setColor(0.03, 0.03, 0.035) end
    love.graphics.rectangle("fill", -0.34, -0.13, 0.68, 0.26, 0.17)
    love.graphics.pop()
  end
  local c = mono and { 1, 1, 1 } or spec.color
  love.graphics.setColor(c[1], c[2], c[3])
  love.graphics.draw(sprite.paint, 0, 0, 0, scale, scale, sprite.ox, sprite.oy)
  if not mono then
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(sprite.detail, 0, 0, 0, scale, scale, sprite.ox, sprite.oy)
  end
  love.graphics.pop()
end

-- size: pixels. zoom: 1 fills the icon with the car; less leaves room round it,
-- as an adaptive icon's mask needs. layer: "full", "back" (no car), "car"
-- (only the car and its boost air, on clear) or "mono" (a white silhouette).
local function render(name, size, zoom, layer)
  local take = TAKES[name]
  assert(take, "no take " .. tostring(name))
  local spec = garage.byId(take.car)
  local canvas = love.graphics.newCanvas(size, size, { msaa = 8 })
  love.graphics.push("all")
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.translate(size / 2, size / 2)
  -- The icon spans 7.6 m at zoom 1.
  local ppm = size / 7.6 * zoom
  love.graphics.scale(ppm)
  local half = size / 2 / ppm
  if layer == "full" or layer == "back" then
    drawBackground(take, half)
    drawRoad(take)
    drawSkids(spec)
    drawSmoke(spec, 1)
  end
  if layer == "full" or layer == "car" then
    drawAir(spec)
    drawCar(spec, false)
  end
  if layer == "mono" then drawCar(spec, true) end
  love.graphics.pop()
  -- Multisampled canvases can't be read back, so copy it to a plain one.
  local plain = love.graphics.newCanvas(size, size)
  love.graphics.push("all")
  love.graphics.setCanvas(plain)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.draw(canvas)
  love.graphics.pop()
  return plain:newImageData()
end

return function(args)
  local i = 1
  while args[i] ~= "--icon" do i = i + 1 end
  local name, out = args[i + 1], args[i + 2]
  local size = tonumber(args[i + 3]) or 1024
  local zoom = tonumber(args[i + 4]) or 1
  local layer = args[i + 5] or "full"
  textures.load()
  local data = render(name, size, zoom, layer)
  local file = data:encode("png")
  local f = assert(io.open(out, "wb"))
  f:write(file:getString())
  f:close()
end
