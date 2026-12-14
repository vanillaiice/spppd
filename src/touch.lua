-- On-screen driving controls: a stick that stays put in the bottom left corner,
-- or left and right buttons in its place, and buttons under the right. The buttons
-- press the same bindings as the keyboard, so a touch is just another pair of
-- hands, and button steering winds on as smoothly as the arrow keys.
local ui = require("src.ui")
local input = require("src.input")
local colors = require("src.colors")
local settings = require("src.settings")
local tilt = require("src.tilt")

local touch = { active = ui.mobile, stick = nil, fingers = {}, armed = {} }

local STICK_RADIUS = 34
-- The thumb wanders while steering, so the pedals only wake up past this.
local PEDAL_DEADZONE = 0.3
-- Thumbs land near a button, not on it.
local HIT_SLOP = 1.25
-- How far past the stick's box a thumb can land and still take it, in radii.
local STICK_REACH = 1.6
-- With PEDALS, a thumb this near a pedal presses it, and one this far either side
-- of the gap between them presses both. Past PEDAL_GAP_MAX apart (moved in TOUCH
-- LAYOUT), the gap doesn't press both.
local PEDAL_SLOP, SEAM, PEDAL_GAP_MAX = 8, 6, 30

-- A stick or a trigger alone hands over to the pad too, past the drift a
-- resting stick can have.
local PAD_WAKE = 0.3

function touch.padUsed(joystick)
  input.gamepad = joystick
  touch.active = false
end

function touch.padAxis(joystick, value)
  if math.abs(value) >= PAD_WAKE then touch.padUsed(joystick) end
end

-- A pad plugged in is a pad about to be used.
function touch.padAdded(joystick)
  input.joystickAdded(joystick)
  if joystick:isGamepad() then touch.active = false end
end

-- True when it was the pad doing the driving. A phone gets its touch controls back.
function touch.padRemoved(joystick)
  local driving = input.gamepad == joystick
  input.joystickRemoved(joystick)
  if driving then touch.active = ui.mobile end
  return driving
end

function touch.shown()
  if settings.touch == "on" then return true end
  return settings.touch == "auto" and touch.active
end

function touch.buttons()
  return settings.touchSteer == "buttons" or (settings.touchSteer == "tilt" and not tilt.available())
end

-- TILT steers by turning the phone. Where the sensor isn't there, it's BUTTONS.
function touch.tilt()
  return settings.touchSteer == "tilt" and tilt.available()
end

-- GAS & BRAKE: PEDALS puts a gas and a brake pedal under the right thumb, close
-- enough that the thumb can press both. The gas is the player's then.
function touch.pedalMode()
  return settings.touchPedals == true
end

function touch.autoGas()
  return settings.autoGas and not touch.pedalMode()
end

-- TOUCH SIZE scales the buttons where they stand. LARGE is as big as the 16:9
-- phone allows: past it DRIFT meets BOOST or the dash. The top row and the arrows
-- are packed tighter, so they stop growing sooner.
local SIZES = { small = 0.85, medium = 1, large = 1.2 }
local TOP_MAX, ARROW_MAX = 1.1, 1.12
-- The pedals sit side by side, so they grow less, and keep a gap a thumb can
-- straddle.
local PEDAL_MAX = 1.1

function touch.size()
  return SIZES[settings.touchSize] or 1
end

-- The manual gearbox gets a pair of buttons, so touch honours it.
function touch.shifting()
  return settings.gearbox == "manual"
end

-- A player's own layout, from TOUCH LAYOUT: settings.touchLayout[name], where name
-- is the control's action, or "stick". Each is { corner = "tl", "tr", "bl" or "br",
-- x =, y = (how far in from that corner to the middle, in menu units), k = (its size,
-- times TOUCH SIZE), hidden = }. Positions are kept from the nearest corner so a
-- layout made on one phone sits the same way on a wider one, or on a tablet.
touch.K_MIN, touch.K_MAX = 0.7, 1.4

