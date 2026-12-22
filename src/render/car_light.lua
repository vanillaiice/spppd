-- How light falls on a car: the shadow it throws, the shine on its paint, and the
-- dark it leaves in another car's headlights. All of it is off on low effects,
-- where a car keeps a plain copy of its outline for a shadow (car_view).
local config = require("src.config")
local textures = require("src.render.textures")

local light = {}

local M = config.METER
local CAR_HEIGHT = 1.25   -- metres to the roof of a car with its weight 0.5 m up
local LAMP_HEIGHT = 9     -- metres up a floodlight or a street lamp hangs
local LAMP_THROW = 2.4    -- the longest shadow a lamp throws, in car heights
local LAMP_DARK = 0.55    -- how dark a lamp's shadow is right under it
local CONTACT = 0.2       -- the dark right under a car, whatever the light
local SUN_DARK = 1.25     -- a car's shadow next to the scenery's, which is env.shadowAlpha
local LAMP_SHINE = 1.5    -- a lamp's highlight next to the sun's
local SKY_SIZE = 900      -- world px the sky's shapes repeat over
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

-- Shine, as if the body were a shallow dome: a hard-edged highlight facing each
-- light, the far side in shade, and shapes of sky that slide over it as it goes.
local SHINE = [[
  uniform Image noise;
  uniform highp vec2 body;       // the car's share of its sprite
  uniform highp vec2 face;       // cos and sin of its angle
  uniform highp vec2 skyAt;
  uniform highp float sky;
  uniform highp vec4 lights[2];  // towards the light, and how strong
  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    float mask = Texel(tex, uv).a;
    highp vec2 p = (uv - 0.5) * 2.0 / body;
    highp vec2 n = vec2(p.x * abs(p.x) * 0.5, p.y * abs(p.y) * 0.95);
    highp vec3 up = normalize(vec3(n.x * face.x - n.y * face.y, n.x * face.y + n.y * face.x, 1.0));
    float lit = 0.0;
    for (int i = 0; i < 2; i++) {
      highp float s = dot(up, normalize(lights[i].xyz + vec3(0.0, 0.0, 1.0)));
      lit += (smoothstep(0.988, 0.993, s) * 0.16 + smoothstep(0.93, 0.95, s) * 0.05) * lights[i].w;
    }
    float cloud = Texel(noise, skyAt + up.xy * 0.22).r;
    lit += smoothstep(0.52, 0.54, cloud) * sky * (0.35 + 0.65 * length(up.xy));
    float shade = smoothstep(0.25, 0.6, -dot(up.xy, lights[0].xy)) * 0.2 * min(1.0, lights[0].w);
    vec3 tone = lit >= shade ? vec3(1.0) : vec3(0.0, 0.0, 0.08);
    return vec4(tone, min(max(lit, shade), 0.8) * mask * color.a);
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

local sweepShader, shineShader, beamShader, quad

local function load()
  if quad then return end
  sweepShader = love.graphics.newShader(SWEEP)
  shineShader = love.graphics.newShader(SHINE)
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
  love.graphics.setColor(0, 0, 0, CONTACT * alpha)
  love.graphics.draw(bent or sprite.shadow, x, y, angle, sprite.scale * 1.13, sprite.scale * 1.2, sprite.ox, sprite.oy)
  local reach = tall * env.sunReach + up
  cast(sprite, bent, x, y, angle, env.sun[1] * reach, env.sun[2] * reach, env.shadowAlpha * SUN_DARK * alpha)
  for _, lamp in ipairs(car.underLamps or {}) do
    if lamp.weight > 0.02 then
      local long = tall * math.min(LAMP_THROW, lamp.d / (LAMP_HEIGHT * M)) + up
      cast(sprite, bent, x, y, angle, lamp.dx * long, lamp.dy * long, LAMP_DARK * lamp.weight ^ 0.7 * alpha)
    end
  end
end

-- Shine ----------------------------------------------------------------------

local lights = { { 0, 0, 1, 0 }, { 0, 0, 1, 0 } }
local body, face, skyAt = {}, {}, {}

local function aim(slot, dx, dy, dz, strength)
  local n = math.sqrt(dx * dx + dy * dy + dz * dz)
  slot[1], slot[2], slot[3], slot[4] = dx / n, dy / n, dz / n, strength
end

-- Over a car already drawn, in its own frame: px, py is how far its body leans.
function light.drawShine(car, sprite, bent, x, y, angle, env, px, py, alpha)
  load()
  local sky, any = env.sky or 0, (env.sky or 0) > 0
  for i = 1, 2 do
    local lamp = car.underLamps and car.underLamps[i]
    if lamp and lamp.weight > 0.02 then
      aim(lights[i], -lamp.dx * lamp.d, -lamp.dy * lamp.d, LAMP_HEIGHT * M, LAMP_SHINE * lamp.weight)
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
  skyAt[1], skyAt[2] = x / SKY_SIZE % 1, y / SKY_SIZE % 1
  shineShader:send("noise", textures.noise)
  shineShader:send("body", body)
  shineShader:send("face", face)
  shineShader:send("skyAt", skyAt)
  shineShader:send("sky", sky)
  shineShader:send("lights", lights[1], lights[2])
  if bent then bent:setTexture(sprite.paint) end
  love.graphics.setColor(1, 1, 1, alpha)
  love.graphics.setShader(shineShader)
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
