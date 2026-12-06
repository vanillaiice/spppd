-- TEMPORARY: three takes on how fast the race looks and sounds, switched from the
-- pause menu (SPEED FEEL) until the player picks one. Only what's shown and
-- heard changes, never the physics, so lap times and online races don't care.
--   A  as it was: the camera pulls back from a standstill, and the cues for speed
--      (buffet, side blur, wind) only start up near the top.
--   B  the camera holds close through the middle and pulls back late; buffet,
--      side blur, wind and road roar come in from about 90 km/h.
--   C  B, plus streaks of air past the car and a whoosh past each board.
local feel = { take = os.getenv("SPPPD_FEEL") or "A", TAKES = { "A", "B", "C" } }

local function clamp01(v) return math.max(0, math.min(1, v)) end

function feel.next(direction)
  for i, t in ipairs(feel.TAKES) do
    if t == feel.take then
      feel.take = feel.TAKES[(i - 1 + direction) % #feel.TAKES + 1]
      return feel.take
    end
  end
  feel.take = "A"
  return feel.take
end

function feel.late() return feel.take == "A" end
function feel.extras() return feel.take == "C" end

-- How far the camera has pulled back, 0 at rest to 1 flat out (speed in m/s).
function feel.pullBack(speed)
  if feel.late() then return math.min(1, speed / 85) end
  local t = clamp01((speed - 22) / 68)
  return t * t * (3 - 2 * t)
end

-- The camera's shake from the air at speed.
function feel.buffet(speed)
  if feel.late() then return math.max(0, speed - 45) / 45 * 0.035 end
  return math.max(0, speed - 25) / 65 * 0.035
end

-- How far the sides of the frame smear.
function feel.sideBlur(speed)
  if feel.late() then return clamp01((speed - 45) / 45) * 0.01 end
  return clamp01((speed - 25) / 65) * 0.01
end

-- The wind and the road's roar, as loops' volumes.
function feel.wind(speed)
  if feel.late() then return math.max(0, (speed - 18) / 110) * 0.55 end
  return 0.36 * math.max(0, (speed - 11) / 79) ^ 0.7
end

function feel.road(speed)
  if feel.late() then return math.min(0.3, speed / 230) end
  return 0.3 * clamp01(speed / 69) ^ 0.6
end

return feel
