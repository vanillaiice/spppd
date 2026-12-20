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
local hud = require("src.hud")
local audio = require("src.audio")
local radio = require("src.radio")
local music = require("src.music")
local network = require("src.network_manager")
local account = require("src.account")
local cheats = require("src.cheats")
local input = require("src.input")
local wheel = require("src.wheel")
local modes = require("src.modes")
local web = require("src.web")
local net = require("src.net_http")
local logShare = require("src.log_share")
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

local TIMES = { "day", "dusk", "night", "midnight" }
local TIME_NAMES = { day = "DAY", dusk = "DUSK", night = "NIGHT", midnight = "MIDNIGHT" }
local DIFFICULTIES = { "rookie", "pro", "ace" }
local DIFFICULTY_NAMES = { rookie = "ROOKIE", pro = "PRO", ace = "ACE" }
local ASSISTS = { "arcade", "sport", "sim" }
local ASSIST_NAMES = { arcade = "ARCADE", sport = "SPORT", sim = "SIM" }
local RULES = { "open", "clean" }
local RULE_NAMES = { open = "OPEN", clean = "CLEAN" }
local RULE_HINTS = {
  open = "Every lap counts, however you get round. Only CLEAN laps go on the lap board.",
  clean = "Off the road, a cut, a reset or a wreck voids the lap.",
}
local ASSIST_HINTS = {
  arcade = "Big grip and easy drifts. Hold the handbrake to slide.",
  sport = "Arcade grip and pace, less help: wilder handbrake slides, looser aids.",
  sim = "No traction or stability control. ABS stays on, except on racing cars.",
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
  return garage.byId(settings.car)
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
  local spec = garage.byId(settings[keys.car])
  return spec, currentColor(spec, settings[keys.hue])
end

menu.driverCar = driverCar
-- Driver i's handling: arcade, sport or sim.
function menu.driverMode(i)
  return settings[DRIVER_KEYS[i].assists]
end
menu.paintColor = currentColor
menu.PAINTS = PAINTS

-- Two at one screen: a desktop with a pad for the second, in a mode that has room
-- for two. Time trial is one driver's, against their own ghost.
function menu.canSplit(mode)
  mode = mode or settings.mode
  if ui.mobile or not modes.has(mode, "split") then return false end
  return #input.gamepads() >= 1
end

local function splitting(mode)
  return settings.players == 2 and menu.canSplit(mode)
end

function menu.splitting() return splitting() end

-- P1 or P2 on the car card, when two share the screen.
function menu.splitTag()
  return menu.screen == "setup" and splitting() and ("P" .. menu.driver) or nil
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

-- Where the focus goes on each screen as it opens, and where it was last.
local focusOn = {}

function menu.go(screen, focus)
  -- CONTROLS is a tab of SETTINGS.
  if screen == "controls" then
    screen = "settings"
    menu.settingsTab = menu.CONTROLS_TAB
  elseif screen == "settings" and menu.screen == "main" then
    menu.settingsTab = 1
  end
  -- The setup screen always opens on P1.
  if screen == "setup" then menu.driver = 1 end
  if menu.screen then focusOn[menu.screen] = ui.focusId end
  menu.screen = screen
  ui.focus[screen] = ui.focus[screen] or 1
  ui.newScreen(focus or focusOn[screen])
  ui.cancelPress()
  ui.cancelEditing()
  capture, note = nil, nil
end

-- Puts the focus on the row labelled label of this screen's list.
function menu.focusRow(label, list)
  ui.setFocus((list or menu.screen) .. "/" .. label)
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

-- QUICK RACE's own track and car, picked at random when the game opens, again
-- after every finished race, and on leaving a QUICK RACE however it ended. The race's laps, grid and time are the setup's.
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
  menu.quickRunning = extra.quick or false
  -- Where QUIT goes back to: the screen the race was started from, with what was
  -- focused there (START, as a rule). An online race goes back to ONLINE.
  if extra.online then
    menu.raceFrom = { screen = "online" }
  elseif not extra.fromEditor then
    menu.raceFrom = { screen = menu.screen or "main", focus = ui.focusId }
  end
  local mode = extra.online and (extra.mode or "race") or modes.get(settings.mode).id
  local kind = modes.get(mode)
  local entry, cityMap
  if kind.lot then
    entry = freestyleEntry()
    local m = not entry and not extra.online and freestyleMap()
    cityMap = m and mapCatalog.build(m) or nil
  else
    entry = extra.entry or currentEntry()
  end
  local player2, playerName
  -- Online, everyone drives the stock cars; here, each as it's tuned and dressed.
  local livery
  if not extra.online then spec, livery = settings.carFor(spec) end
  if not extra.online and not extra.fromEditor and splitting(mode) then
    local spec2, color2 = driverCar(2)
    local tuned2, livery2 = settings.carFor(spec2)
    player2 = { spec = tuned2, color = color2, name = "P2", livery = livery2,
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
    laps = extra.laps or (kind.laps == "choose" and settings.laps or 9999),
    opponents = kind.opponents and (kind.laps == "field" and math.max(1, settings.opponents) or settings.opponents) or 0,
    difficulty = settings.difficulty,
    time = extra.time or settings.time,
    fromEditor = extra.fromEditor,
    online = extra.online,
    rules = kind.records and settings.trialRules or nil,
    clock = kind.clock and settings.driftClock or nil,
    livery = livery,
    ghost = kind.records and not extra.fromEditor and menu.chosenGhost(entry) or nil,
    -- A look over the field before the lights (src/race_intro.lua).
    intro = not extra.online and not extra.fromEditor,
  })
  state.screen = "race"
