-- Each car model as sprites: somebody's art where assets/ has it (src/assets.lua),
-- otherwise drawn once into canvases, from its plan in car_plans.lua. Paint
-- is white so the sprite can be tinted to any colour; glass, lights and details
-- sit on a second layer.
local plans = require("src.render.car_plans")
local look = require("src.render.car_look")
local textures = require("src.render.textures")
local compat = require("src.compat")
local imageCache = require("src.image_cache")
local soundCache = require("src.sound_cache")
local assets = require("src.assets")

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

-- The edge falls away evenly all round, nose and flanks alike.
local function drawPlanPaint(poly, hl, hw)
  local dark, soft = look.edgeDark, look.edgeSoft
  -- What's clear round the body has its edge's colour: black would bleed into the
  -- edge as the sprite is scaled down, a dark line of its own.
  love.graphics.clear(dark, dark, math.min(1, dark + 0.02), 0)
  love.graphics.setColor(dark, dark, math.min(1, dark + 0.02))
  fillCoords(outlineCoords(poly, hl, hw, 0))
  love.graphics.setColor(soft, soft, math.min(1, soft + 0.02))
  fillCoords(outlineCoords(poly, hl, hw, look.edgeWidth))
  love.graphics.setColor(1, 1, 1)
  fillCoords(outlineCoords(poly, hl, hw, math.max(look.edgeWidth, look.edgeFade)))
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

-- Bake the lens facets once, aligned to the car's centre line.
local lensShader
local function drawPart(part, hl, hw)
  if part.lens then
    lensShader = lensShader or love.graphics.newShader([[
      uniform float centre;
      uniform float radius;
      vec4 effect(vec4 c, Image tex, vec2 uv, vec2 screen) {
        float lens = fract(abs(screen.y - centre) * 9.0 / radius);
        float facet = smoothstep(0.0, 0.25, lens) * (1.0 - smoothstep(0.84, 1.0, lens));
        float glint = 1.0 - smoothstep(0.0, 0.19, abs(lens - 0.34));
        return vec4(c.rgb * (0.55 + 0.45 * facet) + 0.32 * glint, c.a);
      }
    ]])
    local _, y = love.graphics.transformPoint(0, 0)
    local _, edge = love.graphics.transformPoint(0, hw)
    lensShader:send("centre", y)
    lensShader:send("radius", edge - y)
    love.graphics.setShader(lensShader)
  end
  local color, alpha = part[1], part[1][4]
  if color.sheen then alpha = look.glass elseif color.light and part.solo then alpha = alpha * look.patches end
  love.graphics.setColor(color[1], color[2], color[3], alpha)
  for _, poly in ipairs(partPolygons(part)) do fillCoords(outlineCoords(poly, hl, hw, 0)) end
  if part.lens then love.graphics.setShader() end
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

local function drawDetails(style, hl, hw, exhaust)
  for _, share in ipairs(sprites.EXHAUST_TIPS[exhaust or "split"]) do
    local y = hw * share
    love.graphics.setColor(.12, .13, .16)
    love.graphics.rectangle("fill", -hl-2, y-1.5, 3, 3, .5)
    love.graphics.setColor(.72, .76, .81)
    love.graphics.rectangle("fill", -hl-1.6, y-1.2, 2, 2.4, .4)
    love.graphics.setColor(.04, .045, .06)
    love.graphics.rectangle("fill", -hl-1.6, y-.78, .85, 1.56)
  end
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

-- How far the wheels sit from where the physics puts them, and how wide they're
-- drawn, in metres.
function sprites.layout(spec)
  local style = STYLES[spec.bodyStyle]
  return style.axleShift or 0, style.wheelWidth or 0.26
end

-- Where fire and light come out of a car, in metres from its middle, forward and to
-- the right: { tips, head, tail, reverse, brake }. tips has every tailpipe's end; head,
-- tail and reverse are the left lamp and the right one; brake is the lamp up in the
-- middle, on a car that has it. They come from the car's points.json, and a car
-- without one gets the usual places.
local TIP_BEHIND = 0.1  -- past the back bumper
function sprites.points(spec)
  local found = assets.carPoints(spec)
  local hl, hw = spec.length / 2, spec.width / 2
  local tips = {}
  if found and spec.exhaust ~= "none" then
    for i, pipe in ipairs(found.exhaust) do
      -- piece: what a crash knocks it off with (src/render/car_pieces.lua).
      tips[i] = { pipe.at[1], -pipe.at[2], piece = pipe.name and pipe.name:gsub("_tip", ""):gsub("_%d+$", "") }
    end
  end
  if not tips[1] then
    for i, share in ipairs(sprites.EXHAUST_TIPS[spec.exhaust or "split"] or sprites.EXHAUST_TIPS.split) do
      tips[i] = { -hl - TIP_BEHIND, share * hw }
    end
  end
  local function pair(name, x, y)
    local left, right = found and found[name .. "_left"], found and found[name .. "_right"]
    if left and right then
      return { { left.at[1], -left.at[2] }, { right.at[1], -right.at[2] } }
    end
    local bar = found and found[name]
    if bar then  -- one lamp across the car shines near both its ends
      x, y = bar.at[1], bar.size[2] * 0.4
    end
    return { { x, -y }, { x, y } }
  end
  local brake = found and found.brake_light
  return {
    tips = tips,
    head = pair("headlight", hl * 0.92, hw * 0.66),
    tail = pair("tail_light", -hl, hw * 0.62),
    reverse = pair("reverse", -hl, hw * 0.3),
    brake = brake and { brake.at[1], -brake.at[2] },
  }
