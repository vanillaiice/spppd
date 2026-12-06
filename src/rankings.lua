-- The ranked board and drivers' standings, read over HTTPS from the relay's web
-- side (server/ranked.go), as the lap boards are.
local config = require("src.config")
local laps = require("src.laps")

local rankings = {}

rankings.TOP_ROWS = 10

local function name(v)
  return type(v) == "string" and #v <= 16 and v:match("^[%w_%-]+$") or nil
end

local function count(v)
  v = tonumber(v)
  return v and v >= 0 and math.floor(v) or nil
end

local function word(v)
  return type(v) == "string" and #v <= 24 and v:match("^[%w_]+$") or ""
end

-- The top of the board: done({rows, drivers}) or done(nil, why).
function rankings.top(done)
  return laps.fetch(config.RANKINGS_API_PATH, function(data, why)
    if not data then return done(nil, why) end
    local rows = {}
    for _, raw in ipairs(type(data.rows) == "table" and data.rows or {}) do
      local row = type(raw) == "table" and {
        rank = count(raw.rank), name = name(raw.name), rating = count(raw.rating),
        races = count(raw.races) or 0, wins = count(raw.wins) or 0, car = word(raw.car),
      }
      if row and row.rank and row.name and row.rating and #rows < rankings.TOP_ROWS then rows[#rows + 1] = row end
    end
    done({ rows = rows, drivers = count(data.drivers) or #rows })
  end)
end

-- One driver's standing: done({rating, rank, races, placement, wins, podiums}) or
-- done(nil, why). rank is 0 off the board: still placing, or no race in 30 days.
function rankings.driver(who, done)
  return laps.fetch(config.DRIVERS_API_PATH .. who, function(data, why)
    if not data then return done(nil, why) end
    local standing = {
      rating = count(data.rating), rank = count(data.rank) or 0, races = count(data.races) or 0,
      placement = count(data.placement) or 5, wins = count(data.wins) or 0, podiums = count(data.podiums) or 0,
    }
    if not standing.rating then return done(nil, "The server's answer can't be read") end
    done(standing)
  end)
end

local function ordinal(n)
  local tens, ones = n % 100, n % 10
  local suffix = "TH"
  if tens < 11 or tens > 13 then
    suffix = ({ "ST", "ND", "RD" })[ones] or "TH"
  end
  return n .. suffix
end
rankings.ordinal = ordinal

-- A standing in a few words: "1032, 12TH", or "PLACING 2/5".
function rankings.describe(s)
  if not s then return "" end
  if s.races < s.placement then return string.format("PLACING %d/%d", s.races, s.placement) end
  if s.rank > 0 then return string.format("%d, %s", s.rating, ordinal(s.rank)) end
  return tostring(s.rating)
end

return rankings