end

-- Screens ------------------------------------------------------------------

-- What QUICK RACE starts.
local function mainRows()
  local rows = {
    { label = "QUICK RACE", activate = function()
        settings.mode = "race"
        local entry, spec = menu.quickPick()
        menu.startRace({ entry = entry, spec = spec, quick = true })
      end },
    { label = "PLAY", activate = function() menu.go("play") end },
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
  rows[#rows + 1] = { label = "CHANGELOG", activate = function()
      menu.changelogScroll = 0
      menu.go("changelog")
    end }
  rows[#rows + 1] = { label = "CREDITS", activate = function() menu.go("credits") end }
  -- Quitting a browser tab's game would leave a frozen page.
  if not web.on then rows[#rows + 1] = { label = "QUIT", activate = function() love.event.quit() end } end
  return rows
end

-- A row with a few choices. Besides the steps a list takes (left, right,
-- activate), it says its choices and which is picked, so the kit can show them
-- side by side. after, if given, runs after every change.
local function stepper(label, get, set, list, names, after)
  local function changed()
    save()
    if after then after() end
  end
  local function shift(d)
    set(cycle(list, get(), d))
    changed()
  end
  local choices = {}
  for i, v in ipairs(list) do choices[i] = names and names[v] or tostring(v) end
  return {
    label = label,
    value = function() return names and names[get()] or tostring(get()) end,
    left = function() shift(-1) end,
    right = function() shift(1) end,
    activate = function() shift(1) end,
    choices = choices,
    values = list,
    index = function()
      local now = get()
      for i, v in ipairs(list) do
        if v == now then return i end
      end
      return 1
    end,
    pick = function(i)
      set(list[i])
      changed()
    end,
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
    number = { min = low, max = high, get = function() return settings[key] end,
      set = function(v) settings[key] = v save() end },
  }
end

local function toggle(label, key)
  local function flip()
    settings[key] = not settings[key]
    save()
  end
  return { label = label, value = function() return settings[key] and "ON" or "OFF" end,
    left = flip, right = flip, activate = flip, toggle = function() return settings[key] end }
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
    ids[i] = spec.id
    names[spec.id] = spec.name
  end
  return stepper(label or "CAR", function() return garage.byId(settings[key]).id end, function(v)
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

local function handlingRow(label, key, changed)
  local row = stepper(label, function() return settings[key] end,
    function(v) settings[key] = v end, ASSISTS, ASSIST_NAMES, changed)
  row.hint = function() return ASSIST_HINTS[settings[key]] end
  return row
end

-- Picks whose car the rows under it set.
local function driverRow()
  return stepper("DRIVER", function() return menu.driver end,
    function(v) menu.driver = v end, { 1, 2 }, { "P1", "P2" })
end

-- A mode picked on PLAY: its setup.
function menu.pickMode(mode)
  settings.mode = mode.id
  if mode.radio then radio.scan() end
  menu.go("setup")
end

local function setupRows()
  local rows = {}
  local mode = modes.get(settings.mode).id
  local kind = modes.get(mode)
  rows[#rows + 1] = kind.lot and freestyleTrackRow() or trackRow()
  if menu.canSplit(mode) then
    rows[#rows + 1] = stepper("PLAYERS", function() return settings.players end,
      function(v) settings.players = v end, { 1, 2 })
    rows[#rows].hint = splitHint
  end
  local two = splitting(mode)
  if two then
    -- One driver's car, paint, handling and gearbox at a time.
    local keys = driverKeys(true)
    rows[#rows + 1] = driverRow()
    rows[#rows].hint = splitHint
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
  if kind.records then
    rows[#rows + 1] = stepper("RULES", function() return settings.trialRules end,
      function(v) settings.trialRules = v end, RULES, RULE_NAMES)
    rows[#rows].hint = function() return RULE_HINTS[settings.trialRules] end
    local entry = currentEntry()
    if entry.builtin then
      rows[#rows + 1] = { label = "LAP BOARD", value = function()
          local ghost = menu.chosenGhost(entry)
          return ghost and ("GHOST " .. ghost.name) or "VIEW"
        end, activate = function() menu.openBoard(entry) end,
        hint = "The best CLEAN laps here, from drivers everywhere. Pick one to race its ghost." }
    end
  end

  if kind.laps == "choose" then rows[#rows + 1] = lapsRow() end
  -- One out a lap needs someone to knock out, and sets the laps itself.
  local field = kind.laps == "field"
  if field and settings.opponents < 1 then settings.opponents = 1 end
  if kind.opponents then
    rows[#rows + 1] = numberStepper("OPPONENTS", "opponents", field and 1 or 0, config.OPPONENTS_MAX)
  end
  if kind.clock then
    local names = {}
    for _, t in ipairs(kind.clock) do names[t] = string.format("%d:%02d", math.floor(t / 60), t % 60) end
    rows[#rows + 1] = stepper("CLOCK", function() return settings.driftClock end,
      function(v) settings.driftClock = v end, kind.clock, names)
    rows[#rows].hint = "How long the run lasts. Each length keeps its own best score."
  end
  if field then
    rows[#rows + 1] = { label = "LAPS", disabled = true, value = function()
        return tostring(settings.opponents + (two and 1 or 0))
      end, hint = "One a car to knock out: the last one running wins." }
  end
  if kind.opponents then
    rows[#rows + 1] = stepper("DIFFICULTY", function() return settings.difficulty end,
      function(v) settings.difficulty = v end, DIFFICULTIES, DIFFICULTY_NAMES)
  end
  rows[#rows + 1] = timeRow()
  if not two then rows[#rows + 1] = handlingRow("HANDLING", "assists") end
  -- A phone's save folder is out of reach, so there's no way to fill it there.
  if kind.radio and not ui.mobile and not web.on then
    rows[#rows + 1] = stepper("RADIO", function() return settings.radioVolume end,
      function(v) settings.radioVolume = v end, VOLUMES, VOLUME_NAMES)
    rows[#rows + 1] = { label = "MUSIC FOLDER", value = function()
        local count = #radio.tracks
        return count == 1 and "1 SONG" or count .. " SONGS"
      end, activate = function() radio.openFolder() end, hint = MUSIC_HINT }
  end
  rows[#rows + 1] = { label = "START", activate = function() menu.startRace() end }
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

-- SETTINGS, in tabs. CONTROLS on the main menu used to be a screen of its own;
-- it's the CONTROLS tab now, and menu.go("controls") opens it.
local TOUCH_SIZES = { "small", "medium", "large" }
local TOUCH_SIZE_NAMES = { small = "SMALL", medium = "MEDIUM", large = "LARGE" }
local OPACITIES = { 0.25, 0.5, 0.75, 1 }
local OPACITY_NAMES = { [0.25] = "25%", [0.5] = "50%", [0.75] = "75%", [1] = "100%" }

local function hinted(row, hint)
  row.hint = hint
  return row
end

local function volumeRow()
  local function index()
    for i, v in ipairs(VOLUMES) do
      if math.abs(v - settings.volume) < 0.01 then return i - 1 end
    end
    return #VOLUMES - 1
  end
  local row = stepper("VOLUME", function() return settings.volume end, function(v)
    settings.volume = v
    audio.setVolume(v)
  end, VOLUMES, VOLUME_NAMES)
  row.choices = nil
  row.slider = { min = 0, max = #VOLUMES - 1, get = index, set = function(i)
      settings.volume = VOLUMES[i + 1]
      audio.setVolume(settings.volume)
      save()
    end, format = function(i) return VOLUME_NAMES[VOLUMES[i + 1]] end }
  return row
end

-- SHARE RACE LOGS: off unless turned on. Turning it off deletes what's waiting.
function menu.shareRow()
  local function flip()
    logShare.setOn(not settings.shareRaceLogs)
    save()
  end
  return hinted({ label = "SHARE RACE LOGS", value = function() return settings.shareRaceLogs and "ON" or "OFF" end,
    left = flip, right = flip, activate = flip, toggle = function() return settings.shareRaceLogs end },
    "Sends how you drive offline races to the server, to teach the bots. No name or account. See PRIVACY.")
end

function menu.settingsTabs()
  local audioRows = {
    volumeRow(),
    hinted(toggle("MUSIC", "music"), "The menu's own music."),
    stepper("SONG", function() return music.take() end, function(v)
      settings.musicTake = v
      music.setTake(v)
    end, music.ORDER, { a = music.TAKES.a.name, b = music.TAKES.b.name, c = music.TAKES.c.name }),
  }
  local view = {
    hinted(stepper("CAMERA", function() return settings.camera end, function(v) settings.camera = v end,
      { "chase", "fixed" }, { chase = "CHASE", fixed = "FIXED" }), "CHASE turns with the car. FIXED keeps north up."),
    stepper("ZOOM", function() return settings.zoom end, function(v) settings.zoom = v end,
      { "near", "mid", "far" }, { near = "NEAR", mid = "MID", far = "FAR" }),
    hinted(stepper("EFFECTS", function() return settings.quality end, function(v)
      settings.quality = v
      require("src.render.post").quality = v
    end, QUALITY, { high = "HIGH", low = "LOW" }), "LOW skips the glow and the heat haze, for a slower phone."),
  }
  -- A phone always fills the screen, and a browser has its own (F11).
  if not ui.mobile and not web.on then
    local flip = function()
      settings.fullscreen = not settings.fullscreen
      love.window.setFullscreen(settings.fullscreen, "desktop")
      save()
    end
    view[#view + 1] = { label = "FULLSCREEN", value = function() return settings.fullscreen and "ON" or "OFF" end,
      left = flip, right = flip, activate = flip, toggle = function() return settings.fullscreen end }
  end
  local hudRows = {
    stepper("UNITS", function() return settings.units end, function(v) settings.units = v end,
      { "kmh", "mph" }, { kmh = "KM/H", mph = "MPH" }),
    hinted(stepper("DASH", function() return settings.dashStyle end, function(v) settings.dashStyle = v end,
      { "bar", "round" }, { bar = "BAR", round = "ROUND" }), "BAR is a strip of rev lights with sticks for the pedals and boost. ROUND is a rev dial with a boost gauge."),
    toggle("MINIMAP", "minimap"),
    hinted(toggle("PACE NOTES", "paceNotes"), "Calls the next corner before you reach it."),
    toggle("SHOW FPS", "showFps"),
  }
  -- With touch controls up the car sits low in the middle.
  if ui.mobile then table.insert(hudRows, 3, menu.dashPlaceRow()) end
  local controls = {
    hinted(stepper("TOUCH CONTROLS", function() return settings.touch end,
      function(v) settings.touch = v end, { "auto", "on", "off" }, { auto = "AUTO", on = "ON", off = "OFF" }),
      "AUTO shows them after a touch and hides them for a key or a pad."),
    menu.touchSteerRow(),
    hinted(stepper("STEERING FEEL", function() return settings.touchFeel end,
      function(v) settings.touchFeel = v end, { "low", "medium", "high" }, { low = "LOW", medium = "MEDIUM", high = "HIGH" }),
      "How sharply touch steering answers. With TILT, how far to turn the phone."),
    menu.gasRow(),
    hinted(stepper("GEARBOX", function() return settings.gearbox end, function(v) settings.gearbox = v end,
      { "auto", "manual" }, { auto = "AUTO", manual = "MANUAL" }), "MANUAL adds shift buttons on a touch screen."),
    hinted({ label = "TOUCH LAYOUT", value = "EDIT", activate = function() menu.openTouchLayout() end },
      "Move, size and hide the touch controls, and set how big and see-through they are."),
    toggle("VIBRATION", "vibration"),
  }
  if not ui.mobile then controls[#controls + 1] = { label = "KEYBOARD", value = "CHANGE KEYS", activate = function() menu.go("keys") end } end
  controls[#controls + 1] = { label = "PAD", value = "CHANGE BUTTONS", activate = function() menu.go("pad") end }
  if not ui.mobile then
    controls[#controls + 1] = hinted({ label = "WHEEL", value = "SET UP", activate = function() menu.go("wheel") end },
      "A racing wheel and pedals. New and untested: tell us how it goes on Discord.")
  end
  if ui.mobile then controls[#controls + 1] = { label = "BUTTON LIST", activate = function() menu.go("buttons") end } end
  local more = {
    hinted(serverRow(), "Where online races and TRACKS ONLINE come from."),
    hinted(codeRow(), "Know a code? Type it here."),
    { label = "CHANGELOG", activate = function()
        menu.changelogScroll = 0
        menu.go("changelog")
      end },
    { label = "CREDITS", activate = function() menu.go("credits") end },
    { label = "PRIVACY & TERMS", activate = function() love.system.openURL(config.PRIVACY_URL) end },
  }
  if logShare.supported() then table.insert(more, 3, menu.shareRow()) end
  return {
    { label = "AUDIO", rows = audioRows }, { label = "VIEW", rows = view }, { label = "HUD", rows = hudRows },
    { label = "CONTROLS", rows = controls }, { label = "MORE", rows = more },
  }
end

menu.settingsTab = 1
menu.CONTROLS_TAB = 4

-- TILT only where the phone can feel it.
function menu.touchSteerRow()
  local tilts = require("src.tilt").available()
  local choices = tilts and { "stick", "buttons", "tilt" } or { "stick", "buttons" }
  return hinted(stepper("TOUCH STEERING", function()
      if settings.touchSteer == "tilt" and not tilts then return "buttons" end
      return settings.touchSteer
    end, function(v) settings.touchSteer = v end, choices,
    { stick = "STICK", buttons = "BUTTONS", tilt = "TILT" }),
    tilts and "TILT turns the phone like a wheel. It's new and untested: tell us how it goes on Discord."
      or "A stick under the left thumb, or left and right buttons.")
end

-- GAS & BRAKE: AUTO GAS drives for you; PEDALS gives a gas and a brake pedal a
-- thumb can press both of.
function menu.gasRow()
  return hinted(stepper("GAS & BRAKE", function() return settings.autoGas and "auto" or "pedals" end,
    function(v) settings.autoGas = v == "auto" end, { "auto", "pedals" }, { auto = "AUTO GAS", pedals = "PEDALS" }),
    "AUTO GAS drives the gas for you. PEDALS gives you a gas and a brake; a thumb across both presses both.")
end

function menu.dashPlaceRow()
  return hinted(stepper("DASH PLACE", function() return settings.dashPlace end,
    function(v) settings.dashPlace = v end, { "top", "bottom" }, { top = "TOP", bottom = "BOTTOM" }),
    "Where the dash goes with touch controls up. At the BOTTOM it can hide the car.")
end

-- TOUCH LAYOUT's SIZE and OPACITY, for every control at once, and where the dash goes.
function menu.touchLookRows()
  return {
    menu.dashPlaceRow(),
    stepper("SIZE", function() return settings.touchSize end,
      function(v) settings.touchSize = v end, TOUCH_SIZES, TOUCH_SIZE_NAMES),
    stepper("OPACITY", function() return settings.touchOpacity end,
      function(v) settings.touchOpacity = v end, OPACITIES, OPACITY_NAMES),
  }
end

-- TOUCH LAYOUT from SETTINGS: it goes back to CONTROLS.
function menu.openTouchLayout()
  require("src.menus.touch_layout").open(function() menu.go("controls", "settings/CONTROLS/TOUCH LAYOUT") end)
  menu.go("touchlayout")
end

-- Every row of every tab, as one list, for tests and for anything that looks a
-- setting up by its label.
local function settingsRows()
  local rows = {}
  for _, tab in ipairs(menu.settingsTabs()) do
    for _, row in ipairs(tab.rows) do rows[#rows + 1] = row end
  end
  return rows
end

local function controlsRows()
  return menu.settingsTabs()[menu.CONTROLS_TAB].rows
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
-- A wheel's button set a row; the pad press SDL sends with it, if the wheel is
-- also a pad to it, mustn't work the menu too.
local wheelTook = false
local WHEEL_TIME = 10  -- seconds a wheel row waits: a pedal is pressed and let go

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
      id = name,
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
  capture, wheelTook = nil, false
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
  if wheelTook then return true end
  if not capture then return false end
  -- A wheel row is answered by the wheel, through menu.takeWheelButton.
  if capture.kind == "wheel" then return true end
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

local AXIS_NAMES = { steer = "STEERING", gas = "GAS", brake = "BRAKE" }

-- A joystick's button pressed while a wheel row waits for one.
function menu.takeWheelButton(joystick, button)
  if not capture or capture.kind ~= "wheel" then return false end
  if AXIS_NAMES[capture.action] then return true end
  wheel.setButton(capture.action, joystick, button)
  if not wheel.config().name then wheel.config().name = joystick:getName() end
  capture, wheelTook = nil, true
  settings.save()
  ui.played = "select"
  return true
end

-- True when the key that made this text was taken by a waiting row.
function menu.textTaken()
  return textTaken
end

local function updateRemap(dt)
  textTaken, wheelTook = false, false
  if capture and capture.watch then
    local w = capture.watch
    local b = wheel.step(w, dt)
    if not b and capture.age + dt > WHEEL_TIME then b = wheel.giveUp(w) end
    if b then
      wheel.setAxis(capture.action, b, w.name)
      settings.save()
      ui.played = "select"
      say(AXIS_NAMES[capture.action] .. " SET")
      capture = nil
    end
  end
  if capture then
    capture.age = capture.age + dt
    if capture.age > (capture.kind == "wheel" and WHEEL_TIME or CAPTURE_TIME) then capture = nil end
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

-- A wheel's rows: its axes as they read now, so turning it shows it works.
local function startWheel(action)
  if not wheel.device() then
    say("PLUG IN A WHEEL FIRST")
    return
  end
  capture = { kind = "wheel", action = action, age = 0, watch = AXIS_NAMES[action] and wheel.watch(action) or nil }
  note = nil
end
menu.startWheel = startWheel

local function axisValue(kind)
  if waiting("wheel", kind) then return kind == "steer" and "TURN IT RIGHT" or "PRESS IT DOWN, LET GO" end
  local b = wheel.bind(kind)
  if not b then return "NOT SET" end
  local now = wheel[kind]()
  if not now then return "AXIS " .. b.axis .. ", UNPLUGGED" end
  local pct = math.floor(math.abs(now) * 100 + 0.5)
  if kind == "steer" then
    return string.format("AXIS %d  %d%%%s", b.axis, pct, now > 0 and " R" or (now < 0 and " L" or ""))
  end
  return string.format("AXIS %d  %d%%", b.axis, pct)
end

local RANGE_NAMES = { [1] = "100%", [0.75] = "75%", [0.5] = "50%", [0.33] = "33%", [0.25] = "25%" }

local function wheelRows()
  local rows = {
    { label = "DEVICE", disabled = true, value = function()
        local j = wheel.device()
        return j and j:getName():upper():sub(1, 28) or "NONE PLUGGED IN"
      end },
    hinted({ label = "STEERING", value = function() return axisValue("steer") end,
      activate = function() startWheel("steer") end }, "Pick it, then turn the wheel to the right."),
    hinted(stepper("STEER RANGE", wheel.range, wheel.setRange, wheel.RANGES, RANGE_NAMES),
      "How much of the wheel's turn gives full lock. Less is quicker."),
    hinted({ label = "GAS", value = function() return axisValue("gas") end,
      activate = function() startWheel("gas") end }, "Pick it, press the pedal all the way, then let go."),
    hinted({ label = "BRAKE, REVERSE", value = function() return axisValue("brake") end,
      activate = function() startWheel("brake") end }, "Pick it, press the pedal all the way, then let go."),
  }
  for _, action in ipairs(wheel.ACTIONS) do
    rows[#rows + 1] = { label = ACTION_LABELS[action], value = function()
        if waiting("wheel", action) then return "PRESS A BUTTON" end
        local b = wheel.buttonFor(action)
        return b and "BUTTON " .. b.button or "NONE"
      end, activate = function() startWheel(action) end }
  end
  rows[#rows + 1] = { label = "RESET WHEEL", activate = function()
    wheel.reset()
    settings.save()
    say("WHEEL RESET")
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
  return { car = currentCar().id, paint = settings.hue, handling = settings.assists, gearbox = settings.gearbox }
end

-- CHANGE CAR in a room or between races: the same rows as the ONLINE screen,
-- and each change goes straight to the others.
local function sendSelf() network.setMe(onlineSelf()) end

local function carChangeRows(done)
  local handling = handlingRow("HANDLING", "assists", sendSelf)
  local gearbox = stepper("GEARBOX", function() return settings.gearbox end, function(v) settings.gearbox = v end,
    { "auto", "manual" }, { auto = "AUTO", manual = "MANUAL" }, sendSelf)
  return { carRow(nil, nil, sendSelf), paintRow(nil, nil, sendSelf), handling, gearbox,
    { label = "DONE", activate = done } }
end

-- CHANGE TRACK, for the host of a room: the race goes to the others on DONE.
-- What a hosted room can race. ELIMINATION sets its own laps, so LAPS goes.
local ONLINE_MODES, ONLINE_MODE_NAMES = { "race", "elimination" }, { race = "RACE", elimination = "ELIMINATION" }

local function onlineMode()
  return ONLINE_MODE_NAMES[settings.onlineMode] and settings.onlineMode or "race"
end

local function onlineModeRow()
  local row = stepper("MODE", onlineMode, function(v) settings.onlineMode = v end, ONLINE_MODES, ONLINE_MODE_NAMES)
  row.hint = function() return modes.get(onlineMode()).sub end
  return row
end

-- The host's race rows: MODE, TRACK, LAPS unless the mode sets them, and TIME.
local function hostRaceRows()
  local rows = { onlineModeRow(), trackRow() }
  if modes.get(onlineMode()).laps == "choose" then rows[#rows + 1] = lapsRow() end
  rows[#rows + 1] = timeRow()
  return rows
end

local function hostRace()
  local entry = currentEntry()
  return { def = entry.def, title = entry.title, laps = settings.laps, time = settings.time, mode = onlineMode() }
end

local function trackChangeRows(done)
  local rows = hostRaceRows()
  rows[#rows + 1] = { label = "DONE", activate = function()
      local ok, message = network.changeRace(hostRace())
      if ok == false and message then network.message = message end
      done()
    end }
  return rows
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
      ui.newScreen()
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
      if startable and not menu.startable then menu.focusRow("START RACE", "online") end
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
    handlingRow("HANDLING", "assists"),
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
  return { id = label, label = confirming == label and again or label, disabled = account.busy ~= nil, activate = function()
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
  local rows = hostRaceRows()
  rows[#rows + 1] = { label = "START ROOM", activate = function() menu.connect("host") end }
  rows[#rows + 1] = { label = "BACK", activate = function() menu.go("online") end }
  return rows
end
menu.hostRows = hostRows

function menu.connect(role)
  local race
  -- Every room gets a fresh code, so a host never has to think of one.
  if role == "host" then
    network.roomCode = network.generateCode()
    race = hostRace()
  end
  local host, port = settings.serverAddress()
  network.connect(host, port, role, network.roomCode, onlineSelf(), race)
  menu.go("online", "online/CANCEL")
end

-- Looks for a race with whoever else is looking: no code, and the server picks.
function menu.quickMatch()
  local host, port = settings.serverAddress()
  network.queue(host, port, onlineSelf())
  menu.go("online", "online/CANCEL")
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
  menu.go("online", "online/CANCEL")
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
  play = { rows = function() return require("src.menus.play").rows(menu.pickMode) end },
  wheel = { rows = wheelRows },
  online = { rows = onlineRows },
  profile = { rows = profileRows },
  host = { rows = hostRows },
  tracks = { rows = tracksRows },
  mytracks = { rows = myTracksRows },
  board = { rows = boardRows },
  rankings = { rows = rankingsRows },
}

-- A screen's rows as they stand. BACK is in every screen's header, so BACK rows
-- are left out.
function menu.rows(screen)
  local rows = SCREENS[screen].rows()
  local kept = {}
  for _, row in ipairs(rows) do
    if row.label ~= "BACK" then kept[#kept + 1] = row end
  end
  return kept
end

-- The on-screen controls, for a phone. Keys and pad buttons have screens of
-- their own, where they can be changed.
local function touchRows()
  local pedals = not settings.autoGas
  local gas = pedals and "GAS PEDAL" or "AUTO"
  local rows
  if require("src.touch").tilt() then
    rows = {
      { "STEER", "TURN THE PHONE" }, { "ACCELERATE", gas },
      { "BRAKE, REVERSE", pedals and "BRAKE PEDAL" or "HOLD BRAKE, LEFT" },
    }
  elseif settings.touchSteer ~= "stick" then
    rows = {
      { "STEER", "LEFT, RIGHT" }, { "ACCELERATE", gas }, { "BRAKE, REVERSE", pedals and "BRAKE PEDAL" or "HOLD BRAKE" },
    }
  else
    rows = {
      { "STEER", "STICK" }, { "ACCELERATE", pedals and "GAS PEDAL, OR STICK UP" or "AUTO" },
      { "BRAKE, REVERSE", pedals and "BRAKE PEDAL" or "STICK DOWN" },
    }
  end
  rows[#rows + 1] = { "DRIFT", "HOLD DRIFT" }
  rows[#rows + 1] = { "BOOST", "TAP BOOST" }
  if settings.gearbox == "manual" then rows[#rows + 1] = { "SHIFT GEARS", "DOWN LEFT, UP RIGHT" } end
  if pedals then rows[#rows + 1] = { "GAS AND BRAKE AT ONCE", "THUMB ACROSS BOTH PEDALS" } end
  rows[#rows + 1] = { "LIGHTS, HORN, RESET, PAUSE", "TOP RIGHT" }
  return rows
end

function menu.buttonRows()
  return touchRows()
end

menu.changelogScroll = 0  -- how far down CHANGELOG is, in units

-- What each screen is drawn by: src/menus/.
local function screens() return require("src.menus.screens") end
local DRAW = {
  main = function(...) require("src.menus.main").draw(...) end,
  setup = function(...) require("src.menus.setup").draw(...) end,
  play = function(...) require("src.menus.play").draw(...) end,
  host = function(...) require("src.menus.setup").drawHost(...) end,
  online = function(...) require("src.menus.online").draw(...) end,
  settings = function(...) screens().settings(...) end,
  keys = function(...) screens().keys(...) end,
  pad = function(...) screens().pad(...) end,
  wheel = function(...) screens().wheel(...) end,
  buttons = function(...) screens().buttons(...) end,
  profile = function(...) screens().profile(...) end,
  tracks = function(...) screens().tracks(...) end,
  mytracks = function(...) screens().mytracks(...) end,
  board = function(...) screens().board(...) end,
  rankings = function(...) screens().rankings(...) end,
  changelog = function(...) screens().changelog(...) end,
  credits = function(...) screens().credits(...) end,
  touchlayout = function(m, w, h, s)
    local race = rm.race()
    require("src.menus.touch_layout").draw(m, w, h, s, race and race.player)
  end,
}

-- Where BACK goes from each screen; anywhere not listed goes to the main menu.
local UP = { play = "main", setup = "play", host = "online", profile = "online", buttons = "controls", keys = "controls", pad = "controls", wheel = "controls",
  mytracks = "tracks", board = "setup", rankings = "online" }

-- Back from the screen showing: the header's BACK, Escape, a pad's B and
-- Android's back button all come here.
function menu.back()
  local screen = menu.screen
  if screen == "main" then
    require("src.menus.main").back()
    return
  end
  if screen == "online" and require("src.menus.online").back(menu) then return end
  if screen == "touchlayout" then
    require("src.menus.touch_layout").cancel()
    return
  end
  if screen == "online" then network.disconnect() end
  if screen == "profile" then account.cancel() end
  if screen == "tracks" then
    leaveTracks()
    return
  end
  menu.go(UP[screen] or "main")
end

-- What the menu said for a moment (say), and its colour.
function menu.noteText()
  if note then return note.text, colors.kerb end
end

menu.remapTitle = function(plain) return remapTitle(plain) end
menu.boardState = function() return board end
menu.ranksState = function() return ranks end
menu.TIME_NAMES = TIME_NAMES

-- The demo race fills the screen; the menu itself keeps clear of a notch.
-- A new screen fades in and rises into place over SCREEN_IN seconds. It's drawn
-- into a canvas for that long only, so the rest of the time costs nothing, and
-- only the picture moves: a press lands where it always would.
local SCREEN_IN, SCREEN_RISE = 0.2, 10
local shownScreen, shownAt
local screenCanvas

local function transitionCanvas(w, h)
  if not love.graphics.newCanvas then return nil end
  if not screenCanvas or screenCanvas:getWidth() ~= w or screenCanvas:getHeight() ~= h then
    local ok, canvas = pcall(love.graphics.newCanvas, w, h)
    screenCanvas = ok and canvas or nil
  end
  return screenCanvas
end

function menu.draw(fullW, fullH)
  rm.drawScene(fullW, fullH)
  local now = love.timer.getTime()
  if menu.screen ~= shownScreen then shownScreen, shownAt = menu.screen, now end
  local age = now - shownAt
  local canvas = age < SCREEN_IN and transitionCanvas(fullW, fullH)
  local before
  if canvas then
    before = love.graphics.getCanvas()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
  end
  menu.drawScreen(fullW, fullH)
  if canvas then
    love.graphics.setCanvas(before)
    local k = require("src.ui.motion").out(age, SCREEN_IN)
    love.graphics.push()
    love.graphics.origin()
    love.graphics.setColor(k, k, k, k)
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.draw(canvas, 0, math.floor((1 - k) * SCREEN_RISE * ui.scale(fullW, fullH)))
    love.graphics.setBlendMode("alpha")
    love.graphics.pop()
  end
end

function menu.drawScreen(fullW, fullH)
  ui.inSafeArea(fullW, fullH, function(w, h)
    local s = ui.scale(w, h)
    -- A click or tap anywhere lets go of a waiting key or pad row, and does
    -- nothing else.
    if (menu.screen == "keys" or menu.screen == "pad" or menu.screen == "wheel") and capture and ui.clicked then
      capture = nil
      ui.clicked = false
    end
    local screen = menu.screen
    DRAW[screen](menu, w, h, s)
    if menu.screen == screen and ui.consumeBack() then menu.back() end
  end)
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
    entry = entry, laps = cfg.laps, time = TIME_NAMES[cfg.time] and cfg.time or "day", mode = cfg.mode,
    online = { slot = cfg.slot, peers = peers, startIn = network.startIn,
      setup = setupText(settings.assists, settings.gearbox) },
  })
  network.raceLoaded()
end

-- Pause and results overlays ---------------------------------------------------

local RESULTS_SLIDE = 0.3

local function quitRace()
  local opts = rm.race() and rm.opts()
  local fromEditor = opts and opts.fromEditor
  if rm.isFinished() or menu.quickRunning then menu.rollQuick() end
  menu.quickRunning = false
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
    local from = menu.raceFrom
    if from and from.screen ~= "main" then menu.go(from.screen, from.focus) end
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
  menu.go("online", "online/CANCEL")
end

-- The other drivers, to vote one out of a quick match. Two votes remove them.
local function voteRows()
  local rows = {}
  for i, peer in ipairs(network.peerList()) do
    local spec = peer.car and garage.byId(peer.car)
    local voted = network.hasVotedOut(peer.slot)
    rows[#rows + 1] = {
      label = network.nameOf(peer.slot) .. "  " .. (spec and spec.name or "..."),
      value = voted and function() return "VOTED" end or nil,
      disabled = voted,
      id = tostring(i),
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
  local spec, color = driverCar(index)
  local tuned, livery = settings.carFor(spec)
  rm.swapCar(index, tuned, color, livery)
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

-- The pause menu's rows, and what it says over them.
function menu.pauseRows()
  local fromEditor = rm.opts().fromEditor
  local canVote = rm.isOnline() and network.canVoteOut()
  if not canVote then menu.voting = false end
  if menu.voting then return voteRows(), "VOTE OUT", "vote" end
  local rows = {
    { label = "RESUME", primary = true, activate = function() rm.setPaused(false) end },
  }
  if not rm.isOnline() then
    rows[#rows + 1] = { label = "RESTART", activate = function() rm.restart() end }
  end
  -- After RESTART, so RESUME and RESTART stay where hands know them.
  pauseCarRows(rows)
  if canVote then
    rows[#rows + 1] = { label = "VOTE OUT", activate = function()
      menu.voting = true
      ui.newScreen("vote/" .. (network.peerList()[1] and "1" or "BACK"))
    end }
  end
  -- Offline, where the race waits: the controls can be moved mid-race.
  if not rm.isOnline() and require("src.touch").shown() then
    rows[#rows + 1] = { label = "TOUCH LAYOUT", activate = function()
      menu.touchEditing = true
      require("src.menus.touch_layout").open(function()
        menu.touchEditing = false
        ui.newScreen("pause/TOUCH LAYOUT")
      end)
    end }
  end
  rows[#rows + 1] = { label = fromEditor and "BACK TO EDITOR" or "QUIT TO MENU", activate = quitRace }
  -- An online race can't stop for one player, and their car is coasting.
  return rows, rm.isOnline() and "RACE STILL RUNNING" or "PAUSED", "pause"
end

function menu.drawPause(sw, sh)
  require("src.menus.overlays").pause(menu, sw, sh)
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

-- The buttons under the results: race again, the online choices, and out.
function menu.resultsRows()
  local rows = {}
  local panel = rm.isOnline() and menu.resultsPanel
  if panel and (not network.canChangeCar() or (panel == "track" and not network.canChangeRace())) then
    panel, menu.resultsPanel = nil, nil
  end
  local function close()
    menu.resultsPanel = nil
    ui.newScreen()
  end
  local function open(which)
    return function()
      menu.resultsPanel = which
      ui.newScreen()
    end
  end
  if panel and ui.nav.back then
    ui.nav.back = nil
    close()
    panel = nil
  end
  if panel == "car" then
    return carChangeRows(close), "car"
  elseif panel == "track" then
    return trackChangeRows(close), "track"
  elseif not rm.isOnline() then
    rows[1] = { label = "RACE AGAIN", primary = true, activate = function() rm.restart() end }
  elseif network.canRematch() then
    local voted, total = network.rematchCount()
    if network.hasVoted() then
      rows[1] = { label = string.format("WAITING %d/%d", voted, total), disabled = true }
    else
      rows[1] = { label = voted > 0 and string.format("REMATCH %d/%d", voted, total) or "REMATCH", primary = true,
        activate = function() network.voteRematch() end }
    end
  end
  if rm.isOnline() and network.isMatch() then
    -- A ranked race has no rematch, so racing again is finding another.
    rows[#rows + 1] = { label = network.isRanked() and "RACE AGAIN" or "FIND ANOTHER", primary = #rows == 0,
      activate = findAnother }
  end
  -- Between races: the next one goes on the new car, or the host's new track.
  if rm.isOnline() and network.canChangeCar() and next(network.peers) then
    rows[#rows + 1] = { label = "CHANGE CAR", activate = open("car") }
  end
  if rm.isOnline() and network.canChangeRace() and next(network.peers) then
    rows[#rows + 1] = { label = "CHANGE TRACK", activate = open("track") }
  end
  rows[#rows + 1] = { label = rm.opts().fromEditor and "BACK TO EDITOR" or "QUIT TO MENU", activate = quitRace }
  return rows
end

menu.RESULTS_SLIDE = RESULTS_SLIDE

function menu.drawResults(sw, sh)
  require("src.menus.overlays").results(menu, sw, sh)
end

return menu