-- Controls that start hidden, and those a player may hide. HORN is for fun, and a
-- phone's corner is short of room.
touch.HIDDEN = { horn = true }
touch.OPTIONAL = { horn = true, respawn = true, lowBeam = true, highBeam = true }

function touch.nameOf(b)
  return b.action
end

-- Whether a control is hidden in layout (or the saved one).
function touch.isHidden(name, layout)
  local o = (layout or settings.touchLayout or {})[name]
  if o and o.hidden ~= nil then return o.hidden end
  return touch.HIDDEN[name] or false
end

-- How far a control reaches from its middle, across and down. The pedals are
-- boxes; the rest are round.
function touch.halfSize(b)
  if b.hw then return b.hw, b.hh end
  return b.r, b.r
end

-- Whether a and b (controls, or { x, y, r } or { x, y, hw, hh }) are at least gap apart.
function touch.apart(a, b, gap)
  gap = gap or 0
  if a.hw and b.hw then
    return math.abs(a.x - b.x) >= a.hw + b.hw + gap or math.abs(a.y - b.y) >= a.hh + b.hh + gap
  end
  if a.hw or b.hw then
    local box, c = a.hw and a or b, a.hw and b or a
    local nx = math.max(box.x - box.hw, math.min(c.x, box.x + box.hw))
    local ny = math.max(box.y - box.hh, math.min(c.y, box.y + box.hh))
    return (c.x - nx) ^ 2 + (c.y - ny) ^ 2 >= (c.r + gap) ^ 2
  end
  return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 >= (a.r + b.r + gap) ^ 2
end

-- Where x, y is from the nearest corner of a sw x sh screen, as layout keeps it.
function touch.anchor(x, y, sw, sh, s)
  local right, bottom = x > sw / 2, y > sh / 2
  return { corner = (bottom and "b" or "t") .. (right and "r" or "l"),
    x = (right and sw - x or x) / s, y = (bottom and sh - y or y) / s }
end

local function fromAnchor(o, sw, sh, s)
  local x = o.corner:sub(2, 2) == "r" and sw - o.x * s or o.x * s
  local y = o.corner:sub(1, 1) == "b" and sh - o.y * s or o.y * s
  return x, y
end

local function clampTo(v, lo, hi)
  if hi < lo then return (lo + hi) / 2 end
  return math.max(lo, math.min(hi, v))
end

-- Puts a player's changes over the layout as it comes.
local function personalise(layout, sw, sh, own)
  local s = layout.s
  for _, b in ipairs(layout.buttons) do
    local name = touch.nameOf(b)
    local o = own[name]
    if o and o.k then
      b.r, b.size = b.r * o.k, b.size and b.size * o.k
      if b.hw then b.hw, b.hh = b.hw * o.k, b.hh * o.k end
    end
    if o and o.corner then b.x, b.y = fromAnchor(o, sw, sh, s) end
    local hw, hh = touch.halfSize(b)
    b.x, b.y = clampTo(b.x, hw, sw - hw), clampTo(b.y, hh, sh - hh)
    b.hidden = touch.isHidden(name, own) or nil
  end
  local o = own.stick
  if o and o.k then layout.radius = layout.radius * o.k end
  if o and o.corner then layout.rest.x, layout.rest.y = fromAnchor(o, sw, sh, s) end
  local r = layout.radius
  layout.rest.x, layout.rest.y = clampTo(layout.rest.x, r, sw - r), clampTo(layout.rest.y, r, sh - r)
  if layout.divide then
    local left, right
    for _, b in ipairs(layout.buttons) do
      if b.action == "steerLeft" then left = b elseif b.action == "steerRight" then right = b end
    end
    layout.divide = (left.x + right.x) / 2
  end
end

