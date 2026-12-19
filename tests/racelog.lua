-- Reads the race logs (src/race_log.lua): `love . --racelog <command> [log] [out]`,
-- or the make targets that call it. With no log named it takes the newest in
-- the game's save folder.
--
--   list            the logs, newest last
--   report [log]    every slide over DRIFT_IN, its speed, angle, hands and
--                   what ended it, the marks beside it, and a summary
--   csv [log] [out] the people's steps as CSV, one row a step, for training
--   svg [log] [out] the lap drawn on its track, coloured by speed (by slide
--                   with SPPPD_ART=slide), for prints and posters
local raceLog = require("src.race_log")
local catalog = require("src.tracks.catalog")
local trackStore = require("src.sim.track_store")
local config = require("src.config")

local M = config.METER
local deg = math.deg

local DRIFT_IN = math.rad(15)   -- a slide this wide starts a drift
local DRIFT_OUT = math.rad(8)   -- and under this for DRIFT_LINGER s ends it
local DRIFT_LINGER = 0.15
local DRIFT_MIN_SPEED = 9
local SPIN = math.rad(100)

local function newest()
  local list = raceLog.list()
  return list[#list] and list[#list].path
end

-- Where a tool's output goes when it's not named: beside the log, in the save folder.
local function beside(path, suffix)
  local name = path:gsub("^.*/", ""):gsub("%.slog$", suffix)
  return love.filesystem.getSaveDirectory() .. "/" .. raceLog.DIR .. "/" .. name
end

local function load(path)
  path = path or newest()
  if not path then error("no race logs in " .. love.filesystem.getSaveDirectory() .. "/" .. raceLog.DIR) end
  local log, why = raceLog.read(path)
  if not log then error(why) end
  log.path = path
  return log
end

-- The slides in one driver's steps: each a table of what it was like.
local function drifts(log, slot)
  local rows = log.rows[slot] or {}
  local I = log.index
  local dt = 1 / log.header.rate
  local out, cur, calm = {}, nil, 0
  local function close(i, why)
    cur.last = i
    cur.why = why
    out[#out + 1] = cur
    cur = nil
  end
  for i, r in ipairs(rows) do
    local slide, speed = math.abs(r[I.beta]), r[I.speed]
    if not cur then
      if slide > DRIFT_IN and speed > DRIFT_MIN_SPEED and r[I.phase] == 1 and r[I.wreck] == 0 then
        -- Back up to where the slide began to build.
        local first = i
        while first > 1 and math.abs(rows[first - 1][I.beta]) > DRIFT_OUT do first = first - 1 end
        cur = { first = first }
        calm = 0
      end
    else
      if r[I.wreck] == 1 then
        close(i, "crash")
      elseif slide > SPIN then
        close(i, "spun")
      elseif slide < DRIFT_OUT or speed < DRIFT_MIN_SPEED then
        calm = calm + dt
        if calm >= DRIFT_LINGER then close(i, speed < DRIFT_MIN_SPEED and "slowed" or "straight") end
      else
        calm = 0
      end
    end
  end
  if cur then close(#rows, "log end") end

  for _, d in ipairs(out) do
    local a, b = rows[d.first], rows[d.last]
    d.t0, d.t1 = a[I.t], b[I.t]
    d.tick0, d.tick1 = a[I.tick], b[I.tick]
    d.time = (d.last - d.first) * dt
    d.vIn, d.vOut = a[I.speed], b[I.speed]
    local n, sum, peak, vMin = 0, {}, 0, math.huge
    local keys = { "throttle", "steer", "handbrake", "boostOn", "drift", "hold", "esc", "rearGrip", "rearCut",
      "escMoment", "pedal", "gear" }
    for _, k in ipairs(keys) do sum[k] = 0 end
    local beta, counter = 0, 0
    for i = d.first, d.last do
      local r = rows[i]
      n = n + 1
      local s = math.abs(r[I.beta])
      beta = beta + s
      peak = math.max(peak, s)
      vMin = math.min(vMin, r[I.speed])
      -- Countersteer: the stick the way the tail went.
      if r[I.beta] * r[I.steer] > 0 and math.abs(r[I.steer]) > 0.15 then counter = counter + 1 end
      for _, k in ipairs(keys) do
        if I[k] then sum[k] = sum[k] + r[I[k]] end
      end
    end
    d.beta, d.peak, d.vMin = beta / n, peak, vMin
    d.counter = counter / n
    d.mean = {}
    for _, k in ipairs(keys) do d.mean[k] = I[k] and sum[k] / n or nil end
    -- The longest stretch at a held angle: within 5 degrees of the middle of the slide.
    local held, run = 0, 0
    for i = d.first, d.last do
      if math.abs(math.abs(rows[i][I.beta]) - d.beta) < math.rad(5) then run = run + dt else run = 0 end
      held = math.max(held, run)
    end
    d.held = held
    d.boosted = d.mean.boostOn > 0.3
    d.marks = {}
    for _, m in ipairs(log.marks) do
      if m.slot == slot and m.tick >= d.tick0 - 60 and m.tick <= d.tick1 + 240 then d.marks[#d.marks + 1] = m.kind end
    end
  end
  return out
end

local function fmt(v, pattern)
  if v == nil then return "-" end
  return string.format(pattern, v)
end

local function report(path)
  local log = load(path)
  local h = log.header
  print(string.format("%s\n  %s on %s, %s, game %s (%s), %s profile, %.0f Hz", log.path, h.people[1].car,
    h.track.name, h.people[1].tier or "?", h.game, (h.commit or "?"):sub(1, 7), h.profile, h.rate))
  print(string.format("  %d marks, %d events", #log.marks, #log.events))
  for slot in pairs(log.rows) do
    local list = drifts(log, slot)
    print(string.format("\nP%d: %d slides over %.0f deg", slot, #list, deg(DRIFT_IN)))
    print("     t    time  vIn  vMin vOut  angle  peak  held | gas  steer cntr hb  boost drift hold  esc  rGrip rCut | end      marks")
    for _, d in ipairs(list) do
      local m = d.mean
      print(string.format("%7.1f %5.2f %4.0f %4.0f %4.0f %5.1f %5.1f %5.2f | %4.2f %5.2f %4.2f %4.2f %4.2f  %4.2f  %4.2f %4.2f %5s %5s | %-8s %s",
        d.t0, d.time, d.vIn * 3.6, d.vMin * 3.6, d.vOut * 3.6, deg(d.beta), deg(d.peak), d.held,
        m.throttle, m.steer, d.counter, m.handbrake, m.boostOn, m.drift, m.hold, m.esc,
        fmt(m.rearGrip, "%.2f"), fmt(m.rearCut, "%.2f"), d.why, table.concat(d.marks, ",")))
    end
    -- Summary: boosted against not, fast against slow.
    local groups = {}
    for _, d in ipairs(list) do
      local fast = d.vIn > 25 and "fast" or "slow"
      local key = (d.boosted and "boost " or "plain ") .. fast
      local g = groups[key] or { n = 0, time = 0, beta = 0, held = 0, lost = 0 }
      groups[key] = g
      g.n = g.n + 1
      g.time, g.beta, g.held = g.time + d.time, g.beta + d.beta, g.held + d.held
      g.lost = g.lost + (d.vIn - d.vOut) / math.max(d.time, 0.1)
    end
    print("\n  group        n   time  angle  held  speed lost/s (km/h)")
    for _, key in ipairs({ "plain slow", "plain fast", "boost slow", "boost fast" }) do
      local g = groups[key]
      if g then
        print(string.format("  %-11s %3d  %5.2f  %5.1f  %4.2f  %5.1f", key, g.n, g.time / g.n, deg(g.beta / g.n), g.held / g.n,
          g.lost / g.n * 3.6))
      end
    end
  end
  for _, m in ipairs(log.marks) do
    local t = m.tick * log.header.dt
    print(string.format("  mark %s at %.1f s (P%d)", m.kind, t, m.slot))
  end
end

local function csv(path, out)
  local log = load(path)
  out = out or beside(log.path, ".csv")
  local lines = { "slot," .. table.concat(log.columns, ",") }
  for slot, rows in pairs(log.rows) do
    for _, r in ipairs(rows) do lines[#lines + 1] = slot .. "," .. table.concat(r, ",") end
  end
  local f = assert(io.open(out, "w"))
  f:write(table.concat(lines, "\n"), "\n")
  f:close()
  print(out)
end

-- Speed or slide to a colour: blue slow, through green and yellow, to red fast.
local function ramp(u)
  u = math.max(0, math.min(1, u))
  local stops = { { 0.15, 0.35, 0.95 }, { 0.1, 0.8, 0.6 }, { 0.95, 0.85, 0.2 }, { 0.95, 0.25, 0.2 } }
  local f = u * (#stops - 1)
  local i = math.min(#stops - 1, math.floor(f))
  local a, b, k = stops[i + 1], stops[i + 2], f - i
  return string.format("#%02x%02x%02x", (a[1] + (b[1] - a[1]) * k) * 255, (a[2] + (b[2] - a[2]) * k) * 255,
    (a[3] + (b[3] - a[3]) * k) * 255)
end

local function svg(path, out)
  local log = load(path)
  local by = os.getenv("SPPPD_ART") == "slide" and "slide" or "speed"
  out = out or beside(log.path, "-" .. by .. ".svg")
  local rows = log.rows[1] or {}
  local I = log.index
  local entry = catalog.find(log.header.track.name)
  local track = entry and trackStore.entry(entry)
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  local function grow(x, y)
    minX, minY, maxX, maxY = math.min(minX, x), math.min(minY, y), math.max(maxX, x), math.max(maxY, y)
  end
  if track then
    for _, s in ipairs(track.samples) do grow(s.lx / M, s.ly / M); grow(s.rx / M, s.ry / M) end
  end
  for _, r in ipairs(rows) do grow(r[I.x], r[I.y]) end
  local pad = 20
  minX, minY, maxX, maxY = minX - pad, minY - pad, maxX + pad, maxY + pad
  local w, hgt = maxX - minX, maxY - minY
  local parts = {
    string.format('<svg xmlns="http://www.w3.org/2000/svg" viewBox="%.1f %.1f %.1f %.1f" width="%d" height="%d">',
      minX, minY, w, hgt, math.floor(w * 4), math.floor(hgt * 4)),
    string.format('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#0d0f14"/>', minX, minY, w, hgt),
  }
  if track then
    local road = {}
    -- Round each edge and back to where it began, so the start line has no seam.
    for _, s in ipairs(track.samples) do road[#road + 1] = string.format("%.1f,%.1f", s.lx / M, s.ly / M) end
    road[#road + 1] = string.format("%.1f,%.1f", track.samples[1].lx / M, track.samples[1].ly / M)
    road[#road + 1] = string.format("%.1f,%.1f", track.samples[1].rx / M, track.samples[1].ry / M)
    for i = #track.samples, 1, -1 do
      local s = track.samples[i]
      road[#road + 1] = string.format("%.1f,%.1f", s.rx / M, s.ry / M)
    end
    parts[#parts + 1] = '<polygon fill="#2a2e38" fill-rule="evenodd" points="' .. table.concat(road, " ") .. '"/>'
  end
  -- The line, in short strokes so each takes its own colour.
  local top = 0
  for _, r in ipairs(rows) do top = math.max(top, r[I.speed]) end
  local step = math.max(1, math.floor(log.header.rate / 30))
  for i = 1 + step, #rows, step do
    local a, b = rows[i - step], rows[i]
    if b[I.phase] == 1 and math.abs(b[I.x] - a[I.x]) + math.abs(b[I.y] - a[I.y]) < 20 then
      local u = by == "slide" and math.abs(b[I.beta]) / math.rad(45) or b[I.speed] / math.max(top, 1)
      parts[#parts + 1] = string.format(
        '<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" stroke="%s" stroke-width="1.2" stroke-linecap="round"/>',
        a[I.x], a[I.y], b[I.x], b[I.y], ramp(u))
    end
  end
  parts[#parts + 1] = "</svg>"
  local f = assert(io.open(out, "w"))
  f:write(table.concat(parts, "\n"))
  f:close()
  print(out)
end

local function list()
  print(love.filesystem.getSaveDirectory() .. "/" .. raceLog.DIR)
  for _, f in ipairs(raceLog.list()) do print(string.format("  %-60s %8.1f KB", f.name, f.size / 1024)) end
end

local commands = { list = list, report = report, csv = csv, svg = svg }

return function(command, a, b)
  local run = commands[command or "list"]
  if not run then error("unknown command " .. tostring(command) .. ": list, report, csv, svg") end
  run(a ~= "" and a or nil, b ~= "" and b or nil)
end
