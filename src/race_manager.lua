-- The running race as the player sees it: owns the session, drives the
-- simulation at a fixed rate and draws each frame.
local config = require("src.config")
local t = require("src.text")
local speedCues = require("src.speed_cues")
local speedLines = require("src.render.speed_lines")
local Race = require("src.sim.race")
local trackStore = require("src.sim.track_store")
local dynamics = require("src.sim.dynamics")
local world = require("src.world")
local input = require("src.input")
local touch = require("src.touch")
local catalog = require("src.tracks.catalog")
local settings = require("src.settings")
local vfx = require("src.vfx_manager")
local skids = require("src.skid_manager")
local post = require("src.render.post")
local environment = require("src.render.environment")
local track_renderer = require("src.render.track_renderer")
local car_view = require("src.render.car_view")
local carLight = require("src.render.car_light")
local wreckage = require("src.render.wreckage")
local sprites = require("src.render.car_sprites")
local hud = require("src.hud")
local ui = require("src.ui")
local minimap = require("src.minimap")
local map_renderer = require("src.render.map_renderer")
local audio = require("src.audio")
local radio = require("src.radio")
local colors = require("src.colors")
local network = require("src.network_manager")
local rumble = require("src.rumble")
local cheats = require("src.cheats")
local laugh = require("src.laugh")
local garage = require("src.entities.garage")
local modes = require("src.modes")
local intro = require("src.race_intro")

local rm = {}

local M = config.METER
local DT = config.PHYSICS_DT
local function round2(v) return math.floor(v * 100 + 0.5) / 100 end
local SCRAPE_FADE = 12  -- per second, so a car off the wall is silent in 0.08 s
-- Two cars rubbing throw a stream of sparks where they touch, when they slide
-- past each other faster than RUB_SPEED m/s, a spray every RUB_GAP seconds.
local RUB_SPEED = 2.5
local RUB_GAP = 0.05
local LOOK_INTERVAL = 0.5  -- seconds between telling the others about our cheats
local CRASH_SOUND = 3   -- a wreck is always the biggest crash, however heavy the car
local BLIP_GAP = 0.25  -- seconds between rev blips, braking down through the gears

local session -- everything that belongs to the current race
local raceLog = require("src.race_log")

-- How much road the camera shows ahead at speed (picked 2026-12-20, AHEAD):
-- seconds of it, how low the car sits in the view (share of the height below
-- the middle), and how far the camera may pull back for it, as a share of its
-- usual distance: on a phone much less, or the car is a speck. Not on half a
-- screen.
local LOOK = { seconds = 1.2, drop = 0.3, least = 0.6, leastPhone = 0.75 }

-- Camera distance: how close it sits when slow, and how far it pulls back at
-- top speed. Closer feels faster, further shows more road.
local ZOOM = {
  near = { close = 1.42, pullBack = 0.4 },
  mid = { close = 1.2, pullBack = 0.48 },
  far = { close = 1.04, pullBack = 0.6 },
}

local playerDriver = {}
function playerDriver:revs()
  if session.paused then return 0 end
  return math.max(input.throttle(), touch.revs())
end

-- The brake at the lights, held with the gas for a burnout.
function playerDriver:brakes()
  if session.paused then return 0 end
  return math.max(input.brake(), touch.brakes())
end

-- Read at the lights too, so a press there is used up and can't fire at the go.
function playerDriver:boostButton()
  if session.paused then return false end
  local tapped = input.consume("boost")
  return tapped or input.isDown("boost")
end

function playerDriver:update(car)
  -- Only an online race runs on behind the pause menu. The keys are working the
  -- menu, so the car coasts rather than taking them as driving.
  if session.paused then
    local held = car.input
    held.throttle, held.brake, held.steer = 0, 0, 0
    held.handbrake, held.boost, held.shiftUp, held.shiftDown = false, false, false, false
    return
  end
  input.applyTo(car.input, settings.gearbox == "manual")
  touch.applyTo(car.input)
end

-- A driver's own hands when two share the screen: an input.reader, and a
-- function that says whether their gearbox is manual.
local function readerDriver(reader, manual)
  local driver = {}
  function driver:revs()
    if session.paused then return 0 end
    return reader:throttle()
  end
  function driver:brakes()
    if session.paused then return 0 end
    return reader:brake()
  end
  function driver:boostButton()
    if session.paused then return false end
    local tapped = reader:consume("boost")
    return tapped or reader:isDown("boost")
  end
  function driver:update(car)
    reader:applyTo(car.input, manual())
  end
  return driver
end

-- The keyboard, any pad and the touch controls together, for one driver alone.
local MERGED = {
  isDown = function(_, action) return input.isDown(action) end,
  consume = function(_, action) return input.consume(action) end,
}

local function lightsFor(car, env)
  car.highBeam = env.highBeams or false
  car.lowBeam = env.lights and not car.highBeam
end

local function newCamera(x, y, angle)
  return { x = x, y = y, rot = -angle - math.pi / 2, zoom = 1, lookX = 0, lookY = 0, trauma = 0, shakeX = 0, shakeY = 0 }
end

-- One driver's share of the session: their car, their hands, their camera and
-- what the HUD is telling them. One alone has one; two at a screen have one each.
local function newView(race, car, index, hands)
  return {
    index = index,
    car = car,
    hands = hands,
    cam = newCamera(car.curX, car.curY, car.curA),
  }
end

local function viewOf(car)
  if not session then return nil end
  for _, view in ipairs(session.views) do
    if view.car == car then return view end
  end
  return nil
end

-- Two drivers get a half each, side by side: a chase camera looks up the screen,
-- so a half as tall as the window sees as far ahead as one driver alone does.
local function viewRect(index, sw, sh)
  if not session or not session.split then return 0, 0, sw, sh end
  local w = math.floor(sw / 2)
  return index == 1 and 0 or sw - w, 0, w, sh
end

-- The last scene built, kept for the next start on the same track at the same
-- time of day: RESTART, RACE AGAIN, and START again from the setup, which pass
-- the same Track. Nothing draws into a scene once it's built.
local kept

local function sceneFor(track, timeName, boardName, cityMap)
  local key = track or cityMap
  if kept and kept.track == key and kept.time == timeName and kept.boards == boardName then
    return kept.scene
  end
  local scene
  if track then
    scene = track_renderer.load(track, timeName, boardName)
  elseif cityMap then
    scene = map_renderer.load(cityMap, timeName)
  else
    scene = track_renderer.loadApron(timeName)
  end
  kept = { track = key, time = timeName, boards = boardName, scene = scene }
  return scene
end

