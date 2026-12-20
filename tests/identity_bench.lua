-- How much of each car's character a handling tier keeps: `make identity`
-- (plain luajit, under a second). The same hands go through every car on the
-- free body, and the spread across the garage is what's left of the cars'
-- differences. A tier that flattens the cars shows small spreads.
--
--   ssR       steady radius at 22 m/s, steer 0.45, part gas (m)
--   ssBeta    the car's attitude in that corner (deg; + is nose in)
--   liftYaw   how much the yaw rate grows in 0.8 s of lifting (%)
--   liftBeta  how much further the tail swings on that lift (deg)
--   exitR     radius of a full-gas exit from 15 m/s, steer 0.8 (m)
--   exitBeta  the most the tail steps out on that exit (deg)
--   hpTurn    degrees a hairpin (26 m/s in, brake, full lock, full gas) turns
--   hpR       that hairpin's exit radius (m)
--   vec       4WD MONSTER's mean rear vectoring on the hairpin exit (Nm)
--
-- `luajit tests/identity_bench.lua ablate` sets each ARCADE assist to a plain
-- value in turn, to show which of them does the flattening.
package.path = "./?.lua;" .. package.path
local body = require("tests.free_body")
local garage = require("src.entities.garage")
local dynamics = require("src.sim.dynamics")
local DT = require("src.config").PHYSICS_DT
local abs, deg, atan2, sqrt = math.abs, math.deg, math.atan2, math.sqrt
local RPM = 60 / (2 * math.pi)

local bench = {}

bench.CARS = { "hot_hatch", "tartan", "tofu_runner", "smiley", "apex", "rocket", "muscle_monster",
  "4wd_monster", "boxer", "big_bull", "killer_b", "cyber" }
bench.KEYS = { "ssR", "ssBeta", "liftYaw", "liftBeta", "exitR", "exitBeta", "hpTurn", "hpR" }

-- A car at `speed` in the gear that has it nearest `share` of redline.
local function make(id, tier, speed, share)
  local spec = garage.byId(id)
  local s = body.sim(spec, tier)
  s.vx = speed
  for g = 1, #spec.gears do
    s.c.gear = g
    if speed / spec.wheelRadius * spec.gears[g] * spec.finalDrive * RPM < spec.redline * share then break end
  end
  for _, w in ipairs(s.c.wheels) do w.omega = speed / spec.wheelRadius end
  return s
end

local function heading(s) return s.a + atan2(s.vy, s.vx) end

-- Brake for `brakeT` s winding the steering on, then full gas; the exit's
-- radius is measured from 0.3 s after the gas goes down.
function bench.corner(s, opts)
  local brakeT, steer = opts.brakeT or 0.9, opts.steer or 1
  local h0, last = heading(s), heading(s)
  local arc, turn, beta, vec, ticks = 0, 0, 0, 0, 0
  for i = 1, (brakeT + 2.6) / DT do
    local t = i * DT
    if t < brakeT then
      s:step(body.input({ brake = opts.brake or 0.8, steer = math.min(1, t / 0.4) * steer }))
    else
      s:step(body.input({ throttle = 1, steer = steer }))
    end
    local h, v = heading(s), sqrt(s.vx ^ 2 + s.vy ^ 2)
    if t >= brakeT then
      ticks = ticks + 1
      vec = vec + abs(s.c.vectorTransfer or 0)
      beta = math.max(beta, abs(s.c.beta))
      if t >= brakeT + 0.3 then arc, turn = arc + v * DT, turn + (h - last) end
    end
    last = h
  end
  return { turned = deg(heading(s) - h0), radius = turn ~= 0 and arc / abs(turn) or 1e9, beta = deg(beta),
    exitV = sqrt(s.vx ^ 2 + s.vy ^ 2) * 3.6, vec = vec / math.max(1, ticks) }
end

