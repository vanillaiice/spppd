-- Tilt steering: the phone held like a wheel, read from its accelerometer. Only
-- LÖVE 12 has love.sensor; 11 and the browser build go without.
--
-- The accelerometer reads "up" in the phone's own frame (portrait, +x right, +y
-- to the top, +z out of the glass), so the game turns that into the screen's
-- frame for the way the screen is held, and steers by the angle between up and
-- the screen's top. Level is straight ahead, held flat or tipped back alike.
local tilt = {}

-- Where the screen's right and top point, in the phone's own frame, for each
-- way LÖVE says the display is held. SDL's "landscape" is right side up.
local FRAMES = {
  portrait = { right = { 1, 0 }, top = { 0, 1 } },
  portraitflipped = { right = { -1, 0 }, top = { 0, -1 } },
  landscape = { right = { 0, -1 }, top = { 1, 0 } },
  landscapeflipped = { right = { 0, 1 }, top = { -1, 0 } },
}

-- Gravity barely shows across the glass when it lies flat: no steering then.
local FLAT = 2.5    -- m/s^2 of the 9.8
local DEADZONE = math.rad(2)
-- Smoothing against a shaky hand, in seconds.
local SMOOTH = 0.05

local enabled = false
local smoothed, lastTime = nil, nil

-- The tilt sensor's reading, x, y, z, or nil. Tests put their own here.
function tilt.source()
  local sensor = love.sensor
  if not sensor or not enabled then return nil end
  local ok, x, y, z = pcall(sensor.getData, "accelerometer")
  if not ok then return nil end
  return x, y, z
end

function tilt.orientation()
  if love.window and love.window.getDisplayOrientation then
    local ok, o = pcall(love.window.getDisplayOrientation)
    if ok and FRAMES[o] then return o end
  end
  return "landscape"
end

-- Whether this device can steer by tilt.
function tilt.available()
  if tilt.fake ~= nil then return tilt.fake end
  local sensor = love.sensor
  if not sensor or not sensor.hasSensor then return false end
  local ok, has = pcall(sensor.hasSensor, "accelerometer")
  return ok and has == true
end

-- Turns the sensor on while tilt steers, and off when it stops, to spare the battery.
function tilt.setEnabled(on)
  if on == enabled then return end
  enabled = on
  smoothed, lastTime = nil, nil
  if love.sensor and tilt.fake == nil then pcall(love.sensor.setEnabled, "accelerometer", on) end
end

-- The angle in radians the screen is turned from level, clockwise positive (the
-- way a wheel turns right), or nil when it's lying too flat to tell.
function tilt.angle(x, y, orientation)
  local f = FRAMES[orientation] or FRAMES.landscape
  local across = x * f.right[1] + y * f.right[2]
  local up = x * f.top[1] + y * f.top[2]
  if across * across + up * up < FLAT * FLAT then return nil end
  -- Turned clockwise, up swings over to the screen's left.
  return math.atan2(-across, up)
end

-- Steering, -1..1, for full lock at `lock` radians, smoothed over time.
function tilt.steer(lock, now)
  local x, y = tilt.source()
  if not x then return 0 end
  local angle = tilt.angle(x, y, tilt.orientation()) or 0
  now = now or (love.timer and love.timer.getTime()) or 0
  if smoothed and lastTime then
    local k = 1 - math.exp(-math.max(0, now - lastTime) / SMOOTH)
    smoothed = smoothed + (angle - smoothed) * k
  else
    smoothed = angle
  end
  lastTime = now
  local a = smoothed
  if math.abs(a) < DEADZONE then return 0 end
  a = a - (a > 0 and DEADZONE or -DEADZONE)
  return math.max(-1, math.min(1, a / (lock - DEADZONE)))
end

return tilt
