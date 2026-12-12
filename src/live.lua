-- What the game asks spppd.xyz at start, once: the newest version, for the main
-- menu to say so, and the boards supporters bought (src/sponsors.lua). Both are
-- plain downloads that send nothing about the player. The boards are kept in the
-- save folder, so they show offline too, each until its last day. The browser
-- build, with no HTTPS, asks nothing: it's always the newest, and shows the
-- made-up sponsors.
local config = require("src.config")
local json = require("src.lib.json")
local net = require("src.net_http")
local sponsors = require("src.sponsors")

local live = {
  newer = nil,  -- the newest version, when it's newer than this one
}

local KEPT = "boards.json"

-- "4.10.0" -> { 4, 10, 0 }, or nil.
local function parts(v)
  local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.(%d+)$")
  if not a then return nil end
  return { tonumber(a), tonumber(b), tonumber(c) }
end

-- Whether version a is newer than b.
function live.isNewer(a, b)
  local pa, pb = parts(a), parts(b)
  if not pa or not pb then return false end
  for i = 1, 3 do
    if pa[i] ~= pb[i] then return pa[i] > pb[i] end
  end
  return false
end

function live.today()
  return os.date("!%Y-%m-%d")
end

local function decode(text)
  local ok, data = pcall(json.decode, text or "")
  return ok and type(data) == "table" and data or nil
end

-- The boards kept from last time, if any.
local function useKept()
  local text = love.filesystem.getInfo(KEPT) and love.filesystem.read(KEPT)
  local data = text and decode(text)
  if data then sponsors.use(data, live.today()) end
end

function live.start()
  useKept()
  if not net.available() then return end
  net.get(config.BOARDS_URL, function(body)
    local data = body and decode(body)
    if not data then return end
    sponsors.use(data, live.today())
    love.filesystem.write(KEPT, body)
  end)
  if config.UPDATE_NOTICE then
    net.get(config.VERSION_URL, function(body)
      local data = body and decode(body)
      if data and live.isNewer(data.version, config.VERSION) then
        -- The codename the site says, if it's a short plain word; else our own.
        local name = type(data.codename) == "string" and #data.codename <= 12 and data.codename:match("^%u+$")
        live.newer = name and data.version .. " " .. name or config.versionName(data.version)
      end
    end)
  end
end

return live
