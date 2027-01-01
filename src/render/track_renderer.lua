-- Turns a Track into meshes. The road is one mesh painted analytically in a
-- shader, so lines and kerbs stay crisp at any camera zoom.
local config = require("src.config")
local textures = require("src.render.textures")
local environment = require("src.render.environment")
local lot = require("src.sim.lot")
local boards = require("src.render.boards")
local compat = require("src.compat")
local water = require("src.render.water")
local carLight = require("src.render.car_light")
local trackStore = require("src.sim.track_store")
local props = require("src.render.props")
local unpack = table.unpack or unpack

local renderer = {}
local BUSHES  -- the textures that stand low, once they're loaded

local M = config.METER
local KERB = config.KERB_WIDTH * M
local GUTTER = config.GUTTER_WIDTH * M
-- The road mesh reaches this far past each edge, for kerbs and gutters both.
local STRIP = math.max(KERB, GUTTER)
local INK = { 0.15, 0.15, 0.22 }  -- outline colour for anything solid
local STUD_SPACING = 15  -- metres along the road
local STUD_SIZE = 3      -- metres across, with the soft edge of its glow
local STUD_INSET = 0.5   -- metres in from the road's edge, on the painted line
local POOL_SIZE = 70     -- metres across, a lamp on an unlit circuit
local FLOOD_RANGE = 48   -- metres from a floodlight a car still throws its shadow
local POOL_RANGE = 33    -- the same for a lamp on an unlit circuit
local BUSH_SHADOW = 9    -- world px at most a bush's shadow falls from it

-- The size of what's being drawn into: the scene canvas, which is one player's
-- half when two share the screen, or the window.
local function viewSize()
  local canvas = love.graphics.getCanvas()
  if canvas then return canvas:getDimensions() end
  return love.graphics.getDimensions()
end

-- The road's vertices: where, how far along, how far from each edge, and kerbs
-- (1) or gutters (2) on each side.
local ROAD_ATTRIBUTES = {
  { "VertexPosition", 0, 2 },
  { "VertexTexCoord", 1, 2 },
  { "Edge", 3, 2 },
  { "KerbFlags", 4, 2 },
  -- Metres right of the racing line, how hard cars brake here (0..1), how the sun
  -- falls across the road, and how far the road leans into a bend (-1..1).
  { "Wear", 5, 4 },
}

local CENTER_PAINT = { 0.98, 0.98, 0.95 }
local ROAD_SHADER = [[
  varying highp vec2 v_edge;
  varying highp float v_s;
  varying vec2 v_kerb;
  varying highp vec4 v_wear;
  uniform Image noise;
  uniform highp float street;  // 1 for a street, 0 for a race circuit
  uniform highp vec3 verge;
  uniform highp vec3 roadColor;
  uniform highp vec3 centerPaint;
  uniform highp float trackLength;

  #ifdef VERTEX
  ]] .. compat.attributeDeclarations(ROAD_ATTRIBUTES) .. [[

  vec4 position(mat4 transform_projection, vec4 vertex_position) {
    v_edge = Edge;
    v_s = VertexTexCoord.x;
    v_kerb = KerbFlags;
    v_wear = Wear;
    return transform_projection * vertex_position;
  }
  #endif

  #ifdef PIXEL
  // A number 0..1 for a whole number, without sin(), which phones get wrong.
  highp float pick(highp float n) {
    highp float x = mod(n, 289.0);
    x = mod((x * 34.0 + 1.0) * x, 289.0);
    return fract(mod((x * 34.0 + 1.0) * x, 289.0) * 0.0243902);
  }

  // The noise picture laid along the road: metres across and metres along.
  vec3 along(highp float across, highp float s, highp float wide, highp float deep) {
    return Texel(noise, vec2(across / wide, s / deep)).rgb;
  }

  // The tarmac alone, before paint. x is metres right of the middle, s metres
  // along, d metres in from the nearest edge. Something has to run past as the car
  // goes, or the road stops showing its speed: seams on one, bars on the other.
  vec3 tarmac(vec3 base, highp float x, highp float s, float d, float halfWide) {
    float line = abs(v_wear.x), brake = v_wear.y;
    vec3 c;
    if (street < 0.5) {
      // A race circuit: weathered tarmac, laid a length at a time, each with its own
      // tone and a seam. Rubber lies on the racing line, more where cars brake.
      highp float laid = floor(s / 18.0);
      c = base * 1.12 + vec3(0.015, 0.012, 0.0);
      c *= 1.0 + (along(x, s, 30.0, 420.0).r - 0.5) * 0.45;
      c *= 0.93 + pick(laid) * 0.15;
      c *= 1.0 - 0.22 * (1.0 - smoothstep(0.1, 0.22, mod(s, 18.0)));
      c *= 1.0 + (along(x, s, 64.0, 64.0).g - 0.5) * 0.17;
      float groove = 1.0 - smoothstep(0.6, 3.6, line);
      float wheels = 1.0 - smoothstep(0.2, 0.75, abs(line - 0.85));
      float strokes = smoothstep(0.52, 0.8, along(v_wear.x, s, 22.0, 190.0).r + brake * 0.22)
        * (1.0 - smoothstep(2.2, 4.6, line)) * brake;
      c = mix(c, base * 0.55, groove * (0.20 + 0.16 * brake));
      c = mix(c, base * 0.42, wheels * (0.07 + 0.18 * brake) + strokes * 0.28);
    } else {
      // A street or a mountain road, in flat shapes. A line a shade darker
      // where the rubber lies, and bars down both sides.
      c = base * mix(0.96, 0.91, 1.0 - smoothstep(3.0, 3.12, line));
      c = mix(c, base * 0.80, (1.0 - smoothstep(0.42, 0.5, abs(line - 0.95)))
        * step(0.42, brake + along(v_wear.x, s, 9.0, 260.0).g * 0.25));
      c = mix(c, base * 1.55, step(mod(s, 8.0), 4.0) * step(1.5, d) * step(d, 2.4));
    }
    // The road falls away to both edges; in a bend all of it leans in.
    float lean = mix(x / halfWide, v_wear.w, abs(v_wear.w));
    c *= 1.0 - lean * v_wear.z * 0.16;
    if (street < 0.5) {
      // What blows in off the verge lies along the edges, in tongues.
      float reach = 0.5 + 3.4 * smoothstep(0.42, 0.75, along(x * 0.3, s, 60.0, 55.0).r);
      c = mix(c, verge * 0.72, (1.0 - smoothstep(0.1, reach, d)) * 0.62);
    }
    return c;
  }

  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    const float M = ]] .. string.format("%.1f", M) .. [[;
    const vec3 PAINT = vec3(0.98, 0.98, 0.95);
    float dL = v_edge.x, dR = v_edge.y;
    float d = min(dL, dR);

    if (d < 0.0) {
      float kerb = dL < dR ? v_kerb.x : v_kerb.y;
      if (kerb > 1.5) {
        // A gutter: a concrete channel, darker down its middle, in cast lengths.
        float across = -d / ]] .. string.format("%.1f", GUTTER) .. [[;
        float trough = 1.0 - abs(across - 0.5) * 2.0;
        vec3 concrete = mix(vec3(0.66, 0.66, 0.63), vec3(0.34, 0.35, 0.36), smoothstep(0.2, 0.75, trough));
        float joint = mod(v_s, 3.0 * M) < 0.12 * M ? 0.8 : 1.0;
        return vec4(concrete * joint, 1.0);
      }
      if (kerb > 0.5 && -d < ]] .. string.format("%.1f", KERB) .. [[) {
        float block = mod(v_s, 4.0 * M) < 2.0 * M ? 1.0 : 0.0;
        vec3 k = mix(vec3(0.95, 0.12, 0.16), PAINT, block);
        // A ridge: one side of it faces the sun, and its foot is dark.
        float t = -d / ]] .. string.format("%.1f", KERB) .. [[;
        float face = (t < 0.5 ? -1.0 : 1.0) * (dL < dR ? -1.0 : 1.0);
        k *= 1.0 - face * v_wear.z * 0.2;
        k *= mix(0.62, 1.0, smoothstep(0.0, 0.25, t));
        return vec4(k, 1.0);
      }
      // A thin dark outline stops the road melting into the ground.
      return -d < 7.0 ? vec4(0.15, 0.15, 0.22, 1.0) : vec4(0.0);
    }

    highp float x = (dL - dR) * 0.5 / M, far = v_s / M;
    vec3 c = tarmac(roadColor, x, far, d / M, (dL + dR) * 0.5 / M);
    // A circuit's paint has had tyres and weather on it.
    float worn = street > 0.5 ? 1.0 : mix(0.62, 1.0, smoothstep(0.34, 0.5, along(x, far, 14.0, 20.0).r));

    float dash = mod(v_s, 12.0 * M) < 5.0 * M ? 1.0 : 0.0;
    if (abs(dL - dR) < 10.0) c = mix(c, centerPaint, dash * 0.8 * worn);
    if (d > 5.0 && d < 15.0) c = mix(c, PAINT, worn);

    // Start line chequers
    float s = v_s;
    if (s > trackLength - 5.0 * M) s -= trackLength;
    if (s > -M * 1.6 && s < M * 1.6) {
      float cell = M * 1.0;
      float across = floor(dL / cell), along = floor((s + 100.0 * cell) / cell);
      float check = mod(across + along, 2.0);
      c = vec3(check * 0.94 + 0.04);
    }
    return vec4(c, 1.0);
  }
  #endif
]]

