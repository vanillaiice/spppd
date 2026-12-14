local h = require("tests.harness")
local input = require("src.input")
local touch = require("src.touch")
local tilt = require("src.tilt")
local wheel = require("src.wheel")
local settings = require("src.settings")
local menu = require("src.menu")
local ui = require("src.ui")

local SW, SH = 1280, 720
local G = 9.81

-- An accelerometer reading for a phone held landscape, turned clockwise by deg.
local function turned(deg, orientation)
  local a = math.rad(deg)
  -- "Up" in the screen's frame: to the left of the top as it turns right.
  local across, up = -G * math.sin(a), G * math.cos(a)
  if orientation == "landscapeflipped" then return -up, across, 0 end
  return up, -across, 0
end

local function tilting(deg, orientation)
  tilt.source = function() return turned(deg, orientation) end
  tilt.orientation = function() return orientation or "landscape" end
end

local realSource, realOrientation = tilt.source, tilt.orientation

local function freshTilt()
  input.clear()
  touch.reset()
  settings.touch, settings.touchSteer, settings.touchFeel = "on", "tilt", "medium"
  settings.autoGas, settings.gearbox, settings.touchLayout = true, "auto", {}
  tilt.fake = true
  tilting(0)
end

local function doneTilt()
  touch.reset()
  tilt.fake, tilt.source, tilt.orientation = nil, realSource, realOrientation
  settings.touchSteer = "stick"
end

local function drive()
  local t = { steer = 0, throttle = 0, brake = 0 }
  input.applyTo(t)
  touch.applyTo(t)
  return t
end

local function find(layout, action)
  for _, b in ipairs(layout.buttons) do
    if b.action == action then return b end
  end
end

-- A joystick as LÖVE gives one, with axes and buttons the test sets.
local function fakeStick(guid, opts)
  opts = opts or {}
  local j = { axes = opts.axes or { 0, 0, 0, 0 }, connected = true }
  function j.getGUID() return guid end
  function j.getName() return opts.name or "Test Wheel" end
  function j.isConnected() return j.connected end
  function j.isGamepad() return opts.gamepad or false end
  function j.isVibrationSupported() return false end
  function j.getAxisCount() return #j.axes end
  function j.getAxis(_, i) return j.axes[i] end
  function j.getGamepadAxis(_, name)
    if name == "leftx" then return j.axes[1] end
    if name == "triggerright" then return 1 end
    return 0
  end
  return j
end

local realList
local function plugIn(...)
  local list = { ... }
  realList = realList or love.joystick.getJoysticks
  love.joystick.getJoysticks = function() return list end
end

local function freshWheel()
  input.setBindings()
  input.clear()
  menu.cancelCapture()
  wheel.reset()
  input.gamepad = nil
end

local function doneWheel()
  if realList then love.joystick.getJoysticks = realList end
  realList = nil
  wheel.reset()
  input.gamepad = nil
  input.clear()
  menu.cancelCapture()
end

-- Runs a watch over frames, with move(frame) setting the axes each one.
local function watchFor(kind, frames, move)
  local w = wheel.watch(kind)
  for i = 1, frames do
    move(i)
    local b = wheel.step(w, 1 / 60)
    if b then return b, w end
  end
  return nil, w
end