function bench.probe(id, tier)
  local out = {}
  local s = make(id, tier, 22, 0.6)
  for _ = 1, 2.5 / DT do s:step(body.input({ throttle = 0.35, steer = 0.45, manual = true })) end
  out.ssR, out.ssBeta = sqrt(s.vx ^ 2 + s.vy ^ 2) / abs(s.r + 1e-9), -deg(s.c.beta)
  local r0, b0, peak = s.r, abs(s.c.beta), 0
  for _ = 1, 0.8 / DT do
    s:step(body.input({ steer = 0.45, manual = true }))
    peak = math.max(peak, abs(s.c.beta))
  end
  out.liftYaw, out.liftBeta = (s.r - r0) / abs(r0) * 100, deg(peak - b0)
  local exit = bench.corner(make(id, tier, 15, 0.5), { brakeT = 0.001, brake = 0, steer = 0.8 })
  out.exitR, out.exitBeta = exit.radius, exit.beta
  local hairpin = bench.corner(make(id, tier, 26, 0.6), {})
  out.hpTurn, out.hpR, out.vec = hairpin.turned, hairpin.radius, hairpin.vec
  return out
end

-- Every car on a tier, with some of its values swapped for the run.
function bench.tier(tier, over)
  local t = dynamics.ASSISTS[tier]
  local saved = {}
  for k, v in pairs(over or {}) do saved[k], t[k] = t[k], v end
  local ok, rows = pcall(function()
    local rows = {}
    for _, id in ipairs(bench.CARS) do
      local p = bench.probe(id, tier)
      p.id = id
      rows[#rows + 1] = p
    end
    return rows
  end)
  for k, v in pairs(saved) do t[k] = v end
  assert(ok, rows)
  return rows
end

function bench.spread(rows, key)
  local lo, hi, sum = math.huge, -math.huge, 0
  for _, r in ipairs(rows) do lo, hi, sum = math.min(lo, r[key]), math.max(hi, r[key]), sum + r[key] end
  local mean, var = sum / #rows, 0
  for _, r in ipairs(rows) do var = var + (r[key] - mean) ^ 2 end
  return sqrt(var / #rows), lo, hi
end

local function summary(label, rows)
  local parts = {}
  for _, k in ipairs(bench.KEYS) do
    local sd, lo, hi = bench.spread(rows, k)
    parts[#parts + 1] = string.format("%s %.1f..%.1f sd %.2f", k, lo, hi, sd)
  end
  print(string.format("%-20s %s", label, table.concat(parts, " | ")))
end

local function table_(label, rows)
  print("-- " .. label .. " --")
  print("car               ssR ssBeta liftYaw liftBeta exitR exitBeta hpTurn   hpR   vec")
  for _, p in ipairs(rows) do
    print(string.format("%-15s %5.1f %6.1f %7.1f %8.1f %5.1f %8.1f %6.1f %5.1f %5.0f", p.id, p.ssR, p.ssBeta,
      p.liftYaw, p.liftBeta, p.exitR, p.exitBeta, p.hpTurn, p.hpR, p.vec))
  end
end

if arg and arg[0] and arg[0]:match("identity_bench") then
  if arg[1] == "ablate" then
    for _, v in ipairs({ { "ARCADE" }, { "turn 0", { turn = 0 } }, { "turn 3", { turn = 3 } },
      { "transfer 1", { transfer = 1 } }, { "esc 0", { esc = 0 } }, { "tc 0", { tc = 0 } },
      { "grip 1.15", { grip = 1.15 } }, { "rollRear 0", { rollRear = 0 } }, { "vector 0", { vector = 0 } },
      { "carry 0", { carry = 0 } } }) do
      summary(v[1], bench.tier("arcade", v[2]))
    end
    summary("SPORT", bench.tier("sport"))
  else
    local all = {}
    for _, tier in ipairs({ "arcade", "sport", "sim" }) do
      all[tier] = bench.tier(tier)
      table_(tier:upper(), all[tier])
    end
    print()
    for _, tier in ipairs({ "arcade", "sport", "sim" }) do summary(tier:upper(), all[tier]) end
  end
end

return bench
