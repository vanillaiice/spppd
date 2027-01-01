-- Plays a race log back on its track: `make replay` (the newest log) or
-- `make replay LOG=<file>`, through `love . --visual replay` with SPPPD_LOG set.
-- The cars are put where they were, step by step, so it's the race as driven,
-- with the game's own camera, effects and engine sound, for watching or for
-- recording. It doesn't run the physics again: the rest comes from the log.
--
-- From the log: the look over the field and the lights (beeps and GO), laps,
-- the finish and the results, places on the tower, wrecks, staggers and hits
-- with their sparks, marks and sounds, rubbing and scraping, the horn and how
-- the cars were dressed up. A log of FX 1 or
-- later (header `fx`) also kept every banner, the lights' start, every hit and
-- every car's place; an older one gets those worked out, and misses the
-- lighter knocks and the scrapes it never wrote down.
--
--   Space pause   Left/Right 5 s back/on   1-4 speed (1/4, 1/2, 1, 2)
--   C camera      F/F11 fullscreen      Esc quit
local state = require("src.state")
local rm = require("src.race_manager")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local settings = require("src.settings")
local raceLog = require("src.race_log")
local config = require("src.config")
local dynamics = require("src.sim.dynamics")
local car_view = require("src.render.car_view")

local replay = {}

local M = config.METER
local SPEEDS = { 0.25, 0.5, 1, 2 }
local BOOST = { [0] = "ready", [1] = "active", [2] = "cooldown" }
local PHASES = { [0] = "countdown", [1] = "racing", [2] = "finished" }

local function lerp(a, b, u) return a + (b - a) * u end
local function lerpAngle(a, b, u)
  local d = (b - a + math.pi) % (math.pi * 2) - math.pi
  return a + d * u
end

-- Finds where `tick` falls in a list sorted by tick: the index before it and
-- how far on towards the next.
local function locate(list, tick, key)
  local lo, hi = 1, #list
  if hi == 0 then return nil end
  if tick <= list[1][key] then return 1, 0 end
  if tick >= list[hi][key] then return hi, 0 end
  while hi - lo > 1 do
    local mid = math.floor((lo + hi) / 2)
    if list[mid][key] <= tick then lo = mid else hi = mid end
  end
  local a, b = list[lo][key], list[hi][key]
  return lo, (tick - a) / math.max(1, b - a)
end

local jumped = false -- a seek: no in-between from where the cars were

local function place(car, x, y, a, vx, vy)
  car.prevX, car.prevY, car.prevA = car.curX, car.curY, car.curA
  car.curX, car.curY, car.curA = x * M, y * M, a
  if jumped then car.prevX, car.prevY, car.prevA = car.curX, car.curY, car.curA end
  car.body:setPosition(car.curX, car.curY)
  car.body:setAngle(a)
  local ca, sa = math.cos(a), math.sin(a)
  car.body:setLinearVelocity((vx * ca - vy * sa) * M, (vx * sa + vy * ca) * M)
end

-- The events a replay acts on, and their order within one step: the hits land
-- first, as in the game (the impacts are dealt with before the car is drawn),
-- so a wreck folds in where it hit; banners last, over what made them.
local ORDER = { hit = 1, rub = 1, stagger = 2, crash = 2, recover = 3, respawn = 3, lap = 4, finish = 4,
  look = 4, flames = 4, burst = 4, toast = 5 }

