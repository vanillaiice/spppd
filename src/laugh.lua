-- The laugh of a car that won tail first (Race:tookFlag): a flash of its
-- headlights right, left, right, left, then both twice. It has no sound yet; one
-- would have to end before the results come up, as they fade the sound out.
local laugh = {}

-- When each starts and how long it lasts, in seconds from the flag, and the lamps
-- it lights.
laugh.BEATS = {
  { at = 0.6, length = 0.2, lamps = "R" },
  { at = 0.85, length = 0.2, lamps = "L" },
  { at = 1.2, length = 0.2, lamps = "R" },
  { at = 1.45, length = 0.2, lamps = "L" },
  { at = 1.85, length = 0.22, lamps = "LR" },
  { at = 2.2, length = 0.22, lamps = "LR" },
}
laugh.DARK = 0.35  -- the headlights go out here, so the first flash shows at night
laugh.LENGTH = 2.7 -- and come back here

-- Steps one car's laugh. Leaves the lamps lit in car.wink, "" for none, or nil
-- when it isn't laughing.
function laugh.step(car, dt)
  if not car.backwardsWin then return end
  local t = car.laughTime or 0
  car.laughTime = t + dt
  car.wink = nil
  if t < laugh.DARK or t >= laugh.LENGTH then return end
  car.wink = ""
  for _, beat in ipairs(laugh.BEATS) do
    if t >= beat.at and t < beat.at + beat.length then
      car.wink = beat.lamps
    end
  end
end

return laugh
