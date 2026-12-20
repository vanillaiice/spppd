-- The AI's referee and tuner: `love . --ai <command> ...`, or `make ai ARGS=...`.
-- Races AI drivers against each other with no window (src/sim/arena.lua),
-- spread over every core. docs/ai-training.md says how to use it.
--
--   duel A B           A against B: A's score, the share of A/B pairs A beat
--   league A,B,C       every pair, and a table
--   gate A B           a duel that fails (exit 1) when A scores under --gate
--   tune               CMA-ES over a bot's numbers (--mode target or strength)
--   dataset            (observation, hands) rows from arena races, as CSV
--   logdata [log]      the same from a race log: what a person saw and did
--   levels             the presets and the tactics with their ranges
--
-- A bot is a preset (rookie, pro, ace, line) or a JSON bot file (src/sim/arena.lua).
--
-- Options: --matches N (24)  --field N cars (4)  --laps N (1)  --tracks a,b|all
-- --cars a,b|all  --assist arcade|sport|...  --seed N
--
-- How much of the machine it takes: --jobs N or N% (worker processes; every
-- core by default, each about 44 MB) and --nice N (0 to 19: the workers yield
-- to everything else, 0 by default).
local arena = require("src.sim.arena")
local AI = require("src.ai_controller")
local garage = require("src.entities.garage")
local json = require("src.lib.json")

local max, min, abs = math.max, math.min, math.abs

-- How far the tuner may move each number. Skill numbers first: a person's limits.
local RANGES = {
  skill = { 0.75, 1.0 }, reaction = { 0, 0.3 }, wobble = { 0, 0.25 },
  gripShare = { 0.9, 1.25 }, brakeG = { 0.55, 1.0 }, trailBrake = { 0.15, 0.6 },
  lookGain = { 0.4, 1.1 }, lookBase = { 2, 14 }, throttleGain = { 0.2, 1.5 }, brakeGain = { 0.05, 0.8 },
  offLineSlow = { 0.9, 1 }, startHold = { 20, 150 }, startFade = { 40, 200 },
  sideMargin = { 0.15, 1.5 }, followGap = { 0.8, 3 }, headway = { 0.02, 0.4 },
  defendAfter = { 0.3, 2 }, defendStep = { 1, 4 }, defendHold = { 1, 4 }, defendRest = { 1, 6 },
  squeezeLift = { 1, 6 }, speedGrip = { 0, 1 },
}
local SKILL = { "skill", "reaction", "wobble" }

local function fail(msg)
  io.stderr:write("ai: " .. msg .. "\n")
  return false
end

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function writeFile(path, s)
  local f = assert(io.open(path, "wb"))
  f:write(s)
  f:close()
end

