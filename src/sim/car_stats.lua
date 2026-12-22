-- Each car's SPEED, ACCEL, BRAKE, HANDLING and TIRES, measured by driving it
-- through the real dynamics on the realistic bench (modes.PROFILES.bench: SPORT
-- as it once was), rather than typed in.
-- And its CONTROL on each mode: how easy it is to keep pointing the right way,
-- from clumsy hands through its own ECU map (src/sim/modes.lua).
--
-- Measuring the garage takes about half a second with the JIT off, as it is on a
-- phone, so the numbers ship in car_stats_data.lua, written by `make car-stats`.
-- A test measures again and fails when a car's tuning no longer matches them.
local dynamics = require("src.sim.dynamics")
local config = require("src.config")

local stats = {}

local DT = config.PHYSICS_DT
local G = config.GRAVITY
local TIER = "bench"

-- Where each measure scores 0 and 1. Fixed rather than taken from the garage,
-- so a new car doesn't change the others' bars.
stats.RANGES = {
  speed = { 180, 380 },      -- top speed, km/h
  accel = { 8.5, 2.0 },      -- 0-100 km/h, s
  brake = { 47, 26 },        -- 100-0 km/h, m
  handling = { 0.79, 1.08 }, -- slalom at 90 km/h: mean yaw rate, rad/s
  tires = { 0.95, 1.3 },     -- steady cornering, g
  control = { 30, 4 },       -- clumsy hands: the mean worst slide, degrees
}
stats.ORDER = { "speed", "accel", "brake", "handling", "tires", "control" }
stats.LABELS = { speed = "SPEED", accel = "ACCEL", brake = "BRAKE", handling = "HANDLING", tires = "TIRES",
  control = "CONTROL" }
stats.MODES = { "arcade", "sport", "sim" }
-- How CONTROL reads: under each bound, that word.
stats.CONTROL_WORDS = { { 8, "EASY" }, { 13, "MEDIUM" }, { 22, "HARD" }, { math.huge, "EXPERT" } }

-- A free body under the tyre model: just the car, no track or walls.
local function body(spec, mode)
  local s = { c = dynamics.new(spec, mode or TIER), vx = 0, vy = 0, r = 0 }
  function s.step(input)
    local fx, fy, mz = dynamics.step(s.c, input, s.vx, s.vy, s.r, DT)
    s.vx = s.vx + (fx / spec.mass + s.r * s.vy) * DT
    s.vy = s.vy + (fy / spec.mass - s.r * s.vx) * DT
    s.r = s.r + mz / spec.inertia * DT
  end
  return s
end

local function pedals(throttle, brake, steer)
  return { throttle = throttle, brake = brake, steer = steer, handbrake = false, boost = false, keyboard = false }
end

local FULL_GAS = pedals(1, 0, 0)
local FULL_BRAKE = pedals(0, 1, 0)

-- 0-100 km/h, then on to where the car stops gaining: its top speed.
local function straight(spec)
  local s = body(spec)
  local t, t100 = 0, nil
  local lastCheck, lastSpeed = 0, 0
  while t < 90 do
    s.step(FULL_GAS)
    t = t + DT
    if not t100 and s.vx >= 100 / 3.6 then t100 = t end
    if t - lastCheck >= 2 then
      if s.vx - lastSpeed < 0.05 then break end
      lastCheck, lastSpeed = t, s.vx
    end
  end
  return s.vx * 3.6, t100 or math.huge
end

local function stopping(spec)
  local s = body(spec)
  s.vx = 100 / 3.6
  local dist = 0
  while s.vx > 0.5 and dist < 200 do
    s.step(FULL_BRAKE)
    dist = dist + s.vx * DT
  end
  return dist
end

-- A slalom at 90 km/h, full lock one way then the other every half second. The
-- quicker a car turns and turns back, the more yaw it builds: the mean of it.
local function slalom(spec)
  local s = body(spec)
  s.vx = 25
  local sum, n, t = 0, 0, 0
  while t < 6 do
    local dir = math.floor(t / 0.5) % 2 == 0 and 1 or -1
    local v = math.sqrt(s.vx ^ 2 + s.vy ^ 2)
    s.step(pedals(v < 25 and 0.6 or 0, 0, dir))
    t = t + DT
    if t > 2 then sum, n = sum + math.abs(s.r), n + 1 end
  end
  return sum / n
end

-- Peak sideways g in a held full-lock corner at about 108 km/h.
local function cornering(spec)
  local s = body(spec)
  s.vx = 30
  local peak = 0
  for i = 1, 6 / DT do
    local v = math.sqrt(s.vx ^ 2 + s.vy ^ 2)
    s.step(pedals(v < 30 and 0.5 or 0, 0, 1))
    if i > 2 / DT then peak = math.max(peak, math.abs(s.c.ay)) end
  end
  return peak / G
end