end

-- The sprites kept as PNGs (src/image_cache.lua), made once and shipped made.
local store
local function spriteStore()
  store = store or imageCache.open("sprites", { "src/render/car_sprites.lua", "src/render/car_plans.lua", "src/render/car_look.lua" })
  return store
end

-- A car's file name: its id, and what its shape depends on, so a car that's
-- reshaped or resized is drawn again.
function sprites.fileName(spec)
  local shape = string.format("%s %.4f %.4f", tostring(spec.bodyStyle), spec.length, spec.width)
  return spec.id .. "-" .. soundCache.key({ shape, spec.exhaust or "split" }):sub(1, 10)
end

-- White wherever the picture is solid: a car's shape, for its shadow.
local shapeShader

-- A car's two layers as somebody drew them (src/assets.lua).
local function artLayers(art)
  local edge = look.edgeDark
  -- What's clear round the body has a body's edge colour, as in drawPlanPaint.
  art.paint:mapPixel(function(_, _, r, g, b, a)
    if a == 0 then return edge, edge, edge, 0 end
    return r, g, b, a
  end)
  local function image(data)
    local mipmaps = textures.canMipmap(data:getDimensions())
    local picture = love.graphics.newImage(data, { mipmaps = mipmaps })
    picture:setFilter("linear", "linear")
    if mipmaps then picture:setMipmapFilter("linear") end
    return picture
  end
  return image(art.paint), image(art.detail), art.normal and image(art.normal) or nil
end

-- sharpness: canvas px per sprite px, for drawing a car far bigger than a race
-- does (the app icon). Leave it out in the game.
-- How long a car's sprite is, margin and all, in metres of car: what a size
-- given for the whole sprite is measured against.
function sprites.spanOf(spec)
  return spec.length + 16 / RES
end

-- sprites.fresh: set by `make shading`, whose numbers aren't the file's, so what it
-- draws is never kept.
-- livery: the id of one to draw a layer for (src/render/liveries.lua), or nil.
function sprites.get(spec, sharpness, livery)
  sprites.cache = sprites.cache or {}
  local design = require("src.render.liveries").get(livery)
  local key = sharpness and spec.id .. "@" .. sharpness or spec.id
  if design then key = key .. "#" .. livery end
  if sprites.cache[key] then return sprites.cache[key] end
  -- Art comes at a size of its own, whatever sharpness asks for.
  local art = assets.car(spec)
  local sharp = art and art.ppm / RES or sharpness or SHARPNESS
  local kept = not art and not sharpness and not sprites.fresh and spriteStore()
  local name = kept and sprites.fileName(spec)

  local style = STYLES[spec.bodyStyle]
  local hl, hw = spec.length * RES / 2, spec.width * RES / 2
  local poly = bodyOutline(style, hl, hw)
  local width, height = (spec.length * RES + 16) * sharp, (spec.width * RES + 16) * sharp
  if art then width, height = art.paint:getDimensions() end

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

  local paint, detail, normal
  if art then paint, detail, normal = artLayers(art) end
  local function drawShadow()
    if art then
      shapeShader = shapeShader or love.graphics.newShader([[
        vec4 effect(vec4 c, Image tex, vec2 uv, vec2 screen) { return vec4(c.rgb, c.a * Texel(tex, uv).a); }
      ]])
      love.graphics.setShader(shapeShader)
    end
    for i = 1, 8 do
      love.graphics.setColor(1, 1, 1, 0.13)
      local grow = 0.92 + i * 0.022
      if art then love.graphics.draw(paint, 0, 0, 0, grow / sharp, grow / sharp, width / 2, height / 2)
      else fillPoly(poly, hl, hw, grow) end
    end
  end

  local sprite = {
    scale = 12 / RES / sharp, -- canvas px to world px (see config.METER)
    ox = width / 2, oy = height / 2,
    ppm = RES * sharp, -- canvas px per metre of car
    paint = paint or layer("paint", function() drawPlanPaint(poly, hl, hw) end),
    normal = normal, -- which way each spot faces, for the light (car_light)
    detail = detail or layer("detail", function() drawDetails(style, hl, hw, spec.exhaust) end),
    shadow = layer("shadow", drawShadow),
  }
  -- Liveries aren't shipped made: drawn when a car first wears one.
  if design then sprite.livery = layer("livery", function() design.draw(hl, hw) end, true) end
  sprites.cache[key] = sprite
  return sprite
end

return sprites
