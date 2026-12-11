-- Measures a race frame by frame: `love . --perf`. Each case drives an AI around a
-- real circuit and prints one PERF line. GPU work doesn't show in these timers: it
-- appears as waiting in present, and as frames taking longer than the vsync. Any
-- touch during a case adds the time from reaching the game to leaving for the screen.
local state = require("src.state")
local rm = require("src.race_manager")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local settings = require("src.settings")
local AI = require("src.ai_controller")
local hud = require("src.hud")
local post = require("src.render.post")
local renderer = require("src.render.track_renderer")
local vfx = require("src.vfx_manager")
local input = require("src.input")
local ui = require("src.ui")
local touch = require("src.touch")
local minimap = require("src.minimap")
local Race = require("src.sim.race")
local Car = require("src.entities.car")
local world = require("src.world")
local dynamics = require("src.sim.dynamics")
local slipstream = require("src.sim.slipstream")
local audio = require("src.audio")
local car_view = require("src.render.car_view")

local perf = {}

local WARMUP, SAMPLE = 4, 12  -- seconds

local CASES = {
  { name = "mirage-day-low", track = "mirage", time = "day", quality = "low" },
  { name = "harbour-night-low", track = "harbour", time = "night", quality = "low" },
  { name = "harbour-midnight-low", track = "harbour", time = "midnight", quality = "low" },
  { name = "mirage-day-high", track = "mirage", time = "day", quality = "high" },
  { name = "highlands-dusk-high", track = "highlands", time = "dusk", quality = "high" },
  { name = "harbour-night-high", track = "harbour", time = "night", quality = "high" },
  { name = "harbour-midnight-high", track = "harbour", time = "midnight", quality = "high" },
  { name = "mirage-midnight-boost-high", track = "mirage", time = "midnight", quality = "high", boost = true },
  -- The worst of it: speed blur, boost's air and a full minute for a phone to heat up.
  { name = "mirage-night-boost-high", track = "mirage", time = "night", quality = "high", boost = true, sample = 60 },
  -- Freestyle's lot: lapping the slalom, through the cones.
  { name = "lot-night-high", lot = true, time = "night", quality = "high" },
  -- A city map: up DOWNTOWN's boulevard past the blocks, under the street lamps.
  { name = "city-night-high", city = "downtown", time = "night", quality = "high" },
  -- Two at one screen: the same race drawn twice, a half each.
  { name = "split-mirage-day-high", track = "mirage", time = "day", quality = "high", split = true },
  { name = "split-harbour-night-high", track = "harbour", time = "night", quality = "high", split = true },
}

-- SPPPD_PERF=split runs only the cases whose names have that in them.
-- SPPPD_PERF=load times starting a race on every built-in track instead.
local only = os.getenv("SPPPD_PERF")
if only then
  for i = #CASES, 1, -1 do
    if not CASES[i].name:find(only, 1, true) then table.remove(CASES, i) end
  end
end

-- Enough of a pad for a second driver who never touches it.
local idlePad = { isConnected = function() return true end, getID = function() return 99 end,
  getGamepadAxis = function() return 0 end, isVibrationSupported = function() return false end }

-- Fires the boost again whenever braking for a corner has cancelled it.
local function boosting(ai)
  return { update = function(_, car, race, dt)
    ai:update(car, race, dt)
    car.input.boost = car.model.boostState ~= "active"
  end }
end

local spent = {}
local touches, touchAt = {}, nil

local function timed(owner, key, label)
  local fn = owner[key]
  owner[key] = function(...)
    local start = love.timer.getTime()
    local a, b, c = fn(...)
    spent[label] = (spent[label] or 0) + love.timer.getTime() - start
    return a, b, c
  end
end