local GROUND_SHADER = [[
  // highp: GLES gives a varying mediump, too coarse for stones far from the origin.
  varying highp vec2 v_world;
  uniform Image noise;
  uniform highp vec3 colorA;
  uniform highp vec3 colorB;
  uniform highp float pattern;

  #ifdef VERTEX
  vec4 position(mat4 transform_projection, vec4 vertex_position) {
    v_world = vertex_position.xy;
    return transform_projection * vertex_position;
  }
  #endif

  #ifdef PIXEL
  highp float permute(highp float x) { return mod((x * 34.0 + 1.0) * x, 289.0); }

  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    float shape = Texel(noise, v_world / 2600.0).r;
    float mix2;
    float shade = 1.0;
    if (pattern < 0.5) {
      mix2 = step(0.5, fract((v_world.x + v_world.y) / 480.0));
      shade = 1.0 + step(0.52, shape) * 0.05;
    } else if (pattern < 1.5) {
      float wave = sin((v_world.x * 0.8 + v_world.y * 0.6) / 62.0 + shape * 16.0);
      mix2 = smoothstep(-0.03, 0.03, wave);
    } else if (pattern < 2.5) {
      vec2 cell = v_world / 192.0;
      mix2 = mod(floor(cell.x) + floor(cell.y), 2.0);
      vec2 joint = fract(cell);
      shade = joint.x < 0.03 || joint.y < 0.03 ? 0.86 : 1.0;
    } else if (pattern < 3.5) {
      // Patches: soft-edged islands of one colour in the other, the blobs from
      // the noise and their edges roughened by a finer layer of it.
      float rough = Texel(noise, v_world / 1100.0).r - 0.5;
      mix2 = smoothstep(0.49, 0.51, shape + rough * 0.14);
      shade = 1.0 + step(0.58, Texel(noise, v_world / 900.0).r) * 0.05;
    } else {
      // Flagstones: irregular stones, each its own tone between the two colours.
      highp vec2 p = v_world / 96.0;
      highp vec2 g = floor(p);
      highp vec2 f = p - g;
      highp float near1 = 8.0, near2 = 8.0;
      highp float pick = 0.0;
      for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
          highp vec2 o = vec2(float(x), float(y));
          // A hash from whole numbers only, which GLES keeps exact where sin() isn't.
          highp vec2 c = mod(g + o, 289.0);
          highp float a = permute(permute(c.x) + c.y);
          highp vec2 h = vec2(a, permute(a + 17.0)) / 289.0;
          highp vec2 r = o + 0.15 + h * 0.7 - f;
          highp float dd = dot(r, r);
          if (dd < near1) { near2 = near1; near1 = dd; pick = h.x; }
          else if (dd < near2) { near2 = dd; }
        }
      }
      mix2 = floor(pick * 3.0) / 2.0;
      shade = sqrt(near2) - sqrt(near1) < 0.06 ? 0.86 : 1.0;
    }
    return vec4(mix(colorA, colorB, mix2) * shade, 1.0);
  }
  #endif
]]

-- Sand traps are a flat colour with a polka dot of pebbles.
local GRAVEL_SHADER = [[
  varying vec2 v_world;

  #ifdef VERTEX
  vec4 position(mat4 transform_projection, vec4 vertex_position) {
    v_world = vertex_position.xy;
    return transform_projection * vertex_position;
  }
  #endif

  #ifdef PIXEL
  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    vec2 cell = v_world / 36.0;
    vec2 p = fract(cell + vec2(0.5 * mod(floor(cell.y), 2.0), 0.0)) - 0.5;
    float dot2 = step(dot(p, p), 0.03);
    return vec4(color.rgb * (1.0 - dot2 * 0.09), color.a * step(0.02, uv.y));
  }
  #endif
]]

