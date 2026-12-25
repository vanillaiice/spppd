-- How light falls on a car: the shadow it throws, the shading on its paint, and the
-- dark it leaves in another car's headlights. All of it is off on low effects,
-- where a car keeps a plain copy of its outline for a shadow (car_view).
local config = require("src.config")
local look = require("src.render.car_look")

local light = {}

local M = config.METER
local CAR_HEIGHT = 1.25   -- metres to the roof of a car with its weight 0.5 m up
local LAMP_HEIGHT = 9     -- metres up a floodlight or a street lamp hangs
local LAMP_THROW = 2.4    -- the longest shadow a lamp throws, in car heights
local LAMP_DARK = 0.55    -- how dark a lamp's shadow is right under it
local LAMP_LIGHT = 1.3    -- how strongly a lamp shades a car next to the sun
local BLOCKERS = 4        -- cars that can stand in one pair of headlights

-- The car's outline dragged along the light, from its wheels to where its roof
-- falls, in one draw: the darkest of ten copies, so they never pile up.
local SWEEP = [[
  uniform highp vec2 size;   // the sprite, in its own px
  uniform highp vec2 pad;    // room round it for the shadow, in the same
  uniform highp vec2 reach;  // where the roof's shadow falls
  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    highp vec2 p = uv * (size + pad * 2.0) - pad;
    float a = 0.0;
    for (int i = 0; i < 10; i++) {
      float t = float(i) / 9.0;
      // The roof is smaller than the floor.
      highp vec2 q = ((p - reach * t) / size - 0.5) * (1.0 + 0.22 * t) + 0.5;
      // Read every time, and blanked past the sprite's edge after: read inside an
      // if, a graphics card picks the wrong mipmap along the edge and draws a box.
      highp vec2 in01 = step(vec2(0.0), q) * step(q, vec2(1.0));
      a = max(a, Texel(tex, q).a * in01.x * in01.y * (1.0 - 0.25 * t));
    }
    return vec4(color.rgb, color.a * a);
  }
]]

-- Matte paint, as if the body were a shallow dome: it brightens evenly towards each
-- light and darkens away from it, with no hard edge anywhere.
local PAINT = [[
  uniform highp vec2 body;       // the car's share of its sprite
  uniform highp vec2 face;       // cos and sin of its angle
  uniform highp vec4 lights[2];  // towards the light, and how strong
  uniform highp vec4 look;       // lit, shade, gloss, glossSize (car_look)
  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    float mask = Texel(tex, uv).a;
    highp vec2 p = (uv - 0.5) * 2.0 / body;
    highp vec2 n = vec2(p.x * abs(p.x) * 0.5, p.y * abs(p.y) * 0.95);
    highp vec3 up = normalize(vec3(n.x * face.x - n.y * face.y, n.x * face.y + n.y * face.x, 1.0));
    highp float light = 0.0;
    for (int i = 0; i < 2; i++) {
      highp float facing = dot(up.xy, lights[i].xy) * 2.0;
      highp float s = dot(up, normalize(lights[i].xyz + vec3(0.0, 0.0, 1.0)));
      light += (facing * (facing > 0.0 ? look.x : look.y) + look.z * exp((s - 1.0) / (look.w * look.w))) * lights[i].w;
    }
    return vec4(light > 0.0 ? vec3(1.0) : vec3(0.0, 0.0, 0.08), min(abs(light), 0.8) * mask * color.a);
  }
]]

-- The same for a car with a picture of which way each spot of it faces: the light falls
-- on its real shape. Blue says how it breaks: 1 in hard-edged tones, 0 evenly.
local FORM = [[
  uniform Image normals;
  uniform highp vec2 face;
  uniform highp vec4 lights[2];
  uniform highp vec4 look;
  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    float mask = Texel(tex, uv).a;
    highp vec4 map = Texel(normals, uv);
    highp vec2 n = map.xy * 2.0 - 1.0;
    highp float up = sqrt(max(1.0 - dot(n, n), 0.0));
    n = vec2(n.x * face.x - n.y * face.y, n.x * face.y + n.y * face.x);
    highp float light = 0.0;
    for (int i = 0; i < 2; i++) {
      // 1 is what falls on something flat.
      highp float r = up + dot(n, lights[i].xy) / max(lights[i].z, 0.45);
      highp float hard = look.x * smoothstep(1.06, 1.12, r)
        - look.y * (0.8 * (1.0 - smoothstep(0.77, 0.83, r)) + 0.6 * (1.0 - smoothstep(0.52, 0.58, r)));
      highp float even = (r - 1.0) * (r > 1.0 ? look.x * 2.8 : look.y * 2.4);
      light += mix(even, hard, map.z) * lights[i].w;
    }
    return vec4(light > 0.0 ? vec3(1.0) : vec3(0.0, 0.0, 0.08), min(abs(light), 0.6) * mask * color.a);
  }
]]

