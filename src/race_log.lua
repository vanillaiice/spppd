-- The race logger: everything a race's drivers did and what their cars did
-- with it, written to the save folder for replays, tuning, AI training and
-- drawings of a lap. Off unless switched on (raceLog.profile), or unless the
-- player shares their races (SHARE RACE LOGS, src/log_share.lua), when a race's
-- lite log waits in racelogs/outbox for sending.
--
-- Two profiles. "full" is for developing: every physics step of every person's
-- car, with the drift model's inner numbers. "lite" is the one players share:
-- a quarter of the rate and no inner numbers.
--
-- The files are written on a thread of their own (src/race_log_writer.lua): a
-- busy disk once held a race up for 12 s on the game's thread.
--
-- A log is a run of frames, each a little-endian uint32 length and that many
-- bytes of zlib. Decompressed and joined they make lines of text:
--
--   #SPPPDLOG <version>         the first line
--   H <json>                    the header: game, track, cars, settings, tuning
--   C <stream> <name>,<name>…   the columns of a stream
--   P <slot>,<value>,…          a person's car, a step (slot 1 is P1)
--   O <tick>,<car>,x,y,a,speed,place,distance,lap,flags,finish  every car, at OTHER_HZ
--                                    (car is the race's index; flags 1 wreck, 2 finished, 4 out, 8 timed out)
--   E <tick> <kind> <json>      something happened: lap, crash, finish…
--   M <tick> <slot> <good|bad>  the driver marked the moment (F9/F10, R3/D-pad left)
--
-- Positions are metres in the world, angles radians, speeds m/s, the car's own
-- velocity forward (vx) and to the right (vy). No names, accounts or addresses:
-- the header's `session` is a random id. Read one with tools/racelog.lua.
local config = require("src.config")
local json = require("src.lib.json")
local dynamics = require("src.sim.dynamics")
local modes = require("src.sim.modes")
local engine = require("src.sim.engine")

local raceLog = {}

raceLog.FORMAT = 1
raceLog.FX = 1
raceLog.DIR = "racelogs"
raceLog.SWITCH = "racelog.on"     -- a file in the save folder that turns it on
raceLog.KEEP_BYTES = 512 * 1024 * 1024  -- oldest logs go past this
raceLog.FLUSH_SECONDS = 5
raceLog.OTHER_HZ = 30
raceLog.SHARE_DIR = "racelogs/outbox"
raceLog.SHARE_KEEP_BYTES = 20 * 1024 * 1024  -- an outbox that can't send stops growing here
raceLog.SHARE_MIN_SECONDS = 30               -- shorter races aren't worth sending

local M = config.METER
local DT = config.PHYSICS_DT
local floor, max = math.floor, math.max

local BOOST = { ready = 0, active = 1, cooldown = 2 }
local PHASE = { countdown = 0, racing = 1, finished = 2 }

-- The columns of a car's step: a name and how to read it from the car, its
-- model (dynamics state) and the race. `full` ones are left out of lite logs.
local function flag(v) return v and 1 or 0 end
local COLUMNS = {
  { "tick", function(_, _, _, log) return log.tick end, "%d" },
  { "t", function(_, _, race) return race.time end, "%.4f" },
  { "phase", function(_, _, race) return PHASE[race.phase] or 3 end, "%d" },
  { "lap", function(car) return car.lapsDone or 0 end, "%d" },
  -- The hands, as the car took them this step.
  { "throttle", function(car) return car.input.throttle or 0 end, "%.3f" },
  { "brake", function(car) return car.input.brake or 0 end, "%.3f" },
  { "steer", function(car) return car.input.steer or 0 end, "%.3f" },
  { "handbrake", function(car) return flag(car.input.handbrake) end, "%d" },
  { "boost", function(car) return flag(car.input.boost) end, "%d" },
  { "shiftUp", function(car) return flag(car.input.shiftUp) end, "%d" },
  { "shiftDown", function(car) return flag(car.input.shiftDown) end, "%d" },
  { "keys", function(car) return flag(car.input.keyboard) end, "%d" },
  { "autoGas", function(car) return flag(car.input.autoGas) end, "%d" },
  -- Where the car is and how it moves.
  { "x", function(car) return car.curX / M end, "%.3f" },
  { "y", function(car) return car.curY / M end, "%.3f" },
  { "a", function(car) return car.curA end, "%.4f" },
  { "vx", function(_, _, _, _, v) return v.vx end, "%.3f" },
  { "vy", function(_, _, _, _, v) return v.vy end, "%.3f" },
  { "yaw", function(_, _, _, _, v) return v.yaw end, "%.4f" },
  { "speed", function(_, _, _, _, v) return v.speed end, "%.3f" },
  { "trackS", function(car) return (car.trackS or 0) / M end, "%.2f" },
  { "lateral", function(car) return (car.lateral or 0) / M end, "%.2f" },
  { "offTrack", function(car) return flag(car.offTrack) end, "%d" },
  { "wreck", function(car) return flag(car.wreck) end, "%d" },
  -- Rubbing a wall this step: the scrape's sound in a replay.
  { "scrape", function(car) return flag(car.scraping == 1) end, "%d" },
  -- What the model made of it.
  { "wheel", function(_, c) return c.steer end, "%.4f" },
  { "steerIn", function(_, c) return c.steerInput end, "%.3f" },
  { "gear", function(_, c) return c.reverse and -1 or c.gear end, "%d" },
  { "rpm", function(_, c) return c.rpm end, "%.0f" },
  { "pedal", function(_, c) return c.throttle end, "%.3f" },
  { "beta", function(_, c) return c.beta end, "%.4f" },
  { "slide", function(_, c) return c.slideAngle end, "%.4f" },
  { "drift", function(_, c) return c.drift end, "%.3f" },
  { "hold", function(_, c) return c.hold end, "%.3f" },
  { "kick", function(_, c) return c.kick end, "%.3f" },
  { "boostOn", function(_, c) return BOOST[c.boostState] or 0 end, "%d" },
  { "tank", function(_, c) return c.boostTank end, "%.2f" },
  { "esc", function(_, c) return c.escActive end, "%.3f" },
  { "tc", function(_, c) return c.tcActive end, "%.3f" },
  { "rearLoose", function(_, c) return c.wheels[3].surface ~= "asphalt" and 1 or 0 end, "%d" },
  -- The drift model's inner numbers.
  { "holdTime", function(_, c) return c.holdTime end, "%.3f", full = true },
  { "handbrakeHold", function(_, c) return c.handbrakeHold end, "%.3f", full = true },
  { "grip", function(_, c) return c.gripNow or 0 end, "%.3f", full = true },
  { "rearGrip", function(_, c) return c.rearGripNow or 0 end, "%.3f", full = true },
  { "rearCut", function(_, c) return c.rearCutNow or 0 end, "%.3f", full = true },
  { "carry", function(_, c) return c.carryNow or 0 end, "%.3f", full = true },
  { "holdGrade", function(_, c) return c.hold > 0 and (c.holdGrade or 1) or 0 end, "%.2f", full = true },
  { "escMoment", function(_, c) return c.escMoment / (c.spec.mass * config.GRAVITY * c.spec.wheelbase) end, "%.4f",
    full = true },
  { "slip", function(_, c) return c.slip end, "%.3f", full = true },
  { "ax", function(_, c) return c.ax / config.GRAVITY end, "%.3f", full = true },
  { "ay", function(_, c) return c.ay / config.GRAVITY end, "%.3f", full = true },
  { "spool", function(_, c) return c.spool end, "%.3f", full = true },
}
raceLog.COLUMNS = COLUMNS

local log -- the race being logged, or nil

-- Which profile is on: SPPPD_RACELOG ("1" or "full", "lite", "0"), else the
-- switch file (its text says which; empty means full), else none.
local cachedProfile
function raceLog.profile()
  if cachedProfile == nil then
    local env = os.getenv("SPPPD_RACELOG")
    if env and env ~= "" then
      cachedProfile = (env == "lite" and "lite") or (env == "0" and false) or "full"
    elseif love.filesystem.getInfo(raceLog.SWITCH) then
      local text = (love.filesystem.read(raceLog.SWITCH) or ""):match("^%s*(%a*)")
      cachedProfile = text == "lite" and "lite" or "full"
    else
      cachedProfile = false
    end
  end
  return cachedProfile
end

-- For the tests: nil goes back to the environment and the switch file.
function raceLog.setProfile(profile)
  cachedProfile = profile
end

function raceLog.active()
  return log ~= nil
end

local function randomId()
  local parts = {}
  for i = 1, 8 do parts[i] = string.format("%02x", love.math.random(0, 255)) end
  return table.concat(parts)
end

-- The commit a game run from its source is at, if it can tell.
local function gitCommit()
  local head = love.filesystem.read(".git/HEAD")
  if not head then return nil end
  local ref = head:match("^ref: (%S+)")
  if not ref then return head:match("^(%x+)") end
  local sha = love.filesystem.read(".git/" .. ref)
  if sha then return sha:match("^(%x+)") end
  local packed = love.filesystem.read(".git/packed-refs") or ""
  return packed:match("(%x+) " .. ref:gsub("%p", "%%%0") .. "\n")
end

-- A table's plain values, for the header: numbers, strings and booleans, and
-- tables of them, so a car or a tier is written as it was driven.
local function plain(t, depth)
  local out = {}
  for k, v in pairs(t) do
    local kind = type(v)
    if type(k) == "string" or type(k) == "number" then
      if kind == "number" then
        if v == v and v ~= math.huge and v ~= -math.huge then out[k] = v end
      elseif kind == "string" or kind == "boolean" then
        out[k] = v
      elseif kind == "table" and (depth or 0) < 2 then
        out[k] = plain(v, (depth or 0) + 1)
      end
    end
  end
  return out
end

local function safeName(s)
  return (tostring(s or "x"):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", ""))
end

-- The logs in dir (the logs folder unless given), oldest first, with their sizes.
function raceLog.list(dir)
  dir = dir or raceLog.DIR
  local out = {}
  if not love.filesystem.getInfo(dir) then return out end
  for _, file in ipairs(love.filesystem.getDirectoryItems(dir)) do
    if file:match("%.slog$") then
      local info = love.filesystem.getInfo(dir .. "/" .. file)
      out[#out + 1] = { name = file, path = dir .. "/" .. file, size = info and info.size or 0 }
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Drops the oldest logs in dir until the rest fit in keep bytes.
local function prune(dir, keep)
  local files = raceLog.list(dir)
  local total = 0
  for _, f in ipairs(files) do total = total + f.size end
  local i = 1
  while total > keep and i < #files do
    love.filesystem.remove(files[i].path)
    total = total - files[i].size
    i = i + 1
  end
end

-- The writer thread, or nil where there are no threads (the browser), when the
-- writing happens here as it did before.
local writer -- { thread, jobs, answers }
local closed = {}  -- paths closed and kept, for raceLog.closed
local syncs = 0

local function startWriter()
  if writer ~= nil then return writer end
  writer = false
  if love.thread and love.system.getOS() ~= "Web" then
    local ok, thread = pcall(love.thread.newThread, "src/race_log_writer.lua")
    if ok and thread then
      writer = { thread = thread, jobs = love.thread.newChannel(), answers = love.thread.newChannel() }
      thread:start(writer.jobs, writer.answers)
    end
  end
  return writer
end

-- Takes what the writer has said, without waiting.
local function hear(answer)
  if answer.op == "closed" and answer.kept then closed[#closed + 1] = answer.path end
end

local function writeFrame(text)
  local w = startWriter()
  if w then
    w.jobs:push({ op = "write", path = log.path, text = text })
    return
  end
  if log.broken then return end
  local packed = love.data.compress("string", "zlib", text)
  local ok = love.filesystem.append(log.path, love.data.pack("string", "<I4", #packed) .. packed)
  if not ok then log.broken = true end
end

local function close(path, drop)
  local w = startWriter()
  if w then
    w.jobs:push({ op = "close", path = path, drop = drop or false })
  elseif drop then
    love.filesystem.remove(path)
  else
    closed[#closed + 1] = path
  end
end

-- Waits until every log written so far is on disk.
function raceLog.drain()
  local w = writer
  if not w then return end
  if w.thread:getError() then return end
  syncs = syncs + 1
  w.jobs:push({ op = "sync", n = syncs })
  while true do
    local answer = w.answers:demand(5)
    if not answer or (answer.op == "sync" and answer.n == syncs) then return end
    hear(answer)
  end
end

-- The logs finished and kept since the last call, as paths.
function raceLog.closed()
  local w = writer
  if w then
    while true do
      local answer = w.answers:pop()
      if not answer then break end
      hear(answer)
    end
  end
  local out = closed
  closed = {}
  return out
end

-- Before quitting: finishes the log, if any, and lets the writer finish too.
function raceLog.shutdown(reason)
  raceLog.finish(reason or "quit")
  local w = writer
  if not w then return end
  w.jobs:push({ op = "quit" })
  w.thread:wait()
  writer = nil
end

local function flush()
  if not log or #log.lines == 0 then return end
  writeFrame(table.concat(log.lines, "\n") .. "\n")
  log.lines = {}
  log.sinceFlush = 0
end

-- Starts a log of a race: `who` lists the people's cars (slot order). `opts`
-- is what the race was started with. extra.share asks for a lite log to send,
-- in the outbox, when no log is switched on for developing.
function raceLog.begin(race, who, opts, extra)
  raceLog.finish()
  local profile = raceLog.profile()
  local share = not profile and extra and extra.share or false
  if share then profile = "lite" end
  if not profile or #who == 0 then return false end
  local dir = share and raceLog.SHARE_DIR or raceLog.DIR
  love.filesystem.createDirectory(dir)
  if share then
    prune(dir, raceLog.SHARE_KEEP_BYTES)
  else
    prune(dir, raceLog.KEEP_BYTES)
  end

  local entry = opts.entry
  local trackName = entry and entry.name or (opts.map and "map") or (race.kind and race.kind.lot and "lot") or "track"
  local spec = who[1].spec
  local stamp = os.date("%Y%m%d-%H%M%S")
  local base = string.format("%s-%s-%s", stamp, safeName(trackName), safeName(spec.id))
  local path = dir .. "/" .. base .. ".slog"
  local n = 1
  while love.filesystem.getInfo(path) do
    n = n + 1
    path = string.format("%s/%s-%d.slog", dir, base, n)
  end

  local full = profile == "full"
  local columns, names = {}, {}
  for _, col in ipairs(COLUMNS) do
    if full or not col.full then
      columns[#columns + 1] = col
      names[#names + 1] = col[1]
    end
  end
  local formats = {}
  for i, col in ipairs(columns) do formats[i] = col[3] end

  log = {
    path = path,
    profile = profile,
    share = share,
    who = who,
    race = race,
    columns = columns,
    format = "P %d," .. table.concat(formats, ","),
    every = full and 1 or 4,
    otherEvery = max(1, floor(1 / (raceLog.OTHER_HZ * DT) + 0.5)),
    tick = 0,
    lines = {},
    sinceFlush = 0,
    values = {},
    motion = {},
  }

  local cars = {}
  for i, car in ipairs(race.cars) do
    local slot
    for s, c in ipairs(who) do if c == car then slot = s end end
    -- The rivals' made-up names, for a replay's tower; never a person's.
    cars[i] = { index = i, car = car.spec.id, name = slot and ("P" .. slot) or (car.remote and "AI") or car.name, slot = slot,
      remote = car.remote and true or nil }
  end
  local people = {}
  for s, car in ipairs(who) do
    local tier = modes.of(car.model.assist)
    people[s] = { car = car.spec.id, spec = plain(car.spec), tier = tier, assist = plain(modes.flat(car.model.assist)) }
  end
  local header = {
    format = raceLog.FORMAT,
    profile = profile,
    session = randomId(),
    game = config.VERSION,
    commit = gitCommit(),
    os = love.system.getOS(),
    started = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    shared = share or nil,
    dt = DT,
    rate = 1 / (DT * log.every),
    otherRate = 1 / (DT * log.otherEvery),
    mode = opts.mode,
    track = { name = trackName, title = entry and entry.title, builtin = entry and entry.builtin or false,
      hash = extra and extra.trackHash },
    laps = race.laps,
    time = opts.time,
    difficulty = opts.difficulty,
    seed = race.seed or opts.seed,
    online = opts.online and true or false,
    cars = cars,
    people = people,
    settings = extra and extra.settings,
    -- What a replay needs to show the race as it looked: FX 1 logs every
    -- hit, rub and banner, the lights, and each car's place.
    fx = raceLog.FX,
    startDelay = race.startDelay,
    intro = extra and extra.intro or false,
    K = plain(dynamics.K),
    engineK = plain(engine.K or {}),
  }
  log.lines[1] = "#SPPPDLOG " .. raceLog.FORMAT
  log.lines[2] = "H " .. json.encode(header)
  log.lines[3] = "C P slot," .. table.concat(names, ",")
  log.lines[4] = "C O tick,car,x,y,a,speed,place,distance,lap,flags,finish"
  log.header = header
  flush()
  return true
end

-- After each physics step.
function raceLog.step()
  if not log then return end
  local race = log.race
  log.tick = log.tick + 1
  local lines = log.lines
  if log.tick % log.every == 0 then
    local values, v, columns = log.values, log.motion, log.columns
    for slot, car in ipairs(log.who) do
      local c = car.model
      if car.body and not car.body:isDestroyed() then
        v.vx, v.vy = car:getVelocity()
        v.yaw = car.body:getAngularVelocity()
        v.speed = car:getSpeed()
        values[1] = slot
        for i, col in ipairs(columns) do values[i + 1] = col[2](car, c, race, log, v) or 0 end
        lines[#lines + 1] = string.format(log.format, unpack(values, 1, #columns + 1))
      end
    end
  end
  if log.tick % log.otherEvery == 0 then
    for i, car in ipairs(race.cars) do
      if car.body and not car.body:isDestroyed() then
        -- Flags: 1 wrecked, 2 finished, 4 out or retired, 8 timed out.
        local flags = (car.wreck and 1 or 0) + (car.finished and 2 or 0) + ((car.outAt or car.retired) and 4 or 0)
          + (car.timedOut and 8 or 0)
        lines[#lines + 1] = string.format("O %d,%d,%.2f,%.2f,%.3f,%.2f,%d,%.1f,%d,%d,%.3f", log.tick, i, car.curX / M,
          car.curY / M, car.curA, car:getSpeed(), car.place or 0, (car.distance or 0) / M, car.lapsDone or 0, flags,
          car.finishTime or 0)
      end
    end
  end
  log.sinceFlush = log.sinceFlush + DT
  if log.sinceFlush >= raceLog.FLUSH_SECONDS then flush() end
end

local function slotOf(car)
  if not log or not car then return nil end
  for s, c in ipairs(log.who) do if c == car then return s end end
  return nil
end

-- Whether a log is being written, and at full detail.
function raceLog.active() return log ~= nil end
function raceLog.full() return log ~= nil and log.profile == "full" end
-- Whether it's the developer's own: a log to share holds only what PRIVACY.md lists.
function raceLog.own() return log ~= nil and not log.share end

-- Something happened. `car` may be any car in the race; data is a small table.
function raceLog.event(kind, car, data)
  if not log then return end
  local body = data and plain(data) or {}
  if car then
    for i, c in ipairs(log.race.cars) do if c == car then body.car = i end end
    body.slot = slotOf(car)
  end
  log.lines[#log.lines + 1] = string.format("E %d %s %s", log.tick, kind, json.encode(body))
end

-- The driver tags this moment as one they meant (good) or didn't (bad).
function raceLog.mark(kind, slot)
  if not log then return false end
  log.lines[#log.lines + 1] = string.format("M %d %d %s", log.tick, slot or 1, kind)
  return true
end

-- Ends the log, writing what's left. Returns its path. A log to share from a
-- race too short to be worth sending is dropped, and nil returned.
function raceLog.finish(reason)
  if not log then return nil end
  raceLog.event("end", nil, { reason = reason or "stop", t = log.race.time })
  flush()
  local path = log.path
  local drop = log.share and (log.race.time or 0) < raceLog.SHARE_MIN_SECONDS
  close(path, drop)
  log = nil
  return not drop and path or nil
end

function raceLog.path()
  return log and log.path
end

-- Reading ---------------------------------------------------------------------

-- A log's text, from its bytes.
function raceLog.decode(bytes)
  local parts, at = {}, 1
  while at + 3 <= #bytes do
    local size = love.data.unpack("<I4", bytes, at)
    local body = bytes:sub(at + 4, at + 3 + size)
    if #body < size then break end -- cut short by a crash: keep what's whole
    local ok, text = pcall(love.data.decompress, "string", "zlib", body)
    if not ok then break end
    parts[#parts + 1] = text
    at = at + 4 + size
  end
  return table.concat(parts)
end

-- A log, parsed: header, column names, rows per slot (arrays of numbers, in
-- column order), others (tick, car, x, y, a, speed), events and marks.
function raceLog.read(path)
  raceLog.drain()
  local bytes = love.filesystem.read(path)
  if not bytes then
    local f = io.open(path, "rb")
    if not f then return nil, "can't read " .. tostring(path) end
    bytes = f:read("*a")
    f:close()
  end
  local text = raceLog.decode(bytes)
  if not text:match("^#SPPPDLOG ") then return nil, "not a race log" end
  local out = { rows = {}, others = {}, events = {}, marks = {}, columns = {}, index = {} }
  for line in text:gmatch("[^\n]+") do
    local kind, rest = line:sub(1, 1), line:sub(3)
    if kind == "P" then
      local row = {}
      for num in rest:gmatch("[^,]+") do row[#row + 1] = tonumber(num) end
      local slot = row[1]
      out.rows[slot] = out.rows[slot] or {}
      table.remove(row, 1)
      local list = out.rows[slot]
      list[#list + 1] = row
    elseif kind == "O" then
      local row = {}
      for num in rest:gmatch("[^,]+") do row[#row + 1] = tonumber(num) end
      out.others[#out.others + 1] = row
    elseif kind == "E" then
      local tick, name, body = rest:match("^(%d+) (%S+) (.*)$")
      if tick then
        local ok, data = pcall(json.decode, body)
        out.events[#out.events + 1] = { tick = tonumber(tick), kind = name, data = ok and data or {} }
      end
    elseif kind == "M" then
      local tick, slot, what = rest:match("^(%d+) (%d+) (%a+)")
      if tick then out.marks[#out.marks + 1] = { tick = tonumber(tick), slot = tonumber(slot), kind = what } end
    elseif kind == "H" then
      out.header = json.decode(rest)
    elseif kind == "C" then
      local stream, names = rest:match("^(%S+) (.*)$")
      if stream == "P" then
        local list = {}
        for name in names:gmatch("[^,]+") do list[#list + 1] = name end
        table.remove(list, 1) -- slot
        out.columns = list
        for i, name in ipairs(list) do out.index[name] = i end
      end
    end
  end
  if not out.header then return nil, "no header" end
  return out
end

return raceLog
