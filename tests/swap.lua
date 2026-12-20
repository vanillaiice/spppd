-- The swap test: a race log's hands on every car. `make swap LOG=<file>`, or
-- `love . --racelog swap [log]`. For each corner the driver went through, every
-- car starts where the logged car was, as fast and as sideways, and is driven
-- with exactly the logged throttle, brake, steering, handbrake and boost, on
-- the track's own surfaces. What comes out is how far apart the cars' lines
-- end up and which of them reach the fence.
--
-- That tells two things apart: a corner every car makes the same of, because
-- the assists draw the line, and one where each car's own build shows.
--
--   SPPPD_TIER=sport      drive the hands on another tier than the log's
--   SPPPD_CARS=a,b,c      the cars to try (ids), else a spread of the garage
--   SPPPD_CORNER=3        only this corner (its number in the report)
--   SPPPD_PASS=2          only this pass through each corner (default: all)
--   SPPPD_LEAD=30         metres before the corner to start (default 30)
--   SPPPD_K=NAME=v,...    dynamics constants to change first
--   SPPPD_SWAP_MATCH=txt  every log whose file name has txt in it, not one log
--   SPPPD_SWAP_QUIET=1    the summary only
--   SPPPD_SWAP_TRACE=1    the logged car against its log, every quarter second
--
-- A pass is left out of the summary when the logged car, on its own hands,
-- strays more than swap.STRAY from where the log has it: the replay has no
-- walls or other cars, and a slide entered a step later goes its own way.
--
-- The cars drive alone: no walls to bounce off, no other cars. A run stops
-- 40 m after the corner, or where the logged car itself met the fence.
local catalog = require("src.tracks.catalog")
local trackStore = require("src.sim.track_store")
local garage = require("src.entities.garage")
local dynamics = require("src.sim.dynamics")
local freeBody = require("tests.free_body")
local config = require("src.config")

local M = config.METER
local RPM = 60 / (2 * math.pi)

local swap = {}
local TRACE = os.getenv("SPPPD_SWAP_TRACE")
local QUIET = os.getenv("SPPPD_SWAP_QUIET")

swap.CARS = { "hot_hatch", "tartan", "tofu_runner", "smiley", "apex", "rocket", "muscle_monster",
  "4wd_monster", "boxer", "big_bull", "killer_b", "cyber" }

local function wrapS(s, length) return s % length end

-- The gear that puts this car's engine nearest the logged car's share of redline.
local function matchGear(spec, speed, share)
  local best, bestErr = 1, math.huge
  for g = 1, #spec.gears do
    local rpm = speed / spec.wheelRadius * spec.gears[g] * spec.finalDrive * RPM
    local err = math.abs(rpm / spec.redline - share)
    if rpm <= spec.redline * 0.98 and err < bestErr then best, bestErr = g, err end
  end
  return best
end

-- Where this car's middle is on the road (its sample, metres along and
-- across), and how far the nearest corner of its body is from the fence (m).
swap.STRAY = 3 -- m the logged car may stray on its own hands before a pass is left out

local function where(track, x, y, a, hint, halfLength, halfWidth)
  local i, s, across = track:locate(x * M, y * M, hint)
  local ca, sa = math.cos(a), math.sin(a)
  local margin = math.huge
  for _, p in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
    local px, py = x + p[1] * halfLength * ca - p[2] * halfWidth * sa, y + p[1] * halfLength * sa + p[2] * halfWidth * ca
    local j, _, _, off, side = track:locate(px * M, py * M, i, 4)
    margin = math.min(margin, ((track.samples[j]["barrier" .. side] or 0) - off) / M)
  end
  return i, s / M, across / M, margin
end