function rm.start(opts)
  rm.stop()
  local track = opts.track or (opts.entry and trackStore.entry(opts.entry))
  -- A city map, built: free roam, never a circuit.
  local cityMap = not track and opts.map or nil
  -- So a restart drives the same Track, and keeps its scene.
  opts.track = track
  -- Two at a screen need hands for the second: a pad. Without one, as on a RACE
  -- AGAIN after it was pulled out, one drives alone.
  local player2, readers = nil, nil
  if opts.player2 and not opts.demo and not opts.online then
    readers = opts.readers or { input.splitReaders() }
    if readers[1] and readers[2] then player2 = opts.player2 end
  end
  local assist = opts.assist or settings.assists
  local race = Race.new({
    mode = opts.mode, track = track, laps = opts.laps, opponents = opts.opponents, clock = opts.clock,
    spec = opts.spec, color = opts.color, assist = assist, livery = opts.livery,
    difficulty = opts.difficulty, seed = opts.seed, startDelay = opts.startDelay,
    online = opts.online,
    rules = opts.rules,
    player2 = player2,
    playerName = player2 and opts.playerName or t("hud.you"),
    lot = modes.has(opts.mode, "lot") and not opts.demo,
    map = cityMap,
    manualGearbox = settings.gearbox == "manual",
    onLap = function(car, time, clean) rm.onLap(car, time, clean) end,
    onCrash = function(car, hit) rm.onCrash(car, hit) end,
    onRecover = function(car) rm.onRecover(car) end,
    onStagger = function(car, hit) rm.onStagger(car, hit) end,
    onSpoil = function(car, reason) rm.onSpoil(car, reason) end,
    onKnockOut = function(car) rm.onKnockOut(car) end,
  })

  local timeName = opts.time or "day"
  local env = environment.time(timeName)
  local scene = sceneFor(track, timeName, opts.entry and opts.entry.builtin and opts.entry.name or nil, cityMap)
  if track then minimap.load(track) elseif cityMap then minimap.loadMap(cityMap) end

  vfx.load(scene.theme.dust, scene.theme.groundA)
  wreckage.clear(track)
  wreckage.onBounce = function(bit, speed)
    if bit.loud and speed > 2 and not session.demo then audio.knock(math.min(150, speed * 18)) end
  end
  vfx.density = settings.quality == "low" and 0.5 or 1
  skids.load()

  session = {
    opts = opts,
    race = race,
    env = env,
    scene = scene,
    time = timeName,
    accumulator = 0,
    alpha = 1,
    paused = false,
    demo = opts.demo,
    split = #race.players > 1,
    bestLap = nil,
    ghostFrames = {},
    assist = assist,
  }

  for _, car in ipairs(race.cars) do lightsFor(car, env) end
  for _, car in ipairs(race.cars) do sprites.get(car.spec) end

  local hands1, hands2 = MERGED, nil
  if session.split then hands1, hands2 = readers[1], readers[2] end
  session.views = { newView(race, race.player, 1, hands1) }
  if session.split then session.views[2] = newView(race, race.players[2], 2, hands2) end
  rumble.assign(1, session.split and (hands1.pad or false) or nil)
  rumble.assign(2, hands2 and hands2.pad or nil)
  audio.split(session.split)

  if opts.demo then
    local AI = require("src.ai_controller")
    race.player.driver = AI.new(track, race.player, { skill = 0.95 })
    race.player.name = "VOSS"
  elseif session.split then
    race.player.driver = readerDriver(hands1, function() return settings.gearbox == "manual" end)
    race.players[2].driver = readerDriver(hands2, function() return settings.gearbox2 == "manual" end)
  else
    race.player.driver = playerDriver
    if race.kind.records then
      if opts.entry then
        session.bestLap = settings.bestLap(opts.entry.name, opts.spec.id, race.rules)
        session.ghost, session.ghostRate = settings.ghost(opts.entry.name, opts.spec.id, race.rules)
      end
      -- A lap off the board to chase, in the car it was driven in, all session.
      local chase = opts.ghost
      if chase and chase.frames then
        session.ghost, session.ghostRate = chase.frames, chase.hz
        session.boardGhost = chase
        local spec = garage.byId(chase.car) or race.player.spec
        sprites.get(spec)
        session.ghostCar = car_view.standIn(spec)
      end
    end
  end
  input.clear()
  touch.reset()
  rm.syncCamera(1)
  -- A look over the field first, with the lights held till it's done.
  if intro.wanted(race, opts) then
    session.intro = intro.new(race, scene, opts)
    race.held = true
  end
  -- The only switch: rm.stop leaves it alone, so a restart doesn't cut the song.
  radio.tune(race.kind.radio and not opts.demo)
  local share = require("src.log_share").wants(opts)
  if not opts.demo and not opts.replay and (raceLog.profile() or share) then
    local who = {}
    for i, view in ipairs(session.views) do who[i] = view.car end
    raceLog.begin(race, who, opts, {
      share = share,
      intro = session.intro ~= nil,
      trackHash = opts.entry and select(2, catalog.fingerprint(opts.entry.def)) or nil,
      settings = {
        tiers = { session.assist, session.split and settings.assists2 or nil },
        gearbox = settings.gearbox, gearbox2 = session.split and settings.gearbox2 or nil,
        touch = touch.shown() or false, touchSteer = settings.touchSteer, autoGas = settings.autoGas,
        pad = input.padConnected() or false, camera = settings.camera,
      },
    })
  end
end

function rm.stop()
  raceLog.finish("stop")
  if session then
    session.race:destroy()
    session = nil
  end
  audio.silence()
  rumble.stop()
end

-- The driver in this seat tags the moment for the race log: "good" for what
-- they meant, "bad" for what they didn't. Nothing happens without a log.
function rm.mark(kind, slot)
  if not session or session.demo or not raceLog.mark(kind, slot) then return false end
  local view = session.views[slot or 1]
  rm.setToast(kind == "good" and t("race.markedGood") or t("race.markedBad"), kind == "good" and colors.sectorGreen or colors.kerb, 0.8,
    nil, view)
  return true
end

-- Something else moves the cars each step: fn(dt) in place of the physics.
function rm.setStepper(fn)
  if session then session.stepper = fn end
end

function rm.isRunning()
  return session ~= nil
end

function rm.race()
  return session and session.race
end

function rm.opts()
  return session and session.opts
end

function rm.scene()
  return session and session.scene
end

function rm.isPaused()
  return session and session.paused
end

function rm.setPaused(paused)
  if not session then return end
  session.paused = paused
  raceLog.event(paused and "pause" or "resume", nil, { wall = love.timer and love.timer.getTime() or 0 })
  require("src.ui").cancelPress()
  if paused then
    audio.silence()
    rumble.stop()
    require("src.ui").focus.pause = 1
    touch.reset()
  end
  radio.pause(paused)
  input.dropPresses()
end

-- True from the moment the player takes the flag, whatever the rest are doing.
-- With two at a screen, from when the second of them does.
function rm.isFinished()
  return session and session.finishClock ~= nil
end

-- Seconds the results have been up, or nil while they aren't.
function rm.resultsAge()
  local clock = session and session.finishClock
  return clock and clock >= hud.FINISH_HOLD and clock - hud.FINISH_HOLD or nil
end

function rm.isOnline()
  return session and session.opts.online ~= nil
end

-- RESTART and RACE AGAIN go straight to the lights.
function rm.restart()
  if not session then return end
  session.opts.intro = nil
  rm.start(session.opts)
end

local function endIntro()
  session.intro = nil
  session.race.held = false
  raceLog.event("lights")
end

-- Any key, button or tap during the look over the field cuts to the lights.
function rm.skipIntro()
  if not session or not session.intro or session.paused then return end
  endIntro()
end

function rm.inIntro()
  return session ~= nil and session.intro ~= nil
end

-- A car changes model where it stands. What the drawing kept of the old one goes.
local function newCar(car, spec, color)
  session.race:swapCar(car, spec, color)
  sprites.get(spec)
  lightsFor(car, session.env)
  local fx = car.fx
  if fx then
    fx.dents, fx.mesh, fx.wrecked, fx.dentsChanged = {}, nil, false, true
    fx.gear = 1
    for _, trail in ipairs(fx.trails) do skids.lift(trail) end
  end
end

-- Online, a rival who changed car just as the race was built, so their hello came
-- after it, still gets that car: on the grid, before the lights go out.
function rm.updatePeer(slot, spec, color, setupText)
  local race = session and session.opts.online and session.race
  if not race or race.phase ~= "countdown" then return end
  for _, car in ipairs(race.cars) do
    if car.remote and car.slot == slot then
      if car.spec ~= spec or car.color ~= color then newCar(car, spec, color) end
      car.setupText = setupText
    end
  end
