-- A car's model, for the garage: made in Blender (the models repository, toys/), read from
-- assets/cars/<body>/model.bin and drawn as a real shape in a few flat tones with an
-- ink line round it. Only the garage uses it. In a race a car is its pictures.
local assets = require("src.assets")
local compat = require("src.compat")

local model = {}

-- What each part is made of, in the order of MATS in toys/blender/kit.py there. The first
-- wears the car's paint.
local MATERIALS = {
  false, { .085, .125, .18 }, { .045, .045, .055 }, { .13, .13, .155 }, { .90, .95, 1 }, { .93, .10, .08 },
  { .95, .56, .10 }, { .05, .05, .07 }, { .72, .75, .80 }, { .96, .84, .16 }, { .1, .1, .11 }, { .8, .8, .84 }, { .93, .93, .95 },
  { .06, .13, .36 }, { .26, .60, .86 }, { .82, .10, .10 }, { .62, .43, .27 }, { .42, .45, .50 },
  { .74, .54, .20 },
}
local HEAD, CORNER = 10, 10  -- bytes
local INK = { 0.10, 0.10, 0.16 }
local ATTRIBUTES = { { "VertexPosition", 0, 3 }, { "CarNormal", 3, 3 }, { "CarTint", 4, 4 } }

-- Positions are metres: x to the nose, y to the car's left, z up. The perspective is
-- worked out here, so LÖVE's own flat projection takes it from there.
local VERTEX = [[
  uniform highp vec4 turn;    // cos and sin of the car's angle, then of the camera's height
  uniform highp vec4 place;   // the middle on the canvas, px to the metre there, metres to the camera
  uniform highp vec3 aim;     // the metres up the camera looks, how much fatter for the ink, 1 for a shadow
  uniform highp vec3 sun;     // towards the light, in the room
  varying highp vec3 facing;
  varying vec4 tint;
  vec4 position(mat4 transform_projection, vec4 vertex_position) {
    highp vec3 p = vertex_position.xyz + CarNormal * aim.y;
    p = vec3(p.x * turn.x - p.y * turn.y, p.x * turn.y + p.y * turn.x, p.z);
    facing = vec3(CarNormal.x * turn.x - CarNormal.y * turn.y, CarNormal.x * turn.y + CarNormal.y * turn.x, CarNormal.z);
    tint = CarTint;
    if (aim.z > 0.5) p = vec3(p.xy - sun.xy * p.z / sun.z, 0.0);
    // Room to camera: x across, up the screen, and towards the eye.
    highp float h = p.z - aim.x;
    highp vec3 v = vec3(p.x, h * turn.z + p.y * turn.w, h * turn.w - p.y * turn.z);
    highp float near = place.w / (place.w - v.z);
    highp float depth = aim.z > 0.5 ? 0.0 : near * 4.0;
    return transform_projection * vec4(place.x + v.x * near * place.z, place.y - v.y * near * place.z, depth, 1.0);
  }
]]
local PIXEL = [[
  uniform highp vec3 sun;
  uniform vec4 solid;         // one colour for all of it, where its alpha is more than 0
  varying highp vec3 facing;
  varying vec4 tint;
  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    if (solid.a > 0.0) return solid;
    highp vec3 n = normalize(facing);
    highp float lit = dot(n, sun);
    float tone = 0.50 + 0.26 * smoothstep(0.06, 0.09, lit) + 0.20 * smoothstep(0.46, 0.49, lit) + 0.12 * smoothstep(0.86, 0.89, lit);
    // A little of the even light under the tones, so flat planes still differ.
    tone = mix(tone, 0.62 + 0.42 * lit, 0.35);
    vec3 c = mix(tint.rgb, color.rgb, tint.a) * tone;
    c = mix(c, vec3(1.0), 0.10 * smoothstep(0.93, 0.95, lit) * tint.a);
    return vec4(c + vec3(0.0, 0.004, 0.02) * (1.0 - tone), 1.0);
  }
]]

local shader
local kept = {}   -- the one mesh, for the car showing
local canvas, wantW, wantH

