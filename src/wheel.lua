-- A racing wheel and pedals: any joystick, read axis by axis, as set on
-- CONTROLS > WHEEL. A wheel mostly isn't a gamepad to SDL, and when one is (an
-- Xbox wheel on Windows), its stick-and-trigger reading is the wrong shape, so
-- a joystick with a wheel axis set is left out of the pad reading altogether.
--
-- settings.wheel keeps:
--   steer = { guid =, axis =, sign = 1 or -1 }, turned right is sign's way
--   gas, brake = { guid =, axis =, rest =, full = }, the axis at rest and pressed
--   range = how much of the axis is full lock, 0.25..1
--   buttons = { [action] = { guid =, button = } }
--   name = the wheel's name, as last seen
-- Each part keeps its own device, so pedals plugged in apart from the wheel work.
local settings = require("src.settings")

local wheel = {}

-- What a wheel's buttons can be set to. Gas and brake are the pedals.
wheel.ACTIONS = {
  "handbrake", "boost", "shiftUp", "shiftDown", "respawn", "camera", "lowBeam", "highBeam", "radio", "horn",
  "pause",
}
wheel.RANGES = { 1, 0.75, 0.5, 0.33, 0.25 }
wheel.DEFAULT_RANGE = 0.5

-- How far an axis moves before a waiting row takes it.
local STEER_WAKE, PEDAL_WAKE = 0.35, 0.5
-- A pedal resting a hair off its stop isn't pressed.
local PEDAL_SLACK = 0.04
local STEER_DEADZONE = 0.01
-- A pedal let go of has stopped moving for this long, in seconds.
local SETTLE = 0.3

local function config()
  if type(settings.wheel) ~= "table" then settings.wheel = {} end
  return settings.wheel
end
wheel.config = config

local function joysticks()
  if not love.joystick then return {} end
  return love.joystick.getJoysticks()
end

local function find(guid)
  if type(guid) ~= "string" then return nil end
  for _, j in ipairs(joysticks()) do
    if j:isConnected() and j:getGUID() == guid then return j end
  end
  return nil
end

local function axisBind(kind)
  local b = config()[kind]
  if type(b) ~= "table" or type(b.guid) ~= "string" or type(b.axis) ~= "number" then return nil end
  if kind == "steer" then
    if b.sign ~= 1 and b.sign ~= -1 then return nil end
  elseif type(b.rest) ~= "number" or type(b.full) ~= "number" or math.abs(b.full - b.rest) < 0.2 then
    return nil
  end
  return b
end
wheel.bind = axisBind

-- The axis's reading, or nil when it's not set or not plugged in.
local function read(b)
  local j = b and find(b.guid)
  if not j or b.axis < 1 or b.axis > j:getAxisCount() then return nil end
  return j:getAxis(b.axis)
end

function wheel.range()
  local r = config().range
  for _, v in ipairs(wheel.RANGES) do
    if v == r then return r end
  end
  return wheel.DEFAULT_RANGE
end

local function clamp(v, lo, hi)
  return math.max(lo, math.min(hi, v))
end

-- Steering, -1..1, straight from the wheel: no curve, so the car's wheels turn
-- the way the player's do. nil without a wheel.
function wheel.steer()
  local b = axisBind("steer")
  local v = read(b)
  if not v then return nil end
  v = v * b.sign / wheel.range()
  if math.abs(v) < STEER_DEADZONE then return 0 end
  return clamp(v, -1, 1)
end

local function pedal(kind)
  local b = axisBind(kind)
  local v = read(b)
  if not v then return nil end
  local a = (v - b.rest) / (b.full - b.rest)
  return clamp((a - PEDAL_SLACK) / (1 - PEDAL_SLACK), 0, 1)
end

function wheel.gas() return pedal("gas") end
function wheel.brake() return pedal("brake") end

-- True when this joystick drives as a wheel, so its pad reading is left alone.
local function guidOf(joystick)
  return joystick and joystick.getGUID and joystick:getGUID()
end

function wheel.isWheel(joystick)
  local guid
  for _, kind in ipairs({ "steer", "gas", "brake" }) do
    local b = axisBind(kind)
    if b then
      guid = guid or guidOf(joystick)
      if b.guid == guid then return true end
    end
  end
  return false
end

-- True when any part that's set is on this joystick, buttons too.
function wheel.uses(joystick)
  if wheel.isWheel(joystick) then return true end
  local guid = guidOf(joystick)
  if not guid then return false end
  for _, b in pairs(config().buttons or {}) do
    if type(b) == "table" and b.guid == guid then return true end
  end
  return false
end

function wheel.buttonFor(action)
  local b = (config().buttons or {})[action]
  if type(b) == "table" and type(b.guid) == "string" and type(b.button) == "number" then return b end
  return nil