local ROAD_FORMAT = compat.vertexFormat(ROAD_ATTRIBUTES)

-- How hard cars brake at each sample, 0 to 1, eased along the road.
local function brakeWear(track)
  local n = track.count
  local v = track:speedProfile({ mu = 1.25, vmax = 70, accel = 5 })
  local ds = track.length / n / M
  local raw = {}
  for i = 1, n do
    local a, b = v[i], v[i % n + 1]
    raw[i] = math.max(0, math.min(1, (a * a - b * b) / (2 * ds) / 8))
  end
  for _ = 1, 6 do
    local eased = {}
    for i = 1, n do eased[i] = (raw[(i - 2) % n + 1] + 2 * raw[i] + raw[i % n + 1]) / 4 end
    raw = eased
  end
  return raw
end

local function buildRoad(track, env)
  local samples, n = track.samples, track.count
  local verts = {}
  local wear = brakeWear(track)
  local function column(s, along)
    local sun = s.nx * env.sun[1] + s.ny * env.sun[2]
    local lean = math.max(-1, math.min(1, -s.k * 45 * M))
    local line = (s.lineX - s.x) * s.nx + (s.lineY - s.y) * s.ny
    local ex, ey = (s.rx - s.lx) / s.w, (s.ry - s.ly) / s.w
    local kl = (s.gutterL or 0) > 0 and 2 or s.kerbL and 1 or 0
    local kr = (s.gutterR or 0) > 0 and 2 or s.kerbR and 1 or 0
    local w = s.w
    local function add(x, y, dL, dR)
      verts[#verts + 1] = { x, y, along, 0, dL, dR, kl, kr,
        (dL - w / 2 - line) / M, wear[s.index], sun, lean }
    end
    add(s.lx - ex * STRIP, s.ly - ey * STRIP, -STRIP, w + STRIP)
    add(s.lx, s.ly, 0, w)
    add(s.rx, s.ry, w, 0)
    add(s.rx + ex * STRIP, s.ry + ey * STRIP, w + STRIP, -STRIP)
  end
  for i = 1, n do column(samples[i], samples[i].s) end
  column(samples[1], track.length)

  local indices = {}
  for c = 0, n - 1 do
    local base = c * 4
    for strip = 1, 3 do
      local a, b = base + strip, base + strip + 1
      local d, e = a + 4, b + 4
      indices[#indices + 1] = a
      indices[#indices + 1] = b
      indices[#indices + 1] = e
      indices[#indices + 1] = a
      indices[#indices + 1] = e
      indices[#indices + 1] = d
    end
  end
  local mesh = love.graphics.newMesh(ROAD_FORMAT, verts, "triangles", "static")
  mesh:setVertexMap(indices)
  return mesh
end

local function buildGravel(track, theme)
  local samples, n = track.samples, track.count
  local verts, indices = {}, {}
  local g = theme.gravel
  local function strip(side, key)
    local run = {}
    for i = 1, n + 1 do
      local s = samples[(i - 1) % n + 1]
      if s[key] > 0.5 then
        run[#run + 1] = s
      elseif #run > 0 then
        local base = #verts
        local sign = side == "l" and -1 or 1
        for r, q in ipairs(run) do
          local ex, ey = q[side .. "x"], q[side .. "y"]
          local fade = math.min(1, math.min(r - 1, #run - r) / 4)
          local d = math.min(q[key], q["barrier" .. side] - M * 0.6) + KERB * 0.7
          verts[#verts + 1] = { ex, ey, 0, 1, g[1], g[2], g[3], fade }
          verts[#verts + 1] = { ex + q.nx * sign * d, ey + q.ny * sign * d, 0, 0, g[1], g[2], g[3], fade }
          if r < #run then
            local v = base + (r - 1) * 2 + 1
            indices[#indices + 1] = v
            indices[#indices + 1] = v + 1
            indices[#indices + 1] = v + 3
            indices[#indices + 1] = v
            indices[#indices + 1] = v + 3
            indices[#indices + 1] = v + 2
          end
        end
        run = {}
      end
    end
  end
  strip("l", "gravelL")
  strip("r", "gravelR")
  if #verts < 3 then return nil end
  local mesh = love.graphics.newMesh(verts, "triangles", "static")
  mesh:setVertexMap(indices)
  return mesh
end

local function barrierMesh(points, theme, halfWidth, open)
  local verts, indices = {}, {}
  local n = #points
  local segment = 0
  for i = 1, open and n - 1 or n do
    local a, b = points[i], points[i % n + 1]
    local dx, dy = b.x - a.x, b.y - a.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.01 then
      dx, dy = dx / len, dy / len
      local nx, ny = -dy * halfWidth, dx * halfWidth
      local band = math.floor(segment / 3) % 2 == 0 and theme.barrierA or theme.barrierB
      segment = segment + 1
      local base = #verts
      local function add(x, y)
        verts[#verts + 1] = { x, y, 0, 0, band[1], band[2], band[3], 1 }
      end
      add(a.x + nx, a.y + ny)
      add(a.x - nx, a.y - ny)
      add(b.x - nx, b.y - ny)
      add(b.x + nx, b.y + ny)
      for _, k in ipairs({ 1, 2, 3, 1, 3, 4 }) do indices[#indices + 1] = base + k end
    end
  end
  local mesh = love.graphics.newMesh(verts, "triangles", "static")
  mesh:setVertexMap(indices)
  return mesh
end

-- A fence's shadow, from its foot to where its top falls, so it never comes loose
-- from the fence however low the sun is.
local function fenceShadow(points, halfWidth, env, open)
  local verts, indices = {}, {}
  local n = #points
  local sx, sy = env.sun[1] * env.shadowLength * 1.35, env.sun[2] * env.shadowLength * 1.35
  for i = 1, open and n - 1 or n do
    local a, b = points[i], points[i % n + 1]
    local nx, ny = a.y - b.y, b.x - a.x
    local len = math.sqrt(nx * nx + ny * ny)
    if len > 0.01 then
      -- Past the fence's own edge, on the side the shadow falls.
      local k = halfWidth / len * (nx * sx + ny * sy < 0 and -1 or 1)
      local ox, oy = sx + nx * k, sy + ny * k
      local base = #verts
      verts[base + 1] = { a.x, a.y, 0, 0, 0, 0, 0, 1 }
      verts[base + 2] = { b.x, b.y, 0, 0, 0, 0, 0, 1 }
      verts[base + 3] = { b.x + ox, b.y + oy, 0, 0, 0, 0, 0, 1 }
      verts[base + 4] = { a.x + ox, a.y + oy, 0, 0, 0, 0, 0, 1 }
      for _, v in ipairs({ 1, 2, 3, 1, 3, 4 }) do indices[#indices + 1] = base + v end
    end
  end
  local mesh = love.graphics.newMesh(verts, "triangles", "static")
  mesh:setVertexMap(indices)
  return mesh
end

-- Flat coloured rectangles, baked into one mesh. Drawing them one at a time costs
-- a slow phone more than the rest of the world put together. frame is an optional
-- { x, y, angle } the rectangle is placed in.
local function addRect(rects, x, y, w, h, c, alpha, frame)
  rects[#rects + 1] = { x = x, y = y, w = w, h = h, c = c, alpha = alpha or 1, frame = frame }
end

local function rectMesh(rects)
  if #rects == 0 then return nil end
  local verts, indices = {}, {}
  for _, r in ipairs(rects) do
    local c, f = r.c, r.frame
    local ox, oy, ca, sa = 0, 0, 1, 0
    if f then ox, oy, ca, sa = f[1], f[2], math.cos(f[3]), math.sin(f[3]) end
    local base = #verts
    local function corner(x, y)
      verts[#verts + 1] = { ox + x * ca - y * sa, oy + x * sa + y * ca, 0, 0, c[1], c[2], c[3], r.alpha }
    end
    corner(r.x, r.y)
    corner(r.x + r.w, r.y)
    corner(r.x + r.w, r.y + r.h)
    corner(r.x, r.y + r.h)
    for _, k in ipairs({ 1, 2, 3, 1, 3, 4 }) do indices[#indices + 1] = base + k end
  end
  local mesh = love.graphics.newMesh(verts, "triangles", "static")
  mesh:setVertexMap(indices)
  return mesh
end

local function outsideRoad(track, x, y, clearance)
  local i, _, _, off, side = track:locate(x, y)
  if off <= 0 then return false end
  local s = track.samples[i]
  local barrier = side == "l" and s.barrierl or s.barrierr
  return off > barrier + clearance
end

-- Trees and containers stand this far clear of a sponsor board, so the board shows.
local BOARD_CLEARANCE = 6.5 * M
-- And this far clear of the grandstand, a tree's crown reaching about that far.
local STAND_CLEARANCE = 5 * M

local function nearStand(track, x, y, pad)
  local st = track.stand
  if not st then return false end
  local ca, sa = math.cos(st.angle), math.sin(st.angle)
  local dx, dy = x - st.x, y - st.y
  return math.abs(dx * ca + dy * sa) < st.len / 2 + pad and math.abs(-dx * sa + dy * ca) < st.depth / 2 + pad
end

local function scatter(track, theme, rng, boardList)
  local b = track.bounds
  local margin = 80 * M
  local items = {}
  local attempts = theme.scenery == "containers" and 320 or 3000
  -- As many tries a square kilometre on a bigger track, so a long one isn't bare.
  -- Every track up to a square kilometre keeps the scenery it always had.
  local area = (b.maxX - b.minX + 2 * margin) * (b.maxY - b.minY + 2 * margin) / (1000 * M) ^ 2
  attempts = math.floor(attempts * math.min(math.max(area, 1), 6))
  for _ = 1, attempts do
    local x = rng:random(b.minX - margin, b.maxX + margin)
    local y = rng:random(b.minY - margin, b.maxY + margin)
    -- Clumps read as woodland; a pure random spread reads as confetti.
    local clump = compat.noise(x / 1400, y / 1400)
    if clump > (theme.clump or 0.34) and outsideRoad(track, x, y, 3 * M) and not boards.near(boardList, x, y, BOARD_CLEARANCE)
      and not nearStand(track, x, y, STAND_CLEARANCE) then
      items[#items + 1] = { x = x, y = y, spin = rng:random() * math.pi * 2, s = 0.75 + rng:random() * 0.7 }
    end
  end
  return items
end

local BOX_COLORS = { { 0.93, 0.2, 0.2 }, { 0.1, 0.5, 0.92 }, { 0.98, 0.72, 0.1 }, { 0.12, 0.72, 0.5 }, { 0.95, 0.95, 0.97 } }

-- Where a track's scenery stands, as plain data: the same every time for the same
-- track, so it's worked out once and kept with the track (src/sim/track_store.lua
-- writes it into the track's file, and the builds ship the built-in ones).
function renderer.placeScenery(track)
  local theme = environment.theme(track.theme)
  local placed = track.scenery
  if placed and placed.kind == theme.scenery then return placed end
  local rng = love.math.newRandomGenerator(track.count * 7 + 3)
  local boardList = renderer.boardSpots(track)
  local items = scatter(track, theme, rng, boardList)
  local boxes = {}
  if theme.scenery == "containers" then
    -- Stacks of shipping containers, squared up with the quay.
    for i, item in ipairs(items) do
      if i % 2 == 0 then
        local stack = math.floor(item.x / 240) * 240 + 120
        local row = math.floor(item.y / 90) * 90 + 45
        boxes[stack .. ":" .. row] = { x = stack, y = row, color = (i % #BOX_COLORS) + 1, h = 1 + i % 3 }
      end
    end
  end
  local list = {}
  for _, box in pairs(boxes) do
    if outsideRoad(track, box.x, box.y, 7 * M) and not boards.near(boardList, box.x, box.y, BOARD_CLEARANCE) then
      list[#list + 1] = box
    end
  end
  -- In a fixed order, so the same track always draws them alike.
  table.sort(list, function(a, b) return a.y < b.y or (a.y == b.y and a.x < b.x) end)
  placed = { kind = theme.scenery, items = items, boxes = list }
  track.scenery = placed
  return placed
end
trackStore.prepare = renderer.placeScenery

local function buildScenery(track, theme, submerged)
  local placed = renderer.placeScenery(track)
  local items = placed.items
  local batches = {}
  -- Canopies have the sun painted on, so only palms may spin.
  local function add(image, item, size, angle)
    if submerged and submerged(item) then return end
    batches[image] = batches[image] or love.graphics.newSpriteBatch(image, 3000, "static")
    local w, h = image:getDimensions()
    local scale = size * item.s / w
    batches[image]:add(item.x, item.y, angle or 0, scale, scale, w / 2, h / 2)
  end

  if theme.scenery == "trees" then
    for i, item in ipairs(items) do add(textures.tree[i % 3 + 1], item, 8.5 * M) end
  elseif theme.scenery == "palms" then
    for i, item in ipairs(items) do
      if i % 2 == 0 then add(textures.palm, item, 7 * M, item.spin)
      else add(textures.shrub, item, 3 * M) end
    end
  elseif theme.scenery == "pines" then
    -- Umbrella pines over cypresses and flowering oleanders.
    for i, item in ipairs(items) do
      local k = i % 5
      if k < 2 then add(textures.pine, item, 10 * M)
      elseif k < 4 then add(textures.cypress, item, 3.6 * M)
      else add(textures.oleander, item, 3.2 * M) end
    end
  elseif theme.scenery == "heath" then
    -- Mostly low: heather, gorse and boulders, with a tree now and then.
    for i, item in ipairs(items) do
      local k = i % 7
      if k == 0 then add(textures.tree[i % 3 + 1], item, 8 * M)
      elseif k < 3 then add(textures.heather, item, 3.2 * M)
      elseif k < 5 then add(textures.gorse, item, 3 * M)
      else add(textures.rock, item, 2.6 * M) end
    end
  elseif theme.scenery == "conifers" then
    -- Spruces may spin: their rings carry no painted sun.
    for i, item in ipairs(items) do
      if i % 4 == 0 then add(textures.tree[i % 3 + 1], item, 8.5 * M)
      else add(textures.conifer, item, 8 * M, item.spin) end
    end
  end
  local list = {}
  for i, box in ipairs(placed.boxes) do
    if not submerged or not submerged(box) then
      list[#list + 1] = { x = box.x, y = box.y, h = box.h, color = BOX_COLORS[box.color] }
    end
  end
  return batches, list
end

-- Every sponsor board on the track, numbered; see src/render/boards.lua.
function renderer.boardSpots(track)
  local st = track.stand
  return boards.place(track, st and { { x = st.x, y = st.y, angle = st.angle, len = st.len, depth = st.depth } } or {})
end

local function buildGridBoxes(track)
  local rects = {}
  local paint = { 0.92, 0.92, 0.88 }
  local w, near, far, thick = 1.3 * M, 3.2 * M, 3.6 * M, 2
  for slot = 1, 6 do
    local x, y, angle = track:gridSlot(slot)
    local frame = { x, y, angle }
    addRect(rects, near, -w - thick / 2, far - near + thick / 2, thick, paint, 0.8, frame)
    addRect(rects, far - thick / 2, -w + thick / 2, thick, w * 2 - thick, paint, 0.8, frame)
    addRect(rects, near, w - thick / 2, far - near + thick / 2, thick, paint, 0.8, frame)
  end
  return rectMesh(rects)
end

local function buildBoxes(boxes, env, list)
  if list.has("container") then
    for _, box in ipairs(boxes) do list.add("container", box.x, box.y, { color = box.color, tall = box.h }) end
    return nil
  end
  local rects = {}
  local sx, sy = env.sun[1] * env.shadowLength, env.sun[2] * env.shadowLength
  local w, h, edge = 12.2 * M, 2.5 * M, 1.5
  for _, box in ipairs(boxes) do
    local x, y = box.x - w / 2, box.y - h / 2
    addRect(rects, x + sx * box.h * 1.6, y + sy * box.h * 1.6, w, h, { 0, 0, 0 }, env.shadowAlpha)
    addRect(rects, x - edge, y - edge, w + edge * 2, h + edge * 2, INK)
    addRect(rects, x + edge, y + edge, w - edge * 2, h - edge * 2, box.color)
  end
  return rectMesh(rects)
end

local function buildStand(st, env, list)
  -- Its front row is at the top of the picture, which has to face the road.
  if list.add("stand", st.x, st.y, { angle = st.angle, flip = st.side == "l" }) then return nil end
  local CROWD = { { 0.98, 0.25, 0.25 }, { 0.2, 0.55, 0.98 }, { 0.99, 0.85, 0.2 }, { 0.98, 0.98, 0.98 }, { 0.98, 0.45, 0.75 } }
  local rects = {}
  local frame = { st.x, st.y, st.angle }
  local w, h = st.len, st.depth
  addRect(rects, -w / 2 + 12, -h / 2 + 12, w, h, { 0, 0, 0 }, env.shadowAlpha, frame)
  addRect(rects, -w / 2, -h / 2, w, h, { 0.32, 0.36, 0.5 }, 1, frame)
  local rng = love.math.newRandomGenerator(5)
  for row = 0, 9 do
    for col = 0, 150 do
      if rng:random() > 0.2 then
        local c = CROWD[rng:random(1, #CROWD)]
        addRect(rects, -w / 2 + 6 + col * (w - 12) / 150, -h / 2 + 5 + row * (h - 8) / 10, 3, 3, c, 1, frame)
      end
    end
  end
  return rectMesh(rects)
end

-- Where the road studs go: along both edges of the road, as { x, y, side }.
function renderer.studSpots(track)
  local spots = {}
  local stride = math.max(1, math.floor(STUD_SPACING / config.SAMPLE_SPACING))
  for i = 1, track.count, stride do
    local s = track.samples[i]
    local reach = s.w / 2 - STUD_INSET * M
    spots[#spots + 1] = { x = s.x - s.nx * reach, y = s.y - s.ny * reach, side = -1 }
    spots[#spots + 1] = { x = s.x + s.nx * reach, y = s.y + s.ny * reach, side = 1 }
  end
  return spots
end

-- Studs are drawn into the lightmap, so what shows is the paint they sit on: amber
-- down one edge and white down the other, to tell the sides apart in a spin.
local function buildStuds(track)
  textures.load()
  local spots = renderer.studSpots(track)
  local batch = love.graphics.newSpriteBatch(textures.blob, #spots, "static")
  local scale = STUD_SIZE * M / textures.blob:getWidth()
  for _, spot in ipairs(spots) do
    if spot.side < 0 then batch:setColor(1, 0.68, 0.22, 1) else batch:setColor(0.9, 0.95, 1, 1) end
    batch:add(spot.x, spot.y, 0, scale, scale, 32, 32)
  end
  return batch
end

-- The lamps cars throw shadows from: the ones lampBatch lights. By day, and at
-- dusk with the sun still up, there are none.
local function lamplight(self)
  local env = self.env
  if not env.lights or env.sunHeight then return nil end
  if env.floodlit then return carLight.lamps(self.floods, FLOOD_RANGE * M) end
  return carLight.lamps(self.pools, POOL_RANGE * M)
end

-- The truss over the start, bay by bay, with its panel of lamps, in the frame of the
-- start line. nil when it has no picture.
local function buildGantry(atlas, start, env)
  -- The sun, as the start line sees it.
  local c, s = math.cos(start.angle), math.sin(start.angle)
  local turned = setmetatable({ sun = { env.sun[1] * c + env.sun[2] * s, env.sun[2] * c - env.sun[1] * s } }, { __index = env })
  local list = props.list(atlas, turned)
  if not (list.has("gantry") and list.has("lights")) then return nil end
  local span = start.w + 4 * M
  local bays = math.floor(span / (2.4 * M) + 0.5)
  for i = 1, bays do list.add("gantry", 0, (i - 0.5 - bays / 2) * 2.4 * M) end
  list.add("lights", 0, 0)
  return list.mesh()
end

-- trackName is a built-in track's name, which its sold boards are filed under;
-- nil for one of the player's own.
function renderer.load(track, timeName, trackName)
  textures.load()
  local self = {}
  self.track = track
  self.theme = environment.theme(track.theme)
  self.env = environment.time(timeName)

  self.roadShader = renderer.roadShader or love.graphics.newShader(ROAD_SHADER)
  self.groundShader = renderer.groundShader or love.graphics.newShader(GROUND_SHADER)
  self.gravelShader = renderer.gravelShader or love.graphics.newShader(GRAVEL_SHADER)
  renderer.roadShader, renderer.groundShader, renderer.gravelShader =
    self.roadShader, self.groundShader, self.gravelShader

  self.road = buildRoad(track, self.env)
  self.gravel = buildGravel(track, self.theme)
  self.barrierL = barrierMesh(track.barrierL, self.theme, config.BARRIER_THICKNESS * M / 2)
  self.barrierR = barrierMesh(track.barrierR, self.theme, config.BARRIER_THICKNESS * M / 2)
  local ink = { barrierA = INK, barrierB = INK }
  self.barrierEdgeL = barrierMesh(track.barrierL, ink, config.BARRIER_THICKNESS * M / 2 + 2.5)
  self.barrierEdgeR = barrierMesh(track.barrierR, ink, config.BARRIER_THICKNESS * M / 2 + 2.5)

  self.barrierShadowL = fenceShadow(track.barrierL, config.BARRIER_THICKNESS * M / 2 + 1, self.env)
  self.barrierShadowR = fenceShadow(track.barrierR, config.BARRIER_THICKNESS * M / 2 + 1, self.env)

  local b = track.bounds
  local pad = 220 * M
  self.ground = love.graphics.newMesh({
    { b.minX - pad, b.minY - pad, 0, 0 },
    { b.maxX + pad, b.minY - pad, 1, 0 },
    { b.maxX + pad, b.maxY + pad, 1, 1 },
    { b.minX - pad, b.maxY + pad, 0, 1 },
  }, "fan", "static")

  local boardList = renderer.boardSpots(track)
  self.boardList = boardList
  self.boards = boards.build(boardList, trackName, track.title, self.env, addRect, rectMesh)
  local submerged
  local names = { "gantry", "lights", unpack(water.PROPS[track.theme] or {}) }
  if track.stand then names[#names + 1] = "stand" end
  if self.theme.scenery == "containers" and not water.PROPS[track.theme] then names[#names + 1] = "container" end
  self.atlas = props.atlas(names)
  local list = props.list(self.atlas, self.env)
  self.water, submerged = water.circuit(track, self.atlas, self.env)
  self.batches, self.boxes = buildScenery(track, self.theme, submerged)
  self.gridBoxes = buildGridBoxes(track)
  self.boxMesh = buildBoxes(self.boxes, self.env, list)
  self.standMesh = track.stand and buildStand(track.stand, self.env, list) or nil
  self.props = list.mesh()

  -- Floodlights around the lap for night racing.
  self.floods = {}
  local stride = math.floor(55 / config.SAMPLE_SPACING)
  for i = 1, track.count, stride do
    local s = track.samples[i]
    local side = (math.floor(i / stride) % 2 == 0) and "l" or "r"
    local sign = side == "l" and -1 or 1
    local d = s.w / 2 + s["barrier" .. side] + M * 1.2
    self.floods[#self.floods + 1] = { x = s.x + s.nx * sign * d, y = s.y + s.ny * sign * d, nx = -s.nx * sign, ny = -s.ny * sign }
  end

  local start = track.samples[1]
  self.start = { x = start.x, y = start.y, angle = math.atan2(start.ty, start.tx), w = start.w }
  self.gantry = buildGantry(self.atlas, self.start, self.env)
  -- Unlit circuits still light the grid, which marks every lap.
  self.pools = { { x = start.x, y = start.y } }
  if self.env.studs then self.studs = buildStuds(track) end
  self.lamplight = lamplight(self)
  return setmetatable(self, { __index = renderer })
end

-- The ground under everything, painted by its shader for the theme.
local function drawGroundPlane(self)
  local shader = self.groundShader
  shader:send("noise", textures.noise)
  shader:send("colorA", self.theme.groundA)
  shader:send("colorB", self.theme.groundB)
  shader:send("pattern", self.theme.pattern)
  love.graphics.setShader(shader)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(self.ground)
  love.graphics.setShader()
end

-- The playground's containers, baked like the quay's: shadow, ink, then paint.
local LOT_COLORS = { { 0.93, 0.2, 0.2 }, { 0.1, 0.5, 0.92 }, { 0.98, 0.72, 0.1 }, { 0.12, 0.72, 0.5 }, { 0.95, 0.95, 0.97 } }

local function lotBlocks(layout, env)
  local rects = {}
  local sx, sy = env.sun[1] * env.shadowLength * 3, env.sun[2] * env.shadowLength * 3
  local cw, ch, edge = lot.CONTAINER_W, lot.CONTAINER_H, 1.5
  local n = 0
  for _, b in ipairs(layout.blocks) do
    addRect(rects, b.x + sx, b.y + sy, b.w, b.h, { 0, 0, 0 }, env.shadowAlpha)
    addRect(rects, b.x - edge, b.y - edge, b.w + edge * 2, b.h + edge * 2, INK)
    for c = 0, b.cols - 1 do
      for r = 0, b.rows - 1 do
        n = n + 1
        local x, y = b.x + c * cw, b.y + r * ch
        addRect(rects, x + edge, y + edge, cw - edge * 2, ch - edge * 2, LOT_COLORS[(n * 3) % #LOT_COLORS + 1])
      end
    end
  end
  return rectMesh(rects)
end

local function lotWall(self, layout)
  local half = lot.WALL_HALF
  local paint = { barrierA = { 0.98, 0.98, 0.96 }, barrierB = { 0.93, 0.13, 0.18 } }
  local ink = { barrierA = INK, barrierB = INK }
  self.wall = barrierMesh(layout.wall, paint, half, true)
  self.wallEdge = barrierMesh(layout.wall, ink, half + 2.5, true)
  self.wallShadow = fenceShadow(layout.wall, half + 1, self.env, true)
end

-- Painted markings: the start box, the donut ring and the slalom's line.
local function drawLotPaint(layout)
  love.graphics.setColor(0.98, 0.98, 0.96, 0.85)
  love.graphics.setLineWidth(4)
  local b = layout.startBox
  love.graphics.rectangle("line", b.x, b.y, b.w, b.h)
  local d = layout.donut
  love.graphics.circle("line", d.x, d.y, d.ring, 64)
  love.graphics.circle("line", d.x, d.y, d.ring + 6 * M, 64)
  local sl = layout.slalom
  love.graphics.setColor(0.98, 0.82, 0.12, 0.9)
  for y = sl.fromY, sl.toY, -4 * M do
    love.graphics.line(sl.x, y, sl.x, y - 2 * M)
  end
end

local function drawPillars(layout, env)
  local sx, sy = env.sun[1] * env.shadowLength * 2, env.sun[2] * env.shadowLength * 2
  for _, p in ipairs(layout.pillars) do
    love.graphics.setColor(0, 0, 0, env.shadowAlpha)
    love.graphics.circle("fill", p.x + sx, p.y + sy, p.r)
    love.graphics.setColor(INK)
    love.graphics.circle("fill", p.x, p.y, p.r + 2.5)
    -- A stack of tyres, looked down on: rings, with the hole in the middle.
    for i, shade in ipairs({ 0.2, 0.28, 0.2, 0.28 }) do
      love.graphics.setColor(shade, shade, shade + 0.03)
      love.graphics.circle("fill", p.x, p.y, p.r * (1 - (i - 1) * 0.16))
    end
    love.graphics.setColor(0.93, 0.13, 0.18)
    love.graphics.setLineWidth(3)
    love.graphics.circle("line", p.x, p.y, p.r * 0.72)
    love.graphics.setColor(0.06, 0.06, 0.08)
    love.graphics.circle("fill", p.x, p.y, p.r * 0.3)
  end
end

-- The containers and stacks of tyres of a playground or a city map, in one mesh. nil
-- when either has no picture.
function renderer.standing(atlas, layout, env, colors)
  local list = props.list(atlas, env)
  if not (list.has("container") and list.has("tyres")) then return nil end
  props.containers(list, layout.blocks, colors)
  for _, p in ipairs(layout.pillars) do list.add("tyres", p.x, p.y, { size = p.r / (2.39 * M) }) end
  return list.mesh()
end

-- Cones move, so they're drawn where they are, and only near the screen.
function renderer.drawCones(self, cones)
  local sw, sh = viewSize()
  local cx, cy = love.graphics.inverseTransformPoint(sw / 2, sh / 2)
  local ex, ey = love.graphics.inverseTransformPoint(0, 0)
  local reach = (ex - cx) ^ 2 + (ey - cy) ^ 2 + (4 * M) ^ 2
  local env = self.env
  local sx, sy = env.sun[1] * env.shadowLength * 0.8, env.sun[2] * env.shadowLength * 0.8
  local r = lot.CONE_RADIUS
  for _, cone in ipairs(cones) do
    local x, y = cone.body:getPosition()
    if (x - cx) ^ 2 + (y - cy) ^ 2 < reach
      and not props.draw(self.atlas, "cone", x, y, cone.body:getAngle(), r / (0.4 * M), env) then
      love.graphics.setColor(0, 0, 0, env.shadowAlpha)
      -- Drawn bigger than it is to hit, so it reads from the chase camera.
      love.graphics.circle("fill", x + sx, y + sy, r * 2)
      love.graphics.setColor(INK)
      love.graphics.circle("fill", x, y, r * 2 + 2)
      love.graphics.setColor(1, 0.45, 0.08)
      love.graphics.circle("fill", x, y, r * 2)
      love.graphics.setColor(0.98, 0.98, 0.96)
      love.graphics.circle("fill", x, y, r * 1.3)
      love.graphics.setColor(1, 0.45, 0.08)
      love.graphics.circle("fill", x, y, r * 0.75)
    end
  end
end

-- Freestyle has no circuit: just a huge concrete apron with worn paint, and the
-- playground in the middle of it.
function renderer.loadApron(timeName)
  textures.load()
  local self = {}
  self.theme = {
    groundA = { 0.42, 0.46, 0.58 }, groundB = { 0.38, 0.42, 0.54 }, pattern = 2,
    dust = { 0.8, 0.82, 0.86 },
  }
  self.env = environment.time(timeName)
  self.groundShader = renderer.groundShader or love.graphics.newShader(GROUND_SHADER)
  renderer.groundShader = self.groundShader
  local extent = 12000 * M
  self.ground = love.graphics.newMesh({
    { -extent, -extent, 0, 0 }, { extent, -extent, 1, 0 },
    { extent, extent, 1, 1 }, { -extent, extent, 0, 1 },
  }, "fan", "static")

  self.layout = lot.layout()
  lotWall(self, self.layout)
  self.atlas = props.atlas({ "container", "tyres", "cone" })
  self.props = renderer.standing(self.atlas, self.layout, self.env, LOT_COLORS)
  if not self.props then self.blockMesh = lotBlocks(self.layout, self.env) end

  self.floods, self.pools = {}, {}
  for x = -8, 8 do
    for y = -8, 8 do
      self.floods[#self.floods + 1] = { x = x * 70 * M, y = y * 70 * M, nx = 0, ny = 0 }
      -- Scattered lamps, for something to drive around in the dark.
      if x % 3 == 0 and y % 3 == 0 then self.pools[#self.pools + 1] = { x = x * 70 * M, y = y * 70 * M } end
    end
  end

  self.lamplight = lamplight(self)

  function self:drawGround()
    drawGroundPlane(self)

    -- Painted bays around wherever the camera is looking.
    local vw, vh = viewSize()
    local tx, ty = love.graphics.inverseTransformPoint(vw / 2, vh / 2)
    local cell = 40 * M
    local reach = 5
    local cx, cy = math.floor(tx / cell), math.floor(ty / cell)
    love.graphics.setLineWidth(5)
    love.graphics.setColor(0.98, 0.82, 0.12, 0.9)
    for i = -reach, reach do
      local x, y = (cx + i) * cell, (cy + i) * cell
      love.graphics.line(x, (cy - reach) * cell, x, (cy + reach) * cell)
      love.graphics.line((cx - reach) * cell, y, (cx + reach) * cell, y)
    end

    drawLotPaint(self.layout)
    love.graphics.setColor(1, 1, 1, self.env.shadowAlpha * 0.9)
    love.graphics.draw(self.wallShadow)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.wallEdge)
    love.graphics.draw(self.wall)
    if self.props then love.graphics.draw(self.props)
    else
      love.graphics.draw(self.blockMesh)
      drawPillars(self.layout, self.env)
    end
  end

  self.drawCones = renderer.drawCones
  function self:drawOverhead() end
  function self:drawGlow() end
  self.drawLights = renderer.drawLights
  return self
end

-- Everything under the cars.
function renderer:drawGround()
  if not BUSHES then
    BUSHES = {}
    for _, name in ipairs({ "shrub", "oleander", "heather", "gorse", "rock" }) do BUSHES[textures[name]] = true end
  end
  drawGroundPlane(self)

  if self.water then
    love.graphics.setColor(1, 1, 1)
    water.draw(self.water, viewSize())
  end
  if self.gravel then
    love.graphics.setShader(self.gravelShader)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.gravel)
    love.graphics.setShader()
  end

  local road = self.roadShader
  road:send("roadColor", self.theme.road)
  road:send("centerPaint", self.theme.centerPaint or CENTER_PAINT)
  road:send("trackLength", self.track.length)
  road:send("street", environment.roadSkin(self.track.theme, self.track.road) == "street" and 1 or 0)
  road:send("noise", textures.noise)
  road:send("verge", self.theme.gravel)
  love.graphics.setShader(road)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(self.road)
  love.graphics.setShader()

  love.graphics.draw(self.gridBoxes)

  love.graphics.setColor(1, 1, 1, self.env.shadowAlpha * 0.9)
  love.graphics.draw(self.barrierShadowL)
  love.graphics.draw(self.barrierShadowR)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(self.barrierEdgeL)
  love.graphics.draw(self.barrierEdgeR)
  love.graphics.draw(self.barrierL)
  love.graphics.draw(self.barrierR)
  boards.draw(self.boards)

  -- Scenery shadows, then the scenery itself.
  local env = self.env
  local sx, sy = env.sun[1] * env.shadowLength * 1.8, env.sun[2] * env.shadowLength * 1.8
  love.graphics.setColor(0, 0, 0, env.shadowAlpha)
  -- A bush is low, so with the sun down its shadow stays closer than a tree's.
  local low = math.min(1, BUSH_SHADOW / (env.shadowLength * 1.8))
  for image, batch in pairs(self.batches) do
    local k = BUSHES[image] and low or 1
    love.graphics.draw(batch, sx * k, sy * k)
  end
  love.graphics.setColor(1, 1, 1)
  for _, batch in pairs(self.batches) do love.graphics.draw(batch) end
  if self.boxMesh then love.graphics.draw(self.boxMesh) end
  if self.standMesh then love.graphics.draw(self.standMesh) end
  if self.props then love.graphics.draw(self.props) end
end

-- How bright the gantry's lamp i is, 0 to 1, from Race:startLights: lit ones
-- full, and all of them fading fast once they're out.
local OUT_FADE = 0.12
local function lampLevel(i, lit, out)
  if out then return math.max(0, 1 - out / OUT_FADE) end
  return i <= lit and 1 or 0
end

-- The start gantry passes over the top of the cars.
function renderer:drawOverhead(lit, out)
  local st = self.start
  local env = self.env
  love.graphics.push()
  love.graphics.translate(st.x, st.y)
  love.graphics.rotate(st.angle)
  local span = st.w / 2 + 2 * M
  if self.gantry then
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.gantry)
    for i = 1, 5 do
      local k = lampLevel(i, lit or 0, out)
      love.graphics.setColor(0.24 + 0.76 * k, 0.05 + 0.05 * k, 0.05 + 0.03 * k)
      love.graphics.circle("fill", 0, (i - 3) * M * 1.1, M * 0.33)
    end
    love.graphics.pop()
    return
  end
  local sx = env.sun[1] * 16
  love.graphics.setColor(0, 0, 0, env.shadowAlpha)
  love.graphics.rectangle("fill", -M * 0.5 + sx, -span, M, span * 2)
  love.graphics.setColor(0.16, 0.17, 0.2)
  love.graphics.rectangle("fill", -M * 0.5, -span, M, span * 2)
  love.graphics.setColor(0.3, 0.31, 0.35)
  love.graphics.setLineWidth(2)
  for y = -span, span, M * 1.2 do
    love.graphics.line(-M * 0.5, y, M * 0.5, y + M * 0.6)
  end
  for i = 1, 5 do
    local y = (i - 3) * M * 1.1
    love.graphics.setColor(0.03, 0.03, 0.04)
    love.graphics.rectangle("fill", -M * 0.45, y - M * 0.45, M * 0.9, M * 0.9, 2)
    local k = lampLevel(i, lit or 0, out)
    love.graphics.setColor(0.24 + 0.76 * k, 0.05 + 0.05 * k, 0.05 + 0.03 * k)
    love.graphics.circle("fill", 0, y, M * 0.3)
  end
  love.graphics.pop()
end

function renderer:drawGlow(lit, out)
  local st = self.start
  local ca, sa = math.cos(st.angle), math.sin(st.angle)
  for i = 1, 5 do
    local k = lampLevel(i, lit or 0, out)
    if k <= 0 then break end
    local y = (i - 3) * M * 1.1
    love.graphics.setColor(1, 0.12, 0.06, k)
    local size = M * 3 / textures.blob:getWidth()
    love.graphics.draw(textures.blob, st.x - sa * y, st.y + ca * y, 0, size, size, 32, 32)
  end
end

-- The lamps never move, so the first night frame bakes them into one batch:
-- floodlights on a floodlit circuit, pools of light on an unlit one.
local function lampBatch(self)
  if self.lamps then return self.lamps end
  local blob = textures.blob
  local floodlit = self.env.floodlit
  local list = floodlit and self.floods or self.pools
  local batch = love.graphics.newSpriteBatch(blob, math.max(1, #list), "static")
  if floodlit then
    local scale = 62 * M / blob:getWidth()
    batch:setColor(0.78, 0.74, 0.62, 1)
    for _, f in ipairs(list) do batch:add(f.x + f.nx * 12 * M, f.y + f.ny * 12 * M, 0, scale, scale, 32, 32) end
  else
    local scale = POOL_SIZE * M / blob:getWidth()
    batch:setColor(0.62, 0.6, 0.52, 1)
    for _, p in ipairs(list) do batch:add(p.x, p.y, 0, scale, scale, 32, 32) end
  end
  self.lamps = batch
  return batch
end

function renderer:drawLights()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(lampBatch(self))
  if not self.env.floodlit and self.studs then love.graphics.draw(self.studs) end
end

renderer.viewSize = viewSize
renderer.drawPillars = drawPillars
renderer.INK = INK

return renderer
