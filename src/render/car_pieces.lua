-- The real parts a crash knocks off a car: bumpers, bonnet, doors, wing... Its
-- pieces.json lists them, and broken_*.png has their pictures: the car without any of
-- them, then each one as it sits on the car ("on") and lying flat, outside up ("off").
-- The models' own build makes them; a car without them breaks up along the grid in
-- car_damage.lua instead.
local assets = require("src.assets")
local textures = require("src.render.textures")

local pieces = {}

local LAYERS = { "paint", "detail", "normal" }
local MASK = [[
  extern Image mask;
  extern vec4 place;  // the mask's rectangle for this quad: its corner and size, in texture coordinates
  extern vec4 from;   // the quad's own
  extern float only;  // 1: just the mask, for rubbing out
  vec4 effect(vec4 c, Image tex, vec2 uv, vec2 screen) {
    // Up to the outermost pixels a piece covers in part, or a hairline of it stays behind.
    float m = min(1.0, Texel(mask, place.xy + (uv - from.xy) / from.zw * place.zw).a * 4.0);
    if (only > 0.5) return vec4(1.0 - m);
    vec4 t = Texel(tex, uv);
    return vec4(t.rgb * t.a, t.a) * m;
  }
]]
-- Canvases hold their colours multiplied by how solid they are; the car is drawn from
-- pictures that don't.
local PLAIN = [[
  vec4 effect(vec4 c, Image tex, vec2 uv, vec2 screen) {
    vec4 t = Texel(tex, uv);
    return vec4(t.rgb / max(t.a, 0.004), t.a);
  }
]]
local maskShader, plainShader

-- A car's pieces, or nil: { list, byName }. No screen is needed for it.
local known = setmetatable({}, { __mode = "k" })
function pieces.of(spec)
  local found = known[spec]
  if found == nil then
    local list = assets.carPieces(spec)
    found = list and { list = list, byName = {} } or false
    for i, p in ipairs(list or {}) do
      p.order = i
      found.byName[p.name] = p
    end
    known[spec] = found
  end
  return found or nil
end

-- The next piece a knock at lx, ly takes off, in metres from the car's middle, forward
-- and to the right, given what has gone (a set of names): the one that takes the hit
-- first, then what's behind it. nil when there's nothing left there.
local ORDER = {
  front = { "bumper_front", "wing_front", "headlight", "bonnet" },
  rear = { "bumper_rear", "exhaust", "boot", "wing", "spare" },
  side = { "mirror", "door", "door_front", "door_rear" },
}
local SIDE_ON = 0.55  -- of half the length: nearer the middle than this is the car's side

function pieces.zone(spec, lx)
  local share = lx / (spec.length / 2)
  return math.abs(share) < SIDE_ON and "side" or share > 0 and "front" or "rear"
end

local function at(set, name, ly)
  return set.byName[name] and name or set.byName[name .. (ly < 0 and "_left" or "_right")] and name .. (ly < 0 and "_left" or "_right")
end

function pieces.next(spec, gone, lx, ly)
  local set = pieces.of(spec)
  for _, name in ipairs(ORDER[pieces.zone(spec, lx)]) do
    local found = at(set, name, ly)
    if found and not gone[found] then return found end
  end
end

