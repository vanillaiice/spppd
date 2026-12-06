-- A ghost as text small enough to send: the lap board keeps one with each lap.
--
--   G1|HZ|BASE64
--
-- BASE64 is zlib over little-endian integers: the first frame as three int32
-- (x and y in world pixels, the angle in hundredths of a radian), then each
-- frame after it as three int16 steps from the one before. The relay reads the
-- same format (server/laps.go), so a change here is a change there.
local ghostCode = {}

ghostCode.VERSION = "G1"
-- Five minutes at 15 a second, and the frame at the line.
ghostCode.MAX_FRAMES = 5 * 60 * 15 + 1
local STEP_LIMIT = 32767

local function round(v) return math.floor(v + 0.5) end

-- frames is the flat {x, y, a, x, y, a, …} a race records. Returns nil when it
-- can't be sent: empty, too long, or a step too big for a car.
function ghostCode.encode(frames, hz)
  local n = math.floor(#frames / 3)
  if n < 2 or n > ghostCode.MAX_FRAMES then return nil end
  local parts = {}
  local px, py, pa = round(frames[1]), round(frames[2]), round(frames[3] * 100)
  parts[1] = love.data.pack("string", "<i4i4i4", px, py, pa)
  for i = 1, n - 1 do
    local x, y, a = round(frames[i * 3 + 1]), round(frames[i * 3 + 2]), round(frames[i * 3 + 3] * 100)
    local dx, dy, da = x - px, y - py, a - pa
    if math.abs(dx) > STEP_LIMIT or math.abs(dy) > STEP_LIMIT or math.abs(da) > STEP_LIMIT then return nil end
    parts[#parts + 1] = love.data.pack("string", "<i2i2i2", dx, dy, da)
    px, py, pa = x, y, a
  end
  local packed = love.data.compress("string", "zlib", table.concat(parts))
  return ghostCode.VERSION .. "|" .. tostring(hz) .. "|" .. love.data.encode("string", "base64", packed)
end

-- Returns frames and their rate, or nil and why.
function ghostCode.decode(text)
  if type(text) ~= "string" or #text > 200000 then return nil, "too big" end
  local version, hz, body = text:match("^(G%d+)|(%d+)|([%w%+/=]+)$")
  if version ~= ghostCode.VERSION then return nil, "not a ghost" end
  hz = tonumber(hz)
  if not hz or hz < 1 or hz > 60 then return nil, "bad rate" end
  local okRaw, raw = pcall(love.data.decode, "string", "base64", body)
  if not okRaw then return nil, "bad text" end
  local okData, data = pcall(love.data.decompress, "string", "zlib", raw)
  if not okData or type(data) ~= "string" then return nil, "bad data" end
  local steps = (#data - 12) / 6
  if steps < 1 or steps % 1 ~= 0 or steps + 1 > ghostCode.MAX_FRAMES then return nil, "bad length" end
  local x, y, a = love.data.unpack("<i4i4i4", data)
  local frames = { x, y, a / 100 }
  local at = 13
  for _ = 1, steps do
    local dx, dy, da
    dx, dy, da, at = love.data.unpack("<i2i2i2", data, at)
    x, y, a = x + dx, y + dy, a + da
    frames[#frames + 1] = x
    frames[#frames + 1] = y
    frames[#frames + 1] = a / 100
  end
  return frames, hz
end

return ghostCode
