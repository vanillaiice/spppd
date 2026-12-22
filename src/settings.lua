-- Everything the game remembers between sessions.
local SERVER = "spppd.xyz"
local SERVER_PORT = 8080  -- when the address doesn't name one

local settings = {
  assists = "arcade",
  camera = "chase",
  zoom = "near",
  units = "kmh",
  language = "auto",  -- the device's, or "en", "fr": see src/language.lua
  gearbox = "auto",
  volume = 0.8,
  radioVolume = 0.6,
  music = true,      -- the menu's, see src/music.lua
  musicTake = "a",   -- which of its songs
  quality = "high",
  minimap = true,
  dashStyle = "bar",   -- or "round", a rev dial
  dashPlace = "top",   -- where the dash goes with touch controls up: "top" or "bottom"
  paceNotes = true,
  showFps = false,
  fullscreen = false,
  touch = "auto",
  touchSteer = "buttons",  -- or "stick", or "tilt" where the phone has the sensor
  touchSize = "medium",  -- "small", "medium" or "large"
  touchOpacity = 1,
  -- Controls moved, resized or hidden in TOUCH LAYOUT, by name (see touch.layout).
  touchLayout = {},
  touchFeel = "medium",  -- how sharply touch steering answers: "low", "medium" or "high"
  autoGas = true,  -- off: GAS & BRAKE is PEDALS on touch
  vibration = true,
  keys = {},         -- changed keys and pad buttons, see input.setBindings
  padButtons = {},
  wheel = {},        -- a racing wheel's axes and buttons, see src/wheel.lua
  tuneHorn = false,  -- cheat codes, see src/cheats.lua
  neon = false,

  -- Last race setup
  mode = "race",
  track = "mirage",
  freestyleTrack = "lot",  -- or any track's name
  car = "hot_hatch",  -- a car's id (see src/entities/garage.lua)
  hue = 1,
  laps = 3,
  opponents = 5,
  difficulty = "pro",
  time = "day",
  trialRules = "open",  -- or "clean": see Race.new
  driftClock = 90,   -- DRIFT ATTACK's seconds
  onlineMode = "race",  -- a hosted room's mode: "race" or "elimination"
  -- Groundwork for 5.x: a tune by car id (schema.TUNABLE fields, as garage.tuned
  -- takes them), and how a car looks, { livery = id, liveryColor = {r,g,b} }.
  -- No screen sets them yet. Bad ones are dropped on load.
  tunes = {},
  looks = {},
  players = 1,       -- 2 splits the screen, with a pad for the second
  car2 = "4wd_monster",  -- the second driver's car, paint, handling and gearbox
  hue2 = 1,
  assists2 = "arcade",
  gearbox2 = "auto",

  server = SERVER,
  -- Who sent a track in from the editor, and how to reach them (optional).
  trackAuthor = "",
  trackContact = "",
  -- A signed-in driver's best clean laps go on the server's lap boards.
  sendLaps = true,
  -- SHARE RACE LOGS: offline races' driving goes to the server for the bots to
  -- learn from (src/log_share.lua). Off unless the player turns it on.
  shareRaceLogs = false,
  -- ONLINE opens BEFORE YOU RACE by itself until it's been read once.
  seenOnlineNotes = false,
}

local records = {}
local FILE = "settings.lua"
local RECORDS = "records.lua"

-- Saved files are data: run them with no access to anything.
local function loadTable(path)
  if not love.filesystem.getInfo(path) then return nil end
  local loaded, chunk = pcall(love.filesystem.load, path)
  if not loaded or not chunk then return nil end
  setfenv(chunk, {})
  local ok, data = pcall(chunk)
  if ok and type(data) == "table" then return data end
  return nil
end

