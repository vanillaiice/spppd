-- Small eased movements for an interface drawn afresh every frame: a value per
-- id that follows its target over a few frames instead of jumping. Only looks:
-- nothing here moves where a press lands, so a tap goes where it always did.
--
-- A value nobody asked for in a frame is dropped, so a widget that comes back
-- (a new screen, a reopened sheet) starts where it is rather than sliding in
-- from where it was last seen.
local motion = { values = {}, used = {} }

local function frameTime()
  if not (love.timer and love.timer.getDelta) then return 0 end
  return math.min(0.05, love.timer.getDelta())
end

-- The value for id, moved towards target at rate (per second: higher is
-- quicker; 20 is about a tenth of a second to get most of the way).
function motion.to(id, target, rate)
  local v = motion.values[id]
  local dt = frameTime()
  if v == nil or dt <= 0 then
    v = target
  else
    v = v + (target - v) * (1 - math.exp(-rate * dt))
    if math.abs(target - v) < 0.001 then v = target end
  end
  motion.values[id] = v
  motion.used[id] = true
  return v
end

-- Forgets id, so it next starts at its target.
function motion.snap(id)
  motion.values[id] = nil
end

-- Called once a frame, after the drawing.
function motion.endFrame()
  for id in pairs(motion.values) do
    if not motion.used[id] then motion.values[id] = nil end
  end
  motion.used = {}
end

-- 0..1 eased out, for something with a start time: t seconds of length seconds.
function motion.out(t, length)
  local k = math.max(0, math.min(1, t / length))
  return 1 - (1 - k) ^ 3
end

return motion
