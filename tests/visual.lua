-- Scripted screenshots for checking the look: `love . --visual <scene> <out>`.
local state = require("src.state")
local rm = require("src.race_manager")
local menu = require("src.menu")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local settings = require("src.settings")
local input = require("src.input")
local ui = require("src.ui")

-- Focuses the nth row of a screen's list, as keys would.
local function focusNth(screen, n)
  local menu = require("src.menu")
  local rows = menu.rows(screen)
  local row = rows[math.min(n, #rows)]
  if row then ui.setFocus(require("src.menus.common").rowId(screen, row)) end
end

local visual = {}

local function race(opts)
  -- The car the settings name, so the pause menu's CAR row says the one on the road.
  settings.car = (opts.spec or garage[3]).id
  rm.start({
    mode = opts.mode or "race", entry = opts.track and catalog.find(opts.track), spec = opts.spec or garage[3],
    laps = opts.laps or 3, opponents = opts.opponents or 5, difficulty = opts.difficulty or "pro", time = opts.time or "day",
    startDelay = opts.startDelay or 0.2, seed = opts.seed or 3, assist = opts.assist or "sport", clock = opts.clock,
    intro = opts.intro,
  })
  state.screen = "race"
end

local function autopilot()
  local AI = require("src.ai_controller")
  local r = rm.race()
  r.player.driver = AI.new(r.track, r.player, { skill = 0.92 })
end

-- Round and round on the lot, which has no line for the AI to follow.
local function circle()
  rm.race().player.driver = { update = function(_, c) c.input.throttle, c.input.steer = 0.6, 0.5 end }
end

-- The autopilot, tapping the handbrake for 0.3 s (hold) into every corner tighter than
-- 30 m (radius): it throws the car sideways, as a drifter would. With gas, it stays
-- flat out for that many seconds after, to hold the slide.
local function handbrakeTaps(radius, hold, gas)
  local r = rm.race()
  local ai, t = r.player.driver, r.track
  local M = require("src.config").METER
  local tapped, tap, flat = nil, 0, 0
  r.player.driver = { update = function(self, car, rc, dt)
    ai:update(car, rc, dt)
    local i = car.trackIndex or 1
    local corner
    for k = 4, 14 do
      local s = t.samples[(i + k - 1) % t.count + 1]
      if math.abs(s.k) > 1 / ((radius or 30) * M) then corner = (i + k - 1) % t.count + 1 break end
    end
    local speed = car:getSpeed()
    if corner and tapped ~= corner and math.abs(corner - (tapped or -99)) > 20 and speed > 16 then
      tapped, tap, flat = corner, hold or 0.3, gas or 0
    end
    if tap > 0 then
      tap = tap - dt
      car.input.handbrake, car.input.brake = true, 0
    elseif flat > 0 then
      flat = flat - dt
      car.input.throttle, car.input.brake = 1, 0
    end
  end }
end

-- Lay the game out as a phone would. Pair with SPPPD_SIZE=800x360.
-- SPPPD_GEARBOX=manual adds the shift buttons, and SPPPD_TOUCHSIZE (small, large)
-- and SPPPD_OPACITY (0.25 to 1) set the touch controls' size and opacity.
local function phone()
  ui.mobile = true
  settings.touch = "auto"
  settings.gearbox = os.getenv("SPPPD_GEARBOX") or "auto"
  settings.touchSize = os.getenv("SPPPD_TOUCHSIZE") or "medium"
  settings.touchOpacity = tonumber(os.getenv("SPPPD_OPACITY")) or 1
  require("src.touch").active = true
end

-- Two at one screen, both on autopilot, with a pretend pad for the second:
-- SPPPD_MODE=freestyle for the lot (with SPPPD_TRACK, that circuit), SPPPD_TIME and
-- SPPPD_TRACK as elsewhere.
local function split()
  local pad = { isConnected = function() return true end, getID = function() return 99 end,
    getGamepadAxis = function() return 0 end, isVibrationSupported = function() return false end }
  local mode = os.getenv("SPPPD_MODE") or "race"
  rm.start({
    mode = mode,
    entry = (mode ~= "freestyle" or os.getenv("SPPPD_TRACK")) and catalog.find(os.getenv("SPPPD_TRACK") or "mirage") or nil,
    spec = garage[3], color = { 0.78, 0.07, 0.09 }, laps = 3, opponents = mode == "race" and 4 or 0,
    difficulty = "pro", time = os.getenv("SPPPD_TIME") or "day", startDelay = 0.2, seed = 3, assist = "sport",
    playerName = "P1", player2 = { spec = garage.byId("muscle_monster"), color = { 0.07, 0.2, 0.62 }, name = "P2" },
    readers = { input.reader(true, nil), input.reader(false, pad) },
  })
  state.screen = "race"
  local AI = require("src.ai_controller")
  local r = rm.race()
  for i, car in ipairs(r.players) do
    if car.drift then car.drift.total, car.drift.combo, car.drift.chain = 4210 * i, 830, i + 1 end
  end
  for i, car in ipairs(r.players) do
    if mode == "race" then
      car.driver = AI.new(r.track, car, { skill = 0.92 - i * 0.02 })
    else
      car.driver = { update = function(_, c)
        c.input.throttle, c.input.steer = 1, i == 1 and -0.9 or 0.9
        c.input.handbrake = (love.timer.getTime() * 2 + i) % 1 < 0.2
      end }
    end
  end
end

-- Race setup with a pad plugged in and two players chosen.
local function splitSetup()
  local pad = { isConnected = function() return true end, getID = function() return 99 end,
    getName = function() return "Xbox Wireless Controller" end }
  input.gamepads = function() return { pad } end
  settings.players, settings.car2, settings.hue2 = 2, "muscle_monster", 6
  menu.enter()
  settings.mode = os.getenv("SPPPD_MODE") or "race"
  menu.go("setup")
  -- Whose rows show: SPPPD_DRIVER=2 for P2's.
  menu.driver = tonumber(os.getenv("SPPPD_DRIVER")) or 1
  ui.setFocus("setup/driver")
end

-- PROFILE without a driver, or with one, its recovery code showing and just copied
-- (the fullest it gets). Nothing is sent: the driver is written straight to a file
-- of the scene's own.
local function profile(signedIn)
  local account = require("src.account")
  account.FILE = "visual-account.lua"
  love.filesystem.remove(account.FILE)
  if signedIn then
    love.filesystem.write(account.FILE, "return " .. settings.serialize({ [settings.server] = {
      id = 1042, name = "SPEED_DEMON1", key = account.base64url(account.randomBytes(16)),
      recovery = account.base64url(account.randomBytes(16)) } }))
  end
  account.load()
  account.profile = signedIn and { since = "2026-11-07", devices = 2 } or nil
  menu.enter()
  menu.showCode = signedIn
  if signedIn then account.message = require("src.text")("account.copied") end
  menu.go("profile")
end

-- TRACKS ONLINE with a list in it: the built-ins as if sent in (so they show
-- GOT), and more of them renamed (GET), enough to scroll. Nothing is fetched.
local function tracksOnline()
  local online = require("src.tracks.online")
  local Track = require("src.sim.track")
  local list = {}
  for round = 1, 3 do
    for _, entry in ipairs(catalog.builtin()) do
      local track = Track.new(entry.def)
      local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
      for _, p in ipairs(track.samples) do
        minX, minY = math.min(minX, p.x), math.min(minY, p.y)
        maxX, maxY = math.max(maxX, p.x), math.max(maxY, p.y)
      end
      local span = math.max(maxX - minX, maxY - minY)
      local outline = {}
      for i = 1, #track.samples, math.max(1, math.floor(#track.samples / 80)) do
        local p = track.samples[i]
        outline[#outline + 1] = { 50 + (p.x - (minX + maxX) / 2) / span * 100, 50 + (p.y - (minY + maxY) / 2) / span * 100 }
      end
      local _, hash = catalog.fingerprint(entry.def)
      list[#list + 1] = {
        id = #list + 1, title = round == 1 and entry.title or (entry.title .. " " .. round),
        author = round == 1 and "SPPPD" or "XOROZ", theme = entry.def.theme, metres = math.floor(track.length / 12),
        added = "2026-11-18", outline = outline, def = entry.def, hash = round == 1 and hash or ("x" .. #list),
      }
    end
  end
  online.tracks, online.status = list, "ready"
  online.open = function() end
  require("src.net_http").available = function() return true end
  menu.enter()
  menu.openTracks()
  focusNth("tracks", tonumber(os.getenv("SPPPD_FOCUS")) or 12)
end

-- A lap board for BOAT, made up, with nothing fetched. SPPPD_FOCUS picks a row.
local BOARD_NAMES = { "SPEED_DEMON1", "XOROZ", "ALICE", "BOB", "TOFU_KING", "ZOOMER", "DRIFTA", "NOVA", "K1", "LATEBRAKER",
  "SUNDAY", "RX7FAN" }
local function lapBoard()
  local laps = require("src.laps")
  laps.board = function(_, car, done)
    local rows = {}
    for i, name in ipairs(BOARD_NAMES) do
      local spec = garage[(i * 5) % #garage + 1]
      rows[i] = { id = i, place = i, name = name, car = car ~= "" and car or spec.id, ms = 38000 + i * 731,
        time = (38000 + i * 731) / 1000, handling = i % 3 == 0 and "sim" or "arcade",
        gearbox = i % 2 == 0 and "manual" or "auto", date = "2026-12-0" .. (i % 6 + 1) }
    end
    done({ rows = rows, drivers = 31 })
    return function() end
  end
  require("src.net_http").available = function() return true end
  settings.mode, settings.track, settings.trialRules = "trial", "boat", "clean"
  menu.enter()
  menu.openBoard(catalog.find("boat"))
  focusNth("board", tonumber(os.getenv("SPPPD_FOCUS")) or 3)
end

-- A ghost round BOAT a little ahead of the car: its line, at a steady pace.
local function boardGhost()
  local track = require("src.sim.track_store").entry(catalog.find("boat"))
  local frames, step = {}, 20 * 12 / 15  -- 20 m/s
  local s, n = 0, #track.samples
  for _ = 1, 15 * 30 do
    local i = math.floor(s / track.length * n) % n + 1
    local p, q = track.samples[i], track.samples[i % n + 1]
    frames[#frames + 1] = p.x
    frames[#frames + 1] = p.y
    frames[#frames + 1] = math.atan2(q.y - p.y, q.x - p.x)
    s = s + step
  end
  return { track = "boat", name = "XOROZ", frames = frames, hz = 15, car = "wedge", time = 30 }
end

local function trialSetupWithGhost()
  lapBoard()
  local laps = require("src.laps")
  laps.ghost = function(_, done) local g = boardGhost() done(g.frames, g.hz, g.car) return function() end end
  -- As if XOROZ's lap was picked off the board.
  menu.rows("board")[3].activate()
  ui.setFocus("setup/laps")
end

-- RANKINGS, made up, with nothing fetched, as RACER7 placed 23rd.
local function rankingsScreen()
  local rankings = require("src.rankings")
  rankings.top = function(done)
    local rows = {}
    for i, name in ipairs(BOARD_NAMES) do
      if i <= rankings.TOP_ROWS then rows[i] = { rank = i, name = name, rating = 1500 - i * 37, races = 40 - i, wins = 12 - i, car = "rocket" } end
    end
    done({ rows = rows, drivers = 214 })
    return function() end
  end
  rankings.driver = function(_, done)
    done({ rating = 1032, rank = 23, races = 17, placement = 5, wins = 3, podiums = 8 })
    return function() end
  end
  require("src.net_http").available = function() return true end
  require("src.account").driver = function() return { id = 1007, name = "RACER7", key = "", recovery = "" } end
  menu.enter()
  menu.go("online")
  menu.openRankings()
end

-- A ranked race's results, as if online: the relay has rated it.
local function rankedResults()
  race({ track = "boat", time = "day", opponents = 3 })
  autopilot()
  local network = require("src.network_manager")
  rm.isOnline = function() return true end
  network.match, network.slot, network.status = { kind = "ranked", votes = {}, picks = {}, ready = {} }, 1, "racing"
  network.rated = network.unpackRated("1|1:2:1016:16:ok,2:1:1270:12:ok,3:3:988:-9:ok,4:4:941:-19:dnf|")
end

local function room()
  local network = require("src.network_manager")
  settings.seenOnlineNotes = true
  network.status, network.role, network.roomCode, network.slot, network.leader = "lobby", "host", "K7MN2", 1, 1
  network.me = { car = garage[3].id, paint = 1, handling = "arcade", gearbox = "auto" }
  network.setup = { title = "HIGHLANDS", laps = 3, time = "dusk" }
  network.peers = { [2] = { slot = 2, car = "4wd_monster", paint = 2, have = true, handling = "sport", gearbox = "manual" },
    [3] = { slot = 3, car = "tofu_runner", paint = 5, have = false, handling = "sim", gearbox = "auto" } }
  network.names = { [1] = "RACER7", [2] = "SPEED_DEMON1", [3] = "LATEBRAKER_1" }
  menu.enter()
  menu.go("online")
end

-- MY TRACKS with two saved tracks, the second waiting for its second press.
-- Writes them to the test save folder; delete tracks/visual_*.lua after.
local function myTracks()
  for i, name in ipairs({ "harbour", "touge" }) do
    local def = catalog.find(name).def
    catalog.save("visual_" .. name, { title = def.title .. " COPY", author = i == 1 and "XOROZ" or nil,
      theme = def.theme, scale = def.scale, runoff = def.runoff, gutters = def.gutters, nodes = def.nodes or require("src.sim.track").new(def):toNodes(26),
      startPoint = def.startPoint })
  end
  menu.enter()
  menu.openMyTracks()
  ui.focus.mytracks = tonumber(os.getenv("SPPPD_FOCUS")) or 1
end

-- The editor's SEND ONLINE dialog, with a name and an email typed in.
local function editorSend()
  local em = require("src.editor_model")
  local doc = em.fromEntry(catalog.find("highlands"))
  settings.trackAuthor, settings.trackContact = "BOB", "bob@example.org"
  require("src.editor").open(doc)
  require("src.editor").openSend()
  state.screen = "editor"
end

local SCENES = {
  -- SPPPD_SCROLL=px down the file.
  changelog = function()
    menu.enter() menu.go("changelog") menu.changelogScroll = tonumber(os.getenv("SPPPD_SCROLL") or "0")
  end,
  phonechangelog = function()
    phone() menu.enter() menu.go("changelog") menu.changelogScroll = tonumber(os.getenv("SPPPD_SCROLL") or "0")
  end,
  tracks = tracksOnline,
  phonetracks = function() phone() tracksOnline() end,
  board = lapBoard,
  phoneboard = function() phone() lapBoard() end,
  rankings = rankingsScreen,
  phonerankings = function() phone() rankingsScreen() end,
  rankedresults = rankedResults,
  phonerankedresults = function() phone() rankedResults() end,
  trialsetup = trialSetupWithGhost,
  phonetrialsetup = function() phone() trialSetupWithGhost() end,
  -- Time trial on BOAT against XOROZ's ghost in a WEDGE.
  ghostrace = function()
    rm.start({ mode = "trial", entry = catalog.find("boat"), spec = garage[3], laps = 9999, opponents = 0,
      time = "day", startDelay = 0.2, seed = 3, assist = "arcade", rules = "clean", ghost = boardGhost() })
    state.screen = "race"
    autopilot()
  end,
  mytracks = myTracks,
  phonemytracks = function() phone() myTracks() end,
  split = split,
  splitsetup = splitSetup,
  -- The finish with two: P1 home, P2 still out, then both and the results.
  splitfinish = split,
  menu = function() state.screen = "splash" require("src.splash").timer = 99 end,
  setup = function() menu.enter() settings.mode = "race" menu.go("setup") end,
  newestcar = function() settings.car = garage[#garage].id menu.enter() settings.mode = "race" menu.go("setup") end,
  -- Any one car's panel in race setup: SPPPD_CAR=cyber.
  carcard = function()
    for i, spec in ipairs(garage) do
      if spec.id == os.getenv("SPPPD_CAR") then settings.car = spec.id end
    end
    menu.enter() settings.mode = "race" menu.go("setup")
  end,
  -- SPPPD_TAB=5 opens on MORE.
  settings = function()
    menu.enter()
    menu.go("settings")
    menu.settingsTab = tonumber(os.getenv("SPPPD_TAB") or "") or menu.settingsTab
  end,
  freesetup = function()
    menu.enter()
    settings.mode = "freestyle"
    menu.go("setup")
    ui.focus.setup = 7
  end,
  -- Any one car, by id: SPPPD_CAR=cyber, SPPPD_DASH=round for the dial.
  car = function()
    settings.dashStyle = os.getenv("SPPPD_DASH") or settings.dashStyle
    race({ track = "mirage", time = os.getenv("SPPPD_TIME") or "day", spec = garage.byId(os.getenv("SPPPD_CAR") or "cyber"), opponents = 2 })
    autopilot()
  end,
  -- A lap of PROVING with the look over the field, the lights and five rivals,
  -- on a sloppy autopilot: with SPPPD_RACELOG=full, a race log to check replays on.
  lograce = function()
    race({ track = "proving", laps = 1, opponents = 5, startDelay = require("src.config").START_DELAY, intro = true,
      seed = 11 })
    -- A sloppy hand, so it rubs the others and finds the fences.
    local AI = require("src.ai_controller")
    local r = rm.race()
    r.player.driver = AI.new(r.track, r.player, { skill = 1, wobble = 0.3, tactics = { followGap = 0.2, sideMargin = 0 } })
  end,
  day = function() race({ track = "mirage", time = "day" }) autopilot() end,
  -- Any track at any time of day: SPPPD_TRACK=touge SPPPD_TIME=dusk.
  track = function()
    race({ track = os.getenv("SPPPD_TRACK") or "highlands", time = os.getenv("SPPPD_TIME") or "day", opponents = 2 })
    autopilot()
  end,
  dusk = function() race({ track = "highlands", time = "dusk" }) autopilot() end,
  night = function() race({ track = "harbour", time = "night" }) autopilot() end,
  -- Any track in the dark: SPPPD_TRACK=touge.
  midnight = function() race({ track = os.getenv("SPPPD_TRACK") or "highlands", time = "midnight" }) autopilot() end,
  -- No other headlights to see by.
  midnightsolo = function()
    race({ track = os.getenv("SPPPD_TRACK") or "touge", time = "midnight", mode = "trial", opponents = 0 })
    autopilot()
  end,
  marina = function() race({ track = "harbour", time = "day" }) autopilot() end,
  -- Gas and brake held on the lot: SPPPD_CAR=hot_hatch for a front-drive car,
  -- SPPPD_STEER=1 to swing it round, SPPPD_LIGHTS=1 to stay at the lights.
  burnout = function()
    race({ mode = "freestyle", time = "day", opponents = 0, spec = garage.byId(os.getenv("SPPPD_CAR") or "muscle_monster") })
    local r = rm.race()
    if os.getenv("SPPPD_LIGHTS") then r.startDelay = 100 end
    local steer = tonumber(os.getenv("SPPPD_STEER")) or 0
    r.player.driver = {
      revs = function() return 1 end,
      brakes = function() return 1 end,
      update = function(_, c) c.input.throttle, c.input.brake, c.input.steer = 1, 1, steer end,
    }
  end,
  -- The look over the field, then the lights: pick the moment with the frame
  -- count (30 a second; the lights begin near 192). SPPPD_TRACK and SPPPD_TIME.
  intro = function()
    race({ track = os.getenv("SPPPD_TRACK") or "mirage", time = os.getenv("SPPPD_TIME") or "day",
      intro = true, startDelay = require("src.config").START_DELAY })
  end,
  start = function()
    race({ track = "mirage", time = "day" })
    local r = rm.race()
    r.startDelay = 100
    r.player.driver = { revs = function() return 0.68 end }
  end,
  -- Parked on the road beside a sponsor board: SPPPD_BOARD (its number, 1 by
  -- default), SPPPD_TRACK and SPPPD_TIME. SPPPD_SPOTS=1 shows the boards' numbers.
  -- SPPPD_BACK parks that many metres short of it; SPPPD_SPONSOR letters it.
  boards = function()
    local track, n = os.getenv("SPPPD_TRACK") or "mirage", tonumber(os.getenv("SPPPD_BOARD")) or 1
    local sponsors = require("src.sponsors")
    if os.getenv("SPPPD_SPONSOR") then
      sponsors.spots = { [track] = { [n] = { text = os.getenv("SPPPD_SPONSOR"), board = "#F5C518", ink = "#141820" } } }
    end
    race({ track = track, time = os.getenv("SPPPD_TIME") or "day", opponents = 0 })
    local r = rm.race()
    r.startDelay = 100
    local list = require("src.render.track_renderer").boardSpots(r.track)
    local b = list[math.min(#list, n)]
    local i = r.track:locate(b.x, b.y)
    local back = (tonumber(os.getenv("SPPPD_BACK")) or 0) * require("src.config").METER / (r.track.length / r.track.count)
    i = (i - 1 - math.floor(back + 0.5)) % r.track.count + 1
    local s = r.track.samples[i]
    r.player:teleport(s.x, s.y, math.atan2(s.ty, s.tx))
    rm.syncCamera(1)
    r.player.driver = { update = function(_, c) c.input.throttle, c.input.handbrake = 0, true end }
  end,
  -- TOUGE at dusk on ARCADE, the autopilot tapping the handbrake into its hairpins:
  -- drifts past the gutters. SPPPD_CAR picks the car (TOFU RUNNER).
  touge = function()
    race({ track = "touge", time = os.getenv("SPPPD_TIME") or "dusk", opponents = 2, assist = "arcade",
      spec = garage.byId(os.getenv("SPPPD_CAR") or "tofu_runner") })
    autopilot()
    handbrakeTaps()
  end,
  -- Parked at TOUGE's tightest corner, hard by the gutter on its inside.
  gutter = function()
    race({ track = "touge", time = os.getenv("SPPPD_TIME") or "day", opponents = 0 })
    local r = rm.race()
    r.startDelay = 100
    local t, best, at = r.track, 0, 1
    for i = 1, t.count do
      if math.abs(t.samples[i].k) > best then best, at = math.abs(t.samples[i].k), i end
    end
    local s = t.samples[(at - 3) % t.count + 1]
    local inside = s.k < 0 and -1 or 1
    local off = s.w * 0.35 * inside
    r.player:teleport(s.x + s.nx * off, s.y + s.ny * off, math.atan2(s.ty, s.tx))
    rm.syncCamera(1)
    r.player.driver = { update = function(_, c) c.input.throttle, c.input.handbrake = 0, true end }
  end,
  trial = function() race({ track = "highlands", time = "day", mode = "trial", opponents = 0 }) autopilot() end,
  free = function()
    race({ time = "day", mode = "freestyle", opponents = 0 })
    rm.race().player.driver = { update = function(_, c)
      c.input.throttle, c.input.steer, c.input.handbrake = 1, 0.9, (love.timer.getTime() * 2) % 1 < 0.2
    end }
  end,
  -- Freestyle's lot, parked by one of its spots: SPPPD_SPOT=donut, slalom, wall,
  -- blocks or start, and SPPPD_TIME for the time of day.
  lot = function()
    race({ time = os.getenv("SPPPD_TIME") or "day", mode = "freestyle", opponents = 0 })
    local M = require("src.config").METER
    local spots = {
      start = { 0, 0, -math.pi / 2 }, donut = { -12, -72, -math.pi / 4 }, slalom = { 60, -40, -math.pi / 2 },
      wall = { -66, 10, -math.pi / 2 }, blocks = { 0, 105, math.pi / 2 },
    }
    local spot = spots[os.getenv("SPPPD_SPOT") or "start"] or spots.start
    local r = rm.race()
    r.player:teleport(spot[1] * M, spot[2] * M, spot[3])
    rm.syncCamera(1)
    r.player.driver = { update = function(_, c) c.input.throttle, c.input.handbrake = 0, true end }
  end,
  -- A city map in free roam: SPPPD_MAP (downtown), SPPPD_TIME, and SPPPD_DRIVE=1
  -- to drive off round the block instead of sitting at the start.
  city = function()
    local maps = require("src.maps.catalog")
    local entry = maps.find(os.getenv("SPPPD_MAP") or "downtown")
    settings.car = garage[3].id
    rm.start({
      mode = "freestyle", map = maps.build(entry), spec = garage[3], color = { 0.78, 0.07, 0.09 },
      laps = 9999, opponents = 0, time = os.getenv("SPPPD_TIME") or "day", startDelay = 0.2, seed = 3,
      assist = "sport",
    })
    state.screen = "race"
    local drive = os.getenv("SPPPD_DRIVE")
    rm.race().player.driver = { update = function(_, c)
      c.input.throttle = drive and 0.55 or 0
      c.input.steer = drive and ((love.timer.getTime() % 6) < 3 and 0 or 0.35) or 0
      c.input.handbrake = not drive
    end }
  end,
  -- The editor's MAP mode on DOWNTOWN: SPPPD_BRUSH picks the brush lit in the bar.
  editormap = function()
    local em = require("src.editor_model")
    local doc = em.mapFromEntry(require("src.maps.catalog").find("downtown"))
    require("src.editor").open(doc)
    require("src.editor_map").select(os.getenv("SPPPD_BRUSH") or "road")
    state.screen = "editor"
  end,
  -- SPPPD_TRACK picks the track (HIGHLANDS).
  editor = function()
    local em = require("src.editor_model")
    local doc = em.fromEntry(catalog.find(os.getenv("SPPPD_TRACK") or "highlands"))
    require("src.editor").open(doc)
    state.screen = "editor"
  end,
  -- The editor's IMPORT dialog, with a file in the shared folder.
  editorimport = function()
    local em = require("src.editor_model")
    local doc = em.fromEntry(catalog.find("highlands"))
    love.filesystem.createDirectory("shared")
    love.filesystem.write("shared/highlands.spppd", require("src.tracks.share").text(em.definition(doc)))
    require("src.editor").open(doc)
    require("src.editor").openImport()
    state.screen = "editor"
  end,
  editorsend = editorSend,
  phoneeditorsend = function() phone() editorSend() end,
  -- Boost held on, from 7 s in. SPPPD_CAR=wedge for another car's pipes.
  boost = function()
    local id = os.getenv("SPPPD_CAR")
    race({ track = "highlands", time = "day", opponents = 2, spec = id and garage.byId(id) or nil })
    autopilot()
    local r = rm.race()
    local ai = r.player.driver
    r.player.driver = { update = function(self, car, rc, dt)
      ai:update(car, rc, dt)
      -- Keeps the power on, since braking for a corner would cancel the boost.
      if rc.time > 7 then car.input.throttle, car.input.brake = 1, 0 end
      car.input.boost = rc.time > 7 and car.model.boostState ~= "active"
    end }
  end,
  -- The top-gear fire held at one age, flat out on a straight: SPPPD_CAR, and
  -- SPPPD_AGE in seconds from the bang (0.05 bang, 0.3 short flame, 1 long one).
  blaze = function()
    local id = os.getenv("SPPPD_CAR") or "wedge"
    race({ track = "highlands", time = os.getenv("SPPPD_TIME") or "day", opponents = 0, spec = garage.byId(id) })
    autopilot()
    local r = rm.race()
    local ai = r.player.driver
    local age = tonumber(os.getenv("SPPPD_AGE")) or 1
    r.player.driver = { update = function(self, car, rc, dt)
      ai:update(car, rc, dt)
      if rc.time > 3 and car.fx and car.fx.tips then car.fx.blaze = age end
    end }
  end,
  slipstream = function()
    race({ time = "day", mode = "freestyle", opponents = 0 })
    local r = rm.race()
    local M = require("src.config").METER
    local rival = require("src.entities.car").new(garage[1], 0, -12 * M, -math.pi / 2, { name = "RIVAL" })
    r.cars[2] = rival
    r:initProgress(rival)
    for _, car in ipairs(r.cars) do
      car.driver = { update = function(_, c) c.input.throttle = 1 end }
    end
  end,
  touch = function()
    phone()
    race({ track = "mirage", time = "day" })
    autopilot()
    local touch = require("src.touch")
    local sw, sh = love.graphics.getDimensions()
    local layout = touch.layout(sw, sh)
    touch.pressed(1, 150, sh * 0.7, sw, sh)
    touch.moved(1, 150 + layout.radius * 0.7, sh * 0.7 + layout.radius * 0.5)
  end,
  touchbuttons = function()
    phone()
    settings.touchSteer = "buttons"
    settings.autoGas = os.getenv("SPPPD_AUTOGAS") ~= "off"
    -- SPPPD_DASH=round for the dial, SPPPD_DASHPLACE=bottom for the old place.
    settings.dashStyle = os.getenv("SPPPD_DASH") or "bar"
    settings.dashPlace = os.getenv("SPPPD_DASHPLACE") or "top"
    race({ track = "mirage", time = "day" })
    autopilot()
    local touch = require("src.touch")
    local sw, sh = love.graphics.getDimensions()
    touch.pressed(1, 40, sh - 40, sw, sh)
  end,
  -- GAS & BRAKE: PEDALS, a thumb across both pedals and one on the right arrow.
  -- SPPPD_HELD=none for them at rest. SPPPD_STEER=stick or tilt for the others.
  touchpedals = function()
    phone()
    settings.touch, settings.autoGas = "on", false
    settings.touchSteer = os.getenv("SPPPD_STEER") or "buttons"
    require("src.tilt").fake = settings.touchSteer == "tilt" or nil
    race({ track = "mirage", time = os.getenv("SPPPD_TIME") or "day" })
    autopilot()
    if os.getenv("SPPPD_HELD") == "none" then return end
    local touch = require("src.touch")
    local sw, sh = love.graphics.getDimensions()
    local layout = touch.layout(sw, sh)
    local gas, brake, right
    for _, b in ipairs(layout.buttons) do
      if b.action == "throttle" then gas = b elseif b.action == "brake" then brake = b
      elseif b.action == "steerRight" then right = b end
    end
    touch.pressed(1, (brake.x + brake.hw + gas.x - gas.hw) / 2, brake.y, sw, sh)
    if right then touch.pressed(2, right.x, right.y, sw, sh) end
  end,
  -- TILT, turned 15 degrees right, as a phone with the sensor reads it.
  touchtilt = function()
    phone()
    local tilt = require("src.tilt")
    tilt.fake = true
    tilt.source = function() return 9.81 * math.cos(math.rad(15)), 9.81 * math.sin(math.rad(15)), 0 end
    settings.touchSteer, settings.touch = "tilt", "on"
    settings.autoGas = os.getenv("SPPPD_AUTOGAS") ~= "off"
    race({ track = "mirage", time = "day" })
    autopilot()
  end,
  phonetiltcontrols = function()
    phone()
    require("src.tilt").fake = true
    settings.touchSteer = "tilt"
    menu.enter()
    menu.go("controls")
  end,
  -- WHEEL with a pretend wheel plugged in, its steering set and turned a little.
  wheel = function()
    local axes = { -0.1, 0.2, 1 }
    local j = {}
    function j.getGUID() return "fake" end
    function j.getName() return "Logitech G29 Driving Force Racing Wheel" end
    function j.isConnected() return true end
    function j.isGamepad() return false end
    function j.getAxisCount() return #axes end
    function j.getAxis(_, i) return axes[i] end
    love.joystick.getJoysticks = function() return { j } end
    settings.wheel = { steer = { guid = "fake", axis = 1, sign = -1 },
      gas = { guid = "fake", axis = 2, rest = 1, full = -1 }, buttons = { shiftUp = { guid = "fake", button = 5 } } }
    menu.enter()
    menu.go("wheel")
    if os.getenv("SPPPD_WAIT") then menu.startWheel("brake") end
  end,
  play = function() menu.enter() menu.go("play") end,
  -- The cars modelled in Blender, each at four headings, for how the light falls.
  -- SPPPD_TIME for day or dusk. The last two of each have been in a crash.
  modelled = function()
    race({ track = "mirage", mode = "trial", opponents = 0 })
    local view = require("src.render.car_view")
    local env = require("src.render.environment").time(os.getenv("SPPPD_TIME") or "day")
    local cars = {}
    for i, id in ipairs({ "4wd_monster", "rocket", "open_wheeler" }) do
      for j = 1, 4 do
        local car = view.standIn(garage.byId(id))
        if j > 2 then
          view.mend(car)
          require("src.render.car_damage").dent(car.fx.dents, car.length / 2, car.width / 3, 0.4)
          car.fx.dentsChanged = true
        end
        cars[#cars + 1] = { car, 170 + (j - 1) * 330, 170 + (i - 1) * 270, (j - 1) * 1.1 }
      end
    end
    visual.overlay = function()
      love.graphics.push("all")
      love.graphics.reset()
      love.graphics.clear(0.33, 0.34, 0.45)
      local k = 48 / require("src.config").METER
      love.graphics.scale(k)
      for _, c in ipairs(cars) do view.drawShadow(c[1], c[2] / k, c[3] / k, c[4], env) end
      for _, c in ipairs(cars) do view.draw(c[1], c[2] / k, c[3] / k, c[4], 1, env) end
      love.graphics.pop()
    end
  end,
  -- One car's model from all round, its pictures from above, and the car drawn in code
  -- that it takes over from: SPPPD_CAR. bin/blender-sheet.
  carsheet = function()
    race({ track = "mirage", mode = "trial", opponents = 0 })
    local spec = garage.byId(os.getenv("SPPPD_CAR") or "rocket")
    local model, sprites, art = require("src.render.car_model"), require("src.render.car_sprites"), require("src.assets")
    local view, env = require("src.render.car_view"), require("src.render.environment").time("day")
    local new = sprites.get(spec)
    local find = art.car
    sprites.cache, art.car = nil, function() end
    local old = sprites.get(spec)
    sprites.cache, art.car = nil, find
    visual.overlay = function()
      love.graphics.push("all")
      love.graphics.reset()
      love.graphics.clear(0.33, 0.34, 0.45)
      for i, a in ipairs({ -1.15, -0.45, 0, 2.2, 2.75, math.pi / 2 }) do
        local x, y = 265 + (i - 1) % 3 * 535, 190 + math.floor((i - 1) / 3) * 330
        model.draw(spec, spec.color, { x = x, y = y, angle = a, height = i == 3 and 0.04 or 0.33, look = 0.55, away = 9.5, scale = 100 }, 1600, 1000)
      end
      local k = 100 / require("src.config").METER
      for i, sprite in ipairs({ old, new }) do
        local x, y = 265 + (i - 1) * 535, 860
        love.graphics.setColor(spec.color)
        love.graphics.draw(sprite.paint, x, y, 0, sprite.scale * k, sprite.scale * k, sprite.ox, sprite.oy)
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(sprite.detail, x, y, 0, sprite.scale * k, sprite.scale * k, sprite.ox, sprite.oy)
      end
      love.graphics.push()
      love.graphics.scale(k * 0.62)
      for i = 0, 1 do
        local x, y = (1190 + i * 270) / k / 0.62, 860 / k / 0.62
        local car = view.standIn(spec)
        view.drawShadow(car, x, y, -1.2 + i * 1.9, env)
        view.draw(car, x, y, -1.2 + i * 1.9, 1, env)
      end
      love.graphics.pop()
      love.graphics.pop()
    end
  end,
  -- One of them on the road among the others: SPPPD_CAR, SPPPD_TRACK, SPPPD_TIME.
  modelledrace = function()
    race({ track = os.getenv("SPPPD_TRACK") or "mirage", spec = garage.byId(os.getenv("SPPPD_CAR") or "rocket"),
      time = os.getenv("SPPPD_TIME") })
    autopilot()
  end,
  -- Parked on the road SPPPD_AT of the way round SPPPD_TRACK (0 to 1), for what's beside it.
  roadside = function()
    race({ track = os.getenv("SPPPD_TRACK") or "harbour", mode = "trial", opponents = 0, time = os.getenv("SPPPD_TIME") or "day" })
    local r = rm.race()
    local s = r.track.samples[math.floor((tonumber(os.getenv("SPPPD_AT") or "") or 0) * (r.track.count - 1)) + 1]
    r.player:teleport(s.x, s.y, math.atan2(s.ty, s.tx))
    rm.syncCamera(1)
    r.player.driver = { update = function(_, c) c.input.throttle, c.input.handbrake = 0, true end }
  end,
  garage3d = function()
    settings.car = os.getenv("SPPPD_CAR") or "rocket"
    local bay = require("src.menus.garage")
    bay.start = tonumber(os.getenv("SPPPD_ANGLE") or "") or bay.start
    menu.enter()
    settings.mode = "race"
    menu.go("setup")
    menu.go("garage")
  end,
  -- ELIMINATION a lap in: last place gone, the next in danger. SPPPD_OUT=1 knocks
  -- you out instead, for the banner and the results.
  -- Liveries (5.x groundwork): the test-only stripe on a car, in yellow.
  livery = function()
    require("src.render.liveries").register("test_stripe", { name = "TEST STRIPE", draw = function(hl, hw)
      love.graphics.setColor(1, 1, 1)
      love.graphics.rectangle("fill", -hl * 0.9, -hw * 0.2, hl * 1.8, hw * 0.4)
    end })
    settings.looks.wedge = { livery = "test_stripe", liveryColor = { 1, 0.85, 0.1 } }
    settings.car, settings.mode = "wedge", "freestyle"
    menu.startRace({})
    settings.looks.wedge = nil
  end,
  -- DRIFT ATTACK mid-combo at X3, or with SPPPD_END=1, time up on a new best.
  drift = function(ended)
    race({ track = "mirage", time = "day", mode = "drift", opponents = 0, clock = 60 })
    autopilot()
    local r = rm.race()
    r.phase = "racing"
    local d = r.player.drift
    d.total, d.combo, d.chain, d.best, d.top = 12840, 1630, 3, 6120, 4
    d.idle = -1000  -- held, so the combo shows however long the shot waits
    if ended or os.getenv("SPPPD_END") then
      r.time = 60
    else
      r.time = 20
    end
  end,
  elimination = function(out)
    race({ track = "mirage", time = "day", mode = "elimination", opponents = 4 })
    autopilot()
    local r = rm.race()
    r.phase = "racing"
    if out or os.getenv("SPPPD_OUT") then
      r.outLaps = 1
      r:knockOut(r.player)
    else
      r.outLaps = 1
      r:knockOut(r:lastRunning(r.player))
    end
  end,
  -- For the site's clips, played for real rather than posed. ELIMINATION from the
  -- start, four cars on SPPPD_TRACK (MIRAGE), SPPPD_PROBE=1 printing when each is out.
  elimrun = function()
    race({ track = os.getenv("SPPPD_TRACK") or "mirage", time = "day", mode = "elimination",
      opponents = tonumber(os.getenv("SPPPD_OPPONENTS") or "") or 3, seed = tonumber(os.getenv("SPPPD_SEED") or ""),
      spec = garage.byId(os.getenv("SPPPD_CAR") or "wedge") })
    local r = rm.race()
    -- A slower autopilot (SPPPD_SKILL) keeps the player in the fight at the back.
    r.player.driver = require("src.ai_controller").new(r.track, r.player,
      { skill = tonumber(os.getenv("SPPPD_SKILL") or "") or 0.92 })
    if os.getenv("SPPPD_PROBE") then
      local knockOut = r.knockOut
      r.knockOut = function(self, car)
        local near = math.huge
        for _, c in ipairs(self.cars) do
          if c ~= self.player then near = math.min(near, math.abs((c.distance or 0) - (self.player.distance or 0))) end
        end
        print(string.format("out %s at %.2f s, player %s, nearest car %.0f units from the player", car.name or "?",
          self.time or -1, car.isPlayer and "yes" or "no", near))
        return knockOut(self, car)
      end
    end
  end,
  -- DRIFT ATTACK for real on SPPPD_TRACK (TOUGE) on ARCADE, the handbrake tapped into
  -- the corners.
  driftrun = function()
    race({ track = os.getenv("SPPPD_TRACK") or "touge", time = "dusk", mode = "drift", opponents = 0,
      clock = 90, assist = "arcade", spec = garage.byId(os.getenv("SPPPD_CAR") or "tofu_runner") })
    autopilot()
    handbrakeTaps(tonumber(os.getenv("SPPPD_RADIUS") or ""), tonumber(os.getenv("SPPPD_HOLD") or ""),
      tonumber(os.getenv("SPPPD_GAS") or ""))
  end,
  phoneplay = function() phone() menu.enter() menu.go("play") end,
  phonemain = function() phone() menu.enter() end,
  phonesetup = function() phone() menu.enter() settings.mode = "race" menu.go("setup") end,
  phonesettings = function()
    phone()
    menu.enter()
    menu.go("settings")
    menu.settingsTab = tonumber(os.getenv("SPPPD_TAB") or "") or menu.settingsTab
  end,
  controls = function() menu.enter() menu.go("controls") end,
  phonecontrols = function() phone() menu.enter() menu.go("controls") end,
  buttons = function() menu.enter() menu.go("buttons") end,
  phonebuttons = function() phone() menu.enter() menu.go("buttons") end,
  -- The screens that change keys and pad buttons, with a row waiting on the "wait" ones.
  keys = function() menu.enter() menu.go("keys") end,
  keyswait = function() menu.enter() menu.go("keys") menu.startCapture("key", "boost") end,
  pad = function() menu.enter() menu.go("pad") end,
  phonepad = function() phone() menu.enter() menu.go("pad") end,
  -- SPPPD_CAR=boxer shows that car on the card.
  phoneonline = function()
    phone()
    settings.car = os.getenv("SPPPD_CAR") or settings.car
    settings.seenOnlineNotes = true
    menu.enter() settings.mode = "race" menu.go("online")
  end,
  onlinemenu = function() settings.seenOnlineNotes = true menu.enter() menu.go("online") end,
  onlinenotes = function() menu.enter() menu.go("online") end,
  phoneonlinenotes = function() phone() menu.enter() menu.go("online") end,
  -- A hosted room with someone in it still getting the track. Nothing is sent.
  room = room,
  phoneroom = function() phone() room() end,
  quit = function() menu.enter() require("src.menus.main").quitting = true end,
  -- TOUCH LAYOUT. SPPPD_DRAG=1 drops BOOST onto DRIFT, to see a clash.
  phonetouchlayout = function()
    phone()
    settings.touch = "on"
    menu.enter()
    menu.openTouchLayout()
    if os.getenv("SPPPD_DRAG") then
      local editor = require("src.menus.touch_layout")
      editor.draft.boost = { corner = "br", x = 110, y = 50 }
      editor.selected = "boost"
    end
  end,
  phonehost = function() phone() menu.enter() settings.mode = "race" menu.go("host") end,
  profile = function() profile(false) end,
  profiledriver = function() profile(true) end,
  phoneprofile = function() phone() profile(false) end,
  phoneprofiledriver = function() phone() profile(true) end,
  pause = function() race({ track = "mirage", time = "day" }) autopilot() end,
  -- Freestyle's pause menu, with its CAR and PAINT rows: on the lot, on a phone,
  -- and two at a screen (SPPPD_MODE=freestyle).
  freepause = function() race({ mode = "freestyle", time = "day", opponents = 0 }) circle() end,
  phonefreepause = function() phone() race({ mode = "freestyle", time = "day", opponents = 0 }) circle() end,
  splitpause = split,
  results = function() race({ track = "boat", time = "day", opponents = 3 }) autopilot() end,
  phonepause = function() phone() race({ track = "mirage", time = "day" }) autopilot() end,
  phoneresults = function() phone() race({ track = "boat", time = "day", opponents = 7 }) autopilot() end,
  -- SETTINGS with a finger held on MUSIC, or on VOLUME's > with SPPPD_HOLD=arrow.
  phoneheld = function() phone() menu.enter() menu.go("settings") end,
  -- Only the player over the line: 40 frames shows the banner, 120 the results.
  finish = function() race({ track = "boat", time = "day", opponents = 3 }) autopilot() end,
}

-- The design kit's contact sheet: every component, over the menu's live race.
-- SPPPD_SHEET=1 opens a sheet over it. On a phone with SPPPD_PHONE=1.
local kitState = { tab = 1, choice = 2, toggle = true, laps = 3, volume = 8, car = 1, typing = false }

local function kitSheet(sw, sh)
  local kit = require("src.ui.kit")
  local theme = require("src.ui.theme")
  ui.inSafeArea(sw, sh, function(w, h)
    local s = ui.scale(w, h)
    local open = os.getenv("SPPPD_SHEET") == "1"
    if open then ui.block() end
    local hh, out = kit.header("kit", 0, 0, w, s, { title = "KIT", tabs = { "AUDIO", "VIEW", "HUD", "CONTROLS", "MORE" },
      tab = kitState.tab, actions = { { id = "news", icon = "news" }, { id = "gear", icon = "gear" } } })
    if out.tab then kitState.tab = out.tab end
    local pad = theme.gap("lg", s)
    local colW = (w - 3 * pad) / 2
    local x, y = pad, hh + pad
    local rowH = theme.rowH(s)
    kit.option("k/choice", x, y, colW, rowH, s, { kind = "choice", label = "DIFFICULTY",
      choices = { "ROOKIE", "PRO", "ACE" }, index = function() return kitState.choice end,
      set = function(i) kitState.choice = i end, hint = "How hard the other cars drive." })
    y = y + rowH
    kit.option("k/toggle", x, y, colW, rowH, s, { kind = "toggle", label = "MINIMAP",
      get = function() return kitState.toggle end, set = function(v) kitState.toggle = v end })
    y = y + rowH
    kit.option("k/number", x, y, colW, rowH, s, { kind = "number", label = "LAPS", min = 1, max = 20,
      get = function() return kitState.laps end, set = function(v) kitState.laps = v end })
    y = y + rowH
    kit.option("k/slider", x, y, colW, rowH, s, { kind = "slider", label = "VOLUME", min = 0, max = 10,
      get = function() return kitState.volume end, set = function(v) kitState.volume = v end,
      format = function(v) return (v * 10) .. "%" end })
    y = y + rowH
    kit.option("k/action", x, y, colW, rowH, s, { kind = "action", label = "TOUCH LAYOUT", value = "EDIT" })
    y = y + rowH
    kit.option("k/off", x, y, colW, rowH, s, { kind = "choice", label = "DISABLED", disabled = true,
      choices = { "A", "B" }, index = function() return 1 end, set = function() end })
    y = y + rowH + pad
    local bw = (colW - 2 * pad) / 3
    local bh = theme.buttonH(s)
    kit.button("k/primary", "START", x, y, bw, bh, s, { style = "primary" })
    kit.button("k/secondary", "HOST", x + bw + pad, y, bw, bh, s)
    kit.button("k/ghost", "BACK", x + 2 * (bw + pad), y, bw, bh, s, { style = "ghost", icon = "back" })
    y = y + bh + pad
    kit.textField("k/text", kitState.typing and "ABC" or "", kitState.typing, x, y, colW, bh, s,
      function() kitState.typing = not kitState.typing end, { placeholder = "ENTER ROOM CODE" })

    local rx = 2 * pad + colW
    local ty = hh + pad
    local tileH = 60 * s
    kit.tile("k/hero", "QUICK RACE", rx, ty, colW, tileH, s, { hero = true, sub = "HARBOUR  .  HOT HATCH  .  3 LAPS" })
    ty = ty + tileH + pad
    local cols, cw = kit.columns(rx, colW, 3, pad)
    for i, name in ipairs({ "RACE", "TRIAL", "ONLINE" }) do
      kit.tile("k/tile" .. i, name, cols[i], ty, cw, 40 * s, s, { sub = i == 3 and "4 ROOMS OPEN" or nil })
    end
    ty = ty + 40 * s + pad
    local got = kit.carousel("k/car", 6, kitState.car, rx, ty, colW, 50 * s, s, function(i, cx, cy, cw2, ch)
      kit.label("heading", s, "CAR " .. i, cx, cy, cw2, ch, "text", "center")
    end)
    if got then kitState.car = got end
    ty = ty + 50 * s + pad
    local listH = h - ty - pad - 14 * s
    kit.scroll("k/list", rx, ty, colW, listH, s, function(lx, ly, lw)
      for i = 1, 12 do
        kit.listRow("k/row" .. i, i .. "  DRIVER " .. i, string.format("1:%02d.%03d", 10 + i, i * 37), lx, ly + (i - 1) * rowH,
          lw, rowH, s, { selected = i == 3, valueColor = i == 1 and "record" or nil })
      end
      return 12 * rowH
    end)
    kit.helpBar(pad, h - 14 * s, w - 2 * pad, s, ui.hint or "The focused thing's hint shows here.")
    kit.toast("NEW BEST LAP", w / 2, hh + 4 * s, s, theme.color.record)
    if open then
      ui.unblock()
      local sw2, sh2 = math.min(w - 2 * pad, 300 * s), 120 * s
      local ix, iy, iw = kit.sheet((w - sw2) / 2, (h - sh2) / 2, sw2, sh2, s, "QUIT SPPPD?")
      kit.text("body", s, "Your settings are saved. See you on the grid.", ix, iy, "text", "center", iw)
      local bw2 = (iw - pad) / 2
      kit.button("k/no", "STAY", ix, iy + sh2 * 0.4, bw2, bh, s)
      kit.button("k/yes", "QUIT", ix + bw2 + pad, iy + sh2 * 0.4, bw2, bh, s, { style = "danger" })
    end
  end)
end

-- Swaps the body font for a take from SPPPD_FONTDIR: b is Chakra Petch, c is
-- Atkinson Hyperlegible. a, the default, is the game's own.
local function fontTake()
  local take, dir = os.getenv("SPPPD_FONT_TAKE"), os.getenv("SPPPD_FONTDIR")
  if not take or take == "a" or not dir then return end
  local files = { b = { "ChakraPetch-Medium.ttf", "ChakraPetch-SemiBold.ttf" },
    c = { "AtkinsonHyperlegible-Regular.ttf", "AtkinsonHyperlegible-Bold.ttf" } }
  local theme = require("src.ui.theme")
  for i, face in ipairs({ "medium", "bold" }) do
    local f = assert(io.open(dir .. "/" .. files[take][i], "rb"))
    theme.FACES[face] = love.filesystem.newFileData(f:read("*a"), files[take][i])
    f:close()
  end
end

SCENES.kit = function()
  if os.getenv("SPPPD_PHONE") == "1" then phone() end
  fontTake()
  menu.enter()
  ui.focusId = "k/choice"
  visual.overlay = function(sw, sh)
    love.graphics.setColor(0.06, 0.065, 0.075, 0.97)
    love.graphics.rectangle("fill", 0, 0, sw, sh)
    ui.usingMouse = false
    kitSheet(sw, sh)
  end
end

local waitFrames = 180
-- The pause menu on a city map, whose streets stand in for the lap's outline.
SCENES.citypause = SCENES.city
SCENES.driftend = function() SCENES.drift(true) end
SCENES.knockedout = function() SCENES.elimination(true) end
SCENES.credits = function() menu.enter() menu.go("credits") end
SCENES.phonecredits = function() phone() SCENES.credits() end
SCENES.editornew = function() SCENES.editor() require("src.editor").show("new") end
SCENES.editoropen = function() SCENES.editor() require("src.editor").show("open") end
SCENES.editorleave = function() SCENES.editor() require("src.editor").show("leave") end
SCENES.phoneintro = function() phone() SCENES.intro() end
local PAUSED = { pause = true, freepause = true, phonefreepause = true, splitpause = true, phonepause = true,
  citypause = true }
local RESULTS = { results = true, phoneresults = true, rankedresults = true, phonerankedresults = true }

function visual.start(args)
  local scene, out, frames
  for i, a in ipairs(args) do
    if a == "--visual" then scene, out, frames = args[i + 1], args[i + 2], tonumber(args[i + 3]) end
  end
  waitFrames = frames or waitFrames
  -- SPPPD_LANG=fr for a scene in French.
  require("src.text").use(os.getenv("SPPPD_LANG") or "en")
  -- SPPPD_NEWER=4.5.0 shows the main menu's notice of a newer version.
  require("src.live").newer = os.getenv("SPPPD_NEWER")
  local size = os.getenv("SPPPD_SIZE")
  if size then
    local w, h = size:match("(%d+)x(%d+)")
    -- A resizable window gets resized by a tiling desktop.
    love.window.setMode(tonumber(w), tonumber(h), { resizable = false })
  end
  SCENES[scene]()
  visual.scene = scene

  local frame = 0
  local update, draw = love.update, love.draw
  love.update = function(dt)
    frame = frame + 1
    -- Fast-forward at the simulation's own step, whatever the frame rate.
    update(1 / 30)
    -- SPPPD_SKIP=1 goes straight to the last frames without drawing the rest: a shot
    -- far into a lap takes a second or two, not ten.
    if os.getenv("SPPPD_SKIP") then
      while frame < waitFrames - 25 do frame = frame + 1 update(1 / 30) end
    end
    -- Real time, for recording the mix (SPPPD_PACE=1).
    if os.getenv("SPPPD_PACE") then love.timer.sleep(1 / 30) end
    if RESULTS[scene] and rm.race() and frame == 5 then
      local r = rm.race()
      for i, car in ipairs(r.cars) do
        car.finished = true
        car.finishTime = 60 + car.body:getX() % 9
        if car ~= r.player then car.slot = i end
      end
      r.phase = "finished"
    end
    if scene == "splitfinish" and rm.race() and (frame == 60 or frame == 200) then
      local r = rm.race()
      local car = r.players[frame == 60 and 1 or 2]
      car.lapsDone = r.laps - 1
      car.distance = r.track.length * r.laps + 1
    end
    if scene == "finish" and rm.race() and frame == 60 then
      local r = rm.race()
      r.player.lapsDone = r.laps - 1
      r.player.distance = r.track.length * r.laps + 1
    end
    if PAUSED[scene] and frame == waitFrames - 2 then rm.setPaused(true) end
    if scene == "phoneheld" and frame == waitFrames - 10 then
      -- A finger on SETTINGS' second row, or on the first row's slider with SPPPD_HOLD=arrow.
      local sw, sh = love.graphics.getDimensions()
      local ox, oy, w, h = ui.safeArea(sw, sh)
      local s = ui.scale(w, h)
      local theme = require("src.ui.theme")
      local top = theme.headerH(s) + theme.gap("lg", s)
      local arrow = os.getenv("SPPPD_HOLD") == "arrow"
      local x = arrow and w * 0.6 or w * 0.2
      local y = top + theme.rowH(s) * (arrow and 0.5 or 1.5)
      ui.mousemoved(ox + x, oy + y)
      ui.mousepressed(ox + x, oy + y, 1)
    end
  end
  love.draw = function()
    draw()
    if visual.overlay then visual.overlay(love.graphics.getDimensions()) end
    if frame == waitFrames and visual.done then
      visual.done()
    elseif frame == waitFrames then
      love.graphics.captureScreenshot(function(data)
        data:encode("png", out or "shot.png")
        local ok, fps = true, love.timer.getFPS()
        print("captured", scene, love.filesystem.getSaveDirectory() .. "/" .. (out or "shot.png"), ok, fps)
        love.event.quit()
      end)
    end
  end
end

return visual