end

-- True when the pause menu can change the cars, handling and time: freestyle, with nobody else's
-- race to keep to.
function rm.canSwapCars()
  return session ~= nil and not session.demo and not session.opts.online
    and session.race.kind.carSwap
end

-- A driver's car changed from the pause menu, where it stands. index is their
-- seat: 1, or 2 with two at a screen. RESTART keeps the new one.
function rm.swapCar(index, spec, color, livery)
  if not rm.canSwapCars() then return end
  local view = session.views[index]
  if not view then return end
  local car = view.car
  newCar(car, spec, color)
  raceLog.event("swap", car, { id = spec.id })
  car.livery = livery
  view.paceProfile, view.lastGear = nil, nil
  if car.drift then car.drift.combo, car.drift.chain = 0, 1 end
  local opts = session.opts
  if index == 1 then
    opts.spec, opts.color, opts.livery = spec, color, livery
  elseif opts.player2 then
    opts.player2.spec, opts.player2.color, opts.player2.livery = spec, color, livery
  end
end

-- A driver's handling changed from the pause menu, on the move. RESTART keeps it.
function rm.setHandling(index, assist)
  if not rm.canSwapCars() then return end
  local view = session.views[index]
  if not view then return end
  view.car:setHandling(assist)
  view.paceProfile = nil
  raceLog.event("handling", view.car, { tier = assist })
  local opts = session.opts
  if index == 1 then
    opts.assist, session.assist, session.race.handling = assist, assist, assist
  elseif opts.player2 then
    opts.player2.assist = assist
  end
end

-- The time of day changed from the pause menu: the same place under another sky.
-- The cars, cones, skid marks and dents stay as they are.
function rm.setTime(timeName)
  if not rm.canSwapCars() or session.time == timeName then return end
  local opts = session.opts
  opts.time, session.time = timeName, timeName
  session.env = environment.time(timeName)
  session.scene = sceneFor(session.race.track, timeName,
    opts.entry and opts.entry.builtin and opts.entry.name or nil, session.race.map)
  for _, car in ipairs(session.race.cars) do lightsFor(car, session.env) end
  raceLog.event("time", nil, { time = timeName })
end

-- On one driver's half, or on everyone's when it's news for all.
-- A colour's name in src/colors.lua, for the log.
local colorNames
local function colorName(color)
  if not colorNames then
    colorNames = {}
    for name, c in pairs(colors) do if type(c) == "table" then colorNames[c] = name end end
  end
  return colorNames[color]
end

local function showToast(text, color, seconds, size, view)
  local toast = { text = text, color = color, time = seconds or 2.5, size = size }
  if view then
    view.toast = toast
    return
  end
  for _, each in ipairs(session.views) do
    each.toast = { text = toast.text, color = toast.color, time = toast.time, size = toast.size }
  end
end

function rm.setToast(text, color, seconds, size, view)
  -- A replay of a log that kept its banners shows those, not its own.
  if session and session.replayToasts then return end
  raceLog.event("toast", nil, { text = text, color = colorName(color), t = seconds, size = size,
    view = view and view.index or nil })
  showToast(text, color, seconds, size, view)
end

-- The players' views, P1 first. Nil with no race.
function rm.views()
  return session and session.views
end

function rm.isSplit()
  return session ~= nil and session.split
end

-- True when a pad that's gone was one of the two drivers'.
-- Which seat a pad drives from: 1 unless two share the screen.
function rm.padSlot(joystick)
  if not session or not session.split then return 1 end
  for i, view in ipairs(session.views) do
    if view.hands.pad == joystick then return i end
  end
  return 1
end

function rm.usesPad(joystick)
  if not session or not session.split then return false end
  for _, view in ipairs(session.views) do
    if view.hands.pad == joystick then return true end
  end
  return false
end

-- Fire and bangs from a code, for replays.
local function logFire(kind, car, data)
  if raceLog.own() then raceLog.event(kind, car, data) end
end

-- Lights the player's exhaust, and tells the others at once.
local function lightFlames()
  car_view.flames(session.race.player, cheats.FLAME_TIME)
  logFire("flames", session.race.player, { t = cheats.FLAME_TIME })
  session.flamesLit = (session.flamesLit or 0) + 1
  session.lookTimer = 0
end

-- The same for the burst of bangs.
local function fireBurst()
  car_view.burst(session.race.player)
  logFire("burst", session.race.player)
  session.burstsFired = (session.burstsFired or 0) + 1
  session.lookTimer = 0
end

local ONCE = { flames = lightFlames, burst = fireBurst }

-- Notes a car's horn, its tune and its neon for replays, as each changes.
local function logLook(car)
  local horn, tune, neon = car.horn or false, car.hornTune or false, car.neon or false
  local was = car.loggedLook
  if not was then
    was = { horn = false, tune = false, neon = false }
    car.loggedLook = was
  end
  if horn == was.horn and tune == was.tune and neon == was.neon then return end
  was.horn, was.tune, was.neon = horn, tune, neon
  raceLog.event("look", car, was)
end

-- A cheat code typed in the race. Fire goes off at once; a toggle says so.
function rm.cheat(effect, label)
  if not session or session.demo then return end
  session.lookTimer = 0
  if ONCE[effect] then
    cheats.take(effect)
    ONCE[effect]()
  else
    rm.setToast(label, colors.marshal, 1.6)
  end
end

-- A new best goes on the server's lap board when it can: a clean lap, by a
-- signed-in driver, on a built-in track. The answer comes as a toast.
local function sendLap(time, frames)
  local laps = require("src.laps")
  local race = session.race
  local lap = {
    mode = race.mode, rules = race.rules, entry = session.opts.entry, car = session.opts.spec.id,
    tuned = session.opts.spec.tuned,
    handling = session.assist, gearbox = settings.gearbox, time = time, frames = frames,
  }
  if laps.refusal(lap) then return end
  local sentFrom = session
  laps.post(lap, function(answer, why)
    if session ~= sentFrom then return end
    if answer and answer.best and tonumber(answer.place) then
      rm.setToast(t("race.lapBoard", { place = answer.place, of = tonumber(answer.of) or answer.place }),
        colors.sectorGreen, 2.5)
    elseif not answer and why then
      -- The server's reasons are sentences; a toast has room for a line.
      rm.setToast(t.cut(t.upper(why), 34), colors.kerb, 3)
    end
  end)
end

function rm.onLap(car, time, clean)
  raceLog.event("lap", car, { time = time, clean = clean or false })
  local view = viewOf(car)
  if not view or session.demo then return end
  local race = session.race
  -- Freestyle counts no laps out loud.
  if not race.kind.records and not race.kind.lapTimes then return end
  -- The last lap gets the finish sting instead.
  if not race.kind.laps or car.lapsDone < race.laps then audio.play("lap", 0.5) end

  if race.kind.records then
    local entry = session.opts.entry
    if clean then
      -- A test drive from the editor keeps its best in memory only.
      local isRecord = not session.bestLap or time < session.bestLap
      if entry then
        isRecord = settings.submitLap(entry.name, session.opts.spec.id, time, session.ghostFrames, race.rules)
      end
      if isRecord then
        rm.setToast(t("race.newBest", { time = hud.formatTime(time) }), colors.sectorPurple)
        session.bestLap = time
        if not session.boardGhost then
          session.ghost, session.ghostRate = session.ghostFrames, settings.GHOST_HZ
        end
        if entry then sendLap(time, session.ghostFrames) end
      else
        local delta = time - (session.bestLap or time)
        rm.setToast(string.format("%s  +%.3f", hud.formatTime(time), delta), colors.paint)
      end
    else
      rm.setToast(t("race.lapNotCounted"), colors.kerb)
    end
    session.ghostFrames = {}
  elseif race.kind.lapTimes and car.lapsDone < race.laps then
    local best = car.bestLap == time
    rm.setToast(t("race.lapTime", { lap = car.lapsDone, time = hud.formatTime(time) }), best and colors.sectorGreen or colors.paint, 2,
      nil, view)
  end
