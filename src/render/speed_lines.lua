-- SPEED FEEL C: streaks of air going past the car at speed. Each is pinned to a
-- spot in the world ahead and off to the side, so the car runs past it, and is
-- drawn trailing back along the way it's going. Never over the car or the road
-- straight ahead; none on LOW effects.
local config = require("src.config")
local settings = require("src.settings")
local speedFeel = require("src.speed_feel")

local M = config.METER
local lines = {}

local START, FULL = 25, 70  -- m/s: the first streaks, and all of them
lines.MOST = 26

local function clamp01(v) return math.max(0, math.min(1, v)) end

-- How strong they are at speed (m/s), boosting or not: 0 for none.
function lines.strength(speed, boosting)
  if not speedFeel.extras() or settings.quality == "low" then return 0 end
  local k = clamp01((speed - START) / (FULL - START))
  if boosting and k > 0 then k = math.min(1.3, k + 0.3) end
  return k
end

-- Ages them, drops the spent ones and pins new ones ahead. state is the view's
-- own list; car is the view's car.
function lines.update(state, car, dt, boosting)
  for i = #state, 1, -1 do
    local s = state[i]
    s.age = s.age + dt
    if s.age >= s.life then table.remove(state, i) end
  end
  local speed = car:getSpeed()
  local k = lines.strength(speed, boosting)
  state.k = k
  if k <= 0 then
    for i = #state, 1, -1 do state[i] = nil end
    return
  end
  local vx, vy = car.body:getLinearVelocity()
  local v = math.sqrt(vx * vx + vy * vy)
  if v < 1 then return end
  local ux, uy = vx / v, vy / v
  state.ux, state.uy, state.speed = ux, uy, speed
  local want = math.floor(lines.MOST * math.min(1, k) + 0.5)
  local r = love.math.random
  while #state < want do
    local ahead = (8 + r() * 30) * M
    local side = (r() < 0.5 and -1 or 1) * (6 + r() * 16) * M
    state[#state + 1] = {
      x = car.curX + ux * ahead - uy * side,
      y = car.curY + uy * ahead + ux * side,
      age = 0, life = 0.45 + r() * 0.4, len = 0.7 + r() * 0.6,
    }
  end
end

function lines.draw(state)
  local k = state.k or 0
  if k <= 0 or #state == 0 then return end
  local ux, uy = state.ux, state.uy
  local reach = state.speed * 0.12 * M
  love.graphics.setLineWidth(0.25 * M)
  for _, s in ipairs(state) do
    local fade = math.sin(math.pi * s.age / s.life)
    love.graphics.setColor(1, 1, 1, 0.32 * math.min(1, k) ^ 0.6 * fade)
    local len = reach * s.len * (0.6 + 0.4 * math.min(1, k))
    love.graphics.line(s.x, s.y, s.x - ux * len, s.y - uy * len)
  end
  love.graphics.setLineWidth(1)
  love.graphics.setColor(1, 1, 1, 1)
end

return lines