-- Clumsy hands, on a pad: the worst slide each of these gets the car into, up
-- to 60 degrees (a spin), averaged. Floored out of a slow corner, a lift in a
-- fast one, a flat-out slalom, a hairpin braked into on full lock and then
-- floored, and a trail-braked fast corner.
local CLUMSY = {
  { 15, 3, function(_) return 1, 0, 0.8 end },
  { 25, 3, function(t) return t < 2 and 0.5 or 0, 0, 0.6 end },
  { 35, 4, function(t) return 1, 0, (t % 1.2 < 0.6) and 1 or -1 end },
  { 26, 3, function(t) if t < 0.5 then return 0, 1, 1 end return 1, 0, 1 end },
  { 38, 2.5, function(t) if t < 1 then return 0, 0.8, 0.6 end return 0.4, 0, 0.6 end },
}
function stats.control(spec, mode)
  local sum = 0
  for _, run in ipairs(CLUMSY) do
    local s = body(spec, mode)
    s.vx = run[1]
    local worst, t = 0, 0
    while t < run[2] do
      s.step(pedals(run[3](t)))
      t = t + DT
      worst = math.max(worst, math.abs(s.c.beta))
    end
    sum = sum + math.min(60, math.deg(worst))
  end
  return sum / #CLUMSY
end

-- The raw numbers for one car, measured now.
function stats.measure(spec)
  local top, t100 = straight(spec)
  local control = {}
  for _, mode in ipairs(stats.MODES) do control[mode] = stats.control(spec, mode) end
  return { speed = top, accel = t100, brake = stopping(spec), handling = slalom(spec), tires = cornering(spec),
    control = control }
end

-- Rounded as the data file keeps them.
local DIGITS = { speed = 1, accel = 2, brake = 1, handling = 3, tires = 3, control = 1 }
local function round(value, digits)
  local f = 10 ^ digits
  return math.floor(value * f + 0.5) / f
end
function stats.round(raw)
  local out = {}
  for _, key in ipairs(stats.ORDER) do
    if key == "control" then
      out.control = {}
      for _, mode in ipairs(stats.MODES) do out.control[mode] = round(raw.control[mode], DIGITS.control) end
    else
      out[key] = round(raw[key], DIGITS[key])
    end
  end
  return out
end

-- The word for a CONTROL number.
function stats.controlWord(value)
  for _, step in ipairs(stats.CONTROL_WORDS) do
    if value < step[1] then return step[2] end
  end
end

local function score(key, value)
  local lo, hi = stats.RANGES[key][1], stats.RANGES[key][2]
  return math.max(0, math.min(1, (value - lo) / (hi - lo)))
end

local ok, shipped = pcall(require, "src.sim.car_stats_data")
stats.shipped = ok and type(shipped) == "table" and shipped or {}
local cache = {}

-- { speed = { value, score, text }, ... } with score 0..1, from the shipped
-- numbers, or measured once for a car they don't have. CONTROL is the one for
-- `mode` (arcade unless it's given).
function stats.of(spec, mode)
  mode = mode == "sport" and "sport" or mode == "sim" and "sim" or "arcade"
  local byMode = cache[spec]
  if not byMode then byMode = {}; cache[spec] = byMode end
  local done = byMode[mode]
  if done then return done end
  local raw = stats.shipped[spec.id]
  if not raw then
    raw = byMode.raw or stats.round(stats.measure(spec))
    byMode.raw = raw
  end
  local texts = {
    speed = string.format("%.0f KM/H", raw.speed),
    accel = string.format("%.1f S", raw.accel),
    brake = string.format("%.0f M", raw.brake),
    tires = string.format("%.2f G", raw.tires),
    control = stats.controlWord(raw.control[mode]),
  }
  done = {}
  for _, key in ipairs(stats.ORDER) do
    local value = key == "control" and raw.control[mode] or raw[key]
    local s = score(key, value)
    done[key] = { value = value, score = s, text = texts[key] or string.format("%d/10", math.floor(s * 10 + 0.5)) }
  end
  byMode[mode] = done
  return done
end

-- The data file's text, for the whole garage.
function stats.file(garage)
  local lines = {
    "-- Written by `make car-stats` from src/sim/car_stats.lua. Don't edit by hand.",
    "return {",
  }
  for _, spec in ipairs(garage) do
    local r = stats.round(stats.measure(spec))
    lines[#lines + 1] = string.format("  %s = { speed = %s, accel = %s, brake = %s, handling = %s, tires = %s,",
      spec.id:match("^[%a_][%w_]*$") and spec.id or string.format("[%q]", spec.id),
      r.speed, r.accel, r.brake, r.handling, r.tires)
    lines[#lines + 1] = string.format("    control = { arcade = %s, sport = %s, sim = %s } },",
      r.control.arcade, r.control.sport, r.control.sim)
  end
  lines[#lines + 1] = "}"
  return table.concat(lines, "\n") .. "\n"
end

return stats
