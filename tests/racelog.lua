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
--   swap [log]      the log's hands on every car, corner by corner: how far
--                   apart their lines end up (see tests/swap.lua)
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
        -- Boost counts while it's lit (1), not cooling down (2).
        if k == "boostOn" then
          sum[k] = sum[k] + (r[I[k]] == 1 and 1 or 0)
        elseif I[k] then
          sum[k] = sum[k] + r[I[k]]
        end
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

-- Every drift in a log driven again on a free body, from the state the log had
-- LEAD s before it, with the same hands: how far the path turned, the speed it
-- lost and the angle it held, as driven and as the model now makes it.
-- SPPPD_K="NAME=value,…" changes dynamics.K first, to try a tuning against
-- what was really driven.
local LEAD = 0.5
local function bench(path)
  local log = load(path)
  local dynamics = require("src.sim.dynamics")
  local freeBody = require("tests.free_body")
  local garage = require("src.entities.garage")
  for pair in (os.getenv("SPPPD_K") or ""):gmatch("[^,]+") do
    local k, v = pair:match("^%s*([%w_]+)%s*=%s*([-%d.eE]+)%s*$")
    assert(k and dynamics.K[k] ~= nil, "no constant " .. pair)
    dynamics.K[k] = tonumber(v)
  end
  local I = log.index
  local dt = log.header.dt
  local person = log.header.people[1]
  local spec = garage.byId(person.car)
  local rows = log.rows[1]
  local list = drifts(log, 1)
  local function course(a, beta) return a + beta end
  local function wrap(a) return (a + math.pi) % (math.pi * 2) - math.pi end
  local sum = {}
  local function add(which, key, v)
    sum[which] = sum[which] or { n = 0 }
    sum[which][key] = (sum[which][key] or 0) + v
  end
  print(string.format("%s, %s, %d drifts (as driven | as the model drives them now)", person.car, person.tier, #list))
  print("     t   turn deg/s    loss km/h/s   angle deg    tail after release (s)")
  local n = 0
  for _, d in ipairs(list) do
    local from = math.max(1, d.first - math.floor(LEAD / dt + 0.5))
    if d.last - d.first >= 36 and rows[from][I.wreck] == 0 then
      n = n + 1
      local s0 = rows[from]
      local body = freeBody.sim(spec, person.tier)
      body.vx, body.vy, body.r, body.a = s0[I.vx], s0[I.vy], s0[I.yaw], s0[I.a]
      local c = body.c
      c.gear, c.rpm = math.max(1, s0[I.gear]), s0[I.rpm]
      c.steerInput, c.steer = s0[I.steerIn], s0[I.wheel]
      c.drift, c.hold, c.kick = s0[I.drift], s0[I.hold], s0[I.kick]
      c.boostTank = s0[I.tank]
      c.beta = math.atan2(body.vy, math.max(math.abs(body.vx), 1))
      local model = {}
      local wasBoost = false
      -- On 1.5 s past the drift's end, to see how it settles.
      local tail = math.min(#rows, d.last + math.floor(1.5 / dt))
      for i = from, tail do
        local r = rows[i]
        -- The boost button toggles: press it where the log's boost came on or off.
        local on = r[I.boostOn] == 1
        local press = on ~= (c.boostState == "active")
        body:step(freeBody.input({ throttle = r[I.throttle], brake = r[I.brake], steer = r[I.steer],
          handbrake = r[I.handbrake] == 1, boost = press and not wasBoost, keyboard = r[I.keys] == 1,
          autoGas = r[I.autoGas] == 1, shiftUp = r[I.shiftUp] == 1, shiftDown = r[I.shiftDown] == 1 }))
        wasBoost = press and not wasBoost
        if i >= d.first then
          model[#model + 1] = { a = body.a, beta = c.beta, speed = math.sqrt(body.vx ^ 2 + body.vy ^ 2),
            hb = r[I.handbrake] == 1 }
        end
      end
      local real = {}
      for i = d.first, tail do
        local r = rows[i]
        real[#real + 1] = { a = r[I.a], beta = r[I.beta], speed = r[I.speed], hb = r[I.handbrake] == 1 }
      end
      local length = d.last - d.first + 1
      local function measure(full)
        local trace = {}
        for i = 1, math.min(length, #full) do trace[i] = full[i] end
        local first, last = trace[1], trace[#trace]
        local time = (#trace - 1) * dt
        local turn = math.abs(wrap(course(last.a, last.beta) - course(first.a, first.beta))) / time
        local angle = 0
        for _, p in ipairs(trace) do angle = angle + math.abs(p.beta) end
        -- From the last handbrake release, how long the tail stays past 15 degrees.
        local release
        for i = 2, #trace do if trace[i - 1].hb and not trace[i].hb then release = i end end
        local after = 0
        if release then
          local i = release
          while i <= #trace and math.abs(trace[i].beta) > math.rad(15) do i = i + 1 end
          after = (i - release) * dt
        end
        -- Past straight the other way after that release, and the speed the
        -- first second of handbrake cost.
        local swing = 0
        if release then
          local side = trace[release].beta > 0 and 1 or -1
          for i = release, #full do swing = math.max(swing, -side * full[i].beta) end
        end
        local press
        for i = 1, #trace do if trace[i].hb then press = i break end end
        local hbLoss
        if press then
          local later = trace[math.min(#trace, press + math.floor(1 / dt))]
          hbLoss = (trace[press].speed - later.speed) * 3.6
        end
        return { turn = deg(turn), loss = (first.speed - last.speed) * 3.6 / time, angle = deg(angle / #trace), after = after,
          swing = deg(swing), hbLoss = hbLoss }
      end
      local a, b = measure(real), measure(model)
      local group = d.boosted and "boost" or "plain"
      for _, k in ipairs({ "turn", "loss", "angle", "after", "swing" }) do add(group, k, a[k]); add(group .. "M", k, b[k]) end
      sum[group].n, sum[group .. "M"].n = sum[group].n + 1, sum[group .. "M"].n + 1
      if a.hbLoss and b.hbLoss then
        add(group, "hbLoss", a.hbLoss); add(group .. "M", "hbLoss", b.hbLoss)
        sum[group].hbN = (sum[group].hbN or 0) + 1
      end
      print(string.format("%6.1f  %4.0f | %4.0f    %5.1f | %5.1f   %4.0f | %4.0f    %4.2f | %4.2f  %s", d.t0, a.turn, b.turn,
        a.loss, b.loss, a.angle, b.angle, a.after, b.after, d.boosted and "boost" or ""))
    end
  end
  for _, group in ipairs({ "plain", "boost" }) do
    local r, m = sum[group], sum[group .. "M"]
    if r then
      local k = r.n
      local hn = r.hbN or 0
      print(string.format("  %s %4.0f | %4.0f    %5.1f | %5.1f   %4.0f | %4.0f    %4.2f | %4.2f   (%d)  swing %4.1f | %4.1f"
        .. "  handbrake 1st s %s | %s", group, r.turn / k,
        m.turn / k, r.loss / k, m.loss / k, r.angle / k, m.angle / k, r.after / k, m.after / k, k, r.swing / k, m.swing / k,
        hn > 0 and string.format("%.1f", r.hbLoss / hn) or "-", hn > 0 and string.format("%.1f", m.hbLoss / hn) or "-"))
    end
  end
end

local function swap(path)
  local match = os.getenv("SPPPD_SWAP_MATCH")
  local logs = {}
  if match and match ~= "" then
    for _, item in ipairs(raceLog.list()) do
      if item.path:find(match, 1, true) then
        local log = raceLog.read(item.path)
        if log and log.rows[1] then log.path = item.path; logs[#logs + 1] = log end
      end
    end
  else
    logs[1] = load(path)
  end
  require("tests.swap").main(logs)
end

-- The events, counted by kind, then each (FILTER: only those kinds, a,b).
local function events(path)
  local log = load(path)
  local counts, kinds = {}, {}
  for _, e in ipairs(log.events) do
    if not counts[e.kind] then kinds[#kinds + 1] = e.kind end
    counts[e.kind] = (counts[e.kind] or 0) + 1
  end
  table.sort(kinds)
  for _, kind in ipairs(kinds) do print(string.format("%-10s %d", kind, counts[kind])) end
  local filter = os.getenv("FILTER")
  if not filter or filter == "" then return end
  local want = {}
  for kind in filter:gmatch("[^,]+") do want[kind] = true end
  local json = require("src.lib.json")
  for _, e in ipairs(log.events) do
    if want[e.kind] then
      print(string.format("%8.2f s  %-8s %s", e.tick * log.header.dt, e.kind, json.encode(e.data)))
    end
  end
end

local commands = { list = list, report = report, csv = csv, svg = svg, bench = bench, swap = swap, events = events }

return function(command, a, b)
  local run = commands[command or "list"]
  if not run then error("unknown command " .. tostring(command) .. ": list, report, csv, svg, swap, events") end
  run(a ~= "" and a or nil, b ~= "" and b or nil)
end