end

local function actionOf(joystick, button)
  local guid = joystick:getGUID()
  for _, action in ipairs(wheel.ACTIONS) do
    local b = wheel.buttonFor(action)
    if b and b.guid == guid and b.button == button then return action end
  end
  return nil
end

-- A wheel's button, as a key of its own the input knows.
function wheel.pressed(joystick, button)
  local action = actionOf(joystick, button)
  if action then require("src.input").press("wheel:" .. action) end
end

function wheel.released(joystick, button)
  local action = actionOf(joystick, button)
  if action then require("src.input").release("wheel:" .. action) end
end

-- The joystick that looks most like a wheel, for its name: the one set, or else
-- the first that isn't a gamepad, or else any.
function wheel.device()
  for _, kind in ipairs({ "steer", "gas", "brake" }) do
    local b = axisBind(kind)
    local j = b and find(b.guid)
    if j then return j end
  end
  local first
  for _, j in ipairs(joysticks()) do
    if j:isConnected() then
      if not j:isGamepad() then return j end
      first = first or j
    end
  end
  return first
end

-- Setting it up ---------------------------------------------------------------
-- A row waiting for an axis watches every axis of every joystick from where it
-- stood when the row was picked, and takes the one that moves.

function wheel.watch(kind)
  local w = { kind = kind, base = {}, age = 0 }
  for _, j in ipairs(joysticks()) do
    if j:isConnected() then
      local guid = j:getGUID()
      for axis = 1, j:getAxisCount() do
        w.base[guid .. "#" .. axis] = { j = j, guid = guid, axis = axis, value = j:getAxis(axis) }
      end
    end
  end
  return w
end

-- The axis that's moved furthest from where it was, leaving out skip (a bind).
local function moved(w, skip)
  local best, by = nil, 0
  for _, a in pairs(w.base) do
    local taken = skip and skip.guid == a.guid and skip.axis == a.axis
    if not taken and a.j:isConnected() then
      local d = math.abs(a.j:getAxis(a.axis) - a.value)
      if d > by then best, by = a, d end
    end
  end
  return best, by
end

-- Steps a watch; returns the bind once the axis is found, else nil.
function wheel.step(w, dt)
  w.age = w.age + dt
  if w.kind == "steer" then
    local a, by = moved(w, nil)
    if a and by > STEER_WAKE then
      local v = a.j:getAxis(a.axis)
      w.name = a.j:getName()
      return { guid = a.guid, axis = a.axis, sign = v > a.value and 1 or -1 }
    end
    return nil
  end
  -- A pedal: find the axis, follow it down to the floor, and take where it comes
  -- back to as rest. An axis SDL hasn't heard from yet reads 0 until it moves, so
  -- where it stood at first can't be trusted as rest.
  if not w.axis then
    local a, by = moved(w, axisBind("steer"))
    if a and by > PEDAL_WAKE then
      w.axis, w.far, w.last, w.still = a, a.j:getAxis(a.axis), a.j:getAxis(a.axis), 0
    end
    return nil
  end
  local a = w.axis
  if not a.j:isConnected() then return nil end
  local v = a.j:getAxis(a.axis)
  if math.abs(v - a.value) > math.abs(w.far - a.value) then w.far = v end
  w.still = math.abs(v - w.last) < 0.01 and w.still + dt or 0
  w.last = v
  local span = math.abs(w.far - a.value)
  local back = math.abs(v - w.far) > span * 0.8
  if back and w.still >= SETTLE then
    w.name = a.j:getName()
    return { guid = a.guid, axis = a.axis, rest = v, full = w.far }
  end
  return nil
end

-- What a pedal held down till time ran out still gives: where it started as rest.
function wheel.giveUp(w)
  if w.kind == "steer" or not w.axis then return nil end
  local a = w.axis
  if math.abs(w.far - a.value) < 0.2 then return nil end
  return { guid = a.guid, axis = a.axis, rest = a.value, full = w.far }
end

function wheel.setAxis(kind, b, name)
  local c = config()
  c[kind] = b
  if name then c.name = name end
end

-- Puts a button on an action. Whatever had it takes this action's old one.
function wheel.setButton(action, joystick, button)
  local c = config()
  c.buttons = c.buttons or {}
  local new = { guid = joystick:getGUID(), button = button }
  local old = wheel.buttonFor(action)
  for _, other in ipairs(wheel.ACTIONS) do
    local b = wheel.buttonFor(other)
    if other ~= action and b and b.guid == new.guid and b.button == new.button then c.buttons[other] = old end
  end
  c.buttons[action] = new
end

function wheel.setRange(r)
  config().range = r
end

function wheel.reset()
  settings.wheel = {}
end

return wheel