local function serialize(value, indent)
  indent = indent or ""
  local kind = type(value)
  if kind == "number" or kind == "boolean" then return tostring(value) end
  if kind == "string" then return string.format("%q", value) end
  if kind == "table" then
    local inner = indent .. "  "
    local lines = {}
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
      local v = serialize(value[k], inner)
      if v then
        local key = type(k) == "string" and string.format("[%q]", k) or "[" .. tostring(k) .. "]"
        lines[#lines + 1] = inner .. key .. " = " .. v .. ","
      end
    end
    return "{\n" .. table.concat(lines, "\n") .. "\n" .. indent .. "}"
  end
  return nil
end
settings.serialize = serialize
settings.loadTable = loadTable

-- The garage's order up to 4.6, when settings saved a car as its place in it.
local OLD_CARS = {
  "hot_hatch", "4wd_monster", "rocket", "samurai", "big_bull", "muscle_monster", "cyber",
  "tofu_runner", "wedge", "quad_turbo", "baja_beast", "open_wheeler", "formula_kid",
  "smiley", "apex",
}

function settings.load()
  local data = loadTable(FILE)
  if data then
    for _, k in ipairs({ "car", "car2" }) do
      if type(data[k]) == "number" then data[k] = OLD_CARS[data[k]] end
    end
    for k, v in pairs(data) do
      if type(settings[k]) == type(v) then settings[k] = v end
    end
  end
  -- Both local drivers can have a retired handling tier in an older save.
  for _, key in ipairs({ "assists", "assists2" }) do
    if settings[key] == "full" or settings[key] == "easy" then settings[key] = "arcade" end
  end
  -- MIRAGE replaced LUSAIL. Best laps stay under the old name: it was another road.
  if settings.track == "lusail" then settings.track = "mirage" end
  records = loadTable(RECORDS) or {}
  settings.cleanCars()
end

-- Drops tunes that the car file won't take and looks with an unknown livery, so
-- a car can always be built from what's saved.
function settings.cleanCars()
  local garage = require("src.entities.garage")
  local liveries = require("src.render.liveries")
  for id, tune in pairs(settings.tunes) do
    local ok = type(id) == "string" and garage.byId(id).id == id and pcall(garage.tuned, id, tune)
    if not ok then settings.tunes[id] = nil end
  end
  for id, look in pairs(settings.looks) do
    local ok = type(id) == "string" and garage.byId(id).id == id and type(look) == "table"
      and (look.livery == nil or liveries.get(look.livery) ~= nil)
    local c = ok and look.liveryColor
    if c ~= nil and not (type(c) == "table" and #c == 3 and type(c[1]) == "number" and type(c[2]) == "number"
      and type(c[3]) == "number") then
      ok = false
    end
    if not ok then settings.looks[id] = nil end
  end
end

-- A car as saved here: its tune on top, and its livery, if any.
function settings.carFor(spec)
  local tune = settings.tunes[spec.id]
  local tuned = spec
  if tune and next(tune) then
    tuned = require("src.entities.garage").tuned(spec.id, tune)
    tuned.tuned = true
  end
  local look = settings.looks[spec.id]
  local livery = look and look.livery and { id = look.livery, color = look.liveryColor } or nil
  return tuned, livery
end

-- The server as a host and a port. Only people running their own need a port.
function settings.serverAddress()
  local host, port = settings.server:match("^(.+):(%d+)$")
  return host or settings.server, tonumber(port) or SERVER_PORT
end

function settings.save()
  local out = {}
  for k, v in pairs(settings) do
    if type(v) ~= "function" then out[k] = v end
  end
  love.filesystem.write(FILE, "return " .. serialize(out) .. "\n")
end

-- Clean records keep the key they always had. Open ones are their own table, so a
-- cut lap never beats a clean one.
local function recordKey(trackName, carId, rules)
  return trackName .. "/" .. carId .. (rules == "open" and "/open" or "")
end

function settings.bestLap(trackName, carId, rules)
  local r = records[recordKey(trackName, carId, rules)]
  return r and r.time or nil
end

-- DRIFT ATTACK's best score on a track in a car, for that many seconds.
local function driftKey(trackName, carId, clock)
  return "drift/" .. trackName .. "/" .. carId .. "/" .. tostring(clock)
end

function settings.driftBest(trackName, carId, clock)
  local r = records[driftKey(trackName, carId, clock)]
  return r and r.score or nil
end

-- Returns true when this score is a new best.
function settings.submitDrift(trackName, carId, clock, score)
  local key = driftKey(trackName, carId, clock)
  local current = records[key]
  if current and current.score >= score then return false end
  records[key] = { score = score }
  love.filesystem.write(RECORDS, "return " .. serialize(records) .. "\n")
  return true
end

-- Ghost frames are recorded GHOST_HZ times a second of race time. Ghosts saved
-- before 4.3 were timed by the screen's frames and came out slower than that, so
-- their rate is worked out from the lap they belong to.
settings.GHOST_HZ = 15

-- Returns the ghost's frames and how many it holds a second, or nil.
function settings.ghost(trackName, carId, rules)
  local r = records[recordKey(trackName, carId, rules)]
  if not r or not r.ghost then return nil end
  local rate = r.hz
  if not rate and r.time and r.time > 0 and #r.ghost >= 3 then rate = #r.ghost / 3 / r.time end
  return r.ghost, rate or settings.GHOST_HZ
end

-- Returns true when this lap is a new record.
function settings.submitLap(trackName, carId, time, ghost, rules)
  local key = recordKey(trackName, carId, rules)
  local current = records[key]
  if current and current.time <= time then return false end
  records[key] = { time = time, ghost = ghost, hz = settings.GHOST_HZ }
  love.filesystem.write(RECORDS, "return " .. serialize(records) .. "\n")
  return true
end

return settings
