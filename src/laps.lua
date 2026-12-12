-- The lap boards on the server (server/laps.go): a driver's best clean time-trial
-- lap on a built-in track goes up with its ghost, and the boards come back, with
-- any lap on them to race as a ghost.
--
-- A lap is signed like a seat in a room, with the device key, but HTTP has no
-- cookie: the proof covers when it was sent and a hash of the lap.
local config = require("src.config")
local compat = require("src.compat")
local json = require("src.lib.json")
local net = require("src.net_http")
local settings = require("src.settings")
local account = require("src.account")
local online = require("src.tracks.online")
local ghostCode = require("src.ghost_code")

local laps = {}

laps.BOARD_ROWS = 20
-- EASY is a hand, so its laps stay off the boards.
laps.HANDLINGS = { arcade = true, sport = true, sim = true }

-- What the relay needs to know of this version, for server/lapdata.json: the
-- built-in tracks as they're built now, with how many sponsor boards each has
-- (for the dashboard's BOARDS), and the cars.
function laps.serverData()
  local catalog = require("src.tracks.catalog")
  local trackStore = require("src.sim.track_store")
  local garage = require("src.entities.garage")
  local renderer = require("src.render.track_renderer")
  local out = { tracks = {}, cars = {} }
  for _, entry in ipairs(catalog.builtin()) do
    local _, hash = catalog.fingerprint(entry.def)
    local track = trackStore.entry(entry)
    out.tracks[#out.tracks + 1] = {
      id = entry.name, title = entry.title, hash = hash,
      metres = math.floor(track.length / config.METER * 10 + 0.5) / 10,
      boards = #renderer.boardSpots(track),
    }
  end
  for _, spec in ipairs(garage) do out.cars[#out.cars + 1] = { id = spec.id, name = spec.name } end
  -- Supporters' places in the pool: the made-up sponsors' (src/sponsors.lua).
  out.poolPlaces = #require("src.sponsors").madeUp
  return out
end

-- The same, as the file's text: keys in a fixed order, one track to a line, so
-- a change reads well in a diff.
function laps.serverDataText()
  local data = laps.serverData()
  local lines = {}
  for i, t in ipairs(data.tracks) do
    lines[i] = string.format('    {"id": %s, "title": %s, "hash": %s, "metres": %s, "boards": %d}',
      json.encode(t.id), json.encode(t.title), json.encode(t.hash), json.encode(t.metres), t.boards)
  end
  local cars = {}
  for i, car in ipairs(data.cars) do
    cars[i] = string.format('    {"id": %s, "name": %s}', json.encode(car.id), json.encode(car.name))
  end
  return '{\n  "tracks": [\n' .. table.concat(lines, ",\n") .. '\n  ],\n  "cars": [\n' .. table.concat(cars, ",\n")
    .. '\n  ],\n  "poolPlaces": ' .. data.poolPlaces .. '\n}\n'
end

-- Whether a lap can go on a board: why not, or nil when it can.
function laps.refusal(lap)
  if lap.mode ~= "trial" then return "not a time trial" end
  if lap.rules ~= "clean" then return "only CLEAN laps go on the boards" end
  if not lap.entry or not lap.entry.builtin then return "only the built-in tracks have boards" end
  if not laps.HANDLINGS[lap.handling] then return "EASY laps stay off the boards" end
  if lap.tuned then return "tuned cars stay off the boards" end
  if not account.driver() then return "no driver" end
  if not settings.sendLaps then return "sending laps is off" end
  return nil
end

local function hex(raw)
  return love.data.encode("string", "hex", raw)
end

-- The message a lap's proof signs. server/laps.go's lapMessage builds the same.
function laps.message(at, body)
  local fields = table.concat({ body.track, body.hash, body.car, body.handling, body.gearbox,
    tostring(body.ms), body.ghost }, "|")
  return "lap|" .. tostring(at) .. "|" .. hex(compat.hash("sha256", fields))
end

-- The request for a lap, signed, or nil and why.
function laps.body(lap, at)
  local driver = account.driver()
  local key = driver and account.unbase64url(driver.key)
  if not key then return nil, "no driver" end
  local ghost = ghostCode.encode(lap.frames or {}, lap.hz or settings.GHOST_HZ)
  if not ghost then return nil, "no ghost" end
  local catalog = require("src.tracks.catalog")
  local _, hash = catalog.fingerprint(lap.entry.def)
  local body = {
    driver = driver.id, at = at or os.time(),
    track = lap.entry.name, hash = hash, car = lap.car, handling = lap.handling,
    gearbox = lap.gearbox or "auto", version = config.VERSION,
    ms = math.floor(lap.time * 1000 + 0.5), ghost = ghost,
  }
  body.proof = account.proofOf(key, laps.message(body.at, body))
  return body
end

local function reply(body, err, refusal, fallback)
  local ok, data = pcall(json.decode, body or refusal or "")
  if not ok or type(data) ~= "table" then data = {} end
  if body then return data, nil end
  if err == "no https" then return nil, "This version can't reach the boards" end
  return nil, type(data.error) == "string" and data.error or fallback
end

-- Sends a lap that qualifies. done(answer) with the server's {best, place, of,
-- message}, or done(nil, why). Returns a function that stops waiting.
function laps.post(lap, done)
  local body, why = laps.body(lap)
  if not body then
    done(nil, why)
    return function() end
  end
  local id
  local host = settings.serverAddress()
  local asking = online.resolve(function(base, problem)
    if not base then return done(nil, problem) end
    id = net.post(base .. config.LAPS_API_PATH, json.encode(body), function(text, err, _, refusal)
      done(reply(text, err, refusal, "Couldn't reach " .. host))
    end)
  end)
  if asking and not id then id = asking end
  return function() net.cancel(id) end
end

function laps.fetch(path, done)
  local id
  local host = settings.serverAddress()
  local asking = online.resolve(function(base, problem)
    if not base then return done(nil, problem) end
    id = net.get(base .. path, function(text, err, _, refusal)
      done(reply(text, err, refusal, "Couldn't reach " .. host))
    end)
  end)
  if asking and not id then id = asking end
  return function() net.cancel(id) end
end

local function cleanRow(raw)
  if type(raw) ~= "table" then return nil end
  local id, ms, place = tonumber(raw.id), tonumber(raw.ms), tonumber(raw.place)
  local name = type(raw.name) == "string" and raw.name:match("^[%w_%-]+$")
  if not id or not ms or not place or not name or #name > 16 then return nil end
  local function word(v) return type(v) == "string" and v:match("^[%w_]+$") and #v <= 24 and v or "" end
  return {
    id = id, place = place, name = name, ms = ms, time = ms / 1000,
    car = word(raw.car), handling = word(raw.handling), gearbox = word(raw.gearbox),
    date = type(raw.date) == "string" and raw.date:match("^%d%d%d%d%-%d%d%-%d%d$") or nil,
  }
end

-- A board: done({rows, drivers}) or done(nil, why). car "" or nil is every car.
function laps.board(track, car, done)
  local path = config.LAPS_API_PATH .. "/" .. track
  if car and car ~= "" then path = path .. "?car=" .. car end
  return laps.fetch(path, function(data, why)
    if not data then return done(nil, why) end
    local rows = {}
    if type(data.laps) == "table" then
      for _, raw in ipairs(data.laps) do
        local row = cleanRow(raw)
        if row and #rows < laps.BOARD_ROWS then rows[#rows + 1] = row end
      end
    end
    done({ rows = rows, drivers = tonumber(data.drivers) or #rows })
  end)
end

-- A lap's ghost: done(frames, hz, car) or done(nil, why).
function laps.ghost(id, done)
  return laps.fetch(config.LAPS_API_PATH .. "/ghost/" .. tostring(id), function(data, why)
    if not data then return done(nil, why) end
    local frames, hz = ghostCode.decode(data.ghost)
    if not frames then return done(nil, "That ghost can't be read") end
    done(frames, hz, type(data.car) == "string" and data.car or nil)
  end)
end

return laps
