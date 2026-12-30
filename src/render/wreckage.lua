-- What comes off a crashed car: torn-off bodywork (src/render/car_damage.lua)
-- and wheels. Only drawn, never in the physics, so no bit can trip a car up and
-- nothing about them goes over the network. Each has a height: it grows as it
-- rises, its shadow falls away from it, it bounces a few times and slides to a
-- stop, then lies there a while and fades.
local config = require("src.config")

local wreckage = { list = {} }

local M = config.METER
local MAX = 28             -- at most this many bits about at once; the oldest go first
local GRAVITY = 16         -- m/s², stronger than real, so a bit lands while it's on screen
local BOUNCE = 0.38        -- of the speed down a bit keeps going back up
local SETTLE = 1.2         -- m/s down below which a landing stops it bouncing
local SLIDE = 7            -- m/s² a body panel slows by on the ground
local ROLL = 3.5           -- and a wheel, which rolls
local SPIN_GRIP = 3        -- /s a bit's spin dies by on the ground
local WALL_BOUNCE = 0.35   -- of the speed into a fence a bit comes back off it with
local WALL_GAP = 0.3 * M   -- how far short of the fence line a bit stops
local FADE = 0.8           -- seconds of fading at the end of a bit's life
local GROWTH = 0.09        -- bigger by this share per metre up
local WHEEL_LENGTH, WHEEL_WIDTH = 0.68, 0.26  -- metres, as car_view draws them

wreckage.onBounce = nil    -- function(bit, speed in m/s), for the knock of it

-- Each race starts clean; track gives the fences bits bounce off (nil: none).
function wreckage.clear(track)
  wreckage.list = {}
  wreckage.track = track
end

