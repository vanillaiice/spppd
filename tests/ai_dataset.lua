-- Training data for a learned driver: rows of what a driver saw
-- (src/sim/observe.lua) and what it did with its hands next, as CSV.
--
--   make ai ARGS="dataset --out ai.csv [bots...] [--matches N --hz 20 ...]"
--     from arena races between AI drivers (rookie, pro, ace, pro unless named)
--   make ai ARGS="logdata [log ...] --out people.csv [--hz 20]"
--     from race logs: what a person saw and did (the newest log unless named)
--   make ai ARGS="dataset clone.json rookie ... --teacher ace --out d.csv"
--     DAgger: a learned driver drives, and each of its rows holds what the
--     teacher (a preset or bot file) would have done where the learned driver
--     took the car. --mix P (0.3): the share of the time the teacher takes the
--     wheel itself, in stretches of --stretch seconds (1.5), so rows reach
--     places the learned driver alone gets to and the way back from them.
--     Only the learned drivers' rows are written.
--
-- Each row is the view at one moment and the hands taken in the step after it,
-- so a model learns to act on what it sees. Rows only while racing.
local arena = require("src.sim.arena")
local observe = require("src.sim.observe")
local raceLog = require("src.race_log")
local catalog = require("src.tracks.catalog")
local config = require("src.config")

local dataset = {}

local DT = config.PHYSICS_DT