-- One car through one window of rows: its line as offset across the road at
-- each metre of track from the window's start, its least fence margin (below 0
-- is how far past the fence it would have gone) and where it first reached it.
function swap.drive(log, track, w, id, tier)
  local I = log.index
  local rows = log.rows[1]
  local spec = garage.byId(id)
  local r0 = rows[w.from]
  local body = freeBody.sim(spec, tier)
  local c = body.c
  body.vx, body.vy, body.r, body.a = r0[I.vx], r0[I.vy], r0[I.yaw], r0[I.a]
  body.x, body.y = r0[I.x], r0[I.y]
  local speed = math.sqrt(body.vx ^ 2 + body.vy ^ 2)
  local logged = garage.byId(log.header.people[1].car)
  local same = id == logged.id
  c.gear = same and math.max(1, r0[I.gear]) or matchGear(spec, speed, r0[I.rpm] / logged.redline)
  for _, wheel in ipairs(c.wheels) do wheel.omega = body.vx / spec.wheelRadius end
  c.rpm = same and r0[I.rpm] or math.min(spec.redline,
    body.vx / spec.wheelRadius * spec.gears[c.gear] * spec.finalDrive * RPM)
  c.steerInput, c.steer = r0[I.steerIn], r0[I.wheel]
  c.drift, c.hold, c.kick = r0[I.drift], r0[I.hold], r0[I.kick]
  c.boostTank = r0[I.tank]
  c.beta = math.atan2(body.vy, math.max(math.abs(body.vx), 1))
  if r0[I.boostOn] == 1 then c.boostState = "active" end

  local halfLength, halfWidth = spec.length / 2, spec.width / 2
  local hint = nil
  local line, least, hitAt, frozen = {}, math.huge, nil, nil
  local wasBoost = false
  local stray = 0
  local length = track.length / M
  local lastS = r0[I.trackS]
  local ahead = 0
  -- A row is the car after a step, with the hands that step had: from row k
  -- the next step takes row k + 1's.
  for k = w.from, w.to - 1 do
    local r = rows[k + 1]
    -- The wheels' surfaces, as Car:updateSurfaces finds them.
    local ca, sa = math.cos(body.a), math.sin(body.a)
    local wh, win = hint, nil
    for i = 1, 4 do
      local wheel = c.wheels[i]
      local wx, wy = body.x + wheel.x * ca - wheel.y * sa, body.y + wheel.x * sa + wheel.y * ca
      local surface, index, ox, oy = track:surfaceAt(wx * M, wy * M, wh, win)
      wheel.surface = surface
      if ox then wheel.hookX, wheel.hookY = ox * ca + oy * sa, -ox * sa + oy * ca else wheel.hookX = nil end
      wh, win = index, 3
    end
    local on = r[I.boostOn] == 1
    local press = on ~= (c.boostState == "active")
    body:step(freeBody.input({ throttle = r[I.throttle], brake = r[I.brake], steer = r[I.steer],
      handbrake = r[I.handbrake] == 1, boost = press and not wasBoost, keyboard = r[I.keys] == 1,
      autoGas = r[I.autoGas] == 1, shiftUp = same and r[I.shiftUp] == 1, shiftDown = same and r[I.shiftDown] == 1 }))
    wasBoost = press and not wasBoost
    local nextRow = rows[k + 1]
    if same and nextRow then
      stray = math.max(stray, math.sqrt((body.x - nextRow[I.x]) ^ 2 + (body.y - nextRow[I.y]) ^ 2))
    end
    local i, s, across, margin = where(track, body.x, body.y, body.a, hint, halfLength, halfWidth)
    if same and TRACE and nextRow and (k - w.from) % 30 == 0 then
      local n = nextRow
      print(string.format("  %5d log S %.1f lat %.1f v %.1f g %d rpm %.0f b %.2f rl %d | sim S %.1f lat %.1f v %.1f g %d rpm %.0f b %.2f %s %s | in %.2f %.2f %.2f",
        k, n[I.trackS], n[I.lateral], n[I.speed], n[I.gear], n[I.rpm], n[I.beta], n[I.rearLoose],
        s / 1, across, math.sqrt(body.vx ^ 2 + body.vy ^ 2), c.gear, c.rpm, c.beta, c.wheels[1].surface, c.wheels[3].surface,
        r[I.throttle], r[I.brake], r[I.steer]))
    end
    hint = i
    local step = wrapS(s - lastS, length)
    if step > length / 2 then step = step - length end
    ahead, lastS = ahead + step, s
    if ahead > w.span then break end
    -- Past the fence a real car would be against it: its line stays where it met it.
    frozen = frozen or (margin < 0 and across)
    line[math.floor(ahead + 0.5)] = frozen or across
    if margin < least then least = margin end
    if margin < 0 and not hitAt then hitAt = s end
  end
  return { id = id, line = line, least = least, hitAt = hitAt, stray = same and stray or nil,
    speed = math.sqrt(body.vx ^ 2 + body.vy ^ 2) * 3.6 }