end

-- Where the hardest fence hit of the step landed, on the car, in metres: for
-- the log, so a replay folds the car in where it hit. Nil when it wasn't a fence.
local function fencePoint(car)
  if not car.fenceX then return {} end
  local lx, ly = car:toLocal(car.fenceX, car.fenceY)
  return { x = round2(lx), y = round2(ly) }
end

function rm.onCrash(car, hit)
  local at = fencePoint(car)
  raceLog.event("crash", car, { hit = hit, x = at.x, y = at.y })
  local view = viewOf(car)
  if not view or session.demo then return end
  rm.setToast(t("race.crashed"), colors.kerb, Race.WRECK_TIME + 0.3, nil, view)
  view.cam.trauma = 1
  audio.impact(math.max(CRASH_SOUND, hit * car.spec.mass / 9000), car.spec, view.index)
end

-- Clean rules say the moment a lap is lost, not just at the line.
local SPOILED = { off = "race.voidOff", cut = "race.voidCut", reset = "race.voidReset", wreck = "race.voidWreck" }

function rm.onSpoil(car, reason)
  raceLog.event("spoil", car, { reason = reason })
  if not session or car ~= session.race.player or session.demo then return end
  if not session.race.kind.records then return end
  rm.setToast(t(SPOILED[reason]), colors.kerb, reason == "wreck" and Race.WRECK_TIME + 0.3 or 2)
end

-- Someone's out. A driver here gets the banner; everyone else is told who.
function rm.onKnockOut(car)
  raceLog.event("out", car)
  if not session or session.demo then return end
  for _, view in ipairs(session.views) do
    if view.car ~= car then rm.setToast(t("race.isOut", { name = car.name }), colors.kerb, 2.5, nil, view) end
  end
end

-- A hard knock short of a wreck: a corner comes off and the camera jolts.
function rm.onStagger(car, hit)
  local at = fencePoint(car)
  raceLog.event("stagger", car, { hit = hit, x = at.x, y = at.y })
  car_view.stagger(car, hit)
  local view = viewOf(car)
  if not view or session.demo then return end
  view.cam.trauma = math.min(1, view.cam.trauma + 0.5)
end

function rm.onRecover(car)
  raceLog.event("recover", car)
  if not viewOf(car) or session.demo then return end
  audio.play("select", 0.5)
end

-- Simulation ----------------------------------------------------------------

-- The camera and the radio are everyone's; the rest is each driver's own.
local function handleControls(view)
  local race = session.race
  local car, hands = view.car, view.hands
  car.horn = hands:isDown("horn")
  -- The D-pad works the lights, and the results under a finished car, so the
  -- lights stay as they are once it's over.
  local lowBeam, highBeam = hands:consume("lowBeam"), hands:consume("highBeam")
  if car.finished then lowBeam, highBeam = false, false end
  if lowBeam then
    car.lowBeam = not car.lowBeam
    if car.lowBeam then car.highBeam = false end
  end
  if highBeam then
    car.highBeam = not car.highBeam
  end
  if hands:consume("camera") then
    settings.camera = settings.camera == "chase" and "fixed" or "chase"
    settings.save()
  end
  if hands:consume("respawn") and race.phase == "racing" and not car.finished and not car.wreck then
    race:respawn(car)
    raceLog.event("respawn", car)
    car_view.mend(car)
    audio.play("select", 0.5)
  end
  if hands:consume("radio") then radio.skip() end
end

-- Sparks where two cars lean on each other: each touch is drawn once, by the
-- car that saw it first.
local function rubSparks()
  local clock = session.race.time or 0
  for _, car in ipairs(session.race.cars) do
    local rub = car.rub
    car.rub = nil
    if rub and rub.other.rub and clock - (car.rubAt or -1) >= RUB_GAP then
      rub.other.rub = nil
      local ax, ay = car.body:getLinearVelocity()
      local bx, by = rub.other.body:getLinearVelocity()
      local slide = math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) / M
      if slide > RUB_SPEED then
        car.rubAt = clock
        local size = math.min(1, slide / 15) * 0.5
        vfx.scrape(rub.x, rub.y, rub.nx, rub.ny, size)
        raceLog.event("rub", car, { x = round2(rub.x / M), y = round2(rub.y / M), nx = round2(rub.nx), ny = round2(rub.ny),
          s = round2(size) })
      end
    end
  end
end

-- The hits of a step, a car's hardest each, for replays: where on the car,
-- how hard, which way the sparks go, and the other car if it was one. A shared
-- (lite) log keeps only those that break something.
local function logHits(logged)
  local full = raceLog.full()
  for car, hit in pairs(logged) do
    if full or hit.strength >= car_view.HIT_DEBRIS then
      local e = hit.e
      local lx, ly = car:toLocal(e.x, e.y)
      local with
      for i, c in ipairs(session.race.cars) do if c == hit.other then with = i end end
      raceLog.event("hit", car, { s = round2(hit.strength), x = round2(lx), y = round2(ly),
        nx = round2(e.nx), ny = round2(e.ny), wall = e.barrier or false, with = with })
    end
  end
end

local function processImpacts()
  rubSparks()
  local events = world.drainEvents()
  local views = session.views
  -- One crash is several contacts: only the hardest of them is the sound of it.
  local hardest = {}
  local logged = {}
  for _, e in ipairs(events) do
    local strength = e.impulse / 9000
    if e.prop then
      -- A cone: a puff and a knock, never a dent or a broken combo.
      local view = viewOf(e.car)
      if view and not session.demo then
        local vx, vy = view.car.body:getLinearVelocity()
        for _ = 1, 3 do vfx.dust(e.x, e.y, vx, vy, 1) end
        audio.knock(e.impulse)
      end
    elseif strength > 0.02 then
      vfx.scrape(e.x, e.y, e.nx, e.ny, math.min(2.5, strength * 3))
      -- The step's hardest hit a car, for replays.
      for _, car in ipairs({ e.carA or false, e.carB or false }) do
        if car and (not logged[car] or strength > logged[car].strength) then
          logged[car] = { strength = strength, e = e, other = car == e.carA and e.carB or e.carA }
        end
      end
      if e.carA then car_view.hit(e.carA, e.x, e.y, strength, e.barrier) end
      if e.carB then car_view.hit(e.carB, e.x, e.y, strength, e.barrier) end
      if not session.demo then
        for i, view in ipairs(views) do
          if e.carA == view.car or e.carB == view.car then
            local cam = view.cam
            cam.trauma = math.min(1, cam.trauma + math.min(0.6, strength * 0.8))
            hardest[i] = math.max(hardest[i] or 0, strength)
            rumble.crash(strength, i)
          end
        end
      end
    end
  end
  if raceLog.active() then logHits(logged) end
  for i, view in ipairs(views) do
    local car = view.car
    if hardest[i] then audio.impact(hardest[i], car.spec, i) end
    -- Contact flickers as a car bounces along a wall. This rides over the gaps.
    car.scraping = car.scraped and 1 or math.max(0, (car.scraping or 0) - DT * SCRAPE_FADE)
    car.scraped = false
  end
end