-- The mesh of a car, or nil when it has no model that can be read.
function model.mesh(spec)
  if kept.body == spec.bodyStyle then return kept.mesh end
  if kept.mesh then kept.mesh:release() end
  kept = { body = spec.bodyStyle }
  local bytes, path = assets.carModel(spec)
  if not bytes then return nil end
  local ok, mesh = pcall(function()
    assert(bytes:sub(1, 4) == "SPM1", "not a model")
    local corners, count = love.data.unpack("<I2I4", bytes, 5)
    assert(#bytes == HEAD + corners * CORNER + count * 2, "cut short")
    local verts = {}
    for i = 1, corners do
      local x, y, z, nx, ny, nz, mat = love.data.unpack("<i2i2i2i1i1i1B", bytes, HEAD + (i - 1) * CORNER + 1)
      local c = MATERIALS[mat + 1]
      verts[i] = { x / 1000, y / 1000, z / 1000, nx / 127, ny / 127, nz / 127,
        c and c[1] or 1, c and c[2] or 1, c and c[3] or 1, c and 0 or 1 }
    end
    local made = love.graphics.newMesh(compat.vertexFormat(ATTRIBUTES), verts, "triangles", "static")
    made:setVertexMap(love.data.newByteData(bytes:sub(HEAD + corners * CORNER + 1)), "uint16")
    return made
  end)
  if not ok then
    assets.problem(path, "can't be read as a model")
    return nil
  end
  kept.mesh = mesh
  return mesh
end

-- Whether this car has a model to show.
function model.has(spec) return model.mesh(spec) ~= nil end

local function program()
  if not shader then
    shader = love.graphics.newShader(PIXEL, compat.attributeDeclarations(ATTRIBUTES) .. "\n" .. VERTEX)
  end
  return shader
end

local function target(w, h)
  if canvas and wantW == w and wantH == h then return canvas end
  if canvas then canvas:release() end
  wantW, wantH = w, h
  canvas = love.graphics.newCanvas(w, h, { msaa = 4 })
  return canvas
end

local SUN = { -0.42, -0.50, 0.757 }  -- over the camera's left shoulder

-- Where a spot of the floor, in metres from under the car, shows for a view.
function model.floor(view, x, y)
  local ch, sh = math.cos(view.height), math.sin(view.height)
  local up, near = -view.look * ch + y * sh, -view.look * sh - y * ch
  local k = view.away / (view.away - near) * view.scale
  return view.x + x * k, view.y - up * k
end

-- Draws the car, its paint `color`, as view says, in px: x, y is where the camera looks,
-- scale the px to a metre there, angle the car's, height the camera's angle over the
-- floor, look the metres up it aims at, away the metres to it. w by h px is the room
-- there is. False if this graphics card can't.
function model.draw(spec, color, view, w, h)
  local mesh = model.mesh(spec)
  if not mesh or model.broken then return false end
  local ok, why = pcall(function()
    local into, program_ = target(w, h), program()
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setCanvas({ into, depth = true })
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setShader(program_)
    program_:send("turn", { math.cos(view.angle), math.sin(view.angle), math.cos(view.height), math.sin(view.height) })
    program_:send("place", { view.x, view.y, view.scale, view.away })
    program_:send("sun", SUN)
    -- Its shadow on the floor, no spot of it twice.
    love.graphics.setDepthMode("less", true)
    program_:send("aim", { view.look, 0, 1 })
    program_:send("solid", { 0.03, 0.03, 0.06, 0.55 })
    love.graphics.draw(mesh)
    love.graphics.clear(false, false, true)
    -- The ink: the car a little fatter, only its far side.
    love.graphics.setDepthMode("lequal", true)
    love.graphics.setMeshCullMode("front")
    program_:send("aim", { view.look, 0.016, 0 })
    program_:send("solid", { INK[1], INK[2], INK[3], 1 })
    love.graphics.draw(mesh)
    love.graphics.setMeshCullMode("back")
    program_:send("aim", { view.look, 0, 0 })
    program_:send("solid", { 0, 0, 0, 0 })
    love.graphics.setColor(color[1], color[2], color[3])
    love.graphics.draw(mesh)
    love.graphics.pop()
  end)
  if not ok then
    -- An old phone with no depth buffer: the flat picture will do.
    model.broken = true
    love.graphics.reset()
    print("no models here: " .. tostring(why))
    return false
  end
  love.graphics.push("all")
  love.graphics.origin()
  love.graphics.setColor(1, 1, 1)
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.draw(canvas)
  love.graphics.pop()
  return true
end

return model