end

-- Each pass of the logged car through each corner: rows from `lead` metres
-- before the corner to 40 m after it, cut short where the logged car itself
-- reached the fence (past that it was bouncing off a wall the replay hasn't got).
function swap.windows(log, track, lead)
  local I = log.index
  local rows = log.rows[1]
  local length = track.length / M
  local spec = garage.byId(log.header.people[1].car)
  local halfLength, halfWidth = spec.length / 2, spec.width / 2
  -- Distance along the track since the first row, never wrapping.
  local progress, touch = {}, {}
  local hint
  progress[1] = rows[1][I.trackS]
  for k = 1, #rows do
    if k > 1 then
      local step = wrapS(rows[k][I.trackS] - rows[k - 1][I.trackS], length)
      if step > length / 2 then step = step - length end
      progress[k] = progress[k - 1] + step
    end
    local i, _, _, margin = where(track, rows[k][I.x], rows[k][I.y], rows[k][I.a], hint, halfLength, halfWidth)
    hint = i
    touch[k] = margin < 0.15
  end
  local out = {}
  for n, corner in ipairs(track:corners()) do
    local first = track.samples[corner.first].s / M
    local last = track.samples[corner.last].s / M
    local span = lead + wrapS(last - first, length) + 40
    -- The first start line at or after the first row, then one a lap on.
    local v = progress[1] + wrapS(first - lead - progress[1], length)
    local k, pass = 2, 0
    while k <= #rows do
      while k <= #rows and progress[k] < v do k = k + 1 end
      if k > #rows then break end
      local from = k
      local to = from
      while to < #rows and progress[to] < v + span do to = to + 1 end
      local cut
      for j = from, to do
        if touch[j] then cut = j break end
      end
      pass = pass + 1
      local r = rows[from]
      if r[I.phase] == 1 and r[I.wreck] == 0 and not touch[from] then
        out[#out + 1] = { corner = n, degrees = corner.degrees, pass = pass, from = from, to = cut or to,
          span = cut and progress[cut] - progress[from] or span, s = first, entry = r[I.speed] * 3.6,
          cutAt = cut and rows[cut][I.trackS] }
      end
      v = v + length
    end
  end
  return out
end

-- How far apart the cars' lines got: the mean, over the metres every car
-- reached, of how far they spread across the road (standard deviation), and
-- the widest gap between any two at any metre.
function swap.spread(results)
  local widest, sum, count = 0, 0, 0
  local metres = {}
  for _, r in ipairs(results) do for m in pairs(r.line) do metres[m] = true end end
  for m in pairs(metres) do
    local lo, hi, n, total, squares = math.huge, -math.huge, 0, 0, 0
    for _, r in ipairs(results) do
      local v = r.line[m]
      if v then lo, hi, n, total, squares = math.min(lo, v), math.max(hi, v), n + 1, total + v, squares + v * v end
    end
    if n == #results then
      widest = math.max(widest, hi - lo)
      local mean = total / n
      sum, count = sum + math.sqrt(math.max(0, squares / n - mean * mean)), count + 1
    end
  end
  return count > 0 and sum / count or 0, widest
end

local function addK()
  for pair in (os.getenv("SPPPD_K") or ""):gmatch("[^,]+") do
    local k, v = pair:match("^%s*([%w_]+)%s*=%s*([-%d.eE]+)%s*$")
    assert(k and dynamics.K[k] ~= nil, "no constant " .. pair)
    dynamics.K[k] = tonumber(v)
  end
end

local function say(...) if not QUIET then print(string.format(...)) end end

-- One log through every corner. `summary` gathers passes across logs.
function swap.run(log, summary)
  local entry = catalog.find(log.header.track.name)
  assert(entry, "no track " .. tostring(log.header.track.name))
  local track = trackStore.entry(entry)
  local person = log.header.people[1]
  local tier = os.getenv("SPPPD_TIER") or person.tier
  local cars = {}
  for id in (os.getenv("SPPPD_CARS") or table.concat(swap.CARS, ",")):gmatch("[^,]+") do cars[#cars + 1] = id end
  local listed = false
  for _, id in ipairs(cars) do listed = listed or id == person.car end
  if not listed then cars[#cars + 1] = person.car end
  local onlyCorner = tonumber(os.getenv("SPPPD_CORNER") or "")
  local onlyPass = tonumber(os.getenv("SPPPD_PASS") or "")
  local lead = tonumber(os.getenv("SPPPD_LEAD") or "") or 30
  summary = summary or {}
  local group = summary[tier] or { spread = 0, n = 0, skipped = 0, cars = {} }
  summary[tier] = group
  local all = summary
  summary = group
  say("%s, %s driven on %s (logged on %s), %d cars", log.header.track.name, person.car, tier, person.tier, #cars)
  for _, w in ipairs(swap.windows(log, track, lead)) do
    if (not onlyCorner or w.corner == onlyCorner) and (not onlyPass or w.pass == onlyPass) and w.span >= 40 then
      local results = {}
      for _, id in ipairs(cars) do results[#results + 1] = swap.drive(log, track, w, id, tier) end
      local stray = swap.drive(log, track, w, person.car, person.tier).stray
      local spread, widest = swap.spread(results)
      say("corner %d (%d deg) pass %d at %.0f m, in at %.0f km/h: lines %.1f m apart (sd), %.1f m at the widest%s",
        w.corner, w.degrees, w.pass, w.s, w.entry, spread, widest,
        w.cutAt and string.format(", cut at %.0f m where the driven car met the fence", w.cutAt) or "")
      table.sort(results, function(a, b) return a.least > b.least end)
      local parts = {}
      for _, r in ipairs(results) do parts[#parts + 1] = string.format("%s %+.1f", r.id, r.least) end
      say("  least fence margin, m (below 0: that far through it): %s", table.concat(parts, ", "))
      if stray > swap.STRAY then
        say("  left out: %s on its own hands strays %.1f m from the log", person.car, stray)
        summary.skipped = summary.skipped + 1
      else
        say("  %s on its own hands strays up to %.1f m from the log", person.car, stray)
        summary.spread, summary.n = summary.spread + spread, summary.n + 1
        for _, r in ipairs(results) do
          local car = summary.cars[r.id] or { n = 0, margin = 0, hits = 0 }
          summary.cars[r.id] = car
          car.n, car.margin = car.n + 1, car.margin + math.max(-5, math.min(4, r.least))
          if r.hitAt then car.hits = car.hits + 1 end
        end
      end
    end
  end
  return all
end

-- What the passes add up to: how far apart the lines got on average, and each
-- car's mean fence margin (each pass's held to -5..4 m) and fence hits.
function swap.report(summary, tier)
  if summary.n == 0 then
    print(string.format("%s: no passes to compare (%d left out)", tier, summary.skipped))
    return
  end
  print(string.format("%s: lines %.2f m apart (mean sd) over %d passes (%d left out)", tier:upper(),
    summary.spread / summary.n, summary.n, summary.skipped))
  local ids = {}
  for id in pairs(summary.cars) do ids[#ids + 1] = id end
  table.sort(ids, function(a, b)
    return summary.cars[a].margin / summary.cars[a].n > summary.cars[b].margin / summary.cars[b].n
  end)
  for _, id in ipairs(ids) do
    local car = summary.cars[id]
    print(string.format("  %-15s margin %+5.2f m   fence %d of %d", id, car.margin / car.n, car.hits, car.n))
  end
end

function swap.main(logs)
  addK()
  local summary
  for _, log in ipairs(logs) do summary = swap.run(log, summary) end
  for _, tier in ipairs({ "arcade", "sport", "sim", "full" }) do
    if summary and summary[tier] then swap.report(summary[tier], tier) end
  end
end

return swap
