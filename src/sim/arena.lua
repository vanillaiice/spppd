-- The arena: whole races between AI drivers, with no window, for measuring and
-- tuning them (tests/ai_arena.lua). Every race is seeded, so the same race
-- runs the same way every time on the same build.
--
-- A bot is a plain table, the same as a bot file (`make ai ARGS=...`):
--
--   { name = "ace", skill = 0.985, reaction = 0, wobble = 0, tactics = { ... } }
--
-- `skill` is pace, the share of the planned corner speed it drives at.
-- `reaction` holds each decision this long, in seconds, and `wobble` strays
-- the steering by up to this share of full lock: a person's limits. `tactics`
-- override AI.TACTICS: how it races. A bot with a `model` is a learned
-- driver instead (src/sim/net_driver.lua): the network drives, and skill and
-- tactics aren't used. See docs/ai-training.md.
local NetDriver = require("src.sim.net_driver")
local Race = require("src.sim.race")
local AI = require("src.ai_controller")
local Track = require("src.sim.track")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local config = require("src.config")

local arena = {}

local M = config.METER
local DT = config.PHYSICS_DT

-- The game's own levels, as bots. Their skill is Race.DIFFICULTY's, without
-- the spread a race gives each driver.
arena.PRESETS = {}
for name, d in pairs(Race.DIFFICULTY) do
  arena.PRESETS[name] = { name = name, skill = d.skill }
end
-- The racing line at full pace: what the AI's plan alone is worth.
arena.PRESETS.line = { name = "line", skill = 1 }

local SKILL_KEYS = { name = true, skill = true, reaction = true, wobble = true, tactics = true, model = true }

-- A bot from a table, checked, with the defaults filled in.
function arena.bot(t)
  for k in pairs(t) do
    if not SKILL_KEYS[k] then error("unknown bot field " .. tostring(k)) end
  end
  local tactics = {}
  for k, v in pairs(t.tactics or {}) do
    if AI.TACTICS[k] == nil then error("unknown AI tactic " .. tostring(k)) end
    tactics[k] = v
  end
  if t.model ~= nil then
    local why = NetDriver.check(t.model)
    if why then error("bot " .. tostring(t.name or "bot") .. "'s model: " .. why) end
  end
  return {
    name = t.name or "bot",
    skill = t.skill or 1,
    reaction = t.reaction or 0,
    wobble = t.wobble or 0,
    tactics = tactics,
    model = t.model,
  }
end

-- The driver `bot` puts in `car`: its network if it has one, the AI if not.
function arena.driver(bot, track, car, rng)
  if bot.model then return NetDriver.new(bot.model, track, car) end
  return AI.new(track, car, {
    skill = bot.skill, reaction = bot.reaction, wobble = bot.wobble, tactics = bot.tactics,
    rng = rng, revPhase = rng:random(),
  })
end

-- Built tracks, kept: building one costs more than a lap.
local tracks = {}
function arena.track(id)
  local track = tracks[id]
  if not track then
    local entry = catalog.find(id)
    if not entry or not entry.def then error("no track " .. tostring(id)) end
    track = Track.new(entry.def)
    tracks[id] = track
  end
  return track
end

