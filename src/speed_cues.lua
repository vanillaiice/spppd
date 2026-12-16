-- How fast the race looks and sounds: the camera's pull-back, its buffet, the
-- side blur, the wind and the road's roar, all by speed (m/s). Only what's shown
-- and heard, never the physics. The camera holds close through the middle and
-- pulls back late, and the cues come in from about 90 km/h, so 100 feels like
-- 100 (picked 2026-12-06 from three takes; streaks and board whooshes came with
-- it, in src/render/speed_lines.lua and audio.whoosh).
local cues = {}

local function clamp01(v) return math.max(0, math.min(1, v)) end

-- How far the camera has pulled back, 0 at rest to 1 flat out.
function cues.pullBack(speed)
  local t = clamp01((speed - 22) / 68)
  return t * t * (3 - 2 * t)
end

-- Smoothed tread speed deficit, in m/s. ABS still scrubs rubber without
-- reaching the slide threshold that produces tyre smoke.
function cues.brakeScrub(speed, brake, spin)
  return clamp01((speed - 14) / 16) * clamp01(((brake or 0) - 0.5) * 2)
    * clamp01((-spin - 0.5) / 3)
end

-- The camera's shake from the air at speed.
function cues.buffet(speed)
  return math.max(0, speed - 25) / 65 * 0.035
end

-- How far the sides of the frame smear.
function cues.sideBlur(speed)
  return clamp01((speed - 25) / 65) * 0.01
end

-- The wind and the road's roar, as loops' volumes.
function cues.wind(speed)
  return 0.36 * math.max(0, (speed - 11) / 79) ^ 0.7
end

function cues.road(speed)
  return 0.3 * clamp01(speed / 69) ^ 0.6
end

return cues
