-- The laugh of a car that won tail first (Race:tookFlag): four notes on its horn
-- with a flash of its headlights on each, right, left, then both twice. It comes
-- after the finish jingle and is over before the results fade the sound out.
local laugh = {}

-- When each starts, how long it lasts, in seconds from the flag, the lamps it
-- lights and its pitch in semitones from the horn's own.
laugh.BEATS = {
  { at = 1.0, length = 0.24, lamps = "R", note = 4 },
  { at = 1.4, length = 0.24, lamps = "L", note = 2 },
  { at = 1.8, length = 0.2, lamps = "LR", note = 0 },
  { at = 2.12, length = 0.2, lamps = "LR", note = 0 },
}
laugh.DARK = 0.7   -- the headlights go out here, so the first flash shows at night
laugh.LENGTH = 2.6 -- and come back here

-- Steps one car's laugh, after audio.hornStep, whose horn it takes over. Leaves
-- the lamps lit in car.wink, "" for none, or nil when it isn't laughing.
function laugh.step(car, dt)
  if not car.backwardsWin then return end
  local t = car.laughTime or 0
  car.laughTime = t + dt
  car.wink = nil
  if t < laugh.DARK or t >= laugh.LENGTH then return end
  car.wink = ""
  car.hornRatio, car.hornSounding = 1, false
  for _, beat in ipairs(laugh.BEATS) do
    if t >= beat.at and t < beat.at + beat.length then
      car.wink = beat.lamps
      car.hornRatio, car.hornSounding = 2 ^ (beat.note / 12), true
    end
  end
end

return laugh