-- Built-in circuits, by id, in menu order.
function arena.trackIds()
  local out = {}
  for _, entry in ipairs(catalog.builtin()) do out[#out + 1] = entry.name end
  return out
end

-- A rough race length, for the time limit: 20 m/s a lap and a minute more.
local function timeLimit(track, laps)
  return laps * track.length / M / 20 + 60
end

-- One race. `opts`: track (id), laps, car (garage id, everyone's), assist,
-- seed, and bots, in grid order, pole first. Returns a row a bot, in that
-- order: place, time (nil unless it finished), best lap, wrecks, contacts
-- (touching another car, counted once a touch), seconds off the road, and
-- respawns. `opts.onStep(race, cars)` is called after every step, and
-- `opts.driver(bot, track, car, rng, g)`, when given, seats a driver in place
-- of arena.driver.
function arena.race(opts)
  local track = arena.track(opts.track)
  local laps = opts.laps or 1
  local spec = opts.car and garage.byId(opts.car) or garage[1]
  if opts.car and not garage.byId(opts.car) then error("no car " .. opts.car) end
  local n = #opts.bots
  local race = Race.new({
    mode = "race", track = track, laps = laps, opponents = n - 1, spec = spec,
    assist = opts.assist or "arcade", seed = opts.seed or 1, startDelay = opts.startDelay or 1,
  })
  -- Race.new puts the player at the back and the field ahead of it in order.
  -- Seat the bots by grid place instead, all in the same car.
  local byGrid = {}
  for _, car in ipairs(race.cars) do
    byGrid[#byGrid + 1] = car
    car.arenaS = (car.distance or 0)
  end
  table.sort(byGrid, function(a, b) return a.arenaS > b.arenaS end)

  local rows, cars = {}, {}
  for g, bot in ipairs(opts.bots) do
    local car = byGrid[g]
    if car.spec ~= spec then race:swapCar(car, spec, car.color) end
    local rng = love.math.newRandomGenerator((opts.seed or 1) * 7919 + g)
    car.driver = (opts.driver or arena.driver)(bot, track, car, rng, g)
    car.name = bot.name
    cars[g] = car
    rows[g] = { grid = g, wrecks = 0, contacts = 0, off = 0, respawns = 0 }
  end

  local limit = timeLimit(track, laps)
  local respawn = race.respawn
  race.respawn = function(self, car, ...)
    for g, c in ipairs(cars) do if c == car then rows[g].respawns = rows[g].respawns + 1 end end
    return respawn(self, car, ...)
  end
  local wasWreck, wasTouch = {}, {}
  local done = false
  while not done do
    race:step(DT)
    for g, car in ipairs(cars) do
      local row = rows[g]
      local wreck = car.wreck ~= nil
      if wreck and not wasWreck[g] then row.wrecks = row.wrecks + 1 end
      wasWreck[g] = wreck
      local touch = (car.shunted or 0) > 0 and not wasTouch[g]
      if touch and (car.shunted or 0) >= 0.39 then row.contacts = row.contacts + 1 end
      wasTouch[g] = (car.shunted or 0) > 0
      if car.offTrack and not car.finished then row.off = row.off + DT end
    end
    if opts.onStep then opts.onStep(race, cars) end
    done = race.time > limit
    if not done then
      done = true
      for _, car in ipairs(cars) do if not car.finished then done = false break end end
    end
  end
  race:standings()
  for g, car in ipairs(cars) do
    local row = rows[g]
    row.place = car.place
    row.time = car.finished and car.finishTime or nil
    row.best = car.bestLap
    row.distance = car.distance / M
  end
  race.respawn = nil
  race:destroy()
  return rows
end

-- The bots of match `i` of a duel or league: `field` cars, the two sides
-- taking turns down the grid, and who's on pole swapping every match.
function arena.grid(a, b, field, i)
  local bots, sides = {}, {}
  for g = 1, field do
    local side = (g + i) % 2 == 0 and 1 or 2
    bots[g], sides[g] = side == 1 and a or b, side
  end
  return bots, sides
end

-- A match's score for side 1: the share of side-1/side-2 pairs where side 1
-- placed ahead. A car that didn't finish places by distance, like the game.
function arena.score(rows, sides)
  local won, pairs = 0, 0
  for i, r in ipairs(rows) do
    if sides[i] == 1 then
      for j, q in ipairs(rows) do
        if sides[j] == 2 then
          pairs = pairs + 1
          if r.place < q.place then won = won + 1 end
        end
      end
    end
  end
  return pairs > 0 and won / pairs or 0.5
end

-- Match `i` of a plan: which track, car and seed. Tracks and cars go round
-- so every match differs, and every run of the same plan is the same.
function arena.match(plan, i)
  local tracks, cars = plan.tracks, plan.cars
  return {
    track = tracks[(i - 1) % #tracks + 1],
    car = cars[math.floor((i - 1) / #tracks) % #cars + 1],
    seed = (plan.seed or 0) + i,
    laps = plan.laps or 1,
    assist = plan.assist or "arcade",
  }
end

return arena