h.describe("tilt", function()
  h.it("level is straight ahead, and a turn clockwise steers right, either way up", function()
    for _, o in ipairs({ "landscape", "landscapeflipped" }) do
      local x, y = turned(0, o)
      h.assertNear(tilt.angle(x, y, o) or 99, 0, 1e-6, "level " .. o)
      x, y = turned(20, o)
      h.assertNear(math.deg(tilt.angle(x, y, o)), 20, 1e-6, "right " .. o)
      x, y = turned(-35, o)
      h.assertNear(math.deg(tilt.angle(x, y, o)), -35, 1e-6, "left " .. o)
    end
    h.assertEq(tilt.angle(0.3, 0.4, "landscape"), nil, "flat on its back tells nothing")
  end)

  h.it("held tipped back, the turn still reads the same", function()
    -- Half of gravity goes through the glass; the turn on the glass is what counts.
    local x, y = turned(15)
    h.assertNear(math.deg(tilt.angle(x * 0.5, y * 0.5, "landscape")), 15, 1e-6)
  end)

  h.it("STEERING FEEL sets how far the phone turns for full lock", function()
    freshTilt()
    h.assertEq(drive().steer, 0, "level")
    for feel, lock in pairs({ low = 40, medium = 28, high = 18 }) do
      settings.touchFeel = feel
      touch.reset()
      tilting(lock + 5)
      h.assertNear(drive().steer, 1, 1e-6, feel .. " past lock is full lock")
      touch.reset()
      tilting(-(lock + 2) / 2)
      local half = drive().steer
      h.assertTrue(half < -0.4 and half > -0.65, feel .. " half the turn, about half lock: " .. half)
    end
    touch.reset()
    tilting(1.5)
    h.assertEq(drive().steer, 0, "a tremble isn't steering")
    doneTilt()
  end)

  h.it("steers straight, not wound on like the keys, and a held key steers over it", function()
    freshTilt()
    tilting(14)
    local t = drive()
    h.assertTrue(t.steer > 0.3 and not t.keyboard, "the phone steers, as a stick does")
    input.press("left")
    t = drive()
    h.assertEq(t.steer, -1, "a key wins")
    input.release("left")
    doneTilt()
  end)

  h.it("smooths a shaky hand over a few frames", function()
    freshTilt()
    tilting(0)
    tilt.setEnabled(true)
    tilt.steer(math.rad(28), 0)
    tilting(20)
    local first = tilt.steer(math.rad(28), 1 / 60)
    h.assertTrue(first > 0.05 and first < 0.4, "a jolt comes in part of the way: " .. first)
    local now = first
    for i = 2, 30 do now = tilt.steer(math.rad(28), i / 60) end
    h.assertNear(now, (20 - 2) / (28 - 2), 0.01, "and all of it soon after")
    doneTilt()
  end)

  h.it("has no stick or arrows: brake goes under the left thumb, or with the pedals", function()
    freshTilt()
    for _, gas in ipairs({ true, false }) do
      settings.autoGas = gas
      local layout = touch.layout(SW, SH)
      h.assertTrue(not layout.stick and not layout.divide, "nothing steers on screen")
      h.assertEq(find(layout, "steerLeft"), nil)
      local brake = find(layout, "brake")
      if gas then
        h.assertTrue(brake.x < SW / 4 and brake.y > SH / 2, "brake bottom left")
      else
        h.assertTrue(brake.hw and brake.x > SW / 2, "without auto gas, the brake pedal is on the right")
      end
      h.assertTrue(find(layout, "boost") and find(layout, "handbrake"), "boost and drift on the right")
      h.assertEq(find(layout, "throttle") ~= nil, not gas, "gas only without auto gas")
      touch.pressed(1, brake.x, brake.y, SW, SH)
      h.assertTrue(input.isDown("brake"), "it brakes")
      touch.released(1)
      touch.pressed(2, SW * 0.3, SH * 0.6, SW, SH)
      h.assertEq(touch.stick, nil, "a thumb on the left isn't a stick")
      touch.released(2)
    end
    doneTilt()
  end)

  h.it("without the sensor, TILT is BUTTONS, and the menu doesn't offer it", function()
    freshTilt()
    tilt.fake = false
    h.assertTrue(touch.layout(SW, SH).divide ~= nil, "the arrows are back")
    local function steerRow()
      for _, row in ipairs(menu.rows("controls")) do
        if row.label == "TOUCH STEERING" then return row end
      end
    end
    h.assertEq(#steerRow().values, 2)
    h.assertEq(steerRow().value(), "BUTTONS")
    tilt.fake = true
    h.assertEq(steerRow().values[3], "tilt")
    h.assertEq(steerRow().value(), "TILT")
    doneTilt()
  end)
end)

h.describe("wheel", function()
  h.it("turning the wheel sets steering, whichever way its axis runs", function()
    freshWheel()
    for _, sign in ipairs({ 1, -1 }) do
      local w = fakeStick("wheel-1", { axes = { 0, 1, 1 } })
      plugIn(w)
      local b = watchFor("steer", 30, function(i) w.axes[1] = sign * i / 30 end)
      h.assertEq(b.axis, 1)
      h.assertEq(b.sign, sign)
    end
    doneWheel()
  end)

  h.it("a pedal is found, followed to the floor, and rests where it comes back to", function()
    freshWheel()
    -- SDL reads 0 for an axis it hasn't heard from: the pedal really rests at 1.
    local w = fakeStick("wheel-1", { axes = { 0, 0, 1 } })
    plugIn(w)
    local path = { 0.9, 0.5, 0, -0.6, -1, -1, -0.2, 0.7, 1 }
    local b = watchFor("gas", 200, function(i) w.axes[2] = path[math.min(i, #path)] end)
    h.assertEq(b.axis, 2, "the axis that moved, not the steering")
    h.assertEq(b.rest, 1)
    h.assertEq(b.full, -1)
    doneWheel()
  end)

  h.it("pedals on one axis between them both set up", function()
    freshWheel()
    local w = fakeStick("wheel-1", { axes = { 0, 0 } })
    plugIn(w)
    local function press(to)
      return function(i) w.axes[2] = i < 20 and to * i / 20 or (i < 30 and to or 0) end
    end
    wheel.setAxis("gas", (watchFor("gas", 200, press(-1))))
    wheel.setAxis("brake", (watchFor("brake", 200, press(1))))
    w.axes[2] = -0.5
    h.assertNear(wheel.gas(), (0.5 - 0.04) / 0.96, 1e-6)
    h.assertEq(wheel.brake(), 0)
    w.axes[2] = 1
    h.assertEq(wheel.gas(), 0)
    h.assertEq(wheel.brake(), 1)
    doneWheel()
  end)

  h.it("drives: straight steering over STEER RANGE, pedals part way, keys still work", function()
    freshWheel()
    local w = fakeStick("wheel-1", { axes = { 0, 1, 1 } })
    plugIn(w)
    wheel.setAxis("steer", { guid = "wheel-1", axis = 1, sign = 1 })
    wheel.setAxis("gas", { guid = "wheel-1", axis = 2, rest = 1, full = -1 })
    wheel.setAxis("brake", { guid = "wheel-1", axis = 3, rest = 1, full = -1 })
    wheel.setRange(0.5)
    w.axes[1] = 0.25
    local t = { steer = 0, throttle = 0, brake = 0 }
    input.applyTo(t)
    h.assertNear(t.steer, 0.5, 1e-6, "half the range is half lock, no curve")
    h.assertTrue(not t.keyboard, "not wound on like a key")
    h.assertEq(t.throttle, 0, "pedals at rest")
    w.axes[1], w.axes[2], w.axes[3] = -0.9, 0, -1
    input.applyTo(t)
    h.assertEq(t.steer, -1, "past the range is full lock")
    local half = (0.5 - 0.04) / 0.96
    h.assertNear(t.throttle, half, 1e-6)
    h.assertEq(t.brake, 1)
    h.assertNear(input.throttle(), half, 1e-6, "revs at the lights too")
    w.axes[1], w.axes[2], w.axes[3] = 0, 1, 1
    input.press("right")
    input.press("up")
    input.applyTo(t)
    h.assertEq(t.steer, 1, "a centred wheel leaves the keys")
    h.assertEq(t.throttle, 1)
    w.connected = false
    input.release("right")
    input.applyTo(t)
    h.assertEq(t.steer, 0, "unplugged, it's just gone")
    doneWheel()
  end)

  h.it("a wheel SDL calls a pad isn't read as one, nor taken for a second driver", function()
    freshWheel()
    local w = fakeStick("xbox-wheel", { axes = { 0.3, 0, 0 }, gamepad = true })
    plugIn(w)
    input.gamepad = w
    local t = { steer = 0, throttle = 0, brake = 0 }
    input.applyTo(t)
    h.assertTrue(t.steer > 0 and t.throttle == 1, "unset, it's a pad like any other")
    h.assertEq(#input.gamepads(), 1)
    wheel.setAxis("steer", { guid = "xbox-wheel", axis = 1, sign = 1 })
    input.applyTo(t)
    h.assertNear(t.steer, 0.6, 1e-6, "set, the wheel reading alone")
    h.assertEq(t.throttle, 0, "and its pad trigger isn't gas")
    h.assertEq(#input.gamepads(), 0)
    doneWheel()
  end)

  h.it("its buttons are set by pressing them, and swap like the pad's", function()
    freshWheel()
    local w = fakeStick("wheel-1")
    plugIn(w)
    menu.go("wheel")
    menu.startWheel("shiftUp")
    h.assertTrue(menu.takeWheelButton(w, 5))
    h.assertTrue(menu.takeButton("a"), "the pad press SDL sends with it is swallowed")
    h.assertTrue(not menu.capturing())
    menu.startWheel("shiftDown")
    menu.takeWheelButton(w, 6)
    h.assertEq(wheel.buttonFor("shiftUp").button, 5)
    wheel.pressed(w, 5)
    h.assertTrue(input.consume("shiftUp"))
    h.assertTrue(input.isDown("shiftUp"))
    wheel.released(w, 5)
    h.assertTrue(not input.isDown("shiftUp"))
    menu.startWheel("shiftUp")
    menu.takeWheelButton(w, 6)
    h.assertEq(wheel.buttonFor("shiftUp").button, 6)
    h.assertEq(wheel.buttonFor("shiftDown").button, 5, "the other takes the old one")
    -- The keyboard's driver in split screen has the wheel.
    local p1 = input.reader(true, nil)
    wheel.pressed(w, 6)
    h.assertTrue(p1:consume("shiftUp"))
    wheel.released(w, 6)
    menu.go("main")
    doneWheel()
  end)

  h.it("the WHEEL screen turns and presses rows into settings that are saved", function()
    freshWheel()
    local w = fakeStick("wheel-1", { axes = { 0, 1 } })
    plugIn(w)
    menu.go("wheel")
    local function row(label)
      for _, r in ipairs(menu.rows("wheel")) do
        if r.label == label then return r end
      end
    end
    h.assertEq(row("DEVICE").value(), "TEST WHEEL")
    h.assertEq(row("STEERING").value(), "NOT SET")
    row("STEERING").activate()
    h.assertEq(row("STEERING").value(), "TURN IT RIGHT")
    w.axes[1] = -0.5
    menu.update(1 / 60)
    h.assertTrue(not menu.capturing(), "taken")
    h.assertEq(settings.wheel.steer.sign, -1)
    w.axes[1] = -0.25
    h.assertEq(row("STEERING").value(), "AXIS 1  50% R")
    settings.wheel = {}
    settings.load()
    h.assertEq(settings.wheel.steer.axis, 1, "kept")
    h.assertEq(settings.wheel.name, "Test Wheel")
    menu.go("main")
    doneWheel()
    settings.save()
  end)

  h.it("is set up on a computer only", function()
    local before = ui.mobile
    local function has()
      for _, r in ipairs(menu.rows("controls")) do
        if r.label == "WHEEL" then return true end
      end
      return false
    end
    ui.mobile = false
    h.assertTrue(has())
    ui.mobile = true
    h.assertTrue(not has())
    ui.mobile = before
  end)
end)