-- Where a hit landed when an older log didn't say: the side the car was
-- shoved from, by how its speed changed over the hit (rows of a person's car).
local function guessPoint(car, rows, I, tick)
  local k = 1
  while k < #rows and rows[k + 1][I.tick] <= tick do k = k + 1 end
  local before, after = rows[math.max(1, k - 6)], rows[math.min(#rows, k + 3)]
  local function world(r)
    local ca, sa = math.cos(r[I.a]), math.sin(r[I.a])
    return r[I.vx] * ca - r[I.vy] * sa, r[I.vx] * sa + r[I.vy] * ca
  end
  local bx, by = world(before)
  local ax, ay = world(after)
  -- The push went along the change in speed; it came from the other way.
  local dx, dy = bx - ax, by - ay
  if dx * dx + dy * dy < 1e-6 then return nil end
  local a = rows[k][I.a]
  local ca, sa = math.cos(a), math.sin(a)
  local lx, ly = dx * ca + dy * sa, -dx * sa + dy * ca
  local hl, hw = car.length / 2 / M, car.width / 2 / M
  local scale = math.max(math.abs(lx) / hl, math.abs(ly) / hw)
  return lx / scale, ly / scale
end

function replay.start()
  local path = os.getenv("SPPPD_LOG")
  assert(path and path ~= "", "set SPPPD_LOG to a race log (make replay does)")
  local log = assert(raceLog.read(path))
  local h = log.header
  local entry = catalog.find(h.track.name)
  assert(entry, "replays need a track that's here: " .. tostring(h.track.name))
  local spec = assert(garage.byId(h.people[1].car), "no car " .. tostring(h.people[1].car))
  settings.car = spec.id
  local I = log.index
  local fx = (h.fx or 0) >= 1

  -- The people's steps by slot (by the race's car index below).
  local seats = {}
  for i, info in ipairs(h.cars) do
    if info.slot and log.rows[info.slot] then seats[i] = log.rows[info.slot] end
  end
  local first = seats[1] and seats[1][1] or nil

  -- The start: when the lights began and when it went green. An older log
  -- didn't note the lights: they began a countdown before the green.
  local startDelay = h.startDelay or config.START_DELAY
  local goTick
  for _, row in ipairs(seats[1] or {}) do
    if row[I.phase] >= 1 then goTick = row[I.tick] break end
  end
  local firstTick = first and first[I.tick] or 0
  goTick = goTick or firstTick
  local lightsTick
  for _, e in ipairs(log.events) do
    if e.kind == "lights" then lightsTick = e.tick break end
  end
  lightsTick = lightsTick or math.max(firstTick, goTick - math.floor(startDelay / h.dt + 0.5))
  -- A look over the field ran first when the lights waited for it.
  local hadIntro
  if h.intro ~= nil then hadIntro = h.intro else hadIntro = (lightsTick - firstTick) * h.dt > 0.5 end

  local people = #h.people
  rm.start({
    mode = h.mode or "race", entry = entry, spec = spec, laps = h.laps or 3, opponents = math.max(0, #h.cars - people),
    difficulty = h.difficulty or "pro", time = h.time or "day", seed = h.seed, startDelay = startDelay,
    assist = h.people[1].tier, replay = true, intro = hadIntro or nil,
  })
  state.screen = "race"
  local race = rm.race()
  -- The field as it was, should the grid have come out differently.
  for i, info in ipairs(h.cars) do
    local car = race.cars[i]
    local want = garage.byId(info.car)
    if car and want and car.spec.id ~= want.id then race:swapCar(car, want, want.color) end
    -- Rivals by the names they raced under (logs from FX 1 keep them).
    if car and not info.slot and info.name and info.name ~= "AI" then car.name = info.name end
  end
  for _, car in ipairs(race.cars) do car.driver = nil end
  -- The log's banners are the ones shown; the hooks below would make their own.
  rm.setReplayToasts(fx)

  -- Every car's record at OTHER_HZ, by the race's car index.
  local others = {}
  for _, o in ipairs(log.others) do
    local list = others[o[2]] or {}
    others[o[2]] = list
    list[#list + 1] = { tick = o[1], x = o[3], y = o[4], a = o[5], speed = o[6], place = o[7], distance = o[8],
      lap = o[9], flags = o[10], finish = o[11] }
  end
  local lastTick = 0
  for _, rows in pairs(seats) do lastTick = math.max(lastTick, rows[#rows][I.tick]) end
  for _, list in pairs(others) do lastTick = math.max(lastTick, list[#list].tick) end

  local tick, speedIndex, paused = firstTick, 3, false

  local events = {}
  for _, e in ipairs(log.events) do
    local car = e.data.car
    if ORDER[e.kind] and (e.kind == "toast" or (car and race.cars[car])) then events[#events + 1] = e end
  end
  local nextEvent = 1
  local wrecked = {} -- by car index, from crash and recover: an older log's other cars

  local function markHit(car, i, e)
    local lx, ly = e.data.x, e.data.y
    if not lx and seats[i] then lx, ly = guessPoint(car, seats[i], I, e.tick) end
    -- Strength 0 only marks the spot: a hard hit logged in the step stays the one.
    if lx then
      local wx, wy = car:toWorld(lx, ly)
      car_view.hit(car, wx, wy, 0)
    end
  end

  local function finish(car, d)
    car.finished = not d.timedOut
    car.timedOut = d.timedOut or nil
    car.place = d.place or car.place
    car.finishTime = d.time or car.finishTime
  end

  -- The horn and how the car was dressed up, as they stood from here on.
  local function dress(car, d)
    car.horn, car.hornTune, car.neon = d.horn, d.tune, d.neon
  end

  -- The hardest knock of a step a car, for its one sound.
  local hardest = {}

  local function apply(e)
    local d, i = e.data, e.data.car
    local car = i and race.cars[i]
    if e.kind == "toast" then
      if fx then rm.replayToast(d) end
    elseif e.kind == "hit" then
      local wx, wy = car:toWorld(d.x or 0, d.y or 0)
      local strength = d.s or car_view.HIT_DEBRIS
      rm.replayHit(car, wx, wy, strength, d.wall)
      -- Sparks once a contact: two cars share theirs.
      if d.nx and (not d.with or d.with > i) then
        rm.replaySparks(wx, wy, d.nx, d.ny, math.min(2.5, strength * 3))
      end
      hardest[car] = math.max(hardest[car] or 0, strength)
    elseif e.kind == "rub" then
      rm.replaySparks(d.x * M, d.y * M, d.nx, d.ny, d.s)
    elseif e.kind == "stagger" then
      markHit(car, i, e)
      rm.onStagger(car, d.hit)
      -- Older logs have no hits: the knock is the stagger's own, as a crash's is.
      if not fx then hardest[car] = math.max(hardest[car] or 0, (d.hit or 0) * car.spec.mass / 9000) end
    elseif e.kind == "crash" then
      markHit(car, i, e)
      car.wreckHit = d.hit
      wrecked[i] = true
      -- The banner, the jolt and the crash's own sound, as in the race.
      rm.onCrash(car, d.hit or 0)
      hardest[car] = nil
    elseif e.kind == "recover" or e.kind == "respawn" then
      wrecked[i] = nil
      if e.kind == "respawn" then car_view.mend(car) end
      rm.onRecover(car)
    elseif e.kind == "lap" then
      rm.replayLap(car, d.time or 0, d.clean)
    elseif e.kind == "finish" then
      finish(car, d)
    elseif e.kind == "look" then
      dress(car, d)
    elseif e.kind == "flames" then
      car_view.flames(car, d.t)
    elseif e.kind == "burst" then
      car_view.burst(car, d.n)
    end
  end

  -- Every event up to this tick, a step's in the order above.
  local function catchUp()
    while nextEvent <= #events and events[nextEvent].tick <= tick do
      local at, group = events[nextEvent].tick, {}
      while nextEvent <= #events and events[nextEvent].tick == at do
        group[#group + 1] = events[nextEvent]
        nextEvent = nextEvent + 1
      end
      table.sort(group, function(a, b) return ORDER[a.kind] < ORDER[b.kind] end)
      hardest = {}
      for _, e in ipairs(group) do apply(e) end
      for car, strength in pairs(hardest) do rm.replayImpact(car, strength) end
    end
  end

  -- After a seek: every car whole, wrecked and finished or not as the log has
  -- it there, without the sounds and bits of everything on the way.
  local function rewind()
    nextEvent = 1
    wrecked = {}
    for _, car in ipairs(race.cars) do
      car.wreck, car.finished, car.timedOut = nil, false, nil
      car_view.mend(car)
      if car.fx then car.fx.wrecked = false end
      dress(car, {})
      car_view.flames(car, 0)
      car_view.burst(car, 0)
    end
    while nextEvent <= #events and events[nextEvent].tick <= tick do
      local e = events[nextEvent]
      local i = e.data.car
      if e.kind == "crash" then
        wrecked[i] = true
        race.cars[i].wreckHit = e.data.hit
      elseif e.kind == "recover" or e.kind == "respawn" then
        wrecked[i] = nil
      elseif e.kind == "finish" then
        finish(race.cars[i], e.data)
      elseif e.kind == "look" then
        dress(race.cars[i], e.data)
      end
      nextEvent = nextEvent + 1
    end
  end

  local phase = "countdown"

  -- Where the race stands: the lights, then racing, then the flag.
  local function startPhase()
    local rows = seats[1]
    local now = rows and PHASES[rows[locate(rows, tick, 1)][I.phase]] or "racing"
    if now == "countdown" then
      race.timer = tick < lightsTick and 0 or math.min(startDelay, (tick - lightsTick) * h.dt)
      -- The look over the field gives way when the lights began.
      if tick >= lightsTick and rm.inIntro() then rm.skipIntro() end
    else
      if rm.inIntro() then rm.skipIntro() end
      race.timer = startDelay
      if phase == "countdown" and not jumped then race.justStarted = true end
    end
    race.phase, phase = now, now
  end

  local function stepper(dt)
    if not paused then tick = math.min(lastTick, tick + SPEEDS[speedIndex] * dt / h.dt) end
    startPhase()
    for i, car in ipairs(race.cars) do
      local rows = seats[i]
      if rows then
        -- Rows carry their tick in the first column.
        local k, u = locate(rows, tick, 1)
        local a, b = rows[k], rows[math.min(#rows, k + 1)]
        place(car, lerp(a[I.x], b[I.x], u), lerp(a[I.y], b[I.y], u), lerpAngle(a[I.a], b[I.a], u),
          lerp(a[I.vx], b[I.vx], u), lerp(a[I.vy], b[I.vy], u))
        local c = car.model
        c.steer, c.steerInput = a[I.wheel], a[I.steerIn]
        c.beta, c.slideAngle = a[I.beta], a[I.slide]
        c.drift, c.hold, c.kick = a[I.drift], a[I.hold], a[I.kick]
        c.gear, c.reverse = math.max(1, a[I.gear]), a[I.gear] < 0
        c.rpm, c.throttle = a[I.rpm], a[I.pedal]
        c.boostState, c.boostTank = BOOST[a[I.boostOn]] or "ready", a[I.tank]
        c.ax = I.ax and a[I.ax] * config.GRAVITY or 0
        c.ay = I.ay and a[I.ay] * config.GRAVITY or 0
        car.input.throttle, car.input.brake, car.input.steer = a[I.throttle], a[I.brake], a[I.steer]
        car.input.handbrake, car.input.boost = a[I.handbrake] == 1, a[I.boost] == 1
        car.lapsDone = a[I.lap]
        car.offTrack = a[I.offTrack] == 1
        if I.scrape then rm.replayScrape(car, a[I.scrape] == 1) end
        -- Tyre marks where the tail slid.
        local slide = math.min(1, math.abs(a[I.beta]) / 0.3)
        for w = 1, 4 do
          local wheel = c.wheels[w]
          wheel.slide = w > 2 and slide or slide * 0.4
          wheel.vx, wheel.vy = a[I.vx], a[I.vy]
        end
        -- And the driven ones spinning in a burnout, for its smoke and squeal.
        c.brake = a[I.brake]
        dynamics.showBurnout(c, a[I.speed])
        if car == race.player then race.time = lerp(a[I.t], b[I.t], u) end
      end
      local list = others[i]
      if list then
        local k, u = locate(list, tick, "tick")
        local a, b = list[k], list[math.min(#list, k + 1)]
        if not rows then
          local speed = lerp(a.speed, b.speed, u)
          place(car, lerp(a.x, b.x, u), lerp(a.y, b.y, u), lerpAngle(a.a, b.a, u), speed, 0)
          car.model.gear = car.model.gear or 1
        end
        -- Places, gaps and flags for the tower, from a log that kept them.
        if a.place then
          car.place = a.place
          car.distance = lerp(a.distance, b.distance, u) * M
          if not rows then car.lapsDone = a.lap end
          car.finished = a.flags % 4 >= 2
          car.finishTime = a.finish > 0 and a.finish or nil
          car.timedOut = a.flags % 16 >= 8 or nil
          if a.flags % 8 >= 4 then car.outAt = car.outAt or race.time else car.outAt = nil end
        end
      end
    end
    if jumped then rewind() else catchUp() end
    -- Wrecked as the log says: a person's rows say it each step, the others'
    -- record or, in an older log, their events.
    for i, car in ipairs(race.cars) do
      local rows, list = seats[i], others[i]
      local on
      if rows and I.wreck then
        on = rows[locate(rows, tick, 1)][I.wreck] == 1
      elseif list and list[1].flags then
        on = list[locate(list, tick, "tick")].flags % 2 == 1
      else
        on = wrecked[i] == true
      end
      car.wreck = on and (car.wreck or 1) or nil
    end
    jumped = false
  end
  -- SPPPD_REPLAY_SHOT=<s>: a screenshot (replay.png in the save folder) that far
  -- in, then quit. For checking it runs, on the hidden display.
  local shotAt = tonumber(os.getenv("SPPPD_REPLAY_SHOT") or "")
  local watched = 0
  if shotAt then
    local inner = stepper
    stepper = function(dt)
      inner(dt)
      watched = watched + dt
      if watched >= shotAt and not replay.shot then
        replay.shot = true
        love.graphics.captureScreenshot(function(image)
          image:encode("png", "replay.png")
          print("captured", love.filesystem.getSaveDirectory() .. "/replay.png")
          love.event.quit(0)
        end)
      end
    end
  end
  rm.setStepper(stepper)

  local keypressed = love.keypressed
  function love.keypressed(key, scancode, isRepeat)
    if key == "space" then
      paused = not paused
    elseif key == "left" or key == "right" then
      tick = math.max(0, math.min(lastTick, tick + (key == "left" and -5 or 5) / h.dt))
      jumped = true
    elseif SPEEDS[tonumber(key) or 0] then
      speedIndex = tonumber(key)
    elseif key == "escape" then
      love.event.quit(0)
    elseif key == "c" then
      settings.camera = settings.camera == "chase" and "fixed" or "chase"
    elseif key == "f" or key == "f11" then
      love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
    elseif keypressed then
      keypressed(key, scancode, isRepeat)
    end
  end
  print(string.format("replay: %s, %s on %s, %.0f s%s", path, spec.id, entry.name, lastTick * h.dt,
    fx and "" or " (an older log: no light knocks, scrapes or banners of its own)"))
end

return replay
