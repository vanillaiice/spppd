-- The laugh of a car that won tail first (Race:tookFlag): a flash of its
-- headlights right, left, then both twice. It has no sound yet; one would have to
-- end before the results come up, as they fade the sound out.
local laugh = {}

-- When each starts and how long it lasts, in seconds from the flag, and the lamps
-- it lights.
laugh.BEATS = {
  { at = 1.0, length = 0.24, lamps = "R" },
  { at = 1.4, length = 0.24, lamps = "L" },
  { at = 1.8, length = 0.2, lamps = "LR" },
  { at = 2.12, length = 0.2, lamps = "LR" },
}
laugh.DARK = 0.7   -- the headlights go out here, so the first flash shows at night
laugh.LENGTH = 2.6 -- and come back here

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