local function header()
  local cols = { "source", "t" }
  for _, name in ipairs(observe.NAMES) do cols[#cols + 1] = name end
  for _, name in ipairs(observe.ACTIONS) do cols[#cols + 1] = name end
  return "# observe " .. observe.VERSION .. "\n" .. table.concat(cols, ",") .. "\n"
end

local function row(source, t, obs, act)
  local parts = { source, string.format("%.3f", t) }
  for i = 1, observe.SIZE do parts[#parts + 1] = string.format("%.4f", obs[i]) end
  for i = 1, #observe.ACTIONS do parts[#parts + 1] = string.format("%.3f", act[i]) end
  return table.concat(parts, ",") .. "\n"
end

local function open(path)
  if not path then error("--out file.csv, please") end
  local f = assert(io.open(path, "wb"))
  f:write(header())
  return f
end

local function loadBot(name)
  if arena.PRESETS[name] then return arena.bot(arena.PRESETS[name]) end
  local f = assert(io.open(name, "rb"), "no preset or bot file " .. name)
  local t = require("src.lib.json").decode(f:read("*a"))
  f:close()
  t.name = t.name or name
  return arena.bot(t)
end

-- A learned driver with a teacher beside it: the teacher reads the road every
-- step and its hands are the label; the learned driver's hands drive, but for
-- a `mix` share of the time, in stretches, the teacher's do.
local Taught = {}
Taught.__index = Taught

function dataset.taught(student, teacher, rng, mix, stretch)
  return setmetatable({ student = student, teacher = teacher, rng = rng, mix = mix or 0.3,
    stretch = stretch or 1.5, left = 0, teaching = false, label = {} }, Taught)
end

function Taught:update(car, race, dt)
  self.left = self.left - dt
  if self.left <= 0 then
    self.left = self.stretch * (0.5 + self.rng:random())
    self.teaching = self.rng:random() < self.mix
  end
  self.teacher:update(car, race, dt)
  observe.actions(car, self.label)
  if not self.teaching then self.student:update(car, race, dt) end
end

function dataset.arena(opts, rest, plan)
  local names = #rest > 0 and rest or { "rookie", "pro", "ace", "pro" }
  local bots = {}
  for i, name in ipairs(names) do bots[i] = loadBot(name) end
  local teacher = opts.teacher and loadBot(opts.teacher)
  if teacher and teacher.model then error("--teacher drives with skill and tactics, not a model") end
  local mix, stretch = tonumber(opts.mix) or 0.3, tonumber(opts.stretch) or 1.5
  local seat
  if teacher then
    seat = function(bot, track, car, rng, g)
      local driver = arena.driver(bot, track, car, rng)
      if not bot.model then return driver end
      local trng = love.math.newRandomGenerator(rng:random(1, 2 ^ 30))
      return dataset.taught(driver, arena.driver(teacher, track, car, trng), trng, mix, stretch)
    end
  end
  local every = math.max(1, math.floor(1 / DT / (tonumber(opts.hz) or 20) + 0.5))
  local matches = tonumber(opts.matches) or 12
  local out = open(opts.out)
  local count = 0
  for i = 1, matches do
    local m = arena.match(plan, i)
    -- Each bot takes a turn on pole.
    local field = {}
    for g = 1, #bots do field[g] = bots[(g + i - 2) % #bots + 1] end
    local pending, tick = {}, 0
    arena.race({
      track = m.track, car = m.car, seed = m.seed, laps = m.laps, assist = m.assist, bots = field,
      driver = seat,
      onStep = function(race, cars)
        tick = tick + 1
        for g, car in ipairs(cars) do
          local seen = pending[g]
          local label = car.driver.label
          if seen then
            out:write(row(string.format("%s:%s:%s:%d", m.track, m.car, field[g].name, g), seen.t, seen.obs,
              label or observe.actions(car)))
            count = count + 1
            pending[g] = nil
          end
          if race.phase == "racing" and not car.finished and tick % every == 0 and (label or not teacher) then
            pending[g] = { t = race.time, obs = observe.car(race, car) }
          end
        end
      end,
    })
    io.write(string.format("\r%d/%d races, %d rows", i, matches, count))
    io.flush()
  end
  out:close()
  print(string.format("\nwrote %s: %d rows of %d numbers and %d hands", opts.out, count, observe.SIZE, #observe.ACTIONS))
  return true
end

local function newest()
  local list = raceLog.list()
  return list[#list] and list[#list].path
end

-- One log's rows into `out`; returns how many.
local function fromLog(path, out, hz)
  local log, why = raceLog.read(path)
  if not log then error(path .. ": " .. why) end
  local h = log.header
  -- A log a step a row (full) or a quarter of that (lite); thinned to hz.
  local every = math.max(1, math.floor((h.rate or 1 / DT) / hz + 0.5))
  local entry = h.track and h.track.name and catalog.find(h.track.name)
  if not entry or not entry.def then
    print(path .. ": not on a circuit this game knows, skipped")
    return 0
  end
  local track = arena.track(h.track.name)
  local I = log.index
  local need = { "x", "y", "a", "vx", "vy", "yaw", "gear", "rpm", "offTrack", "wreck", "tank", "boostOn", "phase",
    "tick", "t", "steer", "throttle", "brake", "handbrake", "boost" }
  for _, name in ipairs(need) do
    if not I[name] then error(path .. ": an older log, with no " .. name .. " column") end
  end
  -- Others by tick, to find where everyone else was.
  local mine = {}
  for _, car in ipairs(h.cars or {}) do if car.slot then mine[car.index] = car.slot end end
  local others = log.others
  local source = path:gsub("^.*/", "")
  local count = 0
  for slot, rows in pairs(log.rows) do
    local person = h.people and h.people[slot] or {}
    local spec = person.spec or {}
    local at, field = 1, {}
    local hint
    for k = 2, #rows do
      local before, now = rows[k - 1], rows[k]
      -- Where every other car was by the moment seen.
      while others[at] and others[at][1] <= before[I.tick] do
        local o = others[at]
        if mine[o[2]] ~= slot then field[o[2]] = { x = o[3], y = o[4], a = o[5], speed = o[6] } end
        at = at + 1
      end
      if before[I.phase] == 1 and k % every == 0 then
        local list = {}
        for _, o in pairs(field) do list[#list + 1] = o end
        local obs, index = observe.view(track, {
          x = before[I.x], y = before[I.y], a = before[I.a], vf = before[I.vx], vr = before[I.vy], yaw = before[I.yaw],
          gear = before[I.gear], rpm = before[I.rpm], redline = spec.redline,
          off = before[I.offTrack] == 1, tank = before[I.tank] / math.max(0.01, spec.boostTime or 1),
          boostOn = before[I.boostOn], wreck = before[I.wreck] == 1, index = hint,
        }, list)
        hint = index
        out:write(row(source .. ":" .. slot, before[I.t], obs,
          { now[I.steer], now[I.throttle], now[I.brake], now[I.handbrake], now[I.boost] }))
        count = count + 1
      end
    end
  end
  return count
end

function dataset.log(opts, rest)
  local paths = #rest > 0 and rest or { newest() }
  if not paths[1] then error("no race logs; play some with make run-log") end
  local out = open(opts.out)
  local total = 0
  for _, path in ipairs(paths) do
    local n = fromLog(path, out, tonumber(opts.hz) or 20)
    print(string.format("%s: %d rows", path, n))
    total = total + n
  end
  out:close()
  print(string.format("wrote %s: %d rows", opts.out, total))
  return true
end

return dataset
