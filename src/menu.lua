-- Menus sit on a pit board down the left of the screen, with a live race
-- running behind it. Every screen is just a list of rows.
local ui = require("src.ui")
local state = require("src.state")
local colors = require("src.colors")
local config = require("src.config")
local settings = require("src.settings")
local garage = require("src.entities.garage")
local catalog = require("src.tracks.catalog")
local mapCatalog = require("src.maps.catalog")
local trackStore = require("src.sim.track_store")
local rm = require("src.race_manager")
local minimap = require("src.minimap")
local sprites = require("src.render.car_sprites")
local hud = require("src.hud")
local audio = require("src.audio")
local radio = require("src.radio")
local music = require("src.music")
local network = require("src.network_manager")
local account = require("src.account")
local dynamics = require("src.sim.dynamics")
local carStats = require("src.sim.car_stats")
local cheats = require("src.cheats")
local input = require("src.input")
local web = require("src.web")
local net = require("src.net_http")
local online = require("src.tracks.online")
local laps = require("src.laps")
local rankings = require("src.rankings")

local menu = { screen = "main" }

local PAINTS = {
  { name = "FACTORY" },
  { name = "RACE RED", color = { 0.78, 0.07, 0.09 } },
  { name = "SIGNAL YELLOW", color = { 0.95, 0.72, 0.08 } },
  { name = "ICE WHITE", color = { 0.92, 0.93, 0.95 } },
  { name = "GUNMETAL", color = { 0.2, 0.22, 0.25 } },
  { name = "ROYAL BLUE", color = { 0.07, 0.2, 0.62 } },
  { name = "BRITISH GREEN", color = { 0.04, 0.26, 0.15 } },
  { name = "SUNSET ORANGE", color = { 0.93, 0.36, 0.05 } },
  { name = "VIOLET", color = { 0.35, 0.1, 0.55 } },
}

local MODES = {
  race = "RACE", trial = "TIME TRIAL - NO OPPONENTS", freestyle = "FREESTYLE",
}
local TIMES = { "day", "dusk", "night", "midnight" }
local TIME_NAMES = { day = "DAY", dusk = "DUSK", night = "NIGHT", midnight = "MIDNIGHT" }
local DIFFICULTIES = { "rookie", "pro", "ace" }
local DIFFICULTY_NAMES = { rookie = "ROOKIE", pro = "PRO", ace = "ACE" }
local ASSISTS = { "easy", "arcade", "sport", "sim" }
-- EASY is only for racing the computer: online it drives ARCADE.
local ONLINE_ASSISTS = { "arcade", "sport", "sim" }
local ASSIST_NAMES = { easy = "EASY", arcade = "ARCADE", sport = "SPORT", sim = "SIM" }
local RULES = { "open", "clean" }
local RULE_NAMES = { open = "OPEN", clean = "CLEAN" }
local RULE_HINTS = {
  open = "Every lap counts, however you get round. Only CLEAN laps go on the lap board.",
  clean = "Off the road, a cut, a reset or a wreck voids the lap.",
}
local ASSIST_HINTS = {
  easy = "ARCADE with 50% more grip on every car. Online it drives ARCADE.",
  arcade = "Big grip and easy drifts. Hold the handbrake to slide.",
  sport = "Realistic grip, with driver aids as a safety net.",
  sim = "No aids. The car does exactly what you ask.",
}
local QUALITY = { "high", "low" }
local VOLUMES = { 0, 0.2, 0.4, 0.6, 0.8, 1 }
local VOLUME_NAMES = { [0] = "OFF", [0.2] = "20%", [0.4] = "40%", [0.6] = "60%", [0.8] = "80%", [1] = "100%" }
local MUSIC_HINT = "Drop MP3, OGG, " .. (require("src.opus").available and "OPUS, " or "")
  .. "FLAC, WAV here, or press to open the folder."

-- What a player should know before going online. ARCHITECTURE.md explains why.
menu.ONLINE_NOTES = {
  "Online is new, so expect rough edges.",
  "Lose the connection, or leave the game for a moment, and it gets you back in. Away for over 30 seconds, there's no way back in.",
  "Ranked catches impossible driving, not every cheat. Race people you trust.",
  "A slow connection makes cars look late, and contact can look wrong.",
  "Everyone drives with their own handling. ARCADE grips the most.",
  "Everyone in a room needs the same version of the game.",
  "The server sees your IP address. Other drivers don't. See PRIVACY & TERMS.",
}