-- Boost sits under the resting right thumb with drift just inside it. Reset, pause
-- and the horn are up top, where a thumb won't hit them by accident.
--
-- With buttons, brake sits above drift, clear of the dash's row, and the left
-- thumb rocks between two arrows. Without auto gas, gas and brake share the bottom
-- row like a pair of pedals, drift goes up where brake was, and boost moves out
-- beside it.
--
-- With the manual box, DOWN sits on the left above the steering and UP on the
-- right above the cluster, like paddles behind a wheel.
--
-- With PEDALS, a tall gas pedal stands on the right edge and a shorter brake
-- beside it, with DRIFT over the brake and BOOST beyond. The steering is left as
-- TOUCH STEERING has it. The lights are in the top row with pause and reset.
-- own: the player's changes, as settings.touchLayout keeps them (the default).
function touch.layout(sw, sh, own)
  local s = ui.scale(sw, sh)
  local k = touch.size()
  local function at(action, label, size, right, up, r, grow)
    grow = grow or k
    return { action = action, label = label, size = size * s * grow, x = sw - right * s, y = sh - up * s,
      r = r * s * grow }
  end
  local function top(action, label, size, right, r)
    local grow = math.min(k, TOP_MAX)
    return { action = action, label = label, size = size * s * grow, x = sw - right * s, y = 24 * s,
      r = (r or 17) * s * grow }
  end
  local layout = {
    s = s,
    radius = STICK_RADIUS * s * k,
    rest = { x = 62 * s, y = sh - 62 * s },
    buttons = {
      at("boost", "BOOST", 8, 48, 48, 34),
      at("handbrake", "DRIFT", 7, 124, 40, 26),
      top("pause", "II", 7, 24),
      top("respawn", "RESET", 5, 64),
      top("horn", "HORN", 5, 176),
      -- A little smaller, so four fit beside the dash on a 16:9 phone.
      top("lowBeam", "LOW", 5, 101, 14),
      top("highBeam", "HIGH", 5, 136, 14),
    },
  }
  local list = layout.buttons
  list[6].shape, list[7].shape = "lowBeam", "highBeam"
  local pedals = touch.pedalMode()
  if pedals then
    local grow = math.min(k, PEDAL_MAX)
    local function box(action, shape, right, up, hw, hh)
      return { action = action, shape = shape, x = sw - right * s, y = sh - up * s,
        hw = hw * s * grow, hh = hh * s * grow, r = math.max(hw, hh) * s * grow }
    end
    -- The gas stops short of the minimap on a 16:9 phone.
    list[1] = at("boost", "BOOST", 6, 162, 96, 22)
    list[2] = at("handbrake", "DRIFT", 6, 108, 116, 22)
    list[#list + 1] = box("throttle", "gas", 38, 68, 22, 46)
    list[#list + 1] = box("brake", "brake", 96, 50, 26, 30)
  end
  if touch.tilt() then
    -- Both hands hold the phone, so the left thumb brakes where the steering was.
    if pedals then
      -- Gas and brake are both on the right.
    elseif not settings.autoGas then
      list[1] = at("throttle", "GAS", 8, 48, 48, 34)
      list[#list + 1] = at("boost", "BOOST", 7, 134, 104, 26)
    end
    if not pedals then
      local brake = at("brake", "BRAKE", 7, 0, 52, 30)
      brake.x = 56 * s
      list[#list + 1] = brake
    end
  elseif touch.buttons() then
    if pedals then
      -- They're placed above.
    elseif settings.autoGas then
      list[#list + 1] = at("brake", "BRAKE", 7, 134, 104, 26)
    else
      list[1] = at("boost", "BOOST", 6, 196, 96, 22)
      list[2] = at("handbrake", "DRIFT", 7, 134, 104, 26)
      list[#list + 1] = at("brake", "BRAKE", 7, 124, 40, 26)
      list[#list + 1] = at("throttle", "GAS", 8, 48, 48, 34)
    end
    local grow = math.min(k, ARROW_MAX)
    local left = { action = "steerLeft", shape = "left", x = 42 * s, y = sh - 46 * s, r = 32 * s * grow }
    local right = { action = "steerRight", shape = "right", x = 116 * s, y = sh - 46 * s, r = 32 * s * grow }
    list[#list + 1], list[#list + 2] = left, right
    -- A thumb anywhere on the left half steers, to whichever side of this line it's on.
    layout.divide = (left.x + right.x) / 2
  end
  if touch.shifting() then
    local down = at("shiftDown", "DOWN", 5, 0, 128, 18)
    down.x = 28 * s
    list[#list + 1] = down
    list[#list + 1] = pedals and at("shiftUp", "UP", 5, 170, 156, 18) or at("shiftUp", "UP", 5, 128, 160, 18)
  end
  -- The stick is there when nothing else steers.
  layout.stick = not touch.tilt() and not touch.buttons()
  personalise(layout, sw, sh, own or settings.touchLayout or {})
  return layout
end

-- Its own key per action, so it works whatever keys the player has set.
local function keyFor(action)
  return "touch:" .. action
end

-- A thumb across both pedals holds "throttle+brake": each part is an action.
local function parts(action)
  if not action then return {} end
  local list = {}
  for a in action:gmatch("[^+]+") do list[#list + 1] = a end
  return list
end

local function has(action, part)
  for _, a in ipairs(parts(action)) do
    if a == part then return true end
  end
  return false
end

-- Lets go of what before held that no finger holds any more.
local function letGo(before)
  for _, part in ipairs(parts(before)) do
    local still = false
    for _, a in pairs(touch.fingers) do still = still or has(a, part) end
    if not still then input.release(keyFor(part)) end
  end
end

-- Two thumbs can share an action, so it's only let go when the last one lifts.
local function hold(id, action)
  if touch.fingers[id] == action then return end
  local before = touch.fingers[id]
  touch.fingers[id] = action
  letGo(before)
  for _, part in ipairs(parts(action)) do
    if not has(before, part) then input.press(keyFor(part)) end
  end
end

-- RESET throws the car back, so it waits for the thumb to lift and lets it off if
-- the thumb slides away first. Everything else acts the moment it's touched.
local ON_LIFT = { respawn = true }

local function steerSide(layout, x)
  return x < layout.divide and "steerLeft" or "steerRight"
end

-- With PEDALS: which pedal a thumb at x, y presses, "throttle+brake" on the gap
-- between them, or nil off them both. sliding: a thumb already on them keeps the
-- nearer one when it slides off.
local function pedalAt(layout, x, y, sliding)
  local gas, brake
  for _, b in ipairs(layout.buttons) do
    if b.hw and not b.hidden then
      if b.action == "throttle" then gas = b elseif b.action == "brake" then brake = b end
    end
  end
  local s = layout.s
  local pad = PEDAL_SLOP * s
  local function inside(b, more)
    return b and math.abs(x - b.x) <= b.hw + more and math.abs(y - b.y) <= b.hh + more
  end
  if gas and brake then
    -- The gap, and a little of each pedal either side of it, presses both, where
    -- the pedals stand side by side as they come.
    local left, right = brake, gas
    if left.x > right.x then left, right = right, left end
    local from, to = left.x + left.hw, right.x - right.hw
    local top = math.max(left.y - left.hh, right.y - right.hh)
    local bottom = math.min(left.y + left.hh, right.y + right.hh)
    if to - from < PEDAL_GAP_MAX * s and x >= from - SEAM * s and x <= to + SEAM * s
      and y >= top - pad and y <= bottom + pad then
      return "throttle+brake"
    end
  end
  for _, b in ipairs({ gas, brake }) do
    if inside(b, pad) then return b.action end
  end
  if not sliding then return nil end
  local best, nearest = nil, math.huge
  for _, b in ipairs({ gas, brake }) do
    local d = (x - b.x) ^ 2 + (y - b.y) ^ 2
    if d < nearest then best, nearest = b.action, d end
  end
  return best
end

function touch.pressed(id, x, y, sw, sh)
  local layout = touch.layout(sw, sh)
  local hit, nearest = nil, math.huge
  local pedal = pedalAt(layout, x, y)
  for _, b in ipairs(layout.buttons) do
    local d = math.sqrt((x - b.x) ^ 2 + (y - b.y) ^ 2)
    if not b.hidden and not b.hw and d < b.r * HIT_SLOP and d < nearest then hit, nearest = b, d end
  end
  if pedal then
    hold(id, pedal)
  elseif hit and ON_LIFT[hit.action] then
    touch.armed[id] = { action = hit.action, x = hit.x, y = hit.y, reach = hit.r * HIT_SLOP, inside = true }
  elseif hit then
    hold(id, hit.action)
  elseif x < sw / 2 and layout.divide then
    hold(id, steerSide(layout, x))
  elseif layout.stick and x < sw / 2 and not touch.stick then
    -- The box stays where it's drawn, so the thumb has one place to find, and a
    -- thumb resting elsewhere on the left doesn't steer.
    local r, base = layout.radius, layout.rest
    if math.max(math.abs(x - base.x), math.abs(y - base.y)) <= r * STICK_REACH then
      touch.stick = { id = id, baseX = base.x, baseY = base.y, x = 0, y = 0, radius = r }
      touch.moved(id, x, y)
    end
  end
  local action = touch.fingers[id]
  if action == "steerLeft" or action == "steerRight" then
    touch.steering = touch.steering or {}
    touch.steering[id] = { sw = sw, sh = sh }
  elseif (has(action, "throttle") or has(action, "brake")) and (pedal or not settings.autoGas) then
    touch.pedals = touch.pedals or {}
    touch.pedals[id] = { sw = sw, sh = sh }
  end
end

-- A thumb on the pedal pair slides between gas and brake without lifting, the
-- way it rocks between the steering arrows.
local function nearestPedal(layout, x, y)
  local best, nearest = nil, math.huge
  for _, b in ipairs(layout.buttons) do
    if (b.action == "throttle" or b.action == "brake") and not b.hidden then
      local d = (x - b.x) ^ 2 + (y - b.y) ^ 2
      if d < nearest then best, nearest = b.action, d end
    end
  end
  return best
end

local function clamp(v)
  return math.max(-1, math.min(1, v))
end

function touch.moved(id, x, y)
  local armed = touch.armed[id]
  if armed then
    armed.inside = (x - armed.x) ^ 2 + (y - armed.y) ^ 2 < armed.reach ^ 2
    return
  end
  -- A steering thumb rocks from one arrow to the other without lifting.
  local steering = touch.steering and touch.steering[id]
  if steering then
    hold(id, steerSide(touch.layout(steering.sw, steering.sh), x))
    return
  end
  local pedals = touch.pedals and touch.pedals[id]
  if pedals then
    local layout = touch.layout(pedals.sw, pedals.sh)
    local action
    if touch.pedalMode() then action = pedalAt(layout, x, y, true) else action = nearestPedal(layout, x, y) end
    if action then hold(id, action) end
    return
  end
  local stick = touch.stick
  if not stick or stick.id ~= id then return end
  local r = stick.radius
  -- Each axis is free of the other, so full lock doesn't cost any brake, and the
  -- knob goes anywhere in the square box.
  stick.x = clamp((x - stick.baseX) / r)
  stick.y = clamp((stick.baseY - y) / r)
end

function touch.released(id)
  local armed = touch.armed[id]
  if armed then
    touch.armed[id] = nil
    if armed.inside then
      input.press(keyFor(armed.action))
      input.release(keyFor(armed.action))
    end
  end
  local action = touch.fingers[id]
  if action then
    touch.fingers[id] = nil
    letGo(action)
  end
  if touch.steering then touch.steering[id] = nil end
  if touch.pedals then touch.pedals[id] = nil end
  if touch.stick and touch.stick.id == id then touch.stick = nil end
end

-- Fingers can leave the glass unseen while the game is paused or in the background.
function touch.reset()
  for id in pairs(touch.fingers) do touch.released(id) end
  touch.stick = nil
  touch.steering = nil
  touch.pedals = nil
  touch.armed = {}
  tilt.setEnabled(false)
end

local function pedal(v)
  return math.max(0, (v - PEDAL_DEADZONE) / (1 - PEDAL_DEADZONE))
end

-- Only a real push on the stick revs the engine, so auto gas stays quiet at
-- the lights.
function touch.revs()
  if not touch.shown() or not touch.stick then return 0 end
  return pedal(touch.stick.y)
end

-- The stick pulled back at the lights. The BRAKE button presses the brake key, so
-- the keyboard's reading has that.
function touch.brakes()
  if not touch.shown() or not touch.stick then return 0 end
  return pedal(-touch.stick.y)
end

-- TOUCH STEERING FEEL: how far the stick bends its response round the centre, and
-- how fast the arrows wind the wheel on.
-- With TILT, how far the phone turns for full lock.
touch.FEEL = {
  low = { bend = 1.0, arrows = 0.75, tilt = math.rad(40) },
  medium = { bend = 0.6, arrows = 1, tilt = math.rad(28) },
  high = { bend = 0.25, arrows = 1.35, tilt = math.rad(18) },
}

-- Layered over input.applyTo, so a keyboard or pad keeps working alongside.
function touch.applyTo(target)
  target.steerRate, target.autoGas = nil, nil
  local tilting = touch.shown() and touch.tilt()
  tilt.setEnabled(tilting)
  if not touch.shown() then return end
  local feel = touch.FEEL[settings.touchFeel] or touch.FEEL.medium
  local stick = touch.stick
  local up = stick and stick.y or 0
  if tilting then
    -- The keys and a pad still steer over it, so a pad picked up mid-race works.
    if target.steer == 0 then
      target.steer = tilt.steer(feel.tilt)
      target.keyboard = false
    end
  elseif stick then
    target.steer = input.curve(stick.x, feel.bend)
    target.keyboard = false
  elseif touch.buttons() then
    target.steerRate = feel.arrows
  end
  target.brake = math.max(target.brake, pedal(-up))
  local gas = touch.autoGas() and 1 or pedal(up)
  -- Held down for the driver, the gas would keep every stray kick going.
  target.autoGas = touch.autoGas() or nil
  target.throttle = math.max(target.throttle, target.brake > 0 and 0 or gas)
  -- With buttons, the arrows press the keyboard's own steering, and the shift
  -- buttons press its gear keys, so the gearbox setting stands as it is.
end

-- Drawing ---------------------------------------------------------------------

-- TOUCH OPACITY fades everything at rest. A held button stays at least this
-- bright, so a press always shows.
local HELD_FLOOR = 0.6

local function opacity()
  return settings.touchOpacity or 1
end

local HIGH_BEAM = { 0.24, 0.55, 1 }

local function fade(c, a)
  return { c[1], c[2], c[3], (c[4] or 1) * a }
end

local function buttonColor(action, car)
  if action == "boost" then
    local state = car and car.model.boostState
    if state == "active" then return colors.sectorPurple end
    return state == "cooldown" and colors.muted or colors.sectorGreen
  end
  if action == "brake" then return colors.kerb end
  if action == "throttle" or action == "lowBeam" then return colors.sectorGreen end
  if action == "highBeam" then return HIGH_BEAM end
  return action == "handbrake" and colors.marshal or colors.paint
end

-- Whether a light's button shows it on.
local function lit(action, car)
  if not car then return false end
  if action == "lowBeam" then return car.lowBeam == true end
  return action == "highBeam" and car.highBeam == true
end

local function white(a)
  love.graphics.setColor(1, 1, 1, a)
end

-- An open chevron, its point at x + dx * w, y + dy * w (dx, dy one of them 0).
local function chevron(x, y, w, dx, dy, width)
  love.graphics.setLineWidth(width)
  love.graphics.setLineJoin("bevel")
  if dx ~= 0 then
    love.graphics.line(x - dx * w * 0.6, y - w, x + dx * w * 0.6, y, x - dx * w * 0.6, y + w)
  else
    love.graphics.line(x - w, y - dy * w * 0.6, x, y + dy * w * 0.6, x + w, y - dy * w * 0.6)
  end
  love.graphics.setLineJoin("miter")
end

-- A headlamp: its dome on the right, its beams going left, level or dipped.
local function drawLamp(x, y, r, high, s)
  local w = r * 0.42
  love.graphics.setLineWidth(2 * s)
  local dx = x + w * 0.3
  love.graphics.arc("line", "closed", dx, y, w * 0.9, -math.pi / 2, math.pi / 2, 12)
  for i = -1, 1 do
    local ry = y + i * w * 0.6
    love.graphics.line(dx - w * 0.35, ry, dx - w * 1.4, ry + (high and 0 or w * 0.35))
  end
end

-- The brake pedal's outline: square on top, cut in to a point at the bottom.
local function shield(x, y, hw, hh, s)
  local cut, round = 12 * s * hh / (32 * s), 8 * s
  return { x - hw, y - hh + round, x - hw + round, y - hh, x + hw - round, y - hh, x + hw, y - hh + round,
    x + hw, y + hh - cut, x, y + hh, x - hw, y + hh - cut }
end

-- One control with its middle at x, y, see-through until it's pressed, when it
-- fills with its colour.
local function paintButton(x, y, b, c, held, a, s)
  local panel = colors.asphaltDeep
  if b.shape == "left" or b.shape == "right" then
    -- The arrows are bare chevrons, with a glow under a thumb.
    if held then
      white(0.25 * a)
      love.graphics.circle("fill", x, y, b.r * 0.95)
    end
    white((held and 1 or 0.8) * a)
    chevron(x, y, b.r * 0.55, b.shape == "left" and -1 or 1, 0, 5 * s)
    return
  end
  local function body(mode)
    if b.shape == "gas" then
      love.graphics.rectangle(mode, x - b.hw, y - b.hh, b.hw * 2, b.hh * 2, 9 * s)
    elseif b.shape == "brake" then
      love.graphics.polygon(mode, shield(x, y, b.hw, b.hh, s))
    else
      love.graphics.circle(mode, x, y, b.r)
    end
  end
  if held then
    love.graphics.setColor(c[1], c[2], c[3], 0.6 * a)
  else
    love.graphics.setColor(panel[1], panel[2], panel[3], 0.3 * a)
  end
  body("fill")
  -- Boost's ring shows whether it's ready.
  if b.action == "boost" and not held then
    love.graphics.setColor(c[1], c[2], c[3], 0.8 * a)
  else
    white((held and 0.95 or 0.55) * a)
  end
  love.graphics.setLineWidth(2 * s)
  body("line")
  white((held and 1 or 0.8) * a)
  if b.shape == "gas" then
    local w = b.hw * 0.55
    for i = -1, 1 do chevron(x, y + i * b.hh * 0.42, w, 0, -1, 3 * s) end
  elseif b.shape == "brake" then
    love.graphics.setLineWidth(3 * s)
    love.graphics.line(x - b.hw * 0.5, y - b.hh * 0.35, x + b.hw * 0.5, y - b.hh * 0.35)
    chevron(x, y + b.hh * 0.2, b.hw * 0.42, 0, 1, 3 * s)
  elseif b.shape == "lowBeam" or b.shape == "highBeam" then
    drawLamp(x, y, b.r, b.shape == "highBeam", s)
  else
    local text = (b.action == "boost" and not held) and fade(c, a) or { 1, 1, 1, (held and 1 or 0.85) * a }
    ui.text(b.label, x - b.r, y - b.size / 2, b.size, text, "center", b.r * 2)
  end
end

-- The controls look the same frame after frame until they're pressed, and their
-- circles and rounded corners cost a slow phone more than the rest of the HUD. So
-- each look is drawn once into a canvas, keyed by everything that changes it, and
-- kept. paint(x, y, ...) draws it with its middle at x, y.
local looks, lookCount = {}, 0
local MAX_LOOKS = 64

local function drawLook(key, half, x, y, paint, ...)
  local canvas = looks[key]
  if not canvas then
    if lookCount >= MAX_LOOKS then looks, lookCount = {}, 0 end
    canvas = love.graphics.newCanvas(half * 2, half * 2)
    canvas:setFilter("nearest", "nearest")
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    paint(half, half, ...)
    love.graphics.pop()
    looks[key] = canvas
    lookCount = lookCount + 1
  end
  -- On a whole pixel, so the canvas lands on the screen's pixels as drawn.
  local dpi = love.graphics.getDPIScale()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.draw(canvas, math.floor((x - half) * dpi + 0.5) / dpi, math.floor((y - half) * dpi + 0.5) / dpi)
  love.graphics.setBlendMode("alpha")
end

local function paintStickBase(x, y, r, s, alpha)
  local panel = colors.asphaltDeep
  love.graphics.setColor(panel[1], panel[2], panel[3], alpha * 0.6)
  love.graphics.rectangle("fill", x - r, y - r, r * 2, r * 2, 10 * s)
  love.graphics.setColor(1, 1, 1, alpha)
  love.graphics.setLineWidth(2 * s)
  love.graphics.rectangle("line", x - r, y - r, r * 2, r * 2, 10 * s)
end

local function drawStick(layout)
  local stick = touch.stick
  local s, r = layout.s, layout.radius
  local x = stick and stick.baseX or layout.rest.x
  local y = stick and stick.baseY or layout.rest.y
  local alpha = stick and 0.75 * math.max(opacity(), HELD_FLOOR) or 0.4 * opacity()
  drawLook(string.format("stick|%.2f|%.2f|%.3f", r, s, alpha), math.ceil(r + 2 * s + 2), x, y,
    paintStickBase, r, s, alpha)
  local c = colors.marshal
  love.graphics.setColor(c[1], c[2], c[3], math.min(1, alpha + 0.2))
  local knob = 15 * r / STICK_RADIUS
  love.graphics.circle("fill", x + (stick and stick.x or 0) * r, y - (stick and stick.y or 0) * r, knob)
end

local function drawButton(b, car, s)
  local c = buttonColor(b.action, car)
  -- Boost stays lit for as long as it's on, not just while it's pressed.
  local held = input.isDown(b.action) or (b.action == "boost" and car and car.model.boostState == "active")
    or lit(b.action, car)
  for _, armed in pairs(touch.armed) do held = held or (armed.action == b.action and armed.inside) end
  local a = held and math.max(opacity(), HELD_FLOOR) or opacity()
  local key = string.format("%s|%s|%.2f|%.2f|%.2f|%s|%s|%.3f|%.2f", b.action, b.shape or b.label,
    b.r, b.hh or 0, b.size or 0, tostring(c), tostring(held), a, s)
  drawLook(key, math.ceil(b.r + 2 * s + 2), b.x, b.y, paintButton, b, c, held, a, s)
end

function touch.draw(sw, sh, car)
  if not touch.shown() then return end
  local layout = touch.layout(sw, sh)
  if layout.stick then drawStick(layout) end
  for _, b in ipairs(layout.buttons) do
    if not b.hidden then drawButton(b, car, layout.s) end
  end
end

-- For TOUCH LAYOUT: the controls of layout as they'd be at rest, with those in
-- marked outlined in red, and selected (a name) lit.
function touch.drawLayout(layout, marked, selected, car)
  local s = layout.s
  if layout.stick then
    local r = layout.rest
    drawLook(string.format("stick|%.2f|%.2f|%.3f", layout.radius, s, 0.5), math.ceil(layout.radius + 2 * s + 2),
      r.x, r.y, paintStickBase, layout.radius, s, 0.5)
  end
  for _, b in ipairs(layout.buttons) do
    if not b.hidden then drawButton(b, car, s) end
  end
  local function ring(name, x, y, r, square, hw, hh)
    local c = marked[name] and colors.kerb or (selected == name and colors.marshal or nil)
    if not c then return end
    love.graphics.setColor(c)
    love.graphics.setLineWidth(3 * s)
    if square or hw then
      hw, hh = hw or r, hh or r
      love.graphics.rectangle("line", x - hw - 3 * s, y - hh - 3 * s, 2 * hw + 6 * s, 2 * hh + 6 * s, 12 * s)
    else
      love.graphics.circle("line", x, y, r + 3 * s)
    end
  end
  if layout.stick then ring("stick", layout.rest.x, layout.rest.y, layout.radius, true) end
  for _, b in ipairs(layout.buttons) do
    if not b.hidden then ring(touch.nameOf(b), b.x, b.y, b.r, false, b.hw, b.hh) end
  end
end

return touch