-- A hit a replay (tests/replay.lua) brings back from the log: the marks and
-- the jolt the impacts above give it. The sound is the replay's to call, once
-- a step for the hardest, as above.
function rm.replayHit(car, wx, wy, strength, wall)
  car_view.hit(car, wx, wy, strength, wall)
  local view = viewOf(car)
  if view then view.cam.trauma = math.min(1, view.cam.trauma + math.min(0.6, strength * 0.8)) end
end

function rm.replayImpact(car, strength)
  local view = viewOf(car)
  if view then audio.impact(strength, car.spec, view.index) end
end

-- Sparks from a hit or a rub, as the impacts above throw them (world position,
-- normal, size).
function rm.replaySparks(x, y, nx, ny, size)
  vfx.scrape(x, y, nx, ny, size)
end

-- Rubbing a wall, as the impacts above keep it, for the scrape's sound.
function rm.replayScrape(car, on)
  car.scraping = on and 1 or math.max(0, (car.scraping or 0) - DT * SCRAPE_FADE)
end

-- A banner the log kept: shown as it was, colour and all.
function rm.replayToast(data)
  local view = data.view and session.views[data.view] or nil
  showToast(data.text or "", colors[data.color or ""] or colors.paint, data.t, data.size, view)
end

-- A replay with its own banners turns the ones the hooks would make off.
function rm.setReplayToasts(on)
  if session then session.replayToasts = on end
end

-- A lap in a replay: the sound, and for a log without banners the lap's own.
function rm.replayLap(car, time, clean)
  local view = viewOf(car)
  local race = session.race
  if not view or (not race.kind.records and not race.kind.lapTimes) then return end
  if not race.kind.laps or car.lapsDone < race.laps then audio.play("lap", 0.5) end
  if session.replayToasts then return end
  if race.kind.records then
    if not clean then
      showToast(t("race.lapNotCounted"), colors.kerb)
    elseif not session.bestLap or time < session.bestLap then
      session.bestLap = time
      showToast(t("race.newBest", { time = hud.formatTime(time) }), colors.sectorPurple)
    else
      showToast(string.format("%s  +%.3f", hud.formatTime(time), time - session.bestLap), colors.paint)
    end
  elseif race.kind.lapTimes and car.lapsDone < race.laps then
    showToast(t("race.lapTime", { lap = car.lapsDone, time = hud.formatTime(time) }), colors.paint, 2, nil, view)
  end
end

-- A combo lost (src/sim/drift_score.lua) is said, once.
local function updateDrift(view)
  local drift = view.car.drift
  if not drift then return end
  if view.driftLost and drift.lost > view.driftLost then
    rm.setToast(t("race.comboLost"), colors.kerb, 1.2, nil, view)
  end
  view.driftLost = drift.lost
end

-- The call a co-driver would make: what the next corner is, and when to brake.
local function updatePaceNote(view)
  local race = session.race
  local car = view.car
  view.pace = nil
  if not settings.paceNotes or not race.track or race.phase ~= "racing" or car.finished then return end
  if not view.paceProfile then
    local spec = car.spec
    view.paceProfile = race.track:speedProfile({
      mu = spec.grip * 0.95,
      vmax = 95,
      brake = spec.grip * config.GRAVITY * 0.8,
      accel = 6,
    })
  end

  local track = race.track
  local samples, n = track.samples, track.count
  local profile = view.paceProfile
  local speed = car:getSpeed()
  if speed < 12 then return end
  local index = car.trackIndex or 1
  local reach = (speed * speed / 14 + 45) / config.SAMPLE_SPACING

  local slowest, at = speed, nil
  for k = 1, math.floor(reach) do
    local i = (index + k - 1) % n + 1
    if profile[i] < slowest then slowest, at = profile[i], i end
  end
  if not at or slowest > speed * 0.9 then return end

  local corner = track:cornerNear(at)
  view.pace = {
    direction = samples[at].lineK > 0 and 1 or -1,
    -- How far it turns, as 90 or a 180 hairpin; nil for a kink.
    degrees = corner and corner.degrees,
    -- Tightness runs 1 (hairpin) to 4 (fast kink), like a rally note.
    grade = slowest < 18 and 1 or (slowest < 28 and 2 or (slowest < 40 and 3 or 4)),
    brake = profile[index] < speed - 1,
  }
end

-- One frame every 1/GHOST_HZ s of the lap's own time, taken after the physics step
-- that reaches it, so the ghost plays back at the pace it was driven.
function rm.ghostFrameDue(elapsed, frames)
  return elapsed * settings.GHOST_HZ >= frames - 1e-6
end