local function split(s)
  local out = {}
  for part in (s or ""):gmatch("[^,]+") do out[#out + 1] = part end
  return out
end

-- A bot by preset name or file.
local function loadBot(name)
  local preset = arena.PRESETS[name]
  if preset then return arena.bot(preset) end
  local text = readFile(name)
  if not text then error("no preset or bot file called " .. name .. " (presets: rookie, pro, ace, line)") end
  local t = json.decode(text)
  t.name = t.name or name:match("([^/]+)%.json$") or name
  return arena.bot(t)
end

local function botJson(bot)
  local tactics = {}
  for _, k in ipairs(AI.TACTIC_NAMES) do
    if bot.tactics[k] ~= nil then tactics[#tactics + 1] = string.format("    %q: %.4f", k, bot.tactics[k]) end
  end
  local lines = {
    "{",
    string.format("  \"name\": %q,", bot.name),
    string.format("  \"skill\": %.4f,", bot.skill),
    string.format("  \"reaction\": %.4f,", bot.reaction),
    string.format("  \"wobble\": %.4f,", bot.wobble),
    "  \"tactics\": {" .. (#tactics > 0 and "\n" .. table.concat(tactics, ",\n") .. "\n  " or "") .. "}",
    "}",
  }
  return table.concat(lines, "\n") .. "\n"
end

-- Flags into a table, and what's left in order.
local function parse(args)
  local opts, rest = {}, {}
  local i = 1
  while i <= #args do
    local a = args[i]
    local key = a:match("^%-%-(.+)$")
    if key then
      opts[key] = args[i + 1]
      i = i + 2
    else
      rest[#rest + 1] = a
      i = i + 1
    end
  end
  return opts, rest
end

-- How kindly this run and its workers run (nice), from --nice.
local niceness = 0

local function cores()
  local p = io.popen("nproc 2>/dev/null")
  local n = p and tonumber(p:read("*l")) or 4
  if p then p:close() end
  return n or 4
end

-- --jobs: a count, or a share of the cores ("50%"); every core by default.
local function jobsFrom(text)
  if not text then return cores() end
  local share = text:match("^(%d+)%%$")
  if share then return max(1, math.floor(cores() * tonumber(share) / 100)) end
  local n = tonumber(text)
  if not n or n < 1 then error("--jobs is a number of workers or a share of cores, like 50%") end
  return math.floor(n)
end

-- The tracks and cars matches go round. PROVING is a test strip, not a race.
local function plan(opts)
  local tracks
  if not opts.tracks or opts.tracks == "all" then
    tracks = {}
    for _, id in ipairs(arena.trackIds()) do if id ~= "proving" then tracks[#tracks + 1] = id end end
  else
    tracks = split(opts.tracks)
  end
  local cars
  if not opts.cars or opts.cars == "all" then
    cars = {}
    for _, spec in ipairs(garage) do cars[#cars + 1] = spec.id end
  else
    cars = split(opts.cars)
  end
  return {
    tracks = tracks, cars = cars,
    laps = tonumber(opts.laps) or 1,
    field = tonumber(opts.field) or 4,
    matches = tonumber(opts.matches) or 24,
    assist = opts.assist or "arcade",
    seed = tonumber(opts.seed) or 0,
    jobs = jobsFrom(opts.jobs),
  }
end

-- Runs jobs ({ bots = {...}, match = {...} }), spread over worker processes,
-- and returns each one's rows in order. A worker is `love . --ai work <file>`.
local function runJobs(jobs, workers)
  workers = max(1, min(workers or 1, #jobs))
  if workers == 1 then
    local out = {}
    for i, job in ipairs(jobs) do
      local m = job.match
      out[i] = arena.race({ track = m.track, car = m.car, seed = m.seed, laps = m.laps, assist = m.assist, bots = job.bots })
    end
    return out
  end
  -- The same LÖVE as this one: another build could run the physics differently.
  local exe = arg and arg[-2] or os.getenv("LOVE") or "love"
  local source = love.filesystem.getSource()
  local pipes, files = {}, {}
  for w = 1, workers do
    local mine = {}
    for i = w, #jobs, workers do mine[#mine + 1] = { index = i, job = jobs[i] } end
    local path = os.tmpname()
    writeFile(path, json.encode(mine))
    files[w] = path
    -- Workers inherit this process's niceness (--nice).
    pipes[w] = io.popen(string.format("%q %q --ai work %q 2>&1", exe, source, path))
  end
  local out = {}
  for w, pipe in ipairs(pipes) do
    for line in pipe:lines() do
      local i, body = line:match("^R (%d+) (.*)$")
      if i then out[tonumber(i)] = json.decode(body)
      elseif line:match("%S") then io.stderr:write("worker " .. w .. ": " .. line .. "\n") end
    end
    pipe:close()
    os.remove(files[w])
  end
  for i = 1, #jobs do
    if not out[i] then error("a worker died before match " .. i) end
  end
  return out
end

local function work(path)
  local mine = json.decode(assert(readFile(path)))
  for _, item in ipairs(mine) do
    local m, bots = item.job.match, {}
    for g, b in ipairs(item.job.bots) do bots[g] = arena.bot(b) end
    local rows = arena.race({ track = m.track, car = m.car, seed = m.seed, laps = m.laps, assist = m.assist, bots = bots })
    io.write("R ", item.index, " ", json.encode(rows), "\n")
    io.flush()
  end
  return true
end

-- The jobs of a duel: `p.matches` races, the sides taking turns down the grid.
local function duelJobs(a, b, p, offset)
  local jobs, sides = {}, {}
  for i = 1, p.matches do
    local bots, s = arena.grid(a, b, p.field, i)
    local m = arena.match(p, i + (offset or 0))
    jobs[i], sides[i] = { bots = bots, match = m }, s
  end
  return jobs, sides
end

-- A's score and both sides' numbers, from a duel's results.
local function summarise(results, sides)
  local score, n = 0, #results
  local stats = { {}, {} }
  for s = 1, 2 do stats[s] = { races = 0, finished = 0, time = 0, wrecks = 0, contacts = 0, off = 0, respawns = 0 } end
  for i, rows in ipairs(results) do
    score = score + arena.score(rows, sides[i])
    for g, r in ipairs(rows) do
      local st = stats[sides[i][g]]
      st.races = st.races + 1
      if r.time then st.finished = st.finished + 1 end
      st.wrecks, st.contacts = st.wrecks + r.wrecks, st.contacts + r.contacts
      st.off, st.respawns = st.off + r.off, st.respawns + r.respawns
    end
    -- Pace: each side's mean finish time in this race, against the other's.
    local sum, cnt = { 0, 0 }, { 0, 0 }
    for g, r in ipairs(rows) do
      if r.time then
        local s = sides[i][g]
        sum[s], cnt[s] = sum[s] + r.time, cnt[s] + 1
      end
    end
    if cnt[1] > 0 and cnt[2] > 0 then
      stats[1].time = stats[1].time + (sum[1] / cnt[1]) / (sum[2] / cnt[2])
      stats[1].paced = (stats[1].paced or 0) + 1
    end
  end
  return score / max(1, n), stats
end

local function printDuel(a, b, score, stats)
  print(string.format("%s vs %s: %.3f", a.name, b.name, score))
  if stats[1].paced then
    print(string.format("  pace: %s's race time is %.1f%% of %s's", a.name, 100 * stats[1].time / stats[1].paced, b.name))
  end
  for s, bot in ipairs({ a, b }) do
    local st = stats[s]
    local r = max(1, st.races)
    print(string.format("  %-12s finished %d/%d  wrecks %.2f  contacts %.2f  off %.2f s  respawns %.2f  (a race)",
      bot.name, st.finished, st.races, st.wrecks / r, st.contacts / r, st.off / r, st.respawns / r))
  end
end

local function duel(opts, rest)
  if #rest < 2 then return fail("duel needs two bots") end
  local a, b = loadBot(rest[1]), loadBot(rest[2])
  local p = plan(opts)
  local jobs, sides = duelJobs(a, b, p)
  local score, stats = summarise(runJobs(jobs, p.jobs), sides)
  printDuel(a, b, score, stats)
  if opts.gate then
    local gate = tonumber(opts.gate)
    if score < gate then return fail(string.format("%s scored %.3f, under the gate %.3f", a.name, score, gate)) end
    print(string.format("passed the gate %.3f", gate))
  end
  return true
end

local function league(opts, rest)
  local names = split(rest[1])
  if #names < 2 then return fail("league needs two bots or more: a,b,c") end
  local bots = {}
  for i, name in ipairs(names) do bots[i] = loadBot(name) end
  local p = plan(opts)
  -- Every pair's jobs at once, so all the cores stay busy.
  local jobs, owners = {}, {}
  for i = 1, #bots do
    for j = i + 1, #bots do
      local js, sides = duelJobs(bots[i], bots[j], p)
      for k, job in ipairs(js) do
        jobs[#jobs + 1] = job
        owners[#jobs] = { i, j, sides[k] }
      end
    end
  end
  local results = runJobs(jobs, p.jobs)
  local table_ = {}
  for i = 1, #bots do table_[i] = {} end
  local grouped = {}
  for k, rows in ipairs(results) do
    local i, j, s = owners[k][1], owners[k][2], owners[k][3]
    local key = i .. ":" .. j
    grouped[key] = grouped[key] or { results = {}, sides = {} }
    local g = grouped[key]
    g.results[#g.results + 1], g.sides[#g.sides + 1] = rows, s
  end
  for key, g in pairs(grouped) do
    local i, j = key:match("(%d+):(%d+)")
    i, j = tonumber(i), tonumber(j)
    local score = summarise(g.results, g.sides)
    table_[i][j], table_[j][i] = score, 1 - score
  end
  local head = string.format("%-12s", "")
  for _, bot in ipairs(bots) do head = head .. string.format("%9s", bot.name:sub(1, 8)) end
  print(head .. "     mean")
  for i, bot in ipairs(bots) do
    local line, sum = string.format("%-12s", bot.name:sub(1, 12)), 0
    for j = 1, #bots do
      if i == j then line = line .. string.format("%9s", "-")
      else line = line .. string.format("%9.3f", table_[i][j]); sum = sum + table_[i][j] end
    end
    print(line .. string.format("%9.3f", sum / (#bots - 1)))
  end
  return true
end

local sepCMA = require("tests.sep_cmaes")

local function toUnit(key, v)
  local r = RANGES[key]
  return (v - r[1]) / (r[2] - r[1])
end
local function fromUnit(key, u)
  local r = RANGES[key]
  return r[1] + u * (r[2] - r[1])
end

local function getKey(bot, key)
  if key == "skill" or key == "reaction" or key == "wobble" then return bot[key] end
  local v = bot.tactics[key]
  if v == nil then v = AI.TACTICS[key] end
  return v
end

local function withKeys(bot, keys, x, name)
  local out = arena.bot({ name = name or bot.name, skill = bot.skill, reaction = bot.reaction, wobble = bot.wobble, tactics = bot.tactics })
  for i, key in ipairs(keys) do
    local v = fromUnit(key, x[i])
    if key == "skill" or key == "reaction" or key == "wobble" then out[key] = v else out.tactics[key] = v end
  end
  return out
end

-- tune --mode target: a skill that scores --target against --vs (a level).
-- tune --mode strength: tactics that beat --vs. --rounds N then plays N more
-- rounds against the best so far (self-play). Every candidate of a round runs
-- the same races; the winner is then checked on races it never saw.
local function tune(opts)
  local mode = opts.mode or "strength"
  if mode ~= "target" and mode ~= "strength" then return fail("--mode is target or strength") end
  if not opts.out then return fail("tune needs --out file.json") end
  local start = loadBot(opts.start or "pro")
  local vs = loadBot(opts.vs or "pro")
  local target = tonumber(opts.target or 0.5)
  local keys = opts.keys and split(opts.keys) or (mode == "target" and SKILL or AI.TACTIC_NAMES)
  for _, k in ipairs(keys) do
    if not RANGES[k] then return fail("no range for " .. k .. "; tunable: see `levels`") end
  end
  local p = plan(opts)
  local generations = tonumber(opts.generations) or 12
  local rounds = mode == "strength" and (tonumber(opts.rounds) or 1) or 1
  local rng = love.math.newRandomGenerator(tonumber(opts.seed) or 1)
  local name = opts.name or opts.out:match("([^/]+)%.json$") or "tuned"
  local current = start

  for round = 1, rounds do
    print(string.format("round %d: tuning %s against %s (%s, %d keys, %d matches a try)",
      round, round == 1 and start.name or name .. "-r" .. (round - 1), vs.name, mode, #keys, p.matches))
    local x0 = {}
    for i, key in ipairs(keys) do x0[i] = max(0, min(1, toUnit(key, getKey(current, key)))) end
    local function f(xs)
      local jobs, sides, owner = {}, {}, {}
      for k, x in ipairs(xs) do
        local cand = withKeys(current, keys, x, name)
        local js, ss = duelJobs(cand, vs, p)
        for j = 1, #js do
          local at = #jobs + 1
          jobs[at], sides[at], owner[at] = js[j], ss[j], k
        end
      end
      local results = runJobs(jobs, p.jobs)
      local per = {}
      for k = 1, #xs do per[k] = { results = {}, sides = {} } end
      for j, rows in ipairs(results) do
        local g = per[owner[j]]
        g.results[#g.results + 1], g.sides[#g.sides + 1] = rows, sides[j]
      end
      local fs = {}
      for k = 1, #xs do
        local score, stats = summarise(per[k].results, per[k].sides)
        if mode == "target" then
          fs[k] = abs(score - target)
        else
          -- Winning, and not by wrecking: each wreck a race costs a tenth.
          local st = stats[1]
          fs[k] = -score + 0.1 * st.wrecks / max(1, st.races)
        end
      end
      return fs
    end
    local best = sepCMA(x0, tonumber(opts.sigma) or 0.2, generations, f, rng, function(gen, f1, _, bestF, sigma)
      print(string.format("  generation %2d: best %.3f, so far %.3f, step %.3f", gen, f1, bestF, sigma))
    end)
    current = withKeys(current, keys, best, name)
    -- Checked on races it never saw.
    local jobs, sides = duelJobs(current, vs, p, 100000)
    local score, stats = summarise(runJobs(jobs, p.jobs), sides)
    print("  on new races:")
    printDuel(current, vs, score, stats)
    if round < rounds then vs = arena.bot({ name = name .. "-r" .. round, skill = current.skill, reaction = current.reaction,
      wobble = current.wobble, tactics = current.tactics }) end
  end
  writeFile(opts.out, botJson(current))
  print("wrote " .. opts.out .. ". Check it with a league against the shipped levels.")
  return true
end

local function levels()
  print("presets:")
  local names = {}
  for name in pairs(arena.PRESETS) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do print(string.format("  %-8s skill %.3f", name, arena.PRESETS[name].skill)) end
  print("skill (a person's limits):")
  for _, k in ipairs(SKILL) do print(string.format("  %-14s %6.3f .. %-6.3f", k, RANGES[k][1], RANGES[k][2])) end
  print("tactics (how it races), default and range:")
  for _, k in ipairs(AI.TACTIC_NAMES) do
    print(string.format("  %-14s %7.3f  %6.3f .. %-6.3f", k, AI.TACTICS[k], RANGES[k][1], RANGES[k][2]))
  end
  return true
end

local commands = {
  duel = duel, gate = function(o, r) o.gate = o.gate or "0.5"; return duel(o, r) end,
  league = league, tune = tune, levels = levels,
  dataset = function(o, r) return require("tests.ai_dataset").arena(o, r, plan(o)) end,
  logdata = function(o, r) return require("tests.ai_dataset").log(o, r) end,
}

return function(args)
  local command = args[1]
  if command == "work" then return work(args[2]) end
  local run = commands[command]
  if not run then
    return fail("commands: duel, league, gate, tune, dataset, logdata, levels (docs/ai-training.md)")
  end
  local opts, rest = parse({ select(2, unpack(args)) })
  if opts.nice then
    niceness = tonumber(opts.nice)
    if not niceness or niceness < 0 or niceness > 19 then return fail("--nice is 0 to 19") end
    -- This process too: with one job it races the matches itself.
    local stat = io.open("/proc/self/stat", "rb")
    local pid = stat and stat:read("*l"):match("^(%d+)")
    if stat then stat:close() end
    if pid and niceness > 0 then os.execute(string.format("renice -n %d -p %s >/dev/null 2>&1", niceness, pid)) end
  end
  local ok, result = xpcall(run, debug.traceback, opts, rest)
  if not ok then return fail(result) end
  return result
end