-- All a wreck there takes: everything at that end, or down that side with what's on it.
-- A lamp or a pipe on the far side holds, unless the hit was square on.
function pieces.wreck(spec, gone, lx, ly, square)
  local set, names = pieces.of(spec), {}
  local function add(name) if name and set.byName[name] and not gone[name] then names[#names + 1] = name end end
  for _, name in ipairs(ORDER[pieces.zone(spec, lx)]) do
    if square and not set.byName[name] then
      add(name .. "_left")
      add(name .. "_right")
    else
      add(at(set, name, ly))
    end
  end
  return names
end

-- The pictures of a car's pieces, as images, once for each.
local sheets = {}
local function sheet(spec)
  local body = spec.bodyStyle
  if sheets[body] == nil then
    local data = assets.carBroken(spec)
    local made = data and {} or false
    for _, layer in ipairs(LAYERS) do
      if data and data[layer] then
        made[layer] = love.graphics.newImage(data[layer])
        made[layer]:setFilter("linear", "linear")
      end
    end
    sheets[body] = made
  end
  return sheets[body] or nil
end

-- Whether a car's pieces are there to draw. Asked as a race starts, it loads them, so the
-- first crash doesn't have to.
function pieces.ready(spec)
  if not (pieces.of(spec) and sheet(spec)) then return false end
  maskShader = maskShader or love.graphics.newShader(MASK)
  plainShader = plainShader or love.graphics.newShader(PLAIN)
  return true
end

local function overlap(a, b)
  return a.at[1] < b.at[1] + b.on[3] and b.at[1] < a.at[1] + a.on[3] and a.at[2] < b.at[2] + b.on[4] and b.at[2] < a.at[2] + a.on[4]
end

-- Draws the part of box a (on the car's picture, at ax, ay in the texture tex) that lies in the
-- piece hole's place, only where the hole's own picture is solid.
local function through(tex, a, ax, ay, hole, mask, only)
  local x0, y0 = math.max(a[1], hole.at[1]), math.max(a[2], hole.at[2])
  local x1, y1 = math.min(a[1] + a[3], hole.at[1] + hole.on[3]), math.min(a[2] + a[4], hole.at[2] + hole.on[4])
  local w, h = x1 - x0, y1 - y0
  if w <= 0 or h <= 0 then return end
  local tw, th = tex:getDimensions()
  local mw, mh = mask:getDimensions()
  local qx, qy = ax + x0 - a[1], ay + y0 - a[2]
  maskShader:send("from", { qx / tw, qy / th, w / tw, h / th })
  maskShader:send("place", { (hole.on[1] + x0 - hole.at[1]) / mw, (hole.on[2] + y0 - hole.at[2]) / mh, w / mw, h / mh })
  maskShader:send("only", only and 1 or 0)
  love.graphics.draw(tex, love.graphics.newQuad(qx, qy, w, h, tw, th), x0, y0)
end

-- The car's sprite with these pieces (a set of names) off it: a copy of the sprite whose
-- layers have been cut open to what's underneath.
function pieces.opened(sprite, spec, gone)
  local set, art = pieces.of(spec), sheet(spec)
  local w, h = sprite.paint:getDimensions()
  local out = {}
  for k, v in pairs(sprite) do out[k] = v end
  local whole = { 0, 0, w, h }
  love.graphics.push("all")
  love.graphics.reset()
  -- A hole is where a piece's picture is solid in any of its layers. Its normals are.
  local mask = art.normal or art.detail
  local function layer(from, sheetOf)
    local work = love.graphics.newCanvas(w, h, { mipmaps = "none" })
    love.graphics.setCanvas(work)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setBlendMode("alpha", "alphamultiply")
    love.graphics.draw(from)
    love.graphics.setShader(maskShader)
    maskShader:send("mask", mask)
    for _, p in ipairs(set.list) do
      if gone[p.name] then
        love.graphics.setBlendMode("multiply", "premultiplied")
        through(from, whole, 0, 0, p, mask, true)
        if sheetOf then
          love.graphics.setBlendMode("alpha", "premultiplied")
          through(sheetOf, whole, 0, 0, p, mask)
          -- What's still on the car under or over the one that went.
          for _, q in ipairs(set.list) do
            if not gone[q.name] and overlap(p, q) then
              through(sheetOf, { q.at[1], q.at[2], q.on[3], q.on[4] }, q.on[1], q.on[2], p, mask)
            end
          end
        end
      end
    end
    local mipmaps = textures.canMipmap(w, h)
    local done = love.graphics.newCanvas(w, h, { mipmaps = mipmaps and "auto" or "none" })
    love.graphics.setCanvas(done)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.setShader(plainShader)
    love.graphics.draw(work)
    love.graphics.setShader()
    love.graphics.setCanvas()
    work:release()
    done:setFilter("linear", "linear")
    if mipmaps then done:setMipmapFilter("linear") end
    return done
  end
  out.paint, out.detail = layer(sprite.paint, art.paint), layer(sprite.detail, art.detail)
  if sprite.normal and art.normal then out.normal = layer(sprite.normal, art.normal) end
  if sprite.livery then out.livery = layer(sprite.livery) end
  love.graphics.pop()
  return out
end

-- One piece to throw: its layers' quad on the sheet, its size in canvas px and its middle on
-- the car in metres. turns: it starts edge on and falls open to its flat side. across:
-- whether it flips over its long way or its short one.
function pieces.bit(sprite, spec, name)
  local p, art = pieces.of(spec).byName[name], sheet(spec)
  local x, y, w, h = p.off[1], p.off[2], p.off[3], p.off[4]
  return {
    sheet = art, quad = love.graphics.newQuad(x, y, w, h, art.paint:getDimensions()), w = w, h = h,
    scale = sprite.scale, turns = p.turns, flipX = w <= h,
  }, (p.at[1] + p.on[3] / 2 - sprite.ox) / sprite.ppm, (p.at[2] + p.on[4] / 2 - sprite.oy) / sprite.ppm
end

return pieces