local function recordGhost()
  if not session then return end
  local race = session.race
  if not race.kind.records or race.phase ~= "racing" or session.demo then return end
  local car = race.player
  local f = session.ghostFrames
  if rm.ghostFrameDue(race.time - car.lapStart, #f / 3) then
    f[#f + 1] = math.floor(car.curX + 0.5)
    f[#f + 1] = math.floor(car.curY + 0.5)
    f[#f + 1] = math.floor(car.curA * 100 + 0.5) / 100
  end
end

-- How far the camera pulls back on half a screen, against the whole window's
-- framing. A half shows less road to the sides, so it stands a little further off.
local SPLIT_ZOOM = 0.88

-- A phone's screen is a hand's width, so the same pixels make a car a few
-- millimetres long: on phones the camera stands closer and pulls back less with
-- speed, or a car flat out is a speck.
local PHONE_ZOOM, PHONE_PULLBACK = 1.25, 0.6

-- With touch controls up and the dash at the bottom middle, the car would sit
-- right on it: lift the car so its tail clears the dash and the label row above
-- it (slipstream, towing). Returns how far below the middle of the view, in
-- pixels, the car may sit at most.
local CAR_HALF = 2.6 * M
local function carDropCap(sh, zoom)
  if session.split or not touch.shown() or settings.dashPlace ~= "bottom" then return math.huge end
  local fullW, fullH = love.graphics.getDimensions()
  local s = ui.scale(fullW, fullH)
  local _, dashY = hud.dashBox(fullW, fullH, s)
  return math.max(sh * 0.05, dashY - sh / 2 - CAR_HALF * zoom - 18 * s)
end

-- The zoom a camera is measured from: the window's size, and a half's for two.
local function baseZoom(fullW, fullH)
  return math.min(fullW / 1280, fullH / 720) * (session.split and SPLIT_ZOOM or 1)
end

local function syncView(view, blend)
  local cam = view.cam
  local car = view.car
  local x, y, a = car:interpolated(session.alpha)
  local speed = car:getSpeed()

  local beta = math.max(-0.6, math.min(0.6, car.model.beta))
  local facing = a + beta * 0.55
  local fullW, fullH = love.graphics.getDimensions()
  local _, _, sw, sh = viewRect(view.index, fullW, fullH)
  local base = baseZoom(fullW, fullH)
  local framing = ZOOM[settings.zoom] or ZOOM.near
  local speedFade = speedCues.pullBack(speed)
  local phone = ui.mobile and not session.split
  local pullBack = framing.pullBack * (phone and PHONE_PULLBACK or 1)
  local close = base * framing.close * (phone and PHONE_ZOOM or 1)
  local targetZoom = close * (1 - pullBack * speedFade)
  -- Enough road ahead to see a braking point coming, as far as the camera may
  -- pull back for it.
  local drop = LOOK.drop
  if not session.split then
    local ahead = LOOK.seconds * speed
    local least = close * (phone and LOOK.leastPhone or LOOK.least)
    local shown = sh / 2 + math.min(sh * drop, carDropCap(sh, targetZoom))
    if ahead > 0 then targetZoom = math.min(targetZoom, math.max(least, shown / (M * ahead))) end
  end

  -- Use the speed-based zoom through acceleration and boost.
  cam.zoom = cam.zoom + (targetZoom - cam.zoom) * blend * 1.1

  local chase = settings.camera == "chase"
  local targetRot = chase and (-facing - math.pi / 2) or 0
  local diff = (targetRot - cam.rot + math.pi) % (math.pi * 2) - math.pi
  cam.rot = cam.rot + diff * blend * 1.5

  local lookX, lookY
  if chase then
    -- Power and cornering shift the camera's aim within the frame.
    local model = car.model
    local surge = math.max(0, math.min(1, model.ax / 10))
    local fwd = math.min(sh * drop - surge * sh * 0.035, carDropCap(sh, cam.zoom)) / cam.zoom
    local side = -math.max(-1, math.min(1, model.ay / 11)) * sw * 0.035 / cam.zoom
    local ca, sa = math.cos(a), math.sin(a)
    lookX, lookY = ca * fwd - sa * side, sa * fwd + ca * side
  else
    local vx, vy = car.body:getLinearVelocity()
    lookX, lookY = vx * 0.3, vy * 0.3
  end
  cam.lookX = cam.lookX + (lookX - cam.lookX) * blend * 1.5
  cam.lookY = cam.lookY + (lookY - cam.lookY) * blend * 1.5
  cam.x, cam.y = x + cam.lookX, y + cam.lookY
end

function rm.syncCamera(blend)
  for _, view in ipairs(session.views) do syncView(view, blend) end
end

local FINISH_SOUND_WAIT = 0.4  -- seconds

-- The flag falls for the player here, while the rest may race on for a while.
-- Each driver at the screen gets their own banner; the results wait for both.
local function updateFinish(dt)
  if session.demo then return end
  local allDone = true
  for i, view in ipairs(session.views) do
    local car = view.car
    if view.finishClock then
      view.finishClock = view.finishClock + dt
    elseif car.finished or car.timedOut or car.outAt then
      view.finishClock = 0
      raceLog.event("finish", car, { place = car.place, time = session.race.time, timedOut = car.timedOut or false })
      -- Time's up on a drift run: against the best here, kept if it's better.
      local entry = session.opts.entry
      if car.drift and session.race.clock and entry then
        car.driftBefore = settings.driftBest(entry.name, car.spec.id, session.race.clock)
        car.driftRecord = settings.submitDrift(entry.name, car.spec.id, session.race.clock, car.drift.total)
      end
      view.toast = nil
      view.finishSound = true
      rumble.stop(i)
    else
      allDone = false
    end
    -- It sounds brighter for a win, so online it waits to hear who won, briefly.
    if view.finishSound and (session.race:placeSettled(car) or view.finishClock > FINISH_SOUND_WAIT) then
      view.finishSound = nil
      audio.play("finish", 0.6, car.place == 1 and session.race:placeSettled(car) and 1 or 0.84)
    end
  end
  if not allDone then return end
  if session.finishClock then
    session.finishClock = session.finishClock + dt
    return
  end
  -- Held back by the later of the two, so the results never cut a banner short.
  local clock = math.huge
  for _, view in ipairs(session.views) do clock = math.min(clock, view.finishClock) end
  session.finishClock = clock
  session.paused = false
  touch.reset()
  rumble.stop()
end

-- A whoosh as the driver's car passes each board, from its side.
local WHOOSH_FROM = 20      -- m/s
local WHOOSH_REACH = 18     -- metres past the board's own half length
local function updateWhoosh(view)
  local boardList = session.scene and session.scene.boardList
  if not boardList or session.demo or view.index ~= 1 then return end
  local car = view.car
  local speed = car:getSpeed()
  local near
  for _, b in ipairs(boardList) do
    local reach = b.len / 2 + WHOOSH_REACH * config.METER
    if (b.x - car.curX) ^ 2 + (b.y - car.curY) ^ 2 < reach * reach then near = b break end
  end
  if near and near ~= view.lastBoard and speed > WHOOSH_FROM then
    local dx, dy = near.x - car.curX, near.y - car.curY
    local d = math.max(1, math.sqrt(dx * dx + dy * dy))
    -- Right of the car is positive, whichever way it faces.
    local pan = (dx * -math.sin(car.curA) + dy * math.cos(car.curA)) / d
    local k = math.min(1, (speed - WHOOSH_FROM) / 50)
    audio.whoosh(0.15 + 0.4 * k, 0.85 + 0.45 * k, pan)
  end
  view.lastBoard = near or view.lastBoard
end

local function updateCamera(view, dt, who)
  local cam = view.cam
  syncView(view, 1 - math.exp(-dt * 4))

  -- Impacts shake the view; kerbs give it the slightest buzz.
  local car = view.car
  local buzz = 0
  for _, w in ipairs(car.model.wheels) do
    if w.surface == "kerb" or w.surface == "gutter" then buzz = 0.05 end
  end
  -- A kerb struck fast knocks the view once.
  local strike = car.model.kerbStrike
  if strike then
    car.model.kerbStrike = nil
    cam.trauma = math.min(1, cam.trauma + 0.4 * strike)
    if not session.demo then rumble.kerb(strike, who) end
  end
  cam.trauma = math.max(0, cam.trauma - dt * 1.8)
  local speed = car:getSpeed()
  local buffet = speedCues.buffet(speed)
  if car.model.boostState == "active" then buffet = buffet + 0.05 end
  local shake = cam.trauma * cam.trauma + buzz * math.min(1, speed / 30) + buffet
  cam.shakeX = (love.math.random() - 0.5) * 22 * shake
  cam.shakeY = (love.math.random() - 0.5) * 22 * shake
end

local function carInSeat(race, slot)
  for _, car in ipairs(race.cars) do
    if car.slot == slot and car ~= race.player then return car end
  end
  return nil
end

local function updateOnline(dt)
  local race = session.race
  race:syncClock()
  session.netTimer = (session.netTimer or 0) - dt
  if session.netTimer <= 0 then
    session.netTimer = 1 / 20
    network.sendCar(race.player, race.time)
  end
  session.lookTimer = (session.lookTimer or 0) - dt
  if session.lookTimer <= 0 then
    session.lookTimer = LOOK_INTERVAL
    local fx = race.player.fx
    network.sendLook({ neon = settings.neon, tune = settings.tuneHorn, flames = session.flamesLit or 0,
      flameLeft = fx and fx.flameTime or 0, bursts = session.burstsFired or 0, shotsLeft = car_view.shotsLeft(race.player) })
  end
  -- The others' cheats, as their games last said.
  for _, car in ipairs(race.cars) do
    local look = car ~= race.player and car.slot and network.lookOf(car.slot)
    if look then
      car.neon, car.hornTune = look.neon, look.tune
      if look.flames > (car.flamesLit or 0) and look.flameLeft > 0 then
        car_view.flames(car, look.flameLeft)
        logFire("flames", car, { t = look.flameLeft })
      end
      car.flamesLit = look.flames
      if look.bursts > (car.burstsFired or 0) and look.shotsLeft > 0 then
        car_view.burst(car, look.shotsLeft)
        logFire("burst", car, { n = look.shotsLeft })
      end
      car.burstsFired = look.bursts
    end
  end

  for _, slot in ipairs(network.takeDepartures()) do
    local car = carInSeat(race, slot)
    if car and race:peerLeft(car) and not network.lost then
      rm.setToast(t("race.leftTheRace", { name = car.name }), colors.kerb, 4)
    end
  end
  -- Connections that dropped and came back. The race goes on through all of it.
  for _, n in ipairs(network.takeNotices()) do
    if n.kind == "away" then
      rm.setToast(t("race.connectionLost"), colors.marshal, 4)
    elseif n.kind == "back" then
      rm.setToast(t("race.backOnline"), colors.marshal, 3)
    elseif n.kind == "race" then
      local setup = network.setup
      rm.setToast(t("race.nextRace", { track = setup and setup.title or t("race.newTrack") }), colors.marshal, 4)
    elseif n.kind == "vote" then
      -- Everyone hears, the driver it's about too, so a vote is never a surprise.
      local car = carInSeat(race, n.slot)
      local key = n.slot == network.slot and "race.voteAgainstYou" or "race.voteAgainst"
      rm.setToast(t(key, { name = car and car.name or ("P" .. n.slot), votes = n.count }), colors.kerb, 4)
    else
      local car = carInSeat(race, n.slot)
      if car and not car.finished then
        rm.setToast(t(n.kind == "peerAway" and "race.peerAway" or "race.peerBack", { name = car.name }), colors.marshal, 3)
      end
    end
  end
  -- Why the others vanished, which isn't that they all left.
  if network.lost and not session.lostShown then
    session.lostShown = true
    rm.setToast(t.upper(network.lost), colors.kerb, 5)
  end

  local player = race.player
  if race.flagFell and not session.flagShown then
    session.flagShown = true
    if not player.finished then
      rm.setToast(t("race.flagOut", { n = race.FINISH_GRACE }), colors.marshal, 4)
    end
  end
end

-- What one driver hears and feels. Alone, the two nearest engines join in;
-- two at a screen each hear their own car, panned to their own half.
local function updateFeel(view, i, dt)
  local race = session.race
  local car = view.car
  local rival, nearest, second, nextDistance
  if not session.split then
    for _, other in ipairs(race.cars) do
      if other ~= car and not other.wreck and not other.remoteWreck then
        local d = math.sqrt((other.curX - car.curX) ^ 2 + (other.curY - car.curY) ^ 2)
        audio.rivalEffects(car, other, d)
        if not nearest or d < nearest then
          second, nextDistance = rival, nearest
          rival, nearest = other, d
        elseif not nextDistance or d < nextDistance then
          second, nextDistance = other, d
        end
      end
    end
  end
  audio.update(dt, car, rival, nearest or 0, i, second, nextDistance or 0)
  if not view.finishClock and not session.paused then rumble.update(dt, car, i) end
  -- Space out rev blips so a hard stop does not stack every downshift.
  local gear, lastGear = car.model.gear, view.lastGear or 1
  view.blipWait = math.max(0, (view.blipWait or 0) - dt)
  if gear ~= lastGear then
    view.lastGear = gear
    if gear > lastGear then
      audio.shift(car.spec, car.model.rpm)
      rumble.shift(i)
    elseif car.model.throttle < 0.5 and view.blipWait == 0 and car.model.rpm > car.spec.redline * 0.3
      and not car.wreck then
      audio.blip(car.spec, car.model.rpm, i)
      view.blipWait = BLIP_GAP
    end
  end
  -- The bang that lights the top-gear fire: the car's own, a little deeper.
  if car.fx and car.fx.bang then
    car.fx.bang = false
    audio.backfire(car.spec, "bang", 1, 0.85)
  end
end

function rm.update(dt)
  -- An online race can't stop for one player: the menu opens over it instead.
  if not session or (session.paused and not session.opts.online) then return end
  local race = session.race
  if session.paused then
    race.player.horn = false
  elseif not session.demo and not session.stepper then
    for _, view in ipairs(session.views) do handleControls(view) end
  end

  -- A frame this long is a freeze the player saw; the log notes it, as the
  -- clamp below drops the lost time and the steps alone don't show it.
  if dt > 0.1 then raceLog.event("hitch", nil, { ms = math.floor(dt * 1000 + 0.5) }) end
  session.accumulator = math.min(session.accumulator + dt, DT * config.MAX_STEPS_PER_FRAME)
  while session.accumulator >= DT do
    local lightsBefore = race:startLights()
    if session.stepper then
      -- A replay (tests/replay.lua) puts the cars where they were instead.
      session.stepper(DT)
    else
      race:step(DT)
      processImpacts()
      recordGhost()
      raceLog.step()
    end
    session.accumulator = session.accumulator - DT
    if not session.demo then
      local lightsAfter = race:startLights()
      if lightsAfter > lightsBefore then audio.play("beep", 0.6) end
      if race.justStarted then
        race.justStarted = false
        audio.play("go", 0.7)
        -- A fire code entered in the menus goes off with the lights.
        for effect, go in pairs(ONCE) do
          if cheats.take(effect) then go() end
        end
        for _, view in ipairs(session.views) do
          local launch = view.car.model.launch
          if launch >= 0.85 then
            rm.setToast(t("race.perfectStart"), colors.sectorGreen, 1.6, nil, view)
          elseif launch >= 0.25 then
            rm.setToast(t("race.goodStart"), colors.marshal, 1.6, nil, view)
          end
        end
      end
    end
    if not session then return end
  end
  session.alpha = session.accumulator / DT

  if session.intro then
    -- A soft whoosh as the camera swings to the driver.
    if session.intro:update(dt) and not session.demo then audio.whoosh(0.3, 0.8, 0) end
    if session.intro:done() then endIntro() end
  end

  if session.opts.online then updateOnline(dt) end

  updateFinish(dt)
  for i, view in ipairs(session.views) do
    updateDrift(view)
    updatePaceNote(view)
    updateCamera(view, dt, i)
    view.streaks = view.streaks or {}
    speedLines.update(view.streaks, view.car, dt, view.car.model.boostState == "active")
    updateWhoosh(view)
  end
  for _, car in ipairs(race.cars) do car_view.updateFx(car, dt, session.alpha) end
  -- The burst code's explosion jolts its own driver's view, and each shot nudges it.
  for i, view in ipairs(session.views) do
    local fired = car_view.fired(view.car)
    if fired then
      view.cam.trauma = math.max(view.cam.trauma, fired == "boom" and 0.9 or 0.35)
      if fired == "boom" then rumble.crash(0.7, i) else rumble.kerb(0.5, i) end
    end
  end
  vfx.update(dt)
  wreckage.update(dt)

  local song = radio.update()
  if song then rm.setToast(t("race.onAir", { song = song }), colors.marshal, 3) end
  for _, view in ipairs(session.views) do
    if view.toast then view.toast.time = view.toast.time - dt end
  end

  if not session.demo then
    -- The codes are typed on the keyboard, which is P1's, so with two at the
    -- screen they go on P1's car alone.
    -- A replay's cars have them from the log.
    if not session.opts.replay then
      local car = session.views[1].car
      car.neon, car.hornTune = settings.neon, settings.tuneHorn
    end
    for _, car in ipairs(race.cars) do
      if raceLog.own() then logLook(car) end
      audio.hornStep(car, dt)
      laugh.step(car, dt)
    end
    if rm.resultsAge() then
      audio.fadeOut(dt)
    else
      for i, view in ipairs(session.views) do updateFeel(view, i, dt) end
    end
  end
end

-- Drawing ---------------------------------------------------------------------

local function withCamera(sw, sh, fn, cam)
  cam = cam or session.views[1].cam
  love.graphics.push()
  love.graphics.translate(sw / 2 + cam.shakeX, sh / 2 + cam.shakeY)
  love.graphics.scale(cam.zoom)
  love.graphics.rotate(cam.rot)
  love.graphics.translate(-cam.x, -cam.y)
  fn()
  love.graphics.pop()
end

local function drawGhost(env)
  local frames = session.ghost
  local race = session.race
  if not frames or #frames < 6 or race.phase ~= "racing" then return end
  local t = (race.time - race.player.lapStart) * (session.ghostRate or settings.GHOST_HZ)
  local i = math.floor(t)
  local n = #frames / 3
  if i >= n - 1 then return end
  local f = t - i
  local a = i * 3
  local x = frames[a + 1] + (frames[a + 4] - frames[a + 1]) * f
  local y = frames[a + 2] + (frames[a + 5] - frames[a + 2]) * f
  local angle = frames[a + 3] + ((frames[a + 6] - frames[a + 3] + math.pi) % (math.pi * 2) - math.pi) * f
  car_view.draw(session.ghostCar or race.player, x, y, angle, 0.35)
end

-- The gantry's lights: how many are lit, and how long since they went out.
local function lightsState()
  return session.race:startLights()
end

-- How far from the middle of a view, in world px, anything can be and still
-- show: half its diagonal, plus the shake, at the camera's zoom.
local function viewReach(cam, sw, sh)
  return (math.sqrt(sw * sw + sh * sh) / 2 + math.abs(cam.shakeX) + math.abs(cam.shakeY)) / cam.zoom
end

-- Cars too far from the camera to show aren't drawn. A car reaches this far
-- from its middle, slipstream air and all; its beams far more.
local BODY_REACH = 20 * M
local BEAM_REACH = 125 * M

local HAZE_PX = 2.2 -- heat shimmer, in pixels at a 360-unit-high frame

local function inView(car, cam, reach)
  local dx, dy = car.drawX - cam.x, car.drawY - cam.y
  return dx * dx + dy * dy < reach * reach
end

-- Dev benches may set rm.drawOnRoad(race, cam) to paint on the road, in world
-- px, under the cars.
local function drawWorld(sw, sh, cam)
  local race, env, scene = session.race, session.env, session.scene
  local reach = viewReach(cam, sw, sh) + BODY_REACH
  withCamera(sw, sh, function()
    scene:drawGround()
    skids.draw()
    if race.cones then scene:drawCones(race.cones) end
    if rm.drawOnRoad then rm.drawOnRoad(race, cam) end
    drawGhost(env)
    for _, car in ipairs(race.cars) do
      if inView(car, cam, reach) then car_view.drawShadow(car, car.drawX, car.drawY, car.drawA, env) end
    end
    wreckage.drawShadows(env)
    wreckage.draw(false)
    vfx.drawUnder()
    for _, car in ipairs(race.cars) do
      if inView(car, cam, reach) then car_view.draw(car, car.drawX, car.drawY, car.drawA, nil, env) end
    end
    wreckage.draw(true)
    vfx.draw()
    vfx.drawEmissive()
    love.graphics.setBlendMode("add")
    for _, car in ipairs(race.cars) do
      if inView(car, cam, reach) then car_view.drawLamps(car, car.drawX, car.drawY, car.drawA) end
    end
    love.graphics.setBlendMode("alpha")
    local on, out = lightsState()
    scene:drawOverhead(on, out)
  end, cam)
end

-- One view's picture, drawn at x, y on the screen: the whole window for one
-- driver, or each driver's half.
local function drawView(view, x, y, sw, sh)
  local race, env, scene = session.race, session.env, session.scene
  local car, cam = view.car, view.cam
  if session.intro then cam = session.intro:camera(cam, car, baseZoom(love.graphics.getDimensions())) end
  local reach = viewReach(cam, sw, sh)
  local boosting = car.model.boostState == "active"

  post.begin(sw, sh)
  drawWorld(sw, sh, cam)
  if view.streaks then withCamera(sw, sh, function() speedLines.draw(view.streaks) end, cam) end

  if env.lights then
    post.drawLights(env.ambient, function()
      withCamera(sw, sh, function()
        scene:drawLights()
        for _, car in ipairs(race.cars) do
          if inView(car, cam, reach + BEAM_REACH) then
            car_view.drawBeams(car, car.drawX, car.drawY, car.drawA, env.beams, race.cars)
          end
        end
      end, cam)
    end)
  end

  post.drawGlow(function()
    withCamera(sw, sh, function()
      vfx.drawEmissive()
      love.graphics.setBlendMode("add")
      for _, car in ipairs(race.cars) do
        if inView(car, cam, reach + BODY_REACH) then car_view.drawLamps(car, car.drawX, car.drawY, car.drawA) end
      end
      local on, out = lightsState()
      scene:drawGlow(on, out)
    end, cam)
  end)

  post.drawHaze(function()
    withCamera(sw, sh, function() vfx.drawHaze() end, cam)
  end)

  post.present({
    haze = HAZE_PX,
    hazeTime = race.time,
    x = x,
    y = y,
    lights = env.lights,
    grade = env.grade,
    saturation = env.saturation,
    glow = env.glow,
    vignette = env.vignette,
    punch = boosting and 0.25 or 0,
    speedBlur = settings.quality == "low" and 0
      or speedCues.sideBlur(car:getSpeed()) + (boosting and 0.014 or 0),
  })
end

function rm.drawScene(sw, sh)
  -- Each car's pose for this frame, between the last two physics steps.
  for _, car in ipairs(session.race.cars) do
    car.drawX, car.drawY, car.drawA = car:interpolated(session.alpha)
  end
  if settings.quality ~= "low" then carLight.update(session.race.cars, session.scene) end
  for i, view in ipairs(session.views) do
    local x, y, w, h = viewRect(i, sw, sh)
    drawView(view, x, y, w, h)
  end
end

-- Where each driver's car is in this view, in its own pixels, for the YOU, P1 and
-- P2 chips. The same transform withCamera applies, done by hand.
local CAR_REACH = 2.6 * M  -- from a car's middle to past its nose or tail

local function markDrivers(view, sw, sh)
  local cam = view.cam
  local c, sn = math.cos(cam.rot), math.sin(cam.rot)
  view.marks = view.marks or {}
  for i, other in ipairs(session.views) do
    local dx, dy = other.car.drawX - cam.x, other.car.drawY - cam.y
    view.marks[i] = {
      car = other.car,
      x = sw / 2 + cam.shakeX + (dx * c - dy * sn) * cam.zoom,
      y = sh / 2 + cam.shakeY + (dx * sn + dy * c) * cam.zoom,
      reach = CAR_REACH * cam.zoom,
    }
  end
end

function rm.draw(sw, sh)
  if not session then return end
  rm.drawScene(sw, sh)
  if session.demo then return end
  if session.intro then
    session.intro:draw(sw, sh, touch.shown())
    return
  end
  if not session.split then
    -- With nobody else on the road there's no telling the cars apart to do. Drawn
    -- on the whole window, as the scene is, and not in the safe area.
    local view = session.views[1]
    view.marks = nil
    if #session.race.cars > 1 and not view.finishClock then
      markDrivers(view, sw, sh)
      hud.drawMarks(view, ui.scale(sw, sh))
    end
    -- Inside the safe area, so a camera notch doesn't cover the HUD or a button.
    ui.inSafeArea(sw, sh, function(w, h) hud.draw(w, h, session.race, session, session.views[1]) end)
    return
  end
  for i, view in ipairs(session.views) do
    local x, y, w, h = viewRect(i, sw, sh)
    markDrivers(view, w, h)
    love.graphics.push()
    love.graphics.translate(x, y)
    love.graphics.setScissor(x, y, w, h)
    hud.drawView(w, h, session.race, session, view, sw, sh)
    love.graphics.setScissor()
    love.graphics.pop()
  end
  hud.drawShared(sw, sh, session.race, session)
end

return rm
