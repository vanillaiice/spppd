-- Draws each car model once into canvases, from its plan in car_plans.lua. Paint
-- is white so the sprite can be tinted to any colour; glass, lights and details
-- sit on a second layer.
local plans = require("src.render.car_plans")
local textures = require("src.render.textures")
local compat = require("src.compat")
local imageCache = require("src.image_cache")
local soundCache = require("src.sound_cache")

local sprites = {}

sprites.EXHAUST_TIPS = {
  none = {},
  center = { 0 },
  corner = { 0.55 },
  split = { -0.6, 0.6 },
  quad = { -0.74, -0.5, 0.5, 0.74 },
}


local RES = 22 -- sprite px per metre of car
local SHARPNESS = 2 -- canvases hold this many pixels for each sprite px

-- Every car's drawing, by name (src/render/car_plans.lua).
local STYLES = plans

local function chaikin(poly, passes)
  for _ = 1, passes do
    local nextPoly = {}
    for i = 1, #poly do
      local a, b = poly[i], poly[i % #poly + 1]
      nextPoly[#nextPoly + 1] = { a[1] * 0.75 + b[1] * 0.25, a[2] * 0.75 + b[2] * 0.25 }
      nextPoly[#nextPoly + 1] = { a[1] * 0.25 + b[1] * 0.75, a[2] * 0.25 + b[2] * 0.75 }
    end
    poly = nextPoly
  end
  return poly
end

-- Rounds each corner by its own radius in metres (the third number of a point,
-- or the plan's `corner`), so long edges stay straight and a nose can be sharp.
-- Chaikin can't do that: it cuts a fixed share of every edge.
local function filletOutline(points, hl, hw, corner, metres)
  local half = {}
  for i = 1, #points do half[i] = points[i] end
  for i = #points - 1, 1, -1 do half[#half + 1] = { points[i][1], -points[i][2], points[i][3] } end
  local poly = {}
  -- Two curves that each take half an edge meet on the same point, and
  -- triangulating fails on a repeated point.
  local function add(x, y)
    local last = poly[#poly] or poly[1]
    if not last or math.abs(last[1] - x) + math.abs(last[2] - y) > 1e-4 then poly[#poly + 1] = { x, y } end
  end
  local count = #half
  for i = 1, count do
    local p, a, b = half[i], half[(i - 2) % count + 1], half[i % count + 1]
    local ax, ay = (a[1] - p[1]) * hl, (a[2] - p[2]) * hw
    local bx, by = (b[1] - p[1]) * hl, (b[2] - p[2]) * hw
    local la, lb = math.sqrt(ax * ax + ay * ay), math.sqrt(bx * bx + by * by)
    local cut = math.min((p[3] or corner) * metres, la / 2, lb / 2)
    if cut <= 0 then
      add(p[1], p[2])
    else
      local sx, sy = ax / la * cut, ay / la * cut
      local ex, ey = bx / lb * cut, by / lb * cut
      for step = 0, 4 do
        local t = step / 4
        local u = 1 - t
        -- A quadratic curve with the original corner as its control point.
        local x = sx * u * u + ex * t * t
        local y = sy * u * u + ey * t * t
        add(p[1] + x / hl, p[2] + y / hw)
      end
    end
  end
  local first, last = poly[1], poly[#poly]
  if math.abs(last[1] - first[1]) + math.abs(last[2] - first[2]) <= 1e-4 then poly[#poly] = nil end
  return poly
end

local function fillPoly(poly, hl, hw, scale, ox)
  local coords = {}
  for _, p in ipairs(poly) do
    coords[#coords + 1] = (p[1] * scale) * hl + (ox or 0)
    coords[#coords + 1] = p[2] * scale * hw
  end
  local ok, tris = pcall(love.math.triangulate, coords)
  if ok then
    for _, t in ipairs(tris) do love.graphics.polygon("fill", t) end
  end
end

local function outlineCoords(poly, hl, hw, inset)
  local coords = {}
  for _, p in ipairs(poly) do
    coords[#coords + 1] = p[1] * (hl - inset)
    coords[#coords + 1] = p[2] * (hw - inset)
  end
  return coords
end

local function fillCoords(coords)
  for _, t in ipairs(love.math.triangulate(coords)) do love.graphics.polygon("fill", t) end
end

-- Bake the light into the two existing layers. Neutral highlights sit above
-- the tint so even black paint catches the sky. No shader runs during a race.
local finish
local function material(kind, hl, hw)
  finish = finish or love.graphics.newShader([[
    uniform vec2 halfSize;
    uniform float surface;
    uniform vec2 centre;
    float band(float d, float w) { return 1.0 - smoothstep(0.0, w, abs(d)); }
    vec4 effect(vec4 c, Image tex, vec2 uv, vec2 screen) {
      vec2 p = (screen - centre) / halfSize;
      float arch = cos(9.0*p.x);
      float side = abs(p.y) + .036*arch;
      float sky = p.y + .34*p.x + .08*p.x*p.x;
      if (surface < .5) {
        float shade = .98 - .12*p.y - .23*smoothstep(.62,1.0,side)
                    - .13*smoothstep(.76,1.0,abs(p.x)) + .045*arch*side;
        return vec4(c.rgb * shade, c.a);
      }
      if (surface < 1.5) {
        float rim = band(side-.77,.055) * (.13-.10*p.y);
        float shine = band(sky+.31,.32)*.085 + band(sky+.48,.042)*.075;
        return vec4(.87,.95,1.,rim + shine + .11*band(side-.85,.12));
      }
      if (surface > 2.5) {
        float lens = fract(abs(p.y)*9.);
        float facet = smoothstep(.0,.25,lens) * (1.-smoothstep(.84,1.,lens));
        vec3 base = surface > 3.5 ? vec3(1.,.12,.055) : vec3(.86,.95,1.);
        return vec4(base*(.55+.45*facet) + .32*band(lens-.34,.19), c.a);
      }
      float horizon = band(sky+.16,.5)*.24 + band(sky+.38,.043)*.24;
      float glint = band(p.x-.24*p.y-.22,.04)*.11;
      return vec4(c.rgb + vec3(.53,.81,1.)*(horizon+glint),c.a);
    }
  ]])
  local x, y = love.graphics.transformPoint(0, 0)
  local w, h = love.graphics.transformPoint(hl, hw)
  finish:send("centre", { x, y })
  finish:send("halfSize", { w-x, h-y })
  finish:send("surface", kind)
  love.graphics.setShader(finish)
end

local function drawPlanPaint(poly, hl, hw)
  material(0, hl, hw)
  love.graphics.setColor(0.49, 0.49, 0.52)
  fillCoords(outlineCoords(poly, hl, hw, 0))
  love.graphics.setColor(0.84, 0.84, 0.86)
  fillCoords(outlineCoords(poly, hl, hw, 0.9))
  love.graphics.setColor(1, 1, 1)
  fillCoords(outlineCoords(poly, hl, hw, 2.2))
end

-- The filled polygons of one plan part, in outline coordinates.
local function partPolygons(part)
  local function build(points, flip, closed)
    local poly = {}
    for i = 1, #points, 2 do poly[#poly + 1] = { points[i], points[i + 1] * flip } end
    if closed then
      for i = #points - 1, 1, -2 do poly[#poly + 1] = { points[i], -points[i + 1] } end
    end
    return chaikin(poly, part.soft or 0)
  end
  if part.solo then return { build(part.solo, 1) } end
  if part.pair then return { build(part.pair, 1), build(part.pair, -1) } end
  if part.across then return { build(part.across, 1, true) } end
  return {}
end

local function drawPart(part, hl, hw)
  if part.material then material(part.material, hl, hw) end
  love.graphics.setColor(part[1])
  for _, poly in ipairs(partPolygons(part)) do fillCoords(outlineCoords(poly, hl, hw, 0)) end
  if part.material then love.graphics.setShader() end
  if part.trace then
    love.graphics.setLineWidth(part.width or 0.8)
    for _, flip in ipairs({ 1, -1 }) do
      local coords = {}
      for i = 1, #part.trace, 2 do
        coords[#coords + 1] = part.trace[i] * hl
        coords[#coords + 1] = part.trace[i + 1] * flip * hw
      end
      love.graphics.line(coords)
    end
  end
end

local function drawDetails(style, hl, hw, poly, exhaust)
  for _, share in ipairs(sprites.EXHAUST_TIPS[exhaust or "split"]) do
    local y = hw * share
    love.graphics.setColor(.12, .13, .16)
    love.graphics.rectangle("fill", -hl-2, y-1.5, 3, 3, .5)
    love.graphics.setColor(.72, .76, .81)
    love.graphics.rectangle("fill", -hl-1.6, y-1.2, 2, 2.4, .4)
    love.graphics.setColor(.04, .045, .06)
    love.graphics.rectangle("fill", -hl-1.6, y-.78, .85, 1.56)
  end
  material(1, hl, hw)
  love.graphics.setColor(1, 1, 1)
  fillCoords(outlineCoords(poly, hl, hw, 1))
  love.graphics.setShader()
  for _, part in ipairs(style.parts) do drawPart(part, hl, hw) end
end

local function bodyOutline(style, hl, hw)
  return filletOutline(style.outline, hl, hw, style.corner, RES)
end

-- Whether there's a body of this name to draw.
function sprites.hasStyle(name)
  return STYLES[name] ~= nil
end

-- Every filled polygon of a car as flat coordinates in sprite px, for the tests.
function sprites.polygons(spec)
  local style = STYLES[spec.bodyStyle]
  local hl, hw = spec.length * RES / 2, spec.width * RES / 2
  local list = { outlineCoords(bodyOutline(style, hl, hw), hl, hw, 0) }
  for _, part in ipairs(style.parts or {}) do
    for _, poly in ipairs(partPolygons(part)) do list[#list + 1] = outlineCoords(poly, hl, hw, 0) end
  end
  return list, hl + 8, hw + 8
end

-- How far the wheels sit from where the physics puts them, in metres, and where
-- the lamps are as fractions of the half length and half width.
function sprites.layout(spec)
  local style = STYLES[spec.bodyStyle]
  return style.axleShift or 0, style.headlamp or { 0.92, 0.66 }, style.taillamp or { 1, 0.62 }
end

-- The sprites kept as PNGs (src/image_cache.lua), made once and shipped made.
local store
local function spriteStore()
  store = store or imageCache.open("sprites", { "src/render/car_sprites.lua", "src/render/car_plans.lua" })
  return store
end

-- A car's file name: its id, and what its shape depends on, so a car that's
-- reshaped or resized is drawn again.
function sprites.fileName(spec)
  local shape = string.format("%s %.4f %.4f", tostring(spec.bodyStyle), spec.length, spec.width)
  return spec.id .. "-" .. soundCache.key({ shape, spec.exhaust or "split" }):sub(1, 10)
end

-- sharpness: canvas px per sprite px, for drawing a car far bigger than a race
-- does (the app icon). Leave it out in the game.
-- How long a car's sprite is, margin and all, in metres of car: what a size
-- given for the whole sprite is measured against.
function sprites.spanOf(spec)
  return spec.length + 16 / RES
end

-- livery: the id of one to draw a layer for (src/render/liveries.lua), or nil.
function sprites.get(spec, sharpness, livery)
  sprites.cache = sprites.cache or {}
  local design = require("src.render.liveries").get(livery)
  local key = sharpness and spec.id .. "@" .. sharpness or spec.id
  if design then key = key .. "#" .. livery end
  if sprites.cache[key] then return sprites.cache[key] end
  local sharp = sharpness or SHARPNESS
  local kept = not sharpness and spriteStore()
  local name = kept and sprites.fileName(spec)

  local style = STYLES[spec.bodyStyle]
  local hl, hw = spec.length * RES / 2, spec.width * RES / 2
  local poly = bodyOutline(style, hl, hw)
  local width, height = (spec.length * RES + 16) * sharp, (spec.width * RES + 16) * sharp

  local function layer(part, draw, fresh)
    local data = kept and not fresh and kept:load(name .. "-" .. part)
    if data then
      local mipmaps = textures.canMipmap(data:getDimensions())
      local image = love.graphics.newImage(data, { mipmaps = mipmaps })
      image:setFilter("linear", "linear")
      if mipmaps then image:setMipmapFilter("linear") end
      return image
    end
    local mipmaps = textures.canMipmap(width, height)
    local canvas = love.graphics.newCanvas(width, height, { mipmaps = mipmaps and "auto" or "none" })
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.translate(width / 2, height / 2)
    love.graphics.scale(sharp)
    draw()
    love.graphics.pop()
    canvas:setFilter("linear", "linear")
    if mipmaps then canvas:setMipmapFilter("linear") end
    if kept and not fresh then kept:save(name .. "-" .. part, compat.readback(canvas)) end
    return canvas
  end

  local sprite = {
    scale = 12 / RES / sharp, -- canvas px to world px (see config.METER)
    ox = width / 2, oy = height / 2,
    ppm = RES * sharp, -- canvas px per metre of car
    paint = layer("paint", function() drawPlanPaint(poly, hl, hw) end),
    detail = layer("detail", function() drawDetails(style, hl, hw, poly, spec.exhaust) end),
    shadow = layer("shadow", function()
      for i = 1, 8 do
        love.graphics.setColor(1, 1, 1, 0.13)
        fillPoly(poly, hl, hw, 0.92 + i * 0.022)
      end
    end),
  }
  -- Liveries aren't shipped made: drawn when a car first wears one.
  if design then sprite.livery = layer("livery", function() design.draw(hl, hw) end, true) end
  sprites.cache[key] = sprite
  return sprite
end

return sprites