-- Puts a bit into the world. It has x, y, a (world px and radians), vx, vy (px/s),
-- va (rad/s), z and vz (m, m/s), life (s), and either wheel = true, or the body
-- piece's mesh and sprite, with color and livery.
function wreckage.add(bit)
  bit.age = 0
  bit.z, bit.vz = bit.z or 0.3, bit.vz or 3
  bit.tumble = bit.tumble or 0
  local list = wreckage.list
  if #list >= MAX then table.remove(list, 1) end
  list[#list + 1] = bit
end

-- Kept inside the fences: past one, a bit is put back and bounced off it.
local function fence(bit)
  local track = wreckage.track
  if not track then return end
  local index, _, lateral, _, side = track:locate(bit.x, bit.y, bit.hint)
  bit.hint = index
  local s = track.samples[index]
  local limit = s.w / 2 + (s["barrier" .. side] or 0) - WALL_GAP
  if math.abs(lateral) <= limit then return end
  local sign = lateral > 0 and 1 or -1
  local nx, ny = s.nx * sign, s.ny * sign
  local over = math.abs(lateral) - limit
  bit.x, bit.y = bit.x - nx * over, bit.y - ny * over
  local into = bit.vx * nx + bit.vy * ny
  if into > 0 then
    bit.vx, bit.vy = bit.vx - (1 + WALL_BOUNCE) * into * nx, bit.vy - (1 + WALL_BOUNCE) * into * ny
    bit.va = bit.va * -0.6
    if wreckage.onBounce then wreckage.onBounce(bit, into / M) end
  end
end

function wreckage.update(dt)
  if dt <= 0 then return end
  local list = wreckage.list
  local i = 1
  while i <= #list do
    local bit = list[i]
    bit.age = bit.age + dt
    if bit.age >= bit.life then
      table.remove(list, i)
    else
      if bit.z > 0 or bit.vz > 0 then
        bit.vz = bit.vz - GRAVITY * dt
        bit.z = bit.z + bit.vz * dt
        if bit.z <= 0 then
          bit.z = 0
          local down = -bit.vz
          if down > SETTLE then
            bit.vz = down * BOUNCE
            -- Each landing scrubs some of its run and turns it about.
            bit.vx, bit.vy = bit.vx * 0.75, bit.vy * 0.75
            bit.va = bit.va * 0.7 + (love.math.random() - 0.5) * 4
            if wreckage.onBounce then wreckage.onBounce(bit, down) end
          else
            bit.vz = 0
          end
        end
      else
        local speed = math.sqrt(bit.vx * bit.vx + bit.vy * bit.vy)
        if speed > 0 then
          local slow = math.min(speed, (bit.wheel and ROLL or SLIDE) * M * dt)
          bit.vx, bit.vy = bit.vx * (1 - slow / speed), bit.vy * (1 - slow / speed)
        end
        bit.va = bit.va * math.exp(-SPIN_GRIP * dt)
      end
      bit.x, bit.y = bit.x + bit.vx * dt, bit.y + bit.vy * dt
      bit.a = bit.a + bit.va * dt
      -- A wheel in the air tumbles; on the ground it falls flat and rolls on.
      if bit.wheel then
        if bit.z > 0 then
          bit.tumble = bit.tumble + (bit.spinOver or 9) * dt
        else
          bit.tumble = bit.tumble + (math.pi / 2 - bit.tumble % math.pi) * math.min(1, dt * 6)
        end
      end
      -- A part turns over in the air and lies one side up or the other.
      if bit.part then
        if bit.z > 0 then
          bit.tumble = bit.tumble + (bit.spinOver or 7) * dt
        else
          bit.spinOver = (bit.spinOver or 7) * 0.5
          local flat = math.floor(bit.tumble / math.pi + 0.5) * math.pi
          bit.tumble = bit.tumble + (flat - bit.tumble) * math.min(1, dt * 9)
        end
      end
      fence(bit)
      i = i + 1
    end
  end
end

local function fade(bit)
  return math.min(1, (bit.life - bit.age) / FADE)
end

-- A wheel seen from above: a tread on its edge, a disc lying flat, and in between.
local function drawWheel(bit, x, y, scale, shadow)
  local flat = math.abs(math.sin(bit.tumble))
  local length = WHEEL_LENGTH * M * scale
  local width = (WHEEL_WIDTH + (WHEEL_LENGTH - WHEEL_WIDTH) * flat) * M * scale
  love.graphics.push()
  love.graphics.translate(x, y)
  love.graphics.rotate(bit.a)
  if not shadow then love.graphics.setColor(0.05, 0.05, 0.06, fade(bit)) end
  love.graphics.rectangle("fill", -length / 2, -width / 2, length, width, width / 2 * flat + 2)
  if not shadow and flat > 0.4 then
    local r = length * 0.28
    love.graphics.setColor(0.62, 0.62, 0.66, fade(bit) * math.min(1, (flat - 0.4) * 3))
    love.graphics.ellipse("fill", 0, 0, r, r * width / length)
  end
  love.graphics.pop()
end

-- A part of the car, from src/render/car_pieces.lua: its picture squeezed as it turns
-- over, and bare dark metal on its back.
local UNDERSIDE = { 0.13, 0.13, 0.145 }
local function drawPart(bit, x, y, scale, alpha, shadow)
  local part = bit.part
  local s, turn = part.scale * scale, math.cos(bit.tumble)
  if math.abs(turn) < 0.09 then turn = turn < 0 and -0.09 or 0.09 end  -- edge on, it still has a thickness
  local sx, sy = part.flipX and s * turn or s, part.flipX and s or s * turn
  local function put(image) love.graphics.draw(image, part.quad, x, y, bit.a, sx, sy, part.w / 2, part.h / 2) end
  if shadow then
    put(part.sheet.paint)
    put(part.sheet.detail)
    return
  end
  if turn < 0 then
    love.graphics.setColor(UNDERSIDE[1], UNDERSIDE[2], UNDERSIDE[3], alpha)
    put(part.sheet.paint)
    love.graphics.setColor(0.05, 0.05, 0.06, alpha)
    put(part.sheet.detail)
    return
  end
  local c = bit.color
  -- It catches less light the more it's on edge.
  local lit = 0.7 + 0.3 * turn
  love.graphics.setColor(c[1] * lit, c[2] * lit, c[3] * lit, alpha)
  put(part.sheet.paint)
  love.graphics.setColor(lit, lit, lit, alpha)
  put(part.sheet.detail)
end

local function drawPiece(bit, x, y, scale, alpha, shadow)
  if bit.part then return drawPart(bit, x, y, scale, alpha, shadow) end
  local sprite = bit.sprite
  local s = sprite.scale * scale
  local mesh = bit.mesh
  if shadow then
    mesh:setTexture(sprite.paint)
    love.graphics.draw(mesh, x, y, bit.a, s, s)
    return
  end
  local c = bit.color
  mesh:setTexture(sprite.paint)
  love.graphics.setColor(c[1], c[2], c[3], alpha)
  love.graphics.draw(mesh, x, y, bit.a, s, s)
  if sprite.livery and bit.livery then
    local lc = bit.livery
    mesh:setTexture(sprite.livery)
    love.graphics.setColor(lc[1], lc[2], lc[3], alpha)
    love.graphics.draw(mesh, x, y, bit.a, s, s)
  end
  mesh:setTexture(sprite.detail)
  love.graphics.setColor(1, 1, 1, alpha)
  love.graphics.draw(mesh, x, y, bit.a, s, s)
end

-- Shadows on the ground, thrown away from the sun the higher a bit is.
function wreckage.drawShadows(env)
  local sun, alpha = env.sun, env.shadowAlpha
  for _, bit in ipairs(wreckage.list) do
    local off = (0.15 + bit.z) * M * 0.8
    love.graphics.setColor(0, 0, 0, alpha * 0.85 * fade(bit))
    local x, y = bit.x + sun[1] * off, bit.y + sun[2] * off
    if bit.wheel then drawWheel(bit, x, y, 1, true) else drawPiece(bit, x, y, 1, nil, true) end
  end
end

-- The bits on the ground (high false) go under the cars, those flying over them.
function wreckage.draw(high)
  for _, bit in ipairs(wreckage.list) do
    if (bit.z > 0.5) == high then
      local scale = 1 + bit.z * GROWTH
      if bit.wheel then
        drawWheel(bit, bit.x, bit.y, scale)
      else
        drawPiece(bit, bit.x, bit.y, scale, fade(bit))
      end
    end
  end
end

return wreckage