local function percentile(sorted, p)
  return sorted[math.max(1, math.floor(#sorted * p))] or 0
end

local function report(case, frames, drawcalls, switches, garbage)
  table.sort(frames)
  local total = 0
  for _, t in ipairs(frames) do total = total + t end
  local parts = {}
  local labels = {}
  for label in pairs(spent) do labels[#labels + 1] = label end
  table.sort(labels)
  for _, label in ipairs(labels) do
    parts[#parts + 1] = string.format("%s=%.1f", label, spent[label] / #frames * 1000)
  end
  table.sort(touches)
  if #touches > 0 then
    parts[#parts + 1] = string.format("touch(n=%d)=%.1f/%.1f", #touches,
      percentile(touches, 0.5) * 1000, touches[#touches] * 1000)
  end
  print(string.format("PERF %s fps=%.1f p50=%.1f p95=%.1f max=%.1f draws=%d canvases=%d gc=%.0fkB %s",
    case.name, #frames / total, percentile(frames, 0.5) * 1000, percentile(frames, 0.95) * 1000,
    frames[#frames] * 1000, drawcalls, switches, garbage / #frames, table.concat(parts, " ")))
  touches = {}
end

-- What pressing START costs, a part at a time, on every built-in track: the
-- track itself, then rm.start given that track, then RESTART. Each is the median
-- of a few goes. The first start also compiles the track shaders, so it's left out.
local LOAD_GOES = 5

local function measureLoads()
  local Track = require("src.sim.track")
  local boards = require("src.render.boards")
  local parts = {}
  local function clocked(owner, key, label)
    local fn = owner[key]
    owner[key] = function(...)
      local start = love.timer.getTime()
      local a, b, c = fn(...)
      parts[label] = (parts[label] or 0) + love.timer.getTime() - start
      return a, b, c
    end
    return function() owner[key] = fn end
  end
  local undo = {
    clocked(Race, "new", "race"), clocked(world, "load", "box2d"), clocked(AI, "new", "ai"),
    clocked(renderer, "load", "scene"), clocked(renderer, "boardSpots", "boardspots"),
    clocked(boards, "build", "boardmesh"), clocked(minimap, "load", "minimap"),
  }
  local function median(list)
    table.sort(list)
    return list[math.ceil(#list / 2)]
  end
  local function opts(entry, track)
    return { mode = "race", entry = entry, track = track, spec = garage[3], laps = 3, opponents = 5,
      difficulty = "pro", time = "night", startDelay = 3, seed = 3, assist = "arcade" }
  end
  local first = catalog.builtin()[1]
  rm.start(opts(first, Track.new(first.def)))
  local totals = {}
  for _, entry in ipairs(catalog.builtin()) do
    local runs = {}
    local function go(label, fn)
      local start = love.timer.getTime()
      fn()
      runs[label] = runs[label] or {}
      table.insert(runs[label], love.timer.getTime() - start)
    end
    local track
    local byPart = {}
    local store = require("src.sim.track_store")
    store.entry(entry)  -- kept, as the game keeps it on the first start
    for _ = 1, LOAD_GOES do
      go("stored", function() store.entry(entry) end)
      go("track", function() track = Track.new(entry.def) end)
      parts = {}
      go("start", function() rm.start(opts(entry, store.entry(entry))) end)
      for label, t in pairs(parts) do
        byPart[label] = byPart[label] or {}
        table.insert(byPart[label], t)
      end
      go("restart", function() rm.restart() end)
    end
    local line = {}
    for _, label in ipairs({ "track", "stored", "start", "restart" }) do
      local ms = median(runs[label]) * 1000
      line[#line + 1] = string.format("%s=%.0f", label, ms)
      totals[label] = (totals[label] or 0) + ms
    end
    for _, label in ipairs({ "race", "box2d", "ai", "scene", "boardspots", "boardmesh", "minimap" }) do
      if byPart[label] then line[#line + 1] = string.format("%s=%.0f", label, median(byPart[label]) * 1000) end
    end
    print(string.format("PERF load %s samples=%d %s", entry.name, track.count, table.concat(line, " ")))
  end
  local n = #catalog.builtin()
  print(string.format("PERF load mean track=%.0f stored=%.0f start=%.0f restart=%.0f ms",
    totals.track / n, totals.stored / n, totals.start / n, totals.restart / n))
  for _, u in ipairs(undo) do u() end
  rm.stop()
end

function perf.start()
  -- SPPPD_JIT=off runs a desktop like a phone, with LuaJIT's compiler off.
  if os.getenv("SPPPD_JIT") == "off" and jit then jit.off() end
  print("PERF os=" .. love.system.getOS() .. " jit=" .. tostring(jit and jit.status())
    .. " size=" .. love.graphics.getWidth() .. "x" .. love.graphics.getHeight())
  timed(love, "update", "update")
  timed(love, "draw", "draw")
  timed(love.graphics, "present", "present")
  local present = love.graphics.present
  love.graphics.present = function()
    present()
    if touchAt then
      touches[#touches + 1] = love.timer.getTime() - touchAt
      touchAt = nil
    end
  end
  local touchpressed = love.touchpressed
  love.touchpressed = function(...)
    touchAt = touchAt or love.timer.getTime()
    touchpressed(...)
  end
  timed(renderer, "drawGround", "ground")
  timed(hud, "draw", "hud")
  timed(hud, "drawView", "hud")
  timed(post, "drawGlow", "glow")
  timed(post, "present", "composite")
  timed(vfx, "draw", "vfx")
  -- Parts of the HUD, which are also inside its own figure.
  timed(ui, "text", "text")
  timed(ui, "panel", "panel")
  timed(touch, "draw", "touchui")
  timed(minimap, "draw", "minimap")
  -- Parts of the update. Race.step holds the rest of the simulation's figures.
  timed(Race, "step", "sim")
  timed(world, "step", "box2d")
  timed(dynamics, "step", "tyres")
  timed(AI, "update", "ai")
  timed(slipstream, "update", "slip")
  timed(Car, "updateSurfaces", "surfaces")
  timed(Race, "updateProgress", "progress")
  timed(audio, "update", "audio")
  timed(car_view, "updateFx", "carfx")
  timed(vfx, "update", "particles")

  -- CPU time since launch. Everything has loaded by now, so this covers rendering
  -- the sounds on a first launch, and reading them from the cache after that.
  print(string.format("PERF loaded after %.1f s", os.clock()))

  if only == "load" then
    measureLoads()
    print("PERF done")
    love.event.quit()
    return
  end

  local index, clock, last = 0, 0, nil
  local frames, gcStart, draws, switches = {}, 0, 0, 0

  local function nextCase()
    index = index + 1
    local case = CASES[index]
    if not case then
      print("PERF done")
      love.event.quit()
      return
    end
    settings.quality = case.quality
    post.quality = case.quality
    settings.time = case.time
    local maps = require("src.maps.catalog")
    local free = case.lot or case.city
    rm.start({
      mode = free and "freestyle" or "race", entry = case.track and catalog.find(case.track), spec = garage[3],
      map = case.city and maps.build(maps.find(case.city)) or nil,
      laps = 99, opponents = free and 0 or 5,
      difficulty = "pro", time = case.time, startDelay = 0.2, seed = 3, assist = "arcade",
      player2 = case.split and { spec = garage.byId("muscle_monster"), name = "P2" } or nil,
      readers = case.split and { input.reader(true, nil), input.reader(false, idlePad) } or nil,
    })
    state.screen = "race"
    local race = rm.race()
    if case.lot then
      local M = require("src.config").METER
      race.player:teleport(40 * M, -50 * M, -math.pi / 2)
      race.player.driver = { update = function(_, c) c.input.throttle, c.input.steer = 0.75, 0.3 end }
    elseif case.city then
      race.player.driver = { update = function(_, c) c.input.throttle, c.input.steer = 0.6, 0 end }
    else
      race.player.driver = AI.new(race.track, race.player, { skill = 0.92 })
    end
    if case.boost then race.player.driver = boosting(race.player.driver) end
    if case.split then race.players[2].driver = AI.new(race.track, race.players[2], { skill = 0.9 }) end
    clock, frames = 0, {}
  end

  local draw = love.draw
  love.draw = function()
    draw()
    local stats = love.graphics.getStats()
    draws, switches = stats.drawcalls, stats.canvasswitches
  end

  local update = love.update
  love.update = function(dt)
    update(dt)
    local now = love.timer.getTime()
    if last and clock >= WARMUP then frames[#frames + 1] = now - last end
    last = now
    clock = clock + dt
    if clock < WARMUP then
      spent = {}
      gcStart = collectgarbage("count")
    elseif clock >= WARMUP + (CASES[index].sample or SAMPLE) then
      report(CASES[index], frames, draws, switches, collectgarbage("count") - gcStart)
      nextCase()
      last = nil
    end
  end
  nextCase()
end

return perf