-- A headlight beam with cars standing in it, each leaving the road past it dark.
local BEAM = [[
  uniform highp vec2 span;     // the beam's length and width, in metres
  uniform highp vec4 cars[4];  // x, y from the lamps, half its width, half its length
  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    highp vec2 p = vec2(uv.x, uv.y - 0.5) * span;
    highp float far = length(p);
    float lit = 1.0;
    for (int i = 0; i < 4; i++) {
      highp vec4 c = cars[i];
      if (c.z > 0.0 && far > length(c.xy) + c.w) {
        highp float off = length(c.xy - p * (dot(c.xy, p) / max(dot(p, p), 0.01)));
        lit = min(lit, smoothstep(c.z * 0.75, c.z * 1.2, off));
      }
    }
    vec4 beam = Texel(tex, uv) * color;
    return vec4(beam.rgb, beam.a * lit);
  }
]]

local sweepShader, paintShader, formShader, beamShader, quad

local function load()
  if quad then return end
  sweepShader = love.graphics.newShader(SWEEP)
  paintShader = love.graphics.newShader(PAINT)
  formShader = love.graphics.newShader(FORM)
  beamShader = love.graphics.newShader(BEAM)
  quad = love.graphics.newMesh({ { 0, 0, 0, 0 }, { 1, 0, 1, 0 }, { 1, 1, 1, 1 }, { 0, 1, 0, 1 } }, "fan", "static")
end

-- Lamps ----------------------------------------------------------------------

-- The lamps of a scene, filed by the square they stand in, a range wide: a car's
-- are then all in its own square or the eight round it. range is in world px.
function light.lamps(spots, range)
  local cells = {}
  for _, spot in ipairs(spots) do
    local cx, cy = math.floor(spot.x / range), math.floor(spot.y / range)
    cells[cx] = cells[cx] or {}
    cells[cx][cy] = cells[cx][cy] or {}
    table.insert(cells[cx][cy], spot)
  end
  return { cells = cells, range = range }
end

-- The two nearest lamps to x, y, into out: out[i] has the way from the lamp (dx,
-- dy), how far (d), and how much it counts (weight, 1 under it). A lamp fades out
-- as it reaches the range or the third nearest, so none ever jumps in or out.
function light.near(lamps, x, y, out)
  local range = lamps.range
  local d1, d2, d3 = range, range, range
  local a, b
  local cx, cy = math.floor(x / range), math.floor(y / range)
  for i = cx - 1, cx + 1 do
    local column = lamps.cells[i]
    for j = cy - 1, cy + 1 do
      for _, spot in ipairs(column and column[j] or {}) do
        local d = math.sqrt((x - spot.x) ^ 2 + (y - spot.y) ^ 2)
        if d < d1 then
          d1, d2, d3, a, b = d, d1, d2, spot, a
        elseif d < d2 then
          d2, d3, b = d, d2, spot
        elseif d < d3 then
          d3 = d
        end
      end
    end
  end
  for i = 1, 2 do
    local spot, d = i == 1 and a or b, i == 1 and d1 or d2
    local slot = out[i] or {}
    out[i] = slot
    slot.weight = spot and 1 - d / d3 or 0
    if spot then
      local n = math.max(d, 1)
      slot.dx, slot.dy, slot.d = (x - spot.x) / n, (y - spot.y) / n, d
    end
  end
  return out
end

-- Once a frame, before any view is drawn: the lamps each car is under.
function light.update(cars, scene)
  for _, car in ipairs(cars) do
    if scene.lamplight then
      car.underLamps = light.near(scene.lamplight, car.drawX, car.drawY, car.underLamps or {})
    else
      car.underLamps = nil
    end
  end
end

-- Shadows --------------------------------------------------------------------

local size, pad, throw = {}, {}, {}

-- dx, dy is where the roof's shadow falls from the car, in world px. bent is the
-- mesh of a damaged car, whose outline the shader can't drag: it gets a copy half
-- way there instead.
local function cast(sprite, bent, x, y, angle, dx, dy, alpha)
  local k = sprite.scale * 1.03
  love.graphics.setColor(0, 0, 0, alpha)
  if bent then
    love.graphics.draw(bent, x + dx / 2, y + dy / 2, angle, k, k, sprite.ox, sprite.oy)
    return
  end
  local w, h = sprite.ox * 2, sprite.oy * 2
  local ca, sa = math.cos(angle), math.sin(angle)
  size[1], size[2] = w, h
  throw[1], throw[2] = (dx * ca + dy * sa) / k, (dy * ca - dx * sa) / k
  pad[1], pad[2] = math.abs(throw[1]) + 1, math.abs(throw[2]) + 1
  sweepShader:send("size", size)
  sweepShader:send("pad", pad)
  sweepShader:send("reach", throw)
  love.graphics.setShader(sweepShader)
  love.graphics.draw(quad, x, y, angle, (w + 2 * pad[1]) * k, (h + 2 * pad[2]) * k, 0.5, 0.5)
  love.graphics.setShader()
end