-- Weak, so a saved track that's been changed lets go of its old build. The
-- race drives the same Track, which nothing changes once it's built.
local trackCache = setmetatable({}, { __mode = "k" })
local function cachedTrack(entry)
  local key = entry.def
  if not trackCache[key] then
    local track = trackStore.entry(entry)
    local line = {}
    for i = 1, track.count, 3 do
      line[#line + 1] = track.samples[i].x
      line[#line + 1] = track.samples[i].y
    end
    line[#line + 1] = track.samples[1].x
    line[#line + 1] = track.samples[1].y
    trackCache[key] = { track = track, line = line }
  end
  return trackCache[key]
end
menu.cachedTrack = cachedTrack

local function cycle(list, current, direction)
  local index = 1
  for i, v in ipairs(list) do
    if v == current then index = i end
  end
  return list[(index - 1 + direction) % #list + 1]
end

local function save()
  settings.save()
end

local function currentEntry()
  return catalog.find(settings.track) or catalog.builtin()[1]
end

-- Freestyle keeps its own track, so a drive round a circuit doesn't change the
-- race's. The lot is nil, and so is a track that's gone.
local LOT = "lot"
local MAP_PREFIX = "map:"
local function freestyleMap()
  local name = settings.freestyleTrack:match("^map:(.+)$")
  return name and mapCatalog.find(name) or nil
end
menu.freestyleMap = freestyleMap

local function freestyleEntry()
  if settings.freestyleTrack == LOT or freestyleMap() then return nil end
  return catalog.find(settings.freestyleTrack)
end

local function currentCar()
  return garage[math.max(1, math.min(#garage, settings.car))]
end

local function currentColor(spec, hue)
  local paint = PAINTS[math.max(1, math.min(#PAINTS, hue or settings.hue))]
  return paint.color or spec.color
end

-- Each driver's own settings when two share the screen. P1's gearbox is the same
-- setting as CONTROLS > GEARBOX.
local DRIVER_KEYS = {
  { car = "car", hue = "hue", assists = "assists", gearbox = "gearbox" },
  { car = "car2", hue = "hue2", assists = "assists2", gearbox = "gearbox2" },
}

-- Whose car the setup and pause rows set when two share the screen: one driver
-- at a time, picked on the DRIVER row.
menu.driver = 1

local function driverKeys(two)
  return DRIVER_KEYS[two and menu.driver or 1]
end

-- Driver i's car and its paint.
local function driverCar(i)
  local keys = DRIVER_KEYS[i]
  local spec = garage[math.max(1, math.min(#garage, settings[keys.car]))]
  return spec, currentColor(spec, settings[keys.hue])
end

-- Two at one screen: a desktop with a pad for the second, in a race or freestyle.
-- Time trial is one driver's, against their own ghost.
function menu.canSplit(mode)
  mode = mode or settings.mode
  if ui.mobile or mode == "trial" then return false end
  return #input.gamepads() >= 1
end

local function splitting(mode)
  return settings.players == 2 and menu.canSplit(mode)
end

-- Who drives with what, as the PLAYERS row says it.
local function splitHint()
  local pads = input.gamepads()
  if #pads == 0 then return "Plug in a pad for the second driver." end
  local first = #pads >= 2 and "KEYBOARD OR " .. pads[1]:getName():upper() or "KEYBOARD"
  return "P1: " .. first .. ".  P2: " .. pads[#pads >= 2 and 2 or 1]:getName():upper() .. "."
end

-- A row on the keys or pad screen waiting for a press, and a short message said
-- in place of that screen's title. See "Setting keys and pad buttons" below.
local capture = nil  -- { kind = "key" or "pad", action =, age = }
local note = nil     -- { text =, age = }

function menu.go(screen)
  -- The setup screen always opens on P1.
  if screen == "setup" then menu.driver = 1 end
  menu.screen = screen
  ui.focus[screen] = ui.focus[screen] or 1
  ui.cancelPress()
  ui.cancelEditing()
  capture, note = nil, nil
end

function menu.enter()
  state.screen = "menu"
  menu.go("main")
  if not rm.isRunning() or not rm.race() or not menu.demoRunning then
    local list = catalog.builtin()
    local entry = list[love.math.random(1, #list)]
    menu.demoRunning = true
    rm.start({
      demo = true, mode = "race", entry = entry, track = cachedTrack(entry).track, laps = 999, opponents = 3,
      spec = garage[love.math.random(1, #garage)], time = "dusk", assist = "full",
      difficulty = "pro", startDelay = 0.1, seed = love.math.random(1, 100000),
    })
  end
end

-- QUICK RACE's own track and car, picked at random when the game opens and again
-- after every finished race. The race's laps, grid and time are the setup's.
-- RACE keeps what you picked there.
local quick

function menu.rollQuick()
  local tracks, last = catalog.all(), quick
  local entry, spec
  for _ = 1, 4 do
    entry = tracks[love.math.random(#tracks)]
    spec = garage[love.math.random(#garage)]
    -- Not the same race twice in a row, where there's another to have.
    if not last or #tracks < 2 or entry.name ~= last.track then break end
  end
  quick = { track = entry.name, car = spec.id }
end

function menu.quickPick()
  if not quick then menu.rollQuick() end
  local entry = catalog.find(quick.track)
  -- A saved track deleted since, or one that won't build, gives way to another.
  if not entry or not pcall(cachedTrack, entry) then
    menu.rollQuick()
    entry = catalog.find(quick.track) or catalog.builtin()[1]
  end
  return entry, garage.byId(quick.car) or currentCar()
end

function menu.startRace(extra)
  extra = extra or {}
  local spec = extra.spec or currentCar()
  menu.demoRunning = false
  local mode = extra.online and "race" or settings.mode
  local entry, cityMap
  if mode == "freestyle" then
    entry = freestyleEntry()
    local m = not entry and not extra.online and freestyleMap()
    cityMap = m and mapCatalog.build(m) or nil
  else
    entry = extra.entry or currentEntry()
  end
  local player2, playerName
  if not extra.online and not extra.fromEditor and splitting(mode) then
    local spec2, color2 = driverCar(2)
    player2 = { spec = spec2, color = color2, name = "P2",
      assist = settings.assists2, manualGearbox = settings.gearbox2 == "manual" }
    playerName = "P1"
  end
  rm.start({
    player2 = player2,
    playerName = playerName,
    mode = mode,
    entry = entry,
    track = entry and cachedTrack(entry).track,
    map = cityMap,
    spec = spec,
    color = extra.spec and spec.color or currentColor(spec),
    laps = extra.laps or (mode == "race" and settings.laps or 9999),
    opponents = mode == "race" and settings.opponents or 0,
    difficulty = settings.difficulty,
    time = extra.time or settings.time,
    fromEditor = extra.fromEditor,
    online = extra.online,
    rules = mode == "trial" and settings.trialRules or nil,
    ghost = mode == "trial" and not extra.fromEditor and menu.chosenGhost(entry) or nil,
  })
  state.screen = "race"
end

-- Screens ------------------------------------------------------------------

-- What QUICK RACE starts.
local function quickHint()
  local entry, spec = menu.quickPick()
  local laps = settings.laps == 1 and "1 LAP" or settings.laps .. " LAPS"
  return (entry and entry.title or "") .. "  " .. spec.name .. "  " .. laps
end

local function mainRows()
  local rows = {
    { label = "QUICK RACE", activate = function()
        settings.mode = "race"
        local entry, spec = menu.quickPick()
        menu.startRace({ entry = entry, spec = spec })
      end },
    { label = "RACE", activate = function() settings.mode = "race" menu.go("setup") end },
    { label = "TIME TRIAL", activate = function() settings.mode = "trial" menu.go("setup") end },
    { label = "FREESTYLE", activate = function()
        settings.mode = "freestyle"
        radio.scan()
        menu.go("setup")
      end },
  }
  -- The browser has no sockets.
  if not web.on then
    rows[#rows + 1] = { label = "ONLINE", activate = function() settings.mode = "race" menu.go("online") end }
  end
  -- Tracks people made, from spppd.xyz/tracks. The browser build can't fetch
  -- them, so it opens the page instead.
  rows[#rows + 1] = { label = "TRACKS ONLINE", activate = function() menu.openTracks() end }
  -- The editor needs a keyboard and a right click.
  if not ui.mobile then
    rows[#rows + 1] = { label = "TRACK EDITOR", activate = function() menu.openEditor() end }
  end
  rows[#rows + 1] = { label = "SETTINGS", activate = function() menu.go("settings") end }
  rows[#rows + 1] = { label = "CONTROLS", activate = function() menu.go("controls") end }
  rows[#rows + 1] = { label = "CHANGELOG", activate = function()
      menu.changelogScroll = 0
      menu.go("changelog")
    end }
  rows[#rows + 1] = { label = "CREDITS", activate = function() menu.go("credits") end }
  -- Quitting a browser tab's game would leave a frozen page.
  if not web.on then rows[#rows + 1] = { label = "QUIT", activate = function() love.event.quit() end } end
  return rows
end

local function stepper(label, get, set, list, names)
  local function shift(d)
    set(cycle(list, get(), d))
    save()
  end
  return {
    label = label,
    value = function() return names and names[get()] or tostring(get()) end,
    left = function() shift(-1) end,
    right = function() shift(1) end,
    activate = function() shift(1) end,
  }
end

local function numberStepper(label, key, low, high)
  local function shift(d)
    settings[key] = math.max(low, math.min(high, settings[key] + d))
    save()
  end
  return {
    label = label,
    value = function() return tostring(settings[key]) end,
    left = function() shift(-1) end,
    right = function() shift(1) end,
  }
end

local function toggle(label, key)
  local function flip()
    settings[key] = not settings[key]
    save()
  end
  return { label = label, value = function() return settings[key] and "ON" or "OFF" end,
    left = flip, right = flip, activate = flip }
end

local function trackRow()
  local names, titles = {}, {}
  for i, e in ipairs(catalog.all()) do
    names[i] = e.name
    titles[e.name] = e.title
  end
  return stepper("TRACK", function() return settings.track end,
    function(v) settings.track = v end, names, titles)
end

local function freestyleTrackRow()
  local names, titles = { LOT }, { [LOT] = "THE LOT" }
  -- City maps, to roam, then every circuit.
  for _, e in ipairs(mapCatalog.all()) do
    names[#names + 1] = MAP_PREFIX .. e.name
    titles[MAP_PREFIX .. e.name] = e.title
  end
  for _, e in ipairs(catalog.all()) do
    names[#names + 1] = e.name
    titles[e.name] = e.title
  end
  return stepper("TRACK", function()
      return (freestyleEntry() or freestyleMap()) and settings.freestyleTrack or LOT
    end,
    function(v) settings.freestyleTrack = v end, names, titles)
end

-- key is the setting it changes: car, or car2 for the second driver. apply, if
-- given, runs once it has: the pause menu's way of changing the car on the road.
local function carRow(label, key, apply)
  key = key or "car"
  local ids, names = {}, {}
  for i, spec in ipairs(garage) do
    ids[i] = i
    names[i] = spec.name
  end
  return stepper(label or "CAR", function() return settings[key] end, function(v)
    settings[key] = v
    if apply then apply() end
  end, ids, names)
end

local function paintRow(label, key, apply)
  key = key or "hue"
  local ids, names = {}, {}
  for i, p in ipairs(PAINTS) do
    ids[i] = i
    names[i] = p.name
  end
  return stepper(label or "PAINT", function() return settings[key] end, function(v)
    settings[key] = v
    if apply then apply() end
  end, ids, names)
end

local function lapsRow()
  return numberStepper("LAPS", "laps", config.LAPS_MIN, config.LAPS_MAX)
end

local function timeRow()
  return stepper("TIME", function() return settings.time end,
    function(v) settings.time = v end, TIMES, TIME_NAMES)
end

local function handlingRow(label, key)
  return stepper(label, function() return settings[key] end,
    function(v) settings[key] = v end, ASSISTS, ASSIST_NAMES)
end

-- The handling a driver races with online, where there is no EASY.
local function onlineHandling()
  return settings.assists == "easy" and "arcade" or settings.assists
end

local function onlineHandlingRow()
  return stepper("HANDLING", onlineHandling, function(v) settings.assists = v end, ONLINE_ASSISTS, ASSIST_NAMES)
end

-- Picks whose car the rows under it set.
local function driverRow()
  return stepper("DRIVER", function() return menu.driver end,
    function(v) menu.driver = v end, { 1, 2 }, { "P1", "P2" })
end

local function setupRows()
  local rows = {}
  local mode = settings.mode
  rows[#rows + 1] = mode == "freestyle" and freestyleTrackRow() or trackRow()
  if menu.canSplit(mode) then
    rows[#rows + 1] = stepper("PLAYERS", function() return settings.players end,
      function(v) settings.players = v end, { 1, 2 })
  end
  local two = splitting(mode)
  if two then
    -- One driver's car, paint, handling and gearbox at a time.
    local keys = driverKeys(true)
    rows[#rows + 1] = driverRow()
    rows[#rows + 1] = carRow("CAR", keys.car)
    rows[#rows + 1] = paintRow("PAINT", keys.hue)
    rows[#rows + 1] = handlingRow("HANDLING", keys.assists)
    rows[#rows + 1] = stepper("GEARBOX", function() return settings[keys.gearbox] end,
      function(v) settings[keys.gearbox] = v end, { "auto", "manual" }, { auto = "AUTO", manual = "MANUAL" })
  else
    rows[#rows + 1] = carRow()
    rows[#rows + 1] = paintRow()
  end
  -- Open counts every lap; clean voids one that goes off, cuts, resets or wrecks.
  if mode == "trial" then
    rows[#rows + 1] = stepper("RULES", function() return settings.trialRules end,
      function(v) settings.trialRules = v end, RULES, RULE_NAMES)
    local entry = currentEntry()
    if entry.builtin then
      rows[#rows + 1] = { label = "LAP BOARD", value = function()
          local ghost = menu.chosenGhost(entry)
          return ghost and ("GHOST " .. ghost.name) or "VIEW"
        end, activate = function() menu.openBoard(entry) end }
    end
  end

  if mode == "race" then
    rows[#rows + 1] = lapsRow()
    rows[#rows + 1] = numberStepper("OPPONENTS", "opponents", 0, config.OPPONENTS_MAX)
    rows[#rows + 1] = stepper("DIFFICULTY", function() return settings.difficulty end,
      function(v) settings.difficulty = v end, DIFFICULTIES, DIFFICULTY_NAMES)
  end
  rows[#rows + 1] = timeRow()
  if not two then rows[#rows + 1] = handlingRow("HANDLING", "assists") end
  -- A phone's save folder is out of reach, so there's no way to fill it there.
  if mode == "freestyle" and not ui.mobile and not web.on then
    rows[#rows + 1] = stepper("RADIO", function() return settings.radioVolume end,
      function(v) settings.radioVolume = v end, VOLUMES, VOLUME_NAMES)
    rows[#rows + 1] = { label = "MUSIC FOLDER", value = function()
        local count = #radio.tracks
        return count == 1 and "1 SONG" or count .. " SONGS"
      end, activate = function() radio.openFolder() end }
  end
  local start = { label = "START", activate = function() menu.startRace() end }
  local back = { label = "BACK", activate = function() menu.go("main") end }
  if ui.mobile then
    -- A phone's list pages, so START stays in the bottom slot of every page.
    rows[#rows + 1], rows[#rows + 2] = back, start
    rows.pinLast = true
  else
    rows[#rows + 1], rows[#rows + 2] = start, back
  end
  return rows
end

-- Where a phone enters cheat codes. The answer shows in the row for a moment.
local CODE_ANSWER_TIME = 2
local codeAnswer

local function codeRow()
  return { label = "CODE", value = function()
      if ui.editing and ui.editing.field == "code" then return ui.editing.value .. "_" end
      if codeAnswer and love.timer.getTime() < codeAnswer.untilTime then return codeAnswer.text end
      return "ENTER"
    end, activate = function()
      ui.startEditing("", function(word)
        local effect = cheats.enter(word)
        local text = effect and cheats.apply(effect) or "NO SUCH CODE"
        codeAnswer = { text = text, untilTime = love.timer.getTime() + CODE_ANSWER_TIME }
        if effect then audio.play("select", 0.5) end
      end, "^%a$", 8)
      ui.editing.field = "code"
    end }
end

-- The server for online races and TRACKS ONLINE, on both screens.
local function serverRow()
  return { label = "SERVER", value = function()
      return ui.editing and ui.editing.field == "server" and ui.editing.value .. "_" or settings.server
    end, activate = function()
      ui.startEditing(settings.server, function(v) settings.server = v save() end, "^[%w%.:%-]$", 40)
      ui.editing.field = "server"
    end }
end

local function settingsRows()
  local rows = {
    stepper("VOLUME", function() return settings.volume end, function(v)
      settings.volume = v
      audio.setVolume(v)
    end, VOLUMES, VOLUME_NAMES),
    toggle("MUSIC", "music"),
    stepper("SONG", function() return music.take() end, function(v)
      settings.musicTake = v
      music.setTake(v)
    end, music.ORDER, { a = music.TAKES.a.name, b = music.TAKES.b.name, c = music.TAKES.c.name }),
    stepper("CAMERA", function() return settings.camera end, function(v) settings.camera = v end,
      { "chase", "fixed" }, { chase = "CHASE", fixed = "FIXED" }),
    stepper("ZOOM", function() return settings.zoom end, function(v) settings.zoom = v end,
      { "near", "mid", "far" }, { near = "NEAR", mid = "MID", far = "FAR" }),
    stepper("UNITS", function() return settings.units end, function(v) settings.units = v end,
      { "kmh", "mph" }, { kmh = "KM/H", mph = "MPH" }),
    stepper("EFFECTS", function() return settings.quality end, function(v)
      settings.quality = v
      require("src.render.post").quality = v
    end, QUALITY, { high = "HIGH", low = "LOW" }),
    toggle("PACE NOTES", "paceNotes"),
    toggle("MINIMAP", "minimap"),
    toggle("SHOW FPS", "showFps"),
  }
  -- A phone always fills the screen, and a browser has its own (F11).
  if not ui.mobile and not web.on then
    local flip = function()
      settings.fullscreen = not settings.fullscreen
      love.window.setFullscreen(settings.fullscreen, "desktop")
      save()
    end
    rows[#rows + 1] = { label = "FULLSCREEN", value = function() return settings.fullscreen and "ON" or "OFF" end,
      left = flip, right = flip, activate = flip }
  end
  rows[#rows + 1] = serverRow()
  rows[#rows + 1] = codeRow()
  rows[#rows + 1] = { label = "BACK", activate = function() menu.go("main") end }
  return rows
end

-- How the car is driven, by every kind of hand. AUTO shows the touch controls
-- after a touch, and hides them for a key or a pad.
local TOUCH_SIZES = { "small", "medium", "large" }
local TOUCH_SIZE_NAMES = { small = "SMALL", medium = "MEDIUM", large = "LARGE" }
local OPACITIES = { 0.25, 0.5, 0.75, 1 }
local OPACITY_NAMES = { [0.25] = "25%", [0.5] = "50%", [0.75] = "75%", [1] = "100%" }

local function controlsRows()
  local rows = {
    stepper("TOUCH CONTROLS", function() return settings.touch end,
      function(v) settings.touch = v end, { "auto", "on", "off" }, { auto = "AUTO", on = "ON", off = "OFF" }),
    stepper("TOUCH STEERING", function() return settings.touchSteer end,
      function(v) settings.touchSteer = v end, { "stick", "buttons" }, { stick = "STICK", buttons = "BUTTONS" }),
    stepper("STEERING FEEL", function() return settings.touchFeel end,
      function(v) settings.touchFeel = v end, { "low", "medium", "high" }, { low = "LOW", medium = "MEDIUM", high = "HIGH" }),
    toggle("AUTO GAS", "autoGas"),
    stepper("GEARBOX", function() return settings.gearbox end, function(v) settings.gearbox = v end,
      { "auto", "manual" }, { auto = "AUTO", manual = "MANUAL" }),
    stepper("TOUCH SIZE", function() return settings.touchSize end,
      function(v) settings.touchSize = v end, TOUCH_SIZES, TOUCH_SIZE_NAMES),
    stepper("TOUCH OPACITY", function() return settings.touchOpacity end,
      function(v) settings.touchOpacity = v end, OPACITIES, OPACITY_NAMES),
    toggle("VIBRATION", "vibration"),
  }
  if not ui.mobile then rows[#rows + 1] = { label = "KEYBOARD", activate = function() menu.go("keys") end } end
  rows[#rows + 1] = { label = "PAD", activate = function() menu.go("pad") end }
  if ui.mobile then rows[#rows + 1] = { label = "BUTTON LIST", activate = function() menu.go("buttons") end } end
  rows[#rows + 1] = { label = "BACK", activate = function() menu.go("main") end }
  return rows
end

-- Setting keys and pad buttons ----------------------------------------------------
-- Picking a row waits for the next key or button, which takes that action over.
-- Whatever had it before gets the row's old one, so nothing is left without.

local ACTION_LABELS = {
  throttle = "ACCELERATE", brake = "BRAKE, REVERSE", steerLeft = "STEER LEFT", steerRight = "STEER RIGHT",
  handbrake = "HANDBRAKE", boost = "BOOST", shiftUp = "SHIFT UP", shiftDown = "SHIFT DOWN",
  lowBeam = "LOW BEAMS", highBeam = "HIGH BEAMS", respawn = "RESET TO TRACK", camera = "CAMERA",
  radio = "NEXT SONG", horn = "HORN", pause = "PAUSE",
}
menu.ACTION_LABELS = ACTION_LABELS

local KEY_NAMES = {
  lshift = "L SHIFT", rshift = "R SHIFT", lctrl = "L CTRL", rctrl = "R CTRL", lalt = "L ALT", ralt = "R ALT",
  lgui = "L SUPER", rgui = "R SUPER", ["return"] = "ENTER", kpenter = "NUM ENTER", escape = "ESC",
  capslock = "CAPS LOCK", pageup = "PAGE UP", pagedown = "PAGE DOWN", backspace = "BACKSPACE",
  printscreen = "PRT SC", scrolllock = "SCR LK", numlock = "NUM LK", application = "MENU",
}

function menu.keyName(key)
  if KEY_NAMES[key] then return KEY_NAMES[key] end
  local pad = key:match("^kp(.+)$")
  if pad then return "NUM " .. pad:upper() end
  return key:upper()
end

-- PlayStation names first, then Xbox: a pad shows its own, or both without one.
local BUTTON_NAMES = {
  a = { "CROSS", "A" }, b = { "CIRCLE", "B" }, x = { "SQUARE", "X" }, y = { "TRIANGLE", "Y" },
  back = { "SHARE", "BACK" }, start = { "OPTIONS", "START" }, leftstick = { "L3", "LS" },
  rightstick = { "R3", "RS" }, leftshoulder = { "L1", "LB" }, rightshoulder = { "R1", "RB" },
  dpup = "D-PAD UP", dpdown = "D-PAD DOWN", dpleft = "D-PAD LEFT", dpright = "D-PAD RIGHT",
}
local TRIGGER_NAMES = { throttle = { "R2", "RT" }, brake = { "L2", "LT" } }

-- 1 for a PlayStation pad, 2 for any other, nil with none plugged in.
function menu.padFamily(pad)
  pad = pad or (input.padConnected() and input.gamepad) or input.gamepads()[1]
  if not pad then return nil end
  local name = pad:getName():lower()
  for _, word in ipairs({ "playstation", "dualshock", "dualsense", "ps3", "ps4", "ps5", "sony",
    "wireless controller" }) do
    if name:find(word, 1, true) then return 1 end
  end
  return 2
end

function menu.buttonName(button, family)
  local name = BUTTON_NAMES[button] or TRIGGER_NAMES[button]
  if type(name) == "string" then return name end
  if not name then return button:upper() end
  return family and name[family] or (name[1] .. "/" .. name[2])
end

local CAPTURE_TIME = 6  -- seconds a row waits for a press
local NOTE_TIME = 2.5
local textTaken = false

local function say(text)
  note = { text = text, age = 0 }
end

local function startCapture(kind, action)
  if kind == "pad" and #input.gamepads() == 0 then
    say("CONNECT A PAD FIRST")
    return
  end
  capture = { kind = kind, action = action, age = 0 }
  note = nil
end

menu.startCapture = startCapture

-- TRACKS ONLINE ----------------------------------------------------------------

local tracksFromEditor = false

-- From the editor, back goes back there, and a track you have opens in it.
function menu.openTracks(fromEditor)
  if not net.available() then
    love.system.openURL(config.TRACKS_URL)
    return
  end
  if fromEditor then menu.enter() end
  tracksFromEditor = fromEditor or false
  online.open()
  menu.go("tracks")
end

local function leaveTracks()
  if tracksFromEditor then menu.openEditor() else menu.go("main") end
end

local function useTrack(name)
  if tracksFromEditor then
    local entry = catalog.find(name)
    menu.openEditor()
    if entry then require("src.editor").openEntry(entry) end
    return
  end
  settings.track, settings.mode = name, "race"
  save()
  menu.go("setup")
end

local function tracksRows()
  local rows = {}
  if online.status == "ready" then
    for _, track in ipairs(online.tracks) do
      rows[#rows + 1] = {
        label = track.title,
        track = track,
        value = function() return online.have(track) and "GOT" or "GET" end,
        activate = function()
          local have = online.have(track)
          if have then
            useTrack(have.name)
          elseif online.take(track) then
            say("SAVED " .. track.title)
          else
            say("COULDN'T SAVE IT")
          end
        end,
      }
    end
    if #online.tracks == 0 then rows[#rows + 1] = { label = "NO TRACKS YET", disabled = true } end
    rows[#rows + 1] = { label = "REFRESH", activate = online.fetch }
  elseif online.status == "error" then
    rows[#rows + 1] = { label = "TRY AGAIN", activate = online.fetch }
  else
    rows[#rows + 1] = { label = "LOADING...", disabled = true }
  end
  rows[#rows + 1] = { label = "MY TRACKS", activate = function() menu.openMyTracks() end }
  rows[#rows + 1] = { label = "BACK", activate = leaveTracks }
  return rows
end

-- LAP BOARD ---------------------------------------------------------------------

-- The board of one built-in track, over every car or one, from the server. A lap
-- on it can be picked, and its ghost is then raced in time trials there.
local board = { status = "idle", rows = {}, car = "", drivers = 0 }
local chosen = nil  -- { track, name, frames, hz, car, time }

function menu.chosenGhost(entry)
  if chosen and entry and chosen.track == entry.name then return chosen end
  return nil
end

local function fetchBoard()
  if board.cancel then board.cancel() end
  board.status, board.message = "loading", nil
  local asked = board.track
  board.cancel = laps.board(asked, board.car, function(got, why)
    if board.track ~= asked then return end
    board.cancel = nil
    if got then
      board.status, board.rows, board.drivers = "ready", got.rows, got.drivers
    else
      board.status, board.message = "error", why
    end
  end)
end

function menu.openBoard(entry)
  if not net.available() then
    love.system.openURL(config.LAPS_URL .. "?track=" .. entry.name)
    return
  end
  board.track, board.title = entry.name, entry.title
  board.rows = {}
  note = nil
  fetchBoard()
  menu.go("board")
end

local function boardCars()
  local ids, names = { "" }, { [""] = "ALL CARS" }
  for _, spec in ipairs(garage) do
    ids[#ids + 1] = spec.id
    names[spec.id] = spec.name
  end
  return ids, names
end

local function raceGhost(row)
  say("FETCHING " .. row.name .. "'S GHOST")
  local track = board.track
  laps.ghost(row.id, function(frames, hz, car)
    if menu.screen ~= "board" or board.track ~= track then return end
    if not frames then
      say(string.upper(hz or "COULDN'T GET THE GHOST"))
      return
    end
    chosen = { track = track, name = row.name, frames = frames, hz = hz, car = car or row.car, time = row.time }
    note = nil
    menu.go("setup")
  end)
end

local function boardRows()
  local ids, names = boardCars()
  local rows = {
    stepper("CAR", function() return board.car end, function(v)
      board.car = v
      fetchBoard()
    end, ids, names),
  }
  if board.status == "ready" then
    for _, row in ipairs(board.rows) do
      rows[#rows + 1] = {
        label = row.place .. "  " .. row.name,
        lap = row,
        value = hud.formatTime(row.time),
        activate = function() raceGhost(row) end,
      }
    end
    if #board.rows == 0 then rows[#rows + 1] = { label = "NO LAPS YET", disabled = true } end
  elseif board.status == "error" then
    rows[#rows + 1] = { label = "TRY AGAIN", activate = fetchBoard }
  else
    rows[#rows + 1] = { label = "LOADING...", disabled = true }
  end
  if menu.chosenGhost({ name = board.track }) then
    rows[#rows + 1] = { label = "RACE MY OWN GHOST", activate = function()
      chosen = nil
      menu.go("setup")
    end }
  end
  rows[#rows + 1] = { label = "ON THE WEB", activate = function()
    love.system.openURL(config.LAPS_URL .. "?track=" .. board.track)
  end }
  rows[#rows + 1] = { label = "BACK", activate = function() menu.go("setup") end }
  return rows
end

-- RANKINGS: the top of the ranked board, and where this driver stands.
local ranks = { status = "idle", rows = {}, drivers = 0 }
-- This driver's standing, for PROFILE and RANKINGS, once the server has said it.
menu.standing = nil

local function fetchStanding()
  local driver = account.driver()
  if not driver or not net.available() then return end
  local asked = driver.name
  rankings.driver(asked, function(got)
    local now = account.driver()
    if got and now and now.name == asked then menu.standing = got end
  end)
end

local function fetchRankings()
  if ranks.cancel then ranks.cancel() end
  ranks.status, ranks.message = "loading", nil
  ranks.cancel = rankings.top(function(got, why)
    ranks.cancel = nil
    if got then
      ranks.status, ranks.rows, ranks.drivers = "ready", got.rows, got.drivers
    else
      ranks.status, ranks.message = "error", why
    end
  end)
  fetchStanding()
end

function menu.openRankings()
  if not net.available() then
    love.system.openURL(config.RANKINGS_URL)
    return
  end
  ranks.rows = {}
  fetchRankings()
  menu.go("rankings")
end

local function rankingsRows()
  -- Your own place first, so a phone's first page shows it.
  local driver = account.driver()
  local rows = {
    { label = driver and driver.name or "YOU", disabled = true, value = function()
        if not driver then return "NO NAME" end
        return menu.standing and rankings.describe(menu.standing) or "..."
      end },
  }
  if ranks.status == "ready" then
    for _, row in ipairs(ranks.rows) do
      rows[#rows + 1] = { label = row.rank .. "  " .. row.name, value = tostring(row.rating), disabled = true,
        ranked = row }
    end
    if #ranks.rows == 0 then rows[#rows + 1] = { label = "NOBODY RANKED YET", disabled = true } end
  elseif ranks.status == "error" then
    rows[#rows + 1] = { label = "TRY AGAIN", activate = fetchRankings }
  else
    rows[#rows + 1] = { label = "LOADING...", disabled = true }
  end
  rows[#rows + 1] = { label = "ON THE WEB", activate = function() love.system.openURL(config.RANKINGS_URL) end }
  rows[#rows + 1] = { label = "BACK", activate = function() menu.go("online") end }
  return rows
end
menu.rankingsRows = rankingsRows

-- MY TRACKS: the saved ones, got online or made in the editor, to delete. The
-- built-ins aren't listed. A track asks for a second press before it goes.
local doomed = nil  -- the name waiting for its second press

function menu.openMyTracks()
  doomed = nil
  catalog.refresh()
  menu.go("mytracks")
end

-- A saved track's shape for the preview, fitted in the same 100 x 100 box the
-- server fits its outlines in.
local outlines = setmetatable({}, { __mode = "k" })
function menu.trackOutline(def)
  if outlines[def] then return outlines[def] end
  local out = {}
  local nodes = def.nodes or {}
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  for _, n in ipairs(nodes) do
    minX, maxX = math.min(minX, n.x), math.max(maxX, n.x)
    minY, maxY = math.min(minY, n.y), math.max(maxY, n.y)
  end
  local span = math.max(maxX - minX, maxY - minY)
  if #nodes >= 2 and span > 0 then
    local ox, oy = (span - (maxX - minX)) / 2, (span - (maxY - minY)) / 2
    for _, n in ipairs(nodes) do
      out[#out + 1] = { (n.x - minX + ox) / span * 100, (n.y - minY + oy) / span * 100 }
    end
  end
  outlines[def] = out
  return out
end

local function myTracksRows()
  local rows = {}
  for _, entry in ipairs(catalog.user()) do
    local name = entry.name
    rows[#rows + 1] = {
      label = doomed == name and "PRESS AGAIN TO DELETE" or entry.title,
      value = doomed ~= name and "DELETE" or nil,
      track = { title = entry.title, author = entry.author or "YOU", theme = entry.def.theme,
        outline = menu.trackOutline(entry.def), hint = "DELETE TAKES IT OFF THIS DEVICE" },
      activate = function()
        if doomed ~= name then
          doomed = name
          return
        end
        doomed = nil
        if catalog.remove(name) then
          if settings.track == name then
            settings.track = catalog.builtin()[1].name
            save()
          end
          say("DELETED " .. entry.title)
        else
          say("COULDN'T DELETE IT")
        end
      end,
    }
  end
  if #rows == 0 then rows[#rows + 1] = { label = "NO SAVED TRACKS", disabled = true } end
  rows[#rows + 1] = { label = "BACK", activate = function() menu.go("tracks") end }
  return rows
end

function menu.capturing()
  return capture
end

function menu.cancelCapture()
  capture = nil
end

-- A key pressed while a row waits. True when it was used up here.
function menu.takeKey(key, isRepeat)
  if not capture then return false end
  textTaken = true
  if isRepeat then return true end
  local kind, action = capture.kind, capture.action
  if key == "escape" or kind ~= "key" then
    -- A pad row only listens to the pad. Esc lets go of either.
    if key == "escape" then capture = nil end
    return true
  end
  capture = nil
  if input.rebindKey(action, key) then
    settings.keys = input.keyChanges()
    settings.save()
    ui.played = "select"
  else
    for other, fixed in pairs(input.FIXED_KEYS) do
      if fixed == key then say(menu.keyName(key) .. " IS KEPT FOR " .. ACTION_LABELS[other]:match("^[^,]+")) end
    end
  end
  return true
end

-- A pad button pressed while a row waits. On a keyboard row it lets go.
function menu.takeButton(button)
  if not capture then return false end
  local kind, action = capture.kind, capture.action
  capture = nil
  if kind ~= "pad" then return true end
  local ok, why = input.rebindButton(action, button)
  if ok then
    settings.padButtons = input.buttonChanges()
    settings.save()
    ui.played = "select"
  elseif why == "pause" then
    say("PAUSE NEEDS A BUTTON")
  else
    say("PICK ANOTHER BUTTON")
  end
  return true
end

-- True when the key that made this text was taken by a waiting row.
function menu.textTaken()
  return textTaken
end

local function updateRemap(dt)
  textTaken = false
  if capture then
    capture.age = capture.age + dt
    if capture.age > CAPTURE_TIME then capture = nil end
  end
  if note then
    note.age = note.age + dt
    if note.age > NOTE_TIME then note = nil end
  end
end

-- What a keys or pad screen says in place of its title.
local function remapTitle(plain)
  if note then return note.text, colors.kerb end
  if capture then return capture.kind == "key" and "ESC CANCELS" or "ESC OR WAIT TO CANCEL", colors.marshal end
  return plain, colors.marshal
end

local function waiting(kind, action)
  return capture and capture.kind == kind and capture.action == action
end

local function keyRows()
  local rows = {}
  for _, action in ipairs(input.ACTIONS) do
    rows[#rows + 1] = { label = ACTION_LABELS[action], value = function()
        if waiting("key", action) then return "PRESS A KEY" end
        local fixed = input.fixedKeyFor(action)
        return menu.keyName(input.keyFor(action)) .. (fixed and " / " .. menu.keyName(fixed) or "")
      end, activate = function() startCapture("key", action) end }
  end
  rows[#rows + 1] = { label = "RESET KEYS", activate = function()
    input.resetKeys()
    settings.keys = {}
    settings.save()
    say("KEYS RESET")
  end }
  rows[#rows + 1] = { label = "BACK", activate = function() menu.go("controls") end }
  return rows
end

local function padRows()
  local family = menu.padFamily()
  local rows = {
    { label = "STEER", value = "LEFT STICK", disabled = true },
  }
  for _, action in ipairs(input.PAD_ACTIONS) do
    rows[#rows + 1] = { label = ACTION_LABELS[action], value = function()
        if waiting("pad", action) then return "PRESS A BUTTON" end
        local button = input.buttonFor(action)
        local name = button and menu.buttonName(button, family)
        if TRIGGER_NAMES[action] then
          local trigger = menu.buttonName(action, family)
          -- Without a pad both names show, and both triggers too would run long.
          if name and not family then return "+ " .. name end
          return name and trigger .. " + " .. name or trigger
        end
        return name or "NONE"
      end, activate = function() startCapture("pad", action) end }
  end
  rows[#rows + 1] = { label = "RESET PAD", activate = function()
    input.resetButtons()
    settings.padButtons = {}
    settings.save()
    say("PAD RESET")
  end }
  rows[#rows + 1] = { label = "BACK", activate = function() menu.go("controls") end }
  return rows
end

-- What a driver brings to an online race: car, paint, and the handling and
-- gearbox they drive with.
local function onlineSelf()
  return { car = currentCar().id, paint = settings.hue, handling = onlineHandling(), gearbox = settings.gearbox }
end

-- CHANGE CAR in a room or between races: the same rows as the ONLINE screen,
-- and each change goes straight to the others.
local function sendSelf() network.setMe(onlineSelf()) end

local function carChangeRows(done)
  local handling = onlineHandlingRow()
  local gearbox = stepper("GEARBOX", function() return settings.gearbox end, function(v) settings.gearbox = v end,
    { "auto", "manual" }, { auto = "AUTO", manual = "MANUAL" })
  for _, row in ipairs({ handling, gearbox }) do
    local left, right = row.left, row.right
    row.left = function() left() sendSelf() end
    row.right = function() right() sendSelf() end
    row.activate = row.right
  end
  return { carRow(nil, nil, sendSelf), paintRow(nil, nil, sendSelf), handling, gearbox,
    { label = "DONE", activate = done } }
end

-- CHANGE TRACK, for the host of a room: the race goes to the others on DONE.
local function trackChangeRows(done)
  return { trackRow(), lapsRow(), timeRow(), { label = "DONE", activate = function()
      local entry = currentEntry()
      local ok, message = network.changeRace({ def = entry.def, title = entry.title, laps = settings.laps,
        time = settings.time })
      if ok == false and message then network.message = message end
      done()
    end } }
end

-- How a driver's car is set up, for the lobby and the results. A 3.0 game
-- doesn't say, and drives ARCADE.
local function setupText(handling, gearbox)
  if not handling then return nil end
  return ASSIST_NAMES[handling] .. " " .. (gearbox == "manual" and "MANUAL" or "AUTO")
end
menu.setupText = setupText

-- Everyone picks their own car and setup here. The race itself is the host's to
-- set, on the next screen, or the server's in a quick match, so a joiner never
-- sees choices that wouldn't count. Once connecting, there's nothing left to
-- choose and the status gets the room.
-- The track this driver would like in a quick match, and how many in the room
-- picked it. The race goes to the track with the most picks.
local function pickRow()
  local names, titles = { "any" }, { any = "ANY" }
  for _, entry in ipairs(catalog.builtin()) do
    names[#names + 1] = entry.name
    titles[entry.name] = entry.title
  end
  local function shift(d)
    local picked = cycle(names, network.myPick or "any", d)
    network.pickTrack(picked ~= "any" and picked or nil)
  end
  return {
    label = "TRACK",
    value = function()
      local id = network.myPick
      if not id then return "ANY" end
      local count = network.pickCounts()[id] or 0
      return count > 1 and string.format("%s (%d)", titles[id], count) or titles[id]
    end,
    left = function() shift(-1) end,
    right = function() shift(1) end,
    activate = function() shift(1) end,
  }
end

-- The built-in track this driver picked for a quick match.
local function pickedEntry()
  for _, entry in ipairs(catalog.builtin()) do
    if entry.name == network.myPick then return entry end
  end
end

local function typingCode()
  return ui.editing and ui.editing.field == "room" and ui.editing.value ~= ""
end

local function onlineRows()
  local back = { label = "BACK", activate = function()
    network.disconnect()
    menu.go("main")
  end }
  local busy = network.status ~= "idle" and network.status ~= "error"
  local room = { label = "ROOM CODE", disabled = busy, value = function()
      if ui.editing and ui.editing.field == "room" then return ui.editing.value .. "_" end
      return network.roomCode ~= "" and network.roomCode or "ENTER CODE"
    end, activate = function()
      -- A second press takes what's typed, as Enter would.
      if ui.editing and ui.editing.field == "room" then return ui.commitEditing() end
      -- Always from empty: the field is full at six letters, so an old code left
      -- in it would swallow every letter of the new one.
      ui.startEditing("", function(v) if v ~= "" then network.roomCode = v:upper() end end, "^%w$", 6)
      ui.editing.field = "room"
    end }
  if not busy or not network.canChangeCar() then menu.lobbyPanel = nil end
  local function close() menu.lobbyPanel = nil end
  if menu.lobbyPanel == "car" then return carChangeRows(close) end
  if menu.lobbyPanel == "track" and network.canChangeRace() then return trackChangeRows(close) end
  local function open(panel)
    return function()
      menu.lobbyPanel = panel
      ui.focus.online = 1
    end
  end
  local changeCar = { label = "CHANGE CAR", disabled = not network.canChangeCar(), activate = open("car") }
  if busy and (network.role == "queue" or network.isMatch()) then
    -- TRACK stays put once picks close, so the rows don't move under the cursor.
    local rows = { { label = "CANCEL", activate = function() network.disconnect() end } }
    if network.match and network.match.canPick then
      rows[2] = pickRow()
      rows[2].disabled = not network.picksOpen()
    end
    if network.match and network.match.canReady then
      rows[#rows + 1] = { label = "START NOW", disabled = not network.canReady(), value = function()
          local ready, total = network.readyCount()
          local yes = network.myReady and "YES" or "NO"
          return total > 1 and string.format("%s %d/%d", yes, ready, total) or yes
        end, activate = function() network.setReady(not network.myReady) end }
    end
    rows[#rows + 1] = changeCar
    rows[#rows + 1] = back
    return rows
  end
  if busy then
    local rows = { room }
    if network.isLeader() then
      local startable = network.canStart()
      -- The list skips a disabled row, so focus has to come back when it opens.
      if startable and not menu.startable then ui.focus.online = 2 end
      menu.startable = startable
      rows[2] = { label = "START RACE", disabled = not startable, activate = function() network.startRace() end }
    end
    rows[#rows + 1] = { label = "CANCEL", activate = function() network.disconnect() end }
    rows[#rows + 1] = changeCar
    if network.canChangeRace() then rows[#rows + 1] = { label = "CHANGE TRACK", activate = open("track") } end
    rows[#rows + 1] = back
    return rows
  end
  local server = serverRow()
  local setup = {
    carRow(), paintRow(),
    onlineHandlingRow(),
    stepper("GEARBOX", function() return settings.gearbox end, function(v) settings.gearbox = v end,
      { "auto", "manual" }, { auto = "AUTO", manual = "MANUAL" }),
    { label = "PROFILE", value = function()
        local driver = account.driver()
        return driver and driver.name or "NO NAME"
      end, activate = function() menu.openProfile() end },
  }
  local actions = {
    { label = "QUICK MATCH", activate = function() menu.quickMatch() end },
    { label = "RANKED", activate = function() menu.rankedMatch() end },
    { label = "RANKINGS", activate = function() menu.openRankings() end },
    { label = "HOST A ROOM", activate = function() menu.go("host") end },
    room,
    -- A code typed but not entered counts: tapping JOIN takes it.
    { label = "JOIN A ROOM", disabled = network.roomCode == "" and not typingCode(), activate = function()
        if typingCode() then ui.commitEditing() end
        menu.connect("join")
      end },
  }
  local privacy = { label = "PRIVACY & TERMS", activate = function() love.system.openURL(config.PRIVACY_URL) end }
  -- A phone's list pages, so the ways in come first and the server, which is
  -- seldom changed, goes down with the rest.
  local order = ui.mobile and { actions, setup, { server, privacy, back } }
    or { { server }, setup, actions, { privacy, back } }
  local rows = {}
  for _, group in ipairs(order) do
    for _, row in ipairs(group) do rows[#rows + 1] = row end
  end
  return rows
end
menu.onlineRows = onlineRows

-- PROFILE: the name the others see online. A driver is kept by the server in
-- SETTINGS, and this device holds a key to it.
local confirming = nil   -- a row waiting for its second press

function menu.openProfile()
  confirming, menu.showCode = nil, false
  account.message = ""
  if account.driver() then
    account.refresh()
    fetchStanding()
  end
  menu.go("profile")
end

-- `start` is what the field holds when it opens, when there's something to offer.
local function editRow(label, field, value, pattern, max, done, start)
  return { label = label, disabled = account.busy ~= nil, value = function()
      if ui.editing and ui.editing.field == field then return ui.editing.value .. "_" end
      return value and value() or ""
    end, activate = function()
      ui.startEditing("", function(v) if v ~= "" then done(v) end end, pattern, max)
      ui.editing.field = field
      if start then ui.textinput(start() or "") end
    end }
end

-- A recovery code already on the clipboard, copied on another device, fills the
-- field by itself.
local function copiedCode()
  local text = love.system.getClipboardText()
  return text and account.readCode(text) and text or nil
end

-- A row that does something hard to undo asks for a second press.
local function confirmRow(label, again, run)
  return { label = confirming == label and again or label, disabled = account.busy ~= nil, activate = function()
    if confirming == label then
      confirming = nil
      run()
    else
      confirming = label
    end
  end }
end

local function profileRows()
  local back = { label = "BACK", activate = function()
    account.cancel()
    menu.go("online")
  end }
  local driver = account.driver()
  if not driver then
    return {
      editRow("PICK A NAME", "name", nil, "^[%w_%-]$", 12, account.signUp),
      editRow("I HAVE A RECOVERY CODE", "code", nil, "^[%w%-]$", 48, account.recover, copiedCode),
      back,
    }
  end
  return {
    editRow("NAME", "rename", function() return driver.name end, "^[%w_%-]$", 12, account.rename),
    { label = menu.showCode and "HIDE RECOVERY CODE" or "SHOW RECOVERY CODE", activate = function()
      menu.showCode = not menu.showCode
    end },
    { label = "COPY RECOVERY CODE", activate = function()
      love.system.setClipboardText(account.recoveryCode())
      account.message = "Copied. Keep it somewhere safe."
    end },
    { label = "RANKED", value = function()
        return menu.standing and rankings.describe(menu.standing) or "..."
      end, activate = function() love.system.openURL(config.DRIVER_URL .. "?name=" .. driver.name) end },
    toggle("SEND MY LAPS", "sendLaps"),
    confirmRow("SIGN OUT OF THIS DEVICE", "PRESS AGAIN TO SIGN OUT", account.signOut),
    confirmRow("DELETE DRIVER", "PRESS AGAIN TO DELETE", account.forget),
    back,
  }
end
menu.profileRows = profileRows

-- What goes under the list: the code when it's asked for, then whatever the
-- server last said, or what a driver is for.
function menu.profileText()
  local driver = account.driver()
  if account.busy then return "WAITING FOR THE SERVER..." end
  local lines = {}
  if driver and menu.showCode then
    lines[#lines + 1] = account.recoveryCode()
    lines[#lines + 1] = "Paste it into PROFILE on another device to race as " .. driver.name
      .. " there. Anyone with it can. Lose it and every device, and the driver is gone."
  end
  if account.message ~= "" then lines[#lines + 1] = account.message end
  if #lines == 0 then
    if driver then
      local profile = account.profile
      lines[1] = profile and string.format("Since %s, on %d %s.", profile.since, profile.devices,
        profile.devices == 1 and "device" or "devices") or ""
      if confirming == "SIGN OUT OF THIS DEVICE" then
        lines[1] = "You'll need your recovery code to get " .. driver.name .. " back on this device."
      elseif confirming == "DELETE DRIVER" then
        lines[1] = driver.name .. " goes from every device, for good."
      end
    else
      lines[1] = "Pick a name and the others see it online, instead of P2. No email, no password: "
        .. "this device holds a key, and a recovery code moves it to another."
    end
  end
  return table.concat(lines, "\n\n")
end

local function hostRows()
  return {
    trackRow(), lapsRow(), timeRow(),
    { label = "START ROOM", activate = function() menu.connect("host") end },
    { label = "BACK", activate = function() menu.go("online") end },
  }
end
menu.hostRows = hostRows

function menu.connect(role)
  local race
  -- Every room gets a fresh code, so a host never has to think of one.
  if role == "host" then
    network.roomCode = network.generateCode()
    local entry = currentEntry()
    race = { def = entry.def, title = entry.title, laps = settings.laps, time = settings.time }
  end
  local host, port = settings.serverAddress()
  network.connect(host, port, role, network.roomCode, onlineSelf(), race)
  menu.go("online")
  ui.focus.online = 2  -- START RACE or CANCEL, once the list has shrunk
end

-- Looks for a race with whoever else is looking: no code, and the server picks.
function menu.quickMatch()
  local host, port = settings.serverAddress()
  network.queue(host, port, onlineSelf())
  menu.go("online")
  ui.focus.online = 1  -- CANCEL
end

-- RANKED: a quick match for drivers with a name, rated by the server.
function menu.rankedMatch()
  if not account.driver() then
    menu.openProfile()
    account.message = "Ranked needs a driver name. Pick one, then RANKED again."
    return
  end
  local host, port = settings.serverAddress()
  network.queue(host, port, onlineSelf(), "ranked")
  menu.go("online")
  ui.focus.online = 1  -- CANCEL
end

function menu.testDrive(doc, track)
  local spec = currentCar()
  menu.demoRunning = false
  rm.start({
    mode = "trial", track = track, spec = spec, color = currentColor(spec),
    laps = 9999, opponents = 0, time = settings.time, fromEditor = true, rules = settings.trialRules,
  })
  state.screen = "race"
end

-- A city map from the editor, driven as it stands, saved or not.
function menu.testDriveMap(doc)
  local spec = currentCar()
  menu.demoRunning = false
  rm.start({
    mode = "freestyle", map = require("src.maps.map").build(doc.def), spec = spec, color = currentColor(spec),
    laps = 9999, opponents = 0, time = settings.time, fromEditor = true,
  })
  state.screen = "race"
end

function menu.openEditor()
  require("src.editor").open()
  rm.stop()
  menu.demoRunning = false
  state.screen = "editor"
end

-- Drawing --------------------------------------------------------------------

local SCREENS = {
  main = { rows = mainRows },
  setup = { rows = setupRows },
  settings = { rows = settingsRows },
  controls = { rows = controlsRows },
  keys = { rows = keyRows },
  pad = { rows = padRows },
  online = { rows = onlineRows },
  profile = { rows = profileRows },
  host = { rows = hostRows },
  tracks = { rows = tracksRows },
  mytracks = { rows = myTracksRows },
  board = { rows = boardRows },
  rankings = { rows = rankingsRows },
}

-- A phone's rows are a thumb's height, about 6 mm on the A04, the same as its
-- main menu. A list longer than the screen turns pages with MORE rows.
local PHONE_ROW = 22

-- On a phone, a screen under the main menu shrinks the logo so the list has
-- room, and everything below the header moves up by this much.
local function headerDrop(s)
  return ui.mobile and menu.screen ~= "main" and 28 * s or 0
end

-- A screen's rows as they stand. On a phone the header's BACK button does what a
-- BACK row would, so the rows go and the lists are a row shorter.
function menu.rows(screen)
  local rows = SCREENS[screen].rows()
  if not ui.mobile then return rows end
  local kept = { pinLast = rows.pinLast }
  for _, row in ipairs(rows) do
    if row.label ~= "BACK" then kept[#kept + 1] = row end
  end
  return kept
end

-- Where a phone's BACK button sits: in the compact header, at the right end of
-- the kerb, as tall as a row.
function menu.backButton(w, s)
  local bw = 48 * s
  return w - 14 * s - bw, 2 * s, bw, 24 * s
end

function menu.boardWidth(sw, sh, s)
  return sw > sh and math.min(sw, math.max(250 * s, sw * 0.4)) or sw
end

local function drawBoard(sw, sh, s, title, titleColor)
  local w = menu.boardWidth(sw, sh, s)
  -- The board's backing reaches past the safe area to the screen's edges: under
  -- a notch on the left, and to the top and bottom.
  local left, top = love.graphics.inverseTransformPoint(0, 0)
  local _, bottom = love.graphics.inverseTransformPoint(0, love.graphics.getHeight())
  left, top, bottom = math.min(0, left), math.min(0, top), math.max(sh, bottom)
  ui.panel(left, top, w - left, bottom - top, 0.9)
  love.graphics.setColor(colors.kerb)
  love.graphics.rectangle("fill", w, top, 2 * s, bottom - top)
  local drop = headerDrop(s)
  if drop > 0 then
    local bx = menu.backButton(w, s)
    ui.kerb(14 * s, 20 * s, bx - 20 * s, 3 * s, s)
    ui.text("SPPPD", 14 * s, 7 * s, 10 * s, colors.marshal)
  else
    ui.kerb(14 * s, 44 * s, w - 28 * s, 4 * s, s)
    ui.text("SPPPD", 14 * s, 14 * s, 22 * s, colors.marshal)
  end
  if title then
    ui.text(title, 14 * s, 56 * s - drop, 7 * s, titleColor or colors.marshal)
  end
  ui.text("v" .. config.VERSION, 14 * s, sh - 12 * s, 5 * s, colors.muted)
  return w
end

local function drawCar(spec, color, cx, cy, s, spin)
  local sprite = sprites.get(spec)
  -- The longest cars would run into the text beside them.
  local scale = math.min(sprite.scale * s * 1.3, 80 * s / sprite.paint:getWidth())
  love.graphics.setColor(0, 0, 0, 0.45)
  love.graphics.draw(sprite.shadow, cx + 4 * s, cy + 6 * s, spin, scale, scale, sprite.ox, sprite.oy)
  love.graphics.setColor(color)
  love.graphics.draw(sprite.paint, cx, cy, spin, scale, scale, sprite.ox, sprite.oy)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(sprite.detail, cx, cy, spin, scale, scale, sprite.ox, sprite.oy)
end

-- SPEED, ACCEL, BRAKE, HANDLING and TIRES across the foot of the car panel: a
-- ten-step bar each, with the measured number under it.
local function drawCarStats(spec, x, y, w, s)
  local measured = carStats.of(spec)
  local count = #carStats.ORDER
  local gap = 6 * s
  local cell = (w - gap * (count - 1)) / count
  local segments, segGap = 10, 1 * s
  local segW = (cell - segGap * (segments - 1)) / segments
  for i, key in ipairs(carStats.ORDER) do
    local cx = x + (i - 1) * (cell + gap)
    local stat = measured[key]
    ui.text(carStats.LABELS[key], cx, y, 5 * s, colors.muted)
    local lit = math.max(1, math.floor(stat.score * segments + 0.5))
    for j = 1, segments do
      local c = j <= lit and colors.marshal or colors.asphalt
      love.graphics.setColor(c[1], c[2], c[3], j <= lit and 1 or 0.9)
      love.graphics.rectangle("fill", cx + (j - 1) * (segW + segGap), y + 9 * s, segW, 4 * s)
    end
    ui.text(stat.text, cx, y + 16 * s, 5 * s, colors.paint)
  end
end

-- The notes in one column. Where that would run past bottom, as on a phone, they
-- go in two, and then two in the smaller print the car stats use.
local NOTE_LAYOUTS = { { columns = 1, size = 6, gap = 4 }, { columns = 2, size = 6, gap = 2 },
  { columns = 2, size = 5, gap = 2 } }

local function layOutNotes(w, s, layout)
  local font = ui.font(layout.size * s)
  local inner = (w - 12 * s - (layout.columns - 1) * 8 * s) / layout.columns
  local heights, total = {}, 0
  for i, note in ipairs(menu.ONLINE_NOTES) do
    local _, lines = font:getWrap(note, inner)
    heights[i] = #lines * font:getHeight() * font:getLineHeight() + layout.gap * s
    total = total + heights[i]
  end
  -- Where the second column starts, so the taller of the two is as short as it gets.
  local split, tall = #heights, total
  if layout.columns == 2 then
    local sum = 0
    for i, h in ipairs(heights) do
      sum = sum + h
      local taller = math.max(sum, total - sum)
      if taller < tall then tall, split = taller, i end
    end
  end
  return { inner = inner, heights = heights, split = split, height = 22 * s + tall, size = layout.size * s }
end

local function drawOnlineNotes(x, y, w, s, bottom)
  local fit
  for _, layout in ipairs(NOTE_LAYOUTS) do
    fit = layOutNotes(w, s, layout)
    if y + fit.height <= bottom then break end
  end
  ui.panel(x, y, w, fit.height, 0.82)
  ui.text("BEFORE YOU RACE", x + 6 * s, y + 7 * s, 6 * s, colors.kerb)
  local tx, ty = x + 6 * s, y + 20 * s
  for i, note in ipairs(menu.ONLINE_NOTES) do
    ui.text(note, tx, ty, fit.size, colors.paint, "left", fit.inner)
    ty = ty + fit.heights[i]
    if i == fit.split then tx, ty = tx + fit.inner + 8 * s, y + 20 * s end
  end
  return y + fit.height
end

-- carOnly is true on the ONLINE screen, with the notes over the car, or "car"
-- for the car alone. entry shows that track in place of the one set.
local function drawSetupPreview(sw, sh, boardW, s, carOnly, entry)
  local x = boardW + 14 * s
  local w = sw - x - 14 * s
  if w < 120 * s then return end

  -- The driver the rows are setting, when two share the screen. Online is one
  -- driver's, even with two chosen for races here.
  local two = not carOnly and menu.screen == "setup" and splitting()
  local spec, color = driverCar(two and menu.driver or 1)

  if not carOnly and not entry then
    if settings.mode == "freestyle" then entry = freestyleEntry() else entry = currentEntry() end
  end
  local cityEntry = not carOnly and not entry and settings.mode == "freestyle" and freestyleMap()
  if cityEntry then
    local size = math.min(w, sh * 0.5, sh - 166 * s)
    ui.panel(x, 14 * s, w, size + 34 * s, 0.82)
    minimap.drawCity(mapCatalog.build(cityEntry), x + (w - size) / 2 + 10 * s, 20 * s, size - 20 * s)
    ui.text(cityEntry.title, x + 6 * s, 14 * s + size + 8 * s, 8 * s, colors.marshal)
    ui.text("CITY MAP", x, 14 * s + size + 8 * s, 6 * s, colors.paint, "right", w - 6 * s)
  end
  if entry then
    local data = cachedTrack(entry)
    -- Stops short of the car panel on a screen as low as a phone's.
    local size = math.min(w, sh * 0.5, sh - 166 * s)
    ui.panel(x, 14 * s, w, size + 34 * s, 0.82)
    minimap.drawOutline(data.track, data.line, x + (w - size) / 2 + 10 * s, 20 * s, size - 20 * s, 3, colors.paint)
    ui.text(entry.title, x + 6 * s, 14 * s + size + 8 * s, 8 * s, colors.marshal)
    local detail = string.format("%.2f KM", data.track.length / config.METER / 1000)
    ui.text(detail, x, 14 * s + size + 8 * s, 6 * s, colors.paint, "right", w - 6 * s)
    -- Who made it: SPPPD, or whoever sent it in to spppd.xyz/tracks.
    if entry.author then
      ui.text("BY " .. entry.author, x, 14 * s + size + 20 * s, 6 * s, colors.muted, "right", w - 6 * s)
    end
    -- Freestyle times nothing, so a best lap means nothing there.
    if settings.mode ~= "freestyle" then
      local best = settings.bestLap(entry.name, spec.id, settings.trialRules)
      ui.text("BEST " .. hud.formatTime(best), x + 6 * s, 14 * s + size + 20 * s, 6 * s,
        best and colors.sectorPurple or colors.muted)
    end
  end

  -- The stats need a taller panel. Online, they give way to the notes over it.
  local withStats = true
  if carOnly == true then
    local notesBottom = drawOnlineNotes(x, 14 * s, w, s, sh - (14 + 72 + 6) * s)
    withStats = notesBottom + 6 * s <= sh - 114 * s
  end

  local panelH = (withStats and 100 or 72) * s
  local py = sh - panelH - 14 * s
  ui.panel(x, py, w, panelH, 0.82)
  drawCar(spec, color, x + 42 * s, py + 36 * s, s, 0)
  local tx = x + 84 * s
  ui.text(spec.name, tx, py + 7 * s, 8 * s, colors.paint)
  if two then ui.text("P" .. menu.driver, x, py + 7 * s, 8 * s, colors.marshal, "right", w - 6 * s) end
  ui.text(string.format("%.0f KW  %s  %.0f KG", dynamics.peakPower(spec) / 1000, spec.drive, spec.mass),
    tx, py + 21 * s, 6 * s, colors.marshal)
  ui.text(spec.blurb, tx, py + 33 * s, 6 * s, colors.muted, "left", w - 90 * s)
  if withStats then drawCarStats(spec, x + 6 * s, py + 70 * s, w - 12 * s, s) end
end

local THEME_NAMES = { meadow = "MEADOW", desert = "DESERT", marina = "MARINA" }

-- A track from spppd.xyz: its outline, and who made it.
local function drawOnlineTrack(track, sw, sh, boardW, s)
  local x = boardW + 14 * s
  local w = sw - x - 14 * s
  if w < 120 * s then return end
  local size = math.min(w, sh - 80 * s)
  ui.panel(x, 14 * s, w, size + 46 * s, 0.82)
  local outline = track.outline
  if #outline >= 2 then
    -- The server fits every outline in a 100 x 100 box.
    local box = size - 20 * s
    local ox, oy = x + (w - box) / 2, 24 * s
    local points = {}
    for _, p in ipairs(outline) do
      points[#points + 1] = ox + p[1] / 100 * box
      points[#points + 1] = oy + p[2] / 100 * box
    end
    points[#points + 1], points[#points + 2] = points[1], points[2]
    love.graphics.setLineWidth(3 * s)
    love.graphics.setLineJoin("bevel")
    love.graphics.setColor(colors.paint)
    love.graphics.line(points)
    love.graphics.setLineWidth(1)
  end
  local ty = 14 * s + size + 8 * s
  ui.text(track.title, x + 6 * s, ty, 8 * s, colors.marshal)
  if track.metres then
    ui.text(string.format("%.2f KM", track.metres / 1000), x, ty, 6 * s, colors.paint, "right", w - 6 * s)
  end
  ui.text("BY " .. (track.author or "?"), x + 6 * s, ty + 14 * s, 6 * s, colors.muted)
  local detail = THEME_NAMES[track.theme] or ""
  if track.added then detail = detail .. "  " .. track.added end
  ui.text(detail, x, ty + 14 * s, 6 * s, colors.muted, "right", w - 6 * s)
  ui.text(track.hint or "GET SAVES IT TO YOUR TRACKS", x + 6 * s, ty + 26 * s, 5 * s, colors.muted,
    "left", w - 12 * s)
end

-- A lap on the board: who drove it, in what, and how.
local SETUP_NAMES = { arcade = "ARCADE", sport = "SPORT", sim = "SIM", auto = "AUTO", manual = "MANUAL" }
local function drawBoardLap(lap, sw, sh, boardW, s)
  local x = boardW + 14 * s
  local w = sw - x - 14 * s
  if w < 120 * s then return end
  local spec = garage.byId(lap.car)
  local h = 96 * s
  local y = sh - h - 14 * s
  ui.panel(x, y, w, h, 0.82)
  if spec then drawCar(spec, spec.color, x + 42 * s, y + 36 * s, s, 0) end
  local tx = x + 84 * s
  ui.text(lap.name, tx, y + 7 * s, 8 * s, colors.marshal)
  ui.text(hud.formatTime(lap.time), x, y + 7 * s, 8 * s, colors.sectorPurple, "right", w - 6 * s)
  ui.text(spec and spec.name or string.upper(lap.car), tx, y + 21 * s, 6 * s, colors.paint)
  ui.text((SETUP_NAMES[lap.handling] or "") .. "  " .. (SETUP_NAMES[lap.gearbox] or ""), tx, y + 33 * s, 6 * s,
    colors.muted)
  if lap.date then ui.text(lap.date, x, y + 33 * s, 6 * s, colors.muted, "right", w - 6 * s) end
  ui.text(ui.mobile and "TAP TO RACE THIS GHOST" or "PRESS TO RACE THIS GHOST", x + 6 * s, y + h - 16 * s, 5 * s, colors.muted, "left", w - 12 * s)
end

-- Who's in the room and what they're racing for, down the side of the lobby.
local function drawLobby(sw, sh, boardW, s)
  local x = boardW + 14 * s
  local w = sw - x - 14 * s
  if w < 120 * s then return end
  local setup, match = network.setup, network.match
  local rowH = 20 * s
  ui.panel(x, 14 * s, w, 44 * s + rowH * network.MAX_PLAYERS, 0.82)
  local title = setup and setup.title or network.matchTitle()
  ui.text(title or "GETTING THE RACE...", x + 6 * s, 21 * s, 8 * s, colors.marshal)
  local laps, time = setup and setup.laps or match and match.laps, setup and setup.time or match and match.time
  if laps then
    laps = laps == 1 and "1 LAP" or laps .. " LAPS"
    ui.text(laps .. "  " .. (TIME_NAMES[time] or "DAY"), x + 6 * s, 35 * s, 6 * s, colors.paint)
  end
  if match then ui.text(network.isRanked() and "RANKED" or "QUICK MATCH", x, 35 * s, 6 * s, colors.kerb, "right", w - 6 * s) end

  local drivers = network.peerList()
  local me = network.me
  table.insert(drivers, { slot = network.slot, car = me.car, paint = me.paint, have = network.def ~= nil, you = true,
    handling = me.handling, gearbox = me.gearbox })
  table.sort(drivers, function(a, b) return a.slot < b.slot end)
  local y = 52 * s
  for i, driver in ipairs(drivers) do
    local ry = y + (i - 1) * rowH
    local spec = driver.car and garage.byId(driver.car)
    if spec then
      local paint = PAINTS[driver.paint or 1]
      love.graphics.setColor(paint and paint.color or spec.color)
      love.graphics.rectangle("fill", x + 6 * s, ry + s, 3 * s, 14 * s)
    end
    ui.text(network.nameOf(driver.slot) .. "  " .. (spec and spec.name or "..."), x + 13 * s, ry + 2 * s, 6 * s,
      driver.you and colors.marshal or colors.paint)
    if driver.car then
      ui.text(setupText(driver.handling, driver.gearbox) or "ARCADE", x + 13 * s, ry + 10 * s, 5 * s, colors.muted)
    end
    local host = not match and driver.slot == network.leader
    local note = driver.you and "YOU" or (host and "HOST") or (not driver.have and "GETTING TRACK") or ""
    ui.text(note, x, ry + 2 * s, 6 * s, colors.muted, "right", w - 6 * s)
  end
end

-- The on-screen controls, for a phone. Keys and pad buttons have screens of
-- their own, where they can be changed.
local function touchRows()
  local gas = settings.autoGas and "AUTO" or "HOLD GAS"
  local rows
  if settings.touchSteer == "buttons" then
    rows = {
      { "STEER", "LEFT, RIGHT" }, { "ACCELERATE", gas }, { "BRAKE, REVERSE", "HOLD BRAKE" },
    }
  else
    rows = {
      { "STEER", "STICK" }, { "ACCELERATE", settings.autoGas and "AUTO" or "STICK UP" },
      { "BRAKE, REVERSE", "STICK DOWN" },
    }
  end
  rows[#rows + 1] = { "DRIFT", "HOLD DRIFT" }
  rows[#rows + 1] = { "BOOST", "TAP BOOST" }
  if settings.gearbox == "manual" then rows[#rows + 1] = { "SHIFT GEARS", "DOWN LEFT, UP RIGHT" } end
  rows[#rows + 1] = { "HORN, RESET, PAUSE", "TOP RIGHT" }
  return rows
end

function menu.buttonRows()
  return touchRows()
end

local function drawButtonList(sw, sh, s, w)
  local rows = menu.buttonRows()
  local y = 72 * s - headerDrop(s)
  -- Clear of BACK, which a phone has in the header instead.
  local bottom = ui.mobile and sh - 12 * s or menu.backRowY(sh, s) - 4 * s
  local step = math.min(13 * s, (bottom - y) / #rows)
  for i, row in ipairs(rows) do
    ui.text(row[1], 14 * s, y + (i - 1) * step, 6 * s, colors.paint)
    ui.text(row[2], 0, y + (i - 1) * step, 6 * s, colors.marshal, "right", w - 14 * s)
  end
end

-- CHANGELOG (after the xoroz fork): the file wrapped to the board, dragged with a
-- finger or the mouse, or moved by the wheel and up and down.
local changelog = require("src.changelog")
menu.changelogScroll = 0  -- px from the top
local wrapped, dragging

local CHANGELOG_COLORS = { version = colors.marshal, section = colors.kerb, bullet = colors.paint, text = colors.muted }

local function drawChangelog(sw, sh, s, w)
  local drop = headerDrop(s)
  local x, top = 14 * s, 68 * s - drop
  local boxW = w - 28 * s
  -- Clear of the version in the corner, or of the BACK row off a phone.
  local bottom = ui.mobile and sh - 16 * s or menu.backRowY(sh, s) - 6 * s
  local size = 5 * s
  local font = ui.font(size)
  local lineH = math.floor(font:getHeight() * 1.6 + 0.5)

  -- Wrapped once for each width the board is drawn at.
  local key = boxW .. ":" .. size
  if not wrapped or wrapped.key ~= key then
    local lines = {}
    local dash = font:getWidth("- ")
    for _, block in ipairs(changelog.blocks()) do
      if block.kind == "version" and #lines > 0 then lines[#lines + 1] = false end
      local indent = block.kind == "bullet" and dash or 0
      local _, parts = font:getWrap(block.text, boxW - indent)
      for i, part in ipairs(parts) do
        local first = i == 1 and block.kind == "bullet"
        lines[#lines + 1] = { text = first and "- " .. part or part, x = first and 0 or indent, kind = block.kind }
      end
    end
    wrapped = { key = key, lines = lines }
  end
  local lines = wrapped.lines

  local view = bottom - top
  local maxScroll = math.max(0, #lines * lineH - view)
  local scroll = menu.changelogScroll
  local step = lineH * 3
  if ui.nav.up then scroll = scroll - step end
  if ui.nav.down then scroll = scroll + step end
  if ui.wheel and ui.wheel ~= 0 then
    scroll = scroll - ui.wheel * step
    ui.wheel = 0
  end
  -- A press on the text is the changelog's, so dragging it scrolls.
  local p = ui.press
  if p and p.fresh and not p.claim then
    local px, py = love.graphics.inverseTransformPoint(p.x, p.y)
    if px >= x and px < x + boxW and py >= top and py < bottom then
      p.claim = { list = "changelog" }
      dragging = { y = py, scroll = scroll }
    end
  end
  if dragging and ui.down and p and p.claim and p.claim.list == "changelog" then
    local _, my = love.graphics.inverseTransformPoint(ui.mx, ui.my)
    scroll = dragging.scroll - (my - dragging.y)
  else
    dragging = nil
  end
  scroll = math.max(0, math.min(maxScroll, scroll))
  menu.changelogScroll = scroll

  -- Only the box shows text: lines scrolled half out are cut at its edges.
  local sx1, sy1 = love.graphics.transformPoint(x - 2 * s, top)
  local sx2, sy2 = love.graphics.transformPoint(x + boxW + 2 * s, bottom)
  love.graphics.push("all")
  love.graphics.intersectScissor(sx1, sy1, sx2 - sx1, sy2 - sy1)
  local first = math.max(1, math.floor(scroll / lineH) + 1)
  for i = first, math.min(#lines, first + math.ceil(view / lineH) + 1) do
    local line = lines[i]
    if line then
      ui.text(line.text, x + line.x, top + (i - 1) * lineH - scroll, size, CHANGELOG_COLORS[line.kind])
    end
  end
  love.graphics.pop()

  -- Where in the file this is, when it's longer than the box.
  if maxScroll > 0 then
    local barH = math.max(10 * s, view * view / (view + maxScroll))
    local barY = top + (view - barH) * scroll / maxScroll
    love.graphics.setColor(colors.muted[1], colors.muted[2], colors.muted[3], 0.5)
    love.graphics.rectangle("fill", x + boxW + 4 * s, barY, 2 * s, barH)
  end
end

local function drawCredits(sw, sh, s, w)
  local drop = headerDrop(s)
  ui.text("Created by VANILLAIICE", 14 * s, 76 * s - drop, 6 * s, colors.paint)
  ui.text("Fonts: Press Start 2P by CodeMan38, Barlow by Jeremy Tribby", 14 * s, 92 * s - drop, 6 * s, colors.muted,
    "left", w - 28 * s)
  ui.text("Built with LOVE", 14 * s, 118 * s - drop, 6 * s, colors.muted)
end

-- Where a screen's list sits, and how tall its rows are. Standard rows are about
-- 4 mm tall on a phone, too close for a thumb to pick RACE over TIME TRIAL, so
-- the main menu spreads out over the whole height there.
--
-- On a phone every other screen has thumb-sized rows and pages when it's long.
-- The screens with a line of text under the list keep room for it.
local ROOM_BELOW = { setup = true, online = true, profile = true }

function menu.listLayout(screen, count, sh, s)
  if ui.mobile and screen ~= "main" then
    local y, rowH = 44 * s, PHONE_ROW * s
    local bottom = sh - (ROOM_BELOW[screen] and 40 or 16) * s
    return y, rowH, math.max(3, math.floor((bottom - y) / rowH))
  end
  -- The track list can be long, so it keeps its rows a thumb's height and scrolls.
  if screen == "tracks" or screen == "mytracks" or screen == "board" or screen == "rankings" then
    local y, rowH = 72 * s, 15 * s
    return y, rowH, math.max(3, math.floor((sh - y - 24 * s) / rowH))
  end
  if screen == "main" and ui.mobile then
    local y = 52 * s
    return y, (sh - y - 16 * s) / count
  end
  local rowH = math.min(15 * s, (sh - 96 * s) / count)
  return screen == "main" and 62 * s or 72 * s, rowH
end

-- The lone BACK row under CREDITS and BUTTON LIST, off a phone.
function menu.backRowY(sh, s)
  return sh - 34 * s
end

local drawScreen

-- The demo race fills the screen; the menu itself keeps clear of a notch.
function menu.draw(fullW, fullH)
  rm.drawScene(fullW, fullH)
  ui.inSafeArea(fullW, fullH, drawScreen)
end

function drawScreen(sw, sh)
  local s = ui.scale(sw, sh)

  local titles = {
    setup = MODES[settings.mode], settings = "SETTINGS", online = "ONLINE", host = "HOST A ROOM", profile = "PROFILE",
    controls = "CONTROLS", buttons = "BUTTON LIST", credits = "CREDITS", changelog = "CHANGELOG", keys = "KEYBOARD",
    pad = "PAD",
    tracks = "TRACKS ONLINE", mytracks = "MY TRACKS", board = "LAP BOARD", rankings = "RANKINGS",
  }
  local title, titleColor = titles[menu.screen], nil
  if menu.screen == "board" then title = "LAP BOARD  " .. (board.title or "") end
  if (menu.screen == "tracks" or menu.screen == "mytracks" or menu.screen == "board") and note then
    title, titleColor = note.text, colors.kerb
  elseif menu.screen == "keys" or menu.screen == "pad" then
    title, titleColor = remapTitle(title)
    -- A click or tap anywhere lets go of a waiting row, and does nothing else.
    if capture and ui.clicked then
      capture = nil
      ui.clicked = false
    end
  end
  -- A failure takes over the title, because the full list leaves no room below it.
  local failed = menu.screen == "online" and network.status == "error"
  local w = drawBoard(sw, sh, s, not failed and title or nil, titleColor)
  local drop = headerDrop(s)
  if failed then ui.text(network.statusText(), 14 * s, 53 * s - drop, 5 * s, colors.kerb, "left", w - 28 * s) end
  if menu.screen == "tracks" and online.status == "error" then
    ui.text(online.message, 14 * s, 64 * s - drop, 5 * s, colors.kerb, "left", w - 28 * s)
  end
  if menu.screen == "board" and board.status == "error" and board.message then
    ui.text(board.message, 14 * s, 64 * s - drop, 5 * s, colors.kerb, "left", w - 28 * s)
  end
  if menu.screen == "rankings" and ranks.status == "error" and ranks.message then
    ui.text(ranks.message, 14 * s, 64 * s - drop, 5 * s, colors.kerb, "left", w - 28 * s)
  end
  local x = 8 * s
  local listW = w - 22 * s
  local size = 7 * s

  -- A phone's BACK in the header goes the way Escape or Android's back does.
  if headerDrop(s) > 0 then
    local bx, by, bw, bh = menu.backButton(w, s)
    if ui.button("header", "BACK", bx, by, bw, bh, 7 * s, s) then ui.nav.back = true end
  end

  if ui.consumeBack() then
    if menu.screen == "main" then
      -- nothing to go back to
    else
      if menu.screen == "online" then network.disconnect() end
      if menu.screen == "profile" then account.cancel() end
      if menu.screen == "tracks" then
        leaveTracks()
        return
      end
      local up = { host = "online", profile = "online", buttons = "controls", keys = "controls", pad = "controls",
        mytracks = "tracks", board = "setup", rankings = "online" }
      menu.go(up[menu.screen] or "main")
    end
  end

  local def = SCREENS[menu.screen]
  if def then
    local rows = menu.rows(menu.screen)
    local y, rowH, maxRows = menu.listLayout(menu.screen, #rows, sh, s)
    local focused = ui.list(menu.screen, rows, x, y, listW, rowH, size, s, maxRows)
    if menu.screen == "setup" or menu.screen == "host" then
      drawSetupPreview(sw, sh, w, s)
    elseif menu.screen == "online" and network.slot and menu.lobbyPanel == "car" then
      drawSetupPreview(sw, sh, w, s, "car")
    elseif menu.screen == "online" and network.slot and menu.lobbyPanel == "track" then
      drawSetupPreview(sw, sh, w, s)
    elseif menu.screen == "online" and network.slot and focused.label == "TRACK" and network.myPick then
      drawSetupPreview(sw, sh, w, s, false, pickedEntry())
    elseif menu.screen == "online" and network.slot then
      drawLobby(sw, sh, w, s)
    elseif menu.screen == "online" then
      drawSetupPreview(sw, sh, w, s, true)
    elseif (menu.screen == "tracks" or menu.screen == "mytracks") and focused.track then
      drawOnlineTrack(focused.track, sw, sh, w, s)
    elseif menu.screen == "board" and focused.lap then
      drawBoardLap(focused.lap, sw, sh, w, s)
    end
    if menu.screen == "main" and focused.label == "QUICK RACE" and not ui.mobile then
      ui.text(quickHint(), 14 * s, sh - 34 * s, 5 * s, colors.muted, "left", w - 28 * s)
    end
    if menu.screen == "setup" then
      if focused.label == "HANDLING" then
        ui.text(ASSIST_HINTS[settings[driverKeys(splitting()).assists]], 14 * s, sh - 34 * s, 5 * s, colors.muted,
          "left", w - 28 * s)
      elseif focused.label == "RULES" then
        ui.text(RULE_HINTS[settings.trialRules], 14 * s, sh - 34 * s, 5 * s, colors.muted, "left", w - 28 * s)
      elseif focused.label == "LAP BOARD" then
        ui.text("The best CLEAN laps here, from drivers everywhere. Pick one to race its ghost.",
          14 * s, sh - 34 * s, 5 * s, colors.muted, "left", w - 28 * s)
      elseif focused.label == "MUSIC FOLDER" then
        ui.text(MUSIC_HINT, 14 * s, sh - 34 * s, 5 * s, colors.muted, "left", w - 28 * s)
      elseif focused.label == "PLAYERS" or focused.label == "DRIVER" then
        ui.text(splitHint(), 14 * s, sh - 34 * s, 5 * s, colors.muted, "left", w - 28 * s)
      end
    end
    local below = y + math.min(#rows, maxRows or #rows) * rowH + 8 * s
    if menu.screen == "profile" then
      ui.text(menu.profileText(), 14 * s, below, 6 * s, colors.marshal, "left", w - 28 * s)
    end
    if menu.screen == "online" and not failed then
      ui.text(network.statusText(), 14 * s, below, 6 * s, colors.marshal, "left", w - 28 * s)
    end
  else
    local back = menu.screen == "buttons" and "controls" or "main"
    local rows = { { label = "BACK", activate = function() menu.go(back) end } }
    if menu.screen == "buttons" then drawButtonList(sw, sh, s, w)
    elseif menu.screen == "changelog" then drawChangelog(sw, sh, s, w)
    else drawCredits(sw, sh, s, w) end
    -- A phone has BACK in the header.
    if not ui.mobile then ui.list(menu.screen, rows, x, menu.backRowY(sh, s), listW, 15 * s, size, s) end
  end
end

function menu.update(dt)
  updateRemap(dt)
  account.update(dt)
  rm.update(dt)
  if menu.screen == "online" then menu.updateOnline(dt) end
end

local peerCar

-- Runs in the menus and in a race, because a rematch starts from the results.
function menu.updateOnline(dt)
  network.update(dt)
  if network.ready then
    network.ready = false
    menu.startOnline()
  elseif rm.isRunning() then
    for slot, peer in pairs(network.peers) do
      if peer.car then
        local spec, color, setup = peerCar(peer)
        if spec then rm.updatePeer(slot, spec, color, setup) end
      end
    end
  end
end

-- A rival's car, paint and setup, as their hello says.
peerCar = function(peer)
  local spec = garage.byId(peer.car)
  if not spec then return nil end
  local paint = PAINTS[peer.paint or 1]
  return spec, paint and paint.color or spec.color, setupText(peer.handling, peer.gearbox) or "ARCADE"
end

-- Nothing here touches the saved settings: this race is the host's, not yours.
function menu.startOnline()
  menu.resultsPanel, menu.lobbyPanel = nil, nil
  local cfg = network.raceConfig()
  local entry = { name = "online", title = cfg.title, def = cfg.def }
  -- A shared track came from someone else, so a bad one can't be allowed to throw.
  if not pcall(cachedTrack, entry) then
    network.fail("The host's track couldn't be built")
    return
  end
  local peers = {}
  for _, peer in ipairs(cfg.peers) do
    local spec, color, setup = peerCar(peer)
    peers[#peers + 1] = {
      slot = peer.slot, name = network.names[peer.slot], spec = spec, color = color,
      state = network.stateOf(peer.slot), setup = setup,
    }
  end
  menu.startRace({
    entry = entry, laps = cfg.laps, time = TIME_NAMES[cfg.time] and cfg.time or "day",
    online = { slot = cfg.slot, peers = peers, startIn = network.startIn,
      setup = setupText(onlineHandling(), settings.gearbox) },
  })
  network.raceLoaded()
end

-- Pause and results overlays ---------------------------------------------------

local RESULTS_SLIDE = 0.3

local function quitRace()
  local opts = rm.race() and rm.opts()
  local fromEditor = opts and opts.fromEditor
  if rm.isFinished() then menu.rollQuick() end
  menu.voting = false
  network.disconnect()
  rm.stop()
  ui.nav = {}
  if fromEditor then
    state.screen = "editor"
    require("src.editor").open()
  else
    menu.demoRunning = false
    menu.enter()
  end
end

-- Leaves a quick match's results and looks for another race in one press.
local function findAnother()
  menu.voting = false
  network.findAnother()
  rm.stop()
  ui.nav = {}
  menu.demoRunning = false
  menu.enter()
  menu.go("online")
  ui.focus.online = 1
end

-- The other drivers, to vote one out of a quick match. Two votes remove them.
local function voteRows()
  local rows = {}
  for _, peer in ipairs(network.peerList()) do
    local spec = peer.car and garage.byId(peer.car)
    local voted = network.hasVotedOut(peer.slot)
    rows[#rows + 1] = {
      label = network.nameOf(peer.slot) .. "  " .. (spec and spec.name or "..."),
      value = voted and function() return "VOTED" end or nil,
      disabled = voted,
      activate = function()
        network.voteOut(peer.slot)
        menu.voting = false
      end,
    }
  end
  rows[#rows + 1] = { label = "BACK", activate = function() menu.voting = false end }
  return rows
end

-- Freestyle's car and paint, changed on the road from the pause menu. The
-- saved settings follow, so the setup screen shows them next time too.
function menu.applyCar(index)
  rm.swapCar(index, driverCar(index))
end

-- With two at the screen, DRIVER picks whose car CAR and PAINT change, as in setup.
local function pauseCarRows(rows)
  if not rm.canSwapCars() then return false end
  local two = rm.isSplit()
  local index = two and menu.driver or 1
  local keys = driverKeys(two)
  local apply = function() menu.applyCar(index) end
  if two then rows[#rows + 1] = driverRow() end
  rows[#rows + 1] = carRow("CAR", keys.car, apply)
  rows[#rows + 1] = paintRow("PAINT", keys.hue, apply)
  return true
end

function menu.drawPause(sw, sh)
  local s = ui.scale(sw, sh)
  love.graphics.setColor(0, 0, 0, 0.55)
  love.graphics.rectangle("fill", 0, 0, sw, sh)
  local fromEditor = rm.opts().fromEditor
  local canVote = rm.isOnline() and network.canVoteOut()
  if not canVote then menu.voting = false end
  local rows = {
    { label = "RESUME", activate = function() rm.setPaused(false) end },
  }
  if not rm.isOnline() then
    rows[#rows + 1] = { label = "RESTART", activate = function() rm.restart() end }
  end
  -- After RESTART, so RESUME and RESTART stay where hands know them.
  local cars = pauseCarRows(rows)
  if canVote then
    rows[#rows + 1] = { label = "VOTE OUT", activate = function()
      menu.voting = true
      ui.focus.vote = 1
    end }
  end
  rows[#rows + 1] = { label = fromEditor and "BACK TO EDITOR" or "QUIT TO MENU", activate = quitRace }
  local list, heading = "pause", nil
  if menu.voting then
    rows, list, heading = voteRows(), "vote", "VOTE OUT"
  end
  -- Wide enough for "PAINT  < SUNSET ORANGE >".
  local w = (cars and 230 or 190) * s
  local x = (sw - w) / 2
  -- A phone's rows are a thumb's height, so its panel is taller and centred.
  local rowH = (ui.mobile and PHONE_ROW or 16) * s
  local h = 28 * s + #rows * rowH
  local y = ui.mobile and math.floor((sh - h) / 2) or sh * 0.3
  ui.panel(x, y, w, h, 0.95)
  ui.kerb(x, y, w, 3 * s, s)
  -- An online race can't stop for one player, and their car is coasting.
  ui.text(heading or (rm.isOnline() and "RACE STILL RUNNING" or "PAUSED"), x, y + 10 * s, 8 * s, colors.marshal,
    "center", w)
  ui.list(list, rows, x + 8 * s, y + 24 * s, w - 16 * s, rowH, 7 * s, s)
  if ui.consumeBack() then
    if menu.voting then menu.voting = false else rm.setPaused(false) end
  end
end

-- A car's line in a rated race: its time, or why it has none, and its rating's move.
function menu.ratedText(seat, time)
  if seat.outcome == "flagged" then return "FLAGGED" end
  if network.rated.note then return time end
  return string.format("%s  %+d", time, seat.delta)
end

-- What the ranked race did to this driver's rating, or why it did nothing yet.
function menu.ratingLine()
  local rated = network.rated
  if not rated then return "RATING WHEN EVERYONE IS IN", colors.muted end
  if rated.note then return "NOT RATED: " .. rated.note:upper(), colors.muted end
  local mine = rated.seats[network.slot]
  if not mine then return "NOT RATED", colors.muted end
  if mine.outcome == "flagged" then
    return string.format("RATING %d (%+d)  THE REFEREE FLAGGED THIS RACE", mine.rating, mine.delta), colors.kerb
  end
  return string.format("RATING %d (%+d)", mine.rating, mine.delta), mine.delta >= 0 and colors.marshal or colors.paint
end

function menu.drawResults(sw, sh)
  local s = ui.scale(sw, sh)
  local race = rm.race()
  local slide = math.min(1, rm.resultsAge() / RESULTS_SLIDE)
  local ease = 1 - (1 - slide) ^ 3
  love.graphics.setColor(0, 0, 0, 0.5 * ease)
  love.graphics.rectangle("fill", 0, 0, sw, sh)

  local rows = {}
  local panel = rm.isOnline() and menu.resultsPanel
  if panel and (not network.canChangeCar() or (panel == "track" and not network.canChangeRace())) then
    panel, menu.resultsPanel = nil, nil
  end
  local function close()
    menu.resultsPanel = nil
    ui.focus.results = 1
  end
  local function open(which)
    return function()
      menu.resultsPanel = which
      ui.focus.results = 1
    end
  end
  if panel and ui.nav.back then
    ui.nav.back = nil
    close()
    panel = nil
  end
  if panel == "car" then
    rows = carChangeRows(close)
  elseif panel == "track" then
    rows = trackChangeRows(close)
  elseif not rm.isOnline() then
    rows[1] = { label = "RACE AGAIN", activate = function() rm.restart() end }
  elseif network.canRematch() then
    local voted, total = network.rematchCount()
    if network.hasVoted() then
      rows[1] = { label = string.format("WAITING %d/%d", voted, total), disabled = true }
    else
      rows[1] = { label = voted > 0 and string.format("REMATCH %d/%d", voted, total) or "REMATCH",
        activate = function() network.voteRematch() end }
    end
  end
  if not panel then
    if rm.isOnline() and network.isMatch() then
      -- A ranked race has no rematch, so racing again is finding another.
      rows[#rows + 1] = { label = network.isRanked() and "RACE AGAIN" or "FIND ANOTHER", activate = findAnother }
    end
    -- Between races: the next one goes on the new car, or the host's new track.
    if rm.isOnline() and network.canChangeCar() and next(network.peers) then
      rows[#rows + 1] = { label = "CHANGE CAR", activate = open("car") }
    end
    if rm.isOnline() and network.canChangeRace() and next(network.peers) then
      rows[#rows + 1] = { label = "CHANGE TRACK", activate = open("track") }
    end
    rows[#rows + 1] = { label = rm.opts().fromEditor and "BACK TO EDITOR" or "QUIT TO MENU", activate = quitRace }
  end

  local order = race.order
  local w = math.min(sw - 16 * s, 300 * s)
  -- A phone's buttons are a thumb's height. If that leaves too little room, the
  -- finishing order closes up before the buttons shrink.
  local buttonH = ui.mobile and PHONE_ROW * s or 15 * s
  local buttons = #rows * buttonH + 6 * s
  local ranked = rm.isOnline() and network.isRanked()
  local ratingH = ranked and 11 * s or 0
  local rowH = math.min(13 * s, (sh - 8 * s - 52 * s - ratingH - buttons) / #order)
  local h = 52 * s + rowH * #order + ratingH + buttons
  local x, y = (sw - w) / 2, sh + ((sh - h) / 2 - sh) * ease
  ui.panel(x, y, w, h, 0.95)
  ui.kerb(x, y, w, 3 * s, s)

  local heading, headingColor = hud.finishHeading(race.player.place, race.player.timedOut)
  if #race.players > 1 then heading, headingColor = hud.splitHeading(race.players) end
  ui.text(heading, x, y + 12 * s, 12 * s, headingColor, "center", w)

  local listY = y + 36 * s
  for i, car in ipairs(order) do
    local ry = listY + (i - 1) * rowH
    if car.isPlayer then
      love.graphics.setColor(colors.marshal[1], colors.marshal[2], colors.marshal[3], 0.18)
      love.graphics.rectangle("fill", x + 6 * s, ry - 2 * s, w - 12 * s, rowH)
    end
    local name = car.setupText and (car.name .. "  " .. car.spec.name .. "  " .. car.setupText) or car.name
    ui.text(i .. "  " .. name, x + 10 * s, ry, 6 * s, colors.paint)
    -- The panel opens with the others still out there: they fill in as they finish.
    local t = car.finished and hud.formatTime(car.finishTime)
      or (car.retired and "LEFT THE RACE")
      or (race.phase == "finished" and "DID NOT FINISH" or "RACING")
    local seat = ranked and network.rated and network.rated.seats[car == race.player and network.slot or car.slot]
    if seat then t = menu.ratedText(seat, t) end
    ui.text(t, x, ry, 6 * s, colors.muted, "right", w - 10 * s)
  end
  if ranked then
    local line, color = menu.ratingLine()
    ui.text(line, x + 8 * s, listY + rowH * #order + 2 * s, 6 * s, color, "center", w - 16 * s)
  end

  -- No buttons until it lands, so a press meant for the car can't hit one.
  if slide < 1 then return end
  ui.list("results", rows, x + 8 * s, y + h - buttons + 4 * s, w - 16 * s, buttonH, 7 * s, s)
end

return menu
