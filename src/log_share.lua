-- SHARE RACE LOGS (SETTINGS, MORE): off unless the player turns it on. Then each
-- offline race on a built-in track keeps a lite race log (src/race_log.lua) in
-- racelogs/outbox, and this sends them to the server's /api/racelogs one at a
-- time, between races, for teaching the bots to drive like people.
--
-- A log holds the hands and where the car went, the car, track and settings. No
-- name, driver or account: only a random id for this install, so one player's
-- logs can be told apart from another's. A log the server took, or refused for
-- good, is deleted here; offline or busy, it waits and goes later.
local config = require("src.config")
local settings = require("src.settings")
local net = require("src.net_http")
local raceLog = require("src.race_log")
local compat = require("src.compat")

local share = {}

share.RETRY_SECONDS = 300   -- after the server was busy or out of reach
share.NOT_HERE_SECONDS = 3600  -- after a server that doesn't take logs
share.INSTALL_FILE = "racelogs/install-id"
-- A request's body stays under 64 kB: past that LÖVE 12's lua-https spoils the
-- body with header text, or crashes, when the request has headers of its own.
share.PART_BYTES = 48 * 1024

local ready        -- outbox paths that are whole, set on the first update
local sending      -- the request under way, if any
local waitUntil = 0

-- Whether this game can send at all: not in the browser, which has no HTTPS.
function share.supported()
  return net.available()
end

-- Whether a race started with opts should be logged for sending.
function share.wants(opts)
  if not settings.shareRaceLogs or not share.supported() then return false end
  if opts.demo or opts.replay or opts.online or opts.map then return false end
  if opts.mode == "freestyle" then return false end
  return opts.entry ~= nil and opts.entry.builtin == true
end

-- This install's random id, made the first time it's asked for. It names nothing
-- but the install.
function share.installId()
  local id = love.filesystem.read(share.INSTALL_FILE)
  id = id and id:match("^(%x+)")
  if id and #id == 32 then return id end
  local parts = {}
  for i = 1, 16 do parts[i] = string.format("%02x", love.math.random(0, 255)) end
  id = table.concat(parts)
  love.filesystem.createDirectory(raceLog.DIR)
  love.filesystem.write(share.INSTALL_FILE, id .. "\n")
  return id
end

local function inOutbox(path)
  return path:sub(1, #raceLog.SHARE_DIR + 1) == raceLog.SHARE_DIR .. "/"
end

-- Turning it off deletes what's waiting.
function share.clear()
  for _, f in ipairs(raceLog.list(raceLog.SHARE_DIR)) do
    if f.path ~= raceLog.path() then love.filesystem.remove(f.path) end
  end
  if ready then ready = {} end
  if sending then net.cancel(sending.id) end
  sending = nil
end

function share.setOn(on)
  settings.shareRaceLogs = on and true or false
  if not on then share.clear() end
end

local function oldestReady()
  local best
  for path in pairs(ready) do
    if not best or path < best then best = path end
  end
  return best
end

local function hex(raw)
  return (raw:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

-- Sends a log in parts of PART_BYTES, one after another. The upload's id is its
-- hash, so the server can check the parts make the log, and a log sent again
-- after a break is the same upload.
local function send(path, base)
  local bytes = love.filesystem.read(path)
  if not bytes or #bytes == 0 then
    ready[path] = nil
    love.filesystem.remove(path)
    sending = nil
    return
  end
  local upload = hex(compat.hash("sha256", bytes)):sub(1, 32)
  local parts = math.ceil(#bytes / share.PART_BYTES)
  local function sendPart(i)
    local job = { path = path }
    sending = job
    local url = string.format("%s%s?install=%s&upload=%s&part=%d&parts=%d", base, config.RACELOGS_API_PATH,
      share.installId(), upload, i, parts)
    local body = bytes:sub((i - 1) * share.PART_BYTES + 1, i * share.PART_BYTES)
    job.id = net.request(url, function(_, _, code)
      if sending ~= job then return end
      sending = nil
      if code == 202 and i < parts then
        return sendPart(i + 1)
      end
      -- 201: taken. 404 or 405: this server doesn't take logs (yet), so they wait
      -- an hour. 429, 5xx or no answer: try later. Any other refusal is for good.
      if code == 404 or code == 405 then
        waitUntil = love.timer.getTime() + share.NOT_HERE_SECONDS
      elseif code and (code == 201 or (code >= 400 and code < 500 and code ~= 429)) then
        ready[path] = nil
        love.filesystem.remove(path)
      else
        waitUntil = love.timer.getTime() + share.RETRY_SECONDS
      end
    end, "POST", body, "application/octet-stream")
  end
  sendPart(1)
end

-- Every frame. Sends nothing while a log is being kept, so a race has the
-- connection to itself.
function share.update()
  if not ready then
    ready = {}
    -- At launch every log in the outbox is whole: nothing's writing yet.
    for _, f in ipairs(raceLog.list(raceLog.SHARE_DIR)) do ready[f.path] = true end
  end
  for _, path in ipairs(raceLog.closed()) do
    if inOutbox(path) then ready[path] = true end
  end
  if sending or not settings.shareRaceLogs or raceLog.active() then return end
  if love.timer.getTime() < waitUntil or not share.supported() then return end
  local path = oldestReady()
  if not path then return end
  local job = { path = path }
  sending = job
  local online = require("src.tracks.online")
  local asking = online.resolve(function(base)
    if sending ~= job then return end
    if not base then
      sending = nil
      waitUntil = love.timer.getTime() + share.RETRY_SECONDS
      return
    end
    send(path, base)
  end)
  if asking and sending == job then job.id = asking end
end

-- For the tests: forget what's known, as at launch.
function share.reset()
  ready, sending, waitUntil = nil, nil, 0
end

return share