-- How high a car's roof is, in metres.
function light.height(spec)
  return CAR_HEIGHT * (spec.cgHeight or 0.5) / 0.5
end

-- up: how far off the road the car is, in world px.
function light.drawShadow(car, sprite, bent, x, y, angle, env, up, alpha)
  load()
  local tall = light.height(car.spec) * M
  if bent then bent:setTexture(sprite.shadow) else quad:setTexture(sprite.shadow) end
  -- As far past the nose as past the flanks, near enough.
  local long, wide = sprite.scale * (1 + look.contactSize * 0.65), sprite.scale * (1 + look.contactSize)
  love.graphics.setColor(0, 0, 0, look.contact * alpha)
  love.graphics.draw(bent or sprite.shadow, x, y, angle, long, wide, sprite.ox, sprite.oy)
  local reach = tall * env.sunReach + up
  cast(sprite, bent, x, y, angle, env.sun[1] * reach, env.sun[2] * reach, env.shadowAlpha * look.shadow * alpha)
  for _, lamp in ipairs(car.underLamps or {}) do
    if lamp.weight > 0.02 then
      local long = tall * math.min(LAMP_THROW, lamp.d / (LAMP_HEIGHT * M)) + up
      cast(sprite, bent, x, y, angle, lamp.dx * long, lamp.dy * long, LAMP_DARK * lamp.weight ^ 0.7 * alpha)
    end
  end
end

-- Paint ----------------------------------------------------------------------

local lights = { { 0, 0, 1, 0 }, { 0, 0, 1, 0 } }
local body, face, paint = {}, {}, {}

local function aim(slot, dx, dy, dz, strength)
  local n = math.sqrt(dx * dx + dy * dy + dz * dz)
  slot[1], slot[2], slot[3], slot[4] = dx / n, dy / n, dz / n, strength
end

-- Over a car already drawn, in its own frame: px, py is how far its body leans.
function light.drawPaint(car, sprite, bent, angle, env, px, py, alpha)
  load()
  local any = false
  for i = 1, 2 do
    local lamp = car.underLamps and car.underLamps[i]
    if lamp and lamp.weight > 0.02 then
      aim(lights[i], -lamp.dx * lamp.d, -lamp.dy * lamp.d, LAMP_HEIGHT * M, LAMP_LIGHT * lamp.weight)
      any = true
    elseif i == 1 and env.sunHeight then
      aim(lights[1], -env.sun[1], -env.sun[2], env.sunHeight, 1)
      any = true
    else
      aim(lights[i], 0, 0, 1, 0)
    end
  end
  if not any then return end
  body[1] = car.length / (sprite.ox * 2 * sprite.scale)
  body[2] = car.width / (sprite.oy * 2 * sprite.scale)
  face[1], face[2] = math.cos(angle), math.sin(angle)
  paint[1], paint[2], paint[3], paint[4] = look.lit, look.shade, look.gloss, math.max(look.glossSize, 0.01)
  local shader = sprite.normal and formShader or paintShader
  if sprite.normal then shader:send("normals", sprite.normal) else shader:send("body", body) end
  shader:send("face", face)
  shader:send("look", paint)
  shader:send("lights", lights[1], lights[2])
  if bent then bent:setTexture(sprite.paint) end
  love.graphics.setColor(1, 1, 1, alpha)
  love.graphics.setShader(shader)
  love.graphics.draw(bent or sprite.paint, px, py, 0, sprite.scale, sprite.scale, sprite.ox, sprite.oy)
  love.graphics.setShader()
end

-- Headlights -----------------------------------------------------------------

local span, blockers = {}, {}
for i = 1, BLOCKERS do blockers[i] = { 0, 0, 0, 0 } end

-- The cars standing in the beam from x, y, `length` by `width` metres: how many,
-- and each one's place in the beam's frame. The first four found do.
function light.blockers(car, cars, x, y, angle, length, width)
  local ca, sa = math.cos(angle), math.sin(angle)
  local count = 0
  for _, other in ipairs(cars) do
    if other ~= car and count < BLOCKERS then
      local dx, dy = (other.drawX - x) / M, (other.drawY - y) / M
      local along, across = dx * ca + dy * sa, dy * ca - dx * sa
      if along > 1 and along < length and math.abs(across) < width / 2 then
        count = count + 1
        local b = blockers[count]
        b[1], b[2], b[3], b[4] = along, across, other.width / 2 / M, other.length / 2 / M
      end
    end
  end
  for i = count + 1, BLOCKERS do blockers[i][3] = 0 end
  return count, blockers
end

-- Sets the shader for a beam with cars in it, if there are any: the caller draws
-- the beam and puts the shader back.
function light.beginBeam(car, cars, x, y, angle, length, width)
  if light.blockers(car, cars, x, y, angle, length, width) == 0 then return end
  load()
  span[1], span[2] = length, width
  beamShader:send("span", span)
  beamShader:send("cars", unpack(blockers))
  love.graphics.setShader(beamShader)
end

return light
