-- Four-wheel vehicle model in SI units. Given the chassis velocity it works
-- out tyre forces, and returns the net force and yaw moment in the body frame.
-- It knows nothing about Box2D or LÖVE, so it can be tested on its own.
--
-- Body frame: +x forward, +y to the driver's right, +yaw clockwise on screen.
-- Wheels: 1 front-left, 2 front-right, 3 rear-left, 4 rear-right.
local config = require("src.config")
local engine = require("src.sim.engine")

local rotation = require("src.sim.wheels")
local modes = require("src.sim.modes")

local dynamics = {}
dynamics.resetWheels = rotation.reset

local G = config.GRAVITY
local abs, sqrt, atan, atan2, sin, cos, tan, min, max =
  math.abs, math.sqrt, math.atan, math.atan2, math.sin, math.cos, math.tan, math.min, math.max
local RPM_PER_RADS = engine.RPM_PER_RADS

-- The model's constants share one table, K: `step` is at Lua's limit of upvalues,
-- and the physics bench (`make physics`) tunes them live through dynamics.K.
local K = require("src.sim.constants")
dynamics.K = K
local helpers = require("src.sim.helpers")
local ecu = require("src.sim.ecu")
local updateDrift, holdShare, driftBeta, holdAngle, countersteering, updateHold, updateTurnIn =
  helpers.updateDrift, helpers.holdShare, helpers.driftBeta, helpers.holdAngle, helpers.countersteering,
  helpers.updateHold, helpers.updateTurnIn
-- The AWD hardware reads its constants here, where the physics bench and the
-- race log see them.
require("src.sim.awd").K = K
require("src.sim.awd").G = config.GRAVITY

dynamics.SURFACES = {
  asphalt = { grip = 1.00, roll = K.ASPHALT_ROLL, drag = 0.0 },
  kerb    = { grip = 0.90, roll = 0.020, drag = 0.0 },
  gutter  = { grip = 0.95, roll = 0.020, drag = 0.0 },
  grass   = { grip = 0.48, roll = 0.070, drag = 0.022, loose = true },
  gravel  = { grip = 0.42, roll = 0.180, drag = 0.060, loose = true },
}

-- Where the revs should sit when the lights go out, as a share of redline.
dynamics.LAUNCH_LOW, dynamics.LAUNCH_HIGH = 0.62, 0.82

-- The driving modes (arcade, sport, sim, and the AI's full): src/sim/modes.lua.
modes.K = K
dynamics.DEFAULT_ASSIST = modes.DEFAULT
dynamics.ASSISTS = modes.PROFILES

-- The mode's tyre curve, fitted to each wheel's own peak.
local function fitTyres(c)
  c.tyreC = c.assist.tyreC
  local shape = math.tan(math.pi / (2 * c.tyreC))
  for _, w in ipairs(c.wheels) do w.tyreB = shape / w.peakSlip end
end

function dynamics.new(spec, assist)
  local a = spec.wheelbase * (1 - spec.weightFront)
  local b = spec.wheelbase * spec.weightFront
  local t = spec.track / 2
  local handling = modes.resolve(spec, assist)
  local c = {
    spec = spec,
    assist = handling,
    spool = 1,          -- 0..1 how far a turbo is on boost
    unsettle = 0,       -- 0..1 knocked off balance (dynamics.unsettle)
    a = a, b = b,
    peakSlip = spec.frontPeakSlip or spec.peakSlip or 0.15,

    steer = 0,
    steerInput = 0,
    gear = 1,
    reverse = false,
    rpm = spec.idleRpm,
    shiftTimer = 0,
    shiftCooldown = 0,
    clutch = 0,
    stoppedOnBrake = 0,
    throttle = 0,
    brake = 0,
    handbrake = false,
    handbrakeHold = 0,  -- 0..1 how hard the handbrake is still biting
    escMoment = 0,
    travel = 0,         -- m driven, which picks each hard stop's pull
    pull = 0,           -- -1..1 which way and how hard this stop pulls
    rev = nil,          -- 0..1 throttle at the start lights; nil once racing
    launch = 0,         -- 0..1 how good the launch was
    launchTimer = 0,
    revCut = false,     -- the rev limiter is holding the engine back
    limiting = false,   -- the engine is up against the limiter
    ax = 0, ay = 0,
    roadAx = 0, roadAy = 0,  -- the share of those from forces at the road, which shift the weight
    slip = 0,
    beta = 0,
    slideAngle = 0,
    tcActive = 0,
    absActive = 0,
    escActive = 0,
    drift = 0,      -- 0..1 how far into a handbrake drift the car is
    hold = 0,       -- 0..1 how much of a let-go drift the gas is still holding
    holdTime = 0,
    holdArmed = false,  -- the handbrake has made a slide worth holding
    burnout = 0,    -- 0..1 throttle spinning the tyres with the brake held
    burnTime = 0,   -- s the burnout has gone on
    burnLaunch = 0, -- s left of the launch out of a burnout
    kick = 0,       -- 0..1 a feint, lift or clutch kick loosening the tail
    clock = 0,      -- s, for timing the hands behind a kick
    side = 0,       -- which way the steering is past FEINT_IN, or 0
    sideIn = 0,     -- when it got there
    lastSide = 0, lastIn = 0, lastOut = 0,  -- the last side it was on, and when
    zeroSince = 0, sideCalm = 0, lastCalm = 0,  -- how long the steering was steady before each
    engineBite = 0, -- 0..1 a downshift dragging the driven wheels
    slipstream = 0, -- 0..1 how far into another car's wake, set by the race

    boostState = "ready",
    boostTank = spec.boostTime,  -- seconds of boost left
    boostHeld = false,
    boostFilling = false,  -- a slide is filling the tank right now

    wheels = {
      { x = a, y = -t, front = true, driven = spec.drive ~= "RWD" },
      { x = a, y = t, front = true, driven = spec.drive ~= "RWD" },
      { x = -b, y = -t, front = false, driven = spec.drive ~= "FWD" },
      { x = -b, y = t, front = false, driven = spec.drive ~= "FWD" },
    },
  }
  for _, w in ipairs(c.wheels) do
    -- Each axle has its own tyres.
    w.grip = (w.front and spec.frontGrip or spec.rearGrip) or spec.grip
    w.peakSlip = (w.front and spec.frontPeakSlip or spec.rearPeakSlip) or spec.peakSlip or 0.15
    w.surface = "asphalt"
    w.dig = 0
    w.fz = spec.mass * G / 4
    w.alpha = 0
    w.vx = 0
    w.vy = 0
  end

  fitTyres(c)

  c.drivenCount = spec.drive == "AWD" and 4 or 2
  rotation.reset(c)

  -- Handy derived numbers for the HUD and the AI.
  c.maxPower = dynamics.peakPower(spec)
  return c
end

-- Another driving mode on the move: speed, revs, gear and boost carry on. A
-- held drift is the old mode's help, and SIM never winds one down, so it ends.
function dynamics.setMode(c, assist)
  c.assist = modes.resolve(c.spec, assist)
  fitTyres(c)
  c.drift, c.hold, c.holdTime, c.holdArmed, c.kick = 0, 0, 0, false, 0
end

dynamics.peakPower = engine.peakPower

-- Top speed in m/s if a gear pulls hard enough; used by the AI and the menus.
function dynamics.gearingTopSpeed(spec)
  local top = spec.gears[#spec.gears]
  return spec.redline / RPM_PER_RADS * spec.wheelRadius / (top * spec.finalDrive)
end

-- The sideways grip a car really holds in a steady corner on a tier, as a
-- friction coefficient: a held turn at about 108 km/h through the real model.
-- What it ends up at depends on the whole car, not just its tyres, so the AI
-- plans its corners from it. Worked out once for each car and tier.
local cornerCache = setmetatable({}, { __mode = "k" })
function dynamics.cornerGrip(spec, assist)
  local key = assist or dynamics.DEFAULT_ASSIST
  local byTier = cornerCache[spec]
  if not byTier then byTier = {}; cornerCache[spec] = byTier end
  if byTier[key] then return byTier[key] end
  local c = dynamics.new(spec, assist)
  local vx, vy, r, dt = 30, 0, 0, 1 / 60
  local input = { throttle = 0, brake = 0, steer = 1, ai = true }
  local peak = 0
  for i = 1, 4 / dt do
    input.throttle = sqrt(vx * vx + vy * vy) < 30 and 0.5 or 0
    local fx, fy, mz = dynamics.step(c, input, vx, vy, r, dt)
    vx = vx + (fx / spec.mass + r * vy) * dt
    vy = vy + (fy / spec.mass - r * vx) * dt
    r = r + mz / spec.inertia * dt
    if i > 1.5 / dt then peak = max(peak, abs(c.ay)) end
  end
  byTier[key] = peak / G
  return byTier[key]
end

-- 0..1, from where the revs sit against the launch window.
function dynamics.launchQuality(c)
  local ratio = c.rpm / c.spec.redline
  local miss = max(dynamics.LAUNCH_LOW - ratio, ratio - dynamics.LAUNCH_HIGH, 0)
  return max(0, 1 - miss / K.LAUNCH_FADE)
end

-- Called as the lights go out.
function dynamics.launch(c)
  -- A burnout let go of on the lights is a launch already.
  c.launch = max(dynamics.launchQuality(c), c.burnLaunch > 0 and K.BURNOUT_LAUNCH or 0)
  c.launchTimer = K.LAUNCH_TIME
end

-- The tier's grip at this speed.
function dynamics.tierGrip(assist, speed)
  local over = speed - K.SPEED_GRIP_FROM
  if assist.speedGrip == 0 or over <= 0 then return assist.grip end
  return assist.grip * min(K.SPEED_GRIP_MAX, 1 + assist.speedGrip * (over / K.SPEED_GRIP_SPAN) ^ 2)
end

-- What a car put back on the road keeps: the car itself, what the driver has
-- earned or is still holding, and the distance driven, which picks each hard
-- stop's pull.
local KEPT = { spec = true, assist = true, wheels = true, maxPower = true,
  boostTank = true, boostState = true, boostHeld = true, travel = true }

-- Back to standing still, as new: everything about the run up to here (the slide,
-- the knock, the revs, the hands behind a kick) is over. The one place that
-- says what outlives a respawn; anything the model gains later is cleared
-- unless it's named in KEPT.
function dynamics.reset(c)
  local fresh = dynamics.new(c.spec, c.assist.mode)
  for k in pairs(c) do
    if not KEPT[k] and fresh[k] == nil then c[k] = nil end
  end
  for k, v in pairs(fresh) do
    if not KEPT[k] then c[k] = v end
  end
  for i, w in ipairs(c.wheels) do
    for k in pairs(w) do w[k] = nil end
    for k, v in pairs(fresh.wheels[i]) do w[k] = v end
  end
end

-- Steering --------------------------------------------------------------

-- The steering angle a full input asks for at this speed. With assists on
-- that is the angle that puts the front tyres at their peak grip. The tyres'
-- own pull (`caster`) already points the wheels most of the way along the
-- corner, so only the rest of it is asked for here: with both axles slipping
-- alike, the front slip that leaves is
--   (limit - (1 - caster) * follow) / caster
-- and this is the limit that makes it K.STEER_PEAK of the peak.
function dynamics.steerLimit(c, speed)
  local spec = c.spec
  local lock = spec.steerLock
  local limit = lock
  if speed > 3 then
    local grip = spec.grip * dynamics.tierGrip(c.assist, speed) * (c.roadGrip or 1) + (c.hookGrip or 0)
    local follow = atan(spec.wheelbase * grip * G / (speed * speed))
    local caster = c.assist.caster
    limit = min(lock, (1 - caster) * follow + caster * K.STEER_PEAK * c.peakSlip)
  end
  return lock + (limit - lock) * c.assist.steer
end

-- A key press is all-or-nothing, so digital steering winds on over time: a
-- tap at speed moves the wheel a little, holding the key takes it to the limit.
local function filterKeyboardSteer(c, wanted, speed, dt, scale)
  local current = c.steerInput
  local rate
  if wanted == 0 or wanted * current < 0 then
    rate = K.KEY_STEER_RELEASE
  else
    rate = K.KEY_STEER_RATE * c.assist.keyRate / (1 + speed / K.KEY_STEER_FADE)
    rate = rate * (1 + (K.DRIFT_KEYS - 1) * c.drift * c.assist.drift) * (scale or 1)
  end
  local delta = max(-rate * dt, min(rate * dt, wanted - current))
  c.steerInput = current + delta
  return c.steerInput
end

local function updateSteering(c, input, vx, vy, r, dt)
  local spec = c.spec
  local assist = c.assist
  local speed = sqrt(vx * vx + vy * vy)
  local lock = spec.steerLock
  local drift = c.drift * assist.drift
  local loose = max(drift, holdShare(c))
  local maxAngle = dynamics.steerLimit(c, speed)
  maxAngle = maxAngle + (lock - maxAngle) * drift * K.DRIFT_LOCK
  local steerInput = input.steer
  if input.keyboard then
    steerInput = filterKeyboardSteer(c, steerInput, speed, dt, input.steerRate)
  else
    c.steerInput = steerInput
  end

  -- Direction of travel at the front axle, relative to the chassis. Tyres
  -- pull the steering towards this, which is what catches a slide.
  local travel = 0
  if speed > 2 then
    travel = atan2(vy + r * c.a, max(abs(vx), 2)) * (vx >= 0 and 1 or -1)
  end
  -- On fast AWD entries full lock can scrub the fronts past peak even
  -- with the rears planted. Give the stick more room before saturation.
  if assist.awdSteer > 0 and spec.drive == "AWD" and not input.ai and not input.handbrake then
    local blend = assist.awdSteer * input.throttle * max(0, min(1, (vx - 20) / 20)) * (1 - loose)
    maxAngle = maxAngle * (1 - blend * (0.66 - 0.48 * abs(steerInput)))
  end
  local target = steerInput * maxAngle + travel * assist.caster * (1 - loose * 0.6)
  target = max(-lock, min(lock, target))

  local rate = spec.steerSpeed * assist.steering / (1 + speed * 0.018)
  local delta = target - c.steer
  local maxStep = rate * dt
  if abs(steerInput) < 0.01 then maxStep = maxStep * 1.6 end
  if delta > maxStep then delta = maxStep elseif delta < -maxStep then delta = -maxStep end
  c.steer = c.steer + delta
end

-- Powertrain ------------------------------------------------------------

-- A real slide, not hard cornering: this is what fills the tank faster.
function dynamics.sliding(c, speed)
  return (c.slideAngle or abs(c.beta)) > K.SLIDE_MIN_BETA and speed > K.SLIDE_MIN_SPEED and not c.reverse
end

-- Each press switches the boost on or off, so a tank can be spent in sips. It
-- only refills while off, faster in a slide, and braking shuts it so it can't
-- fight the brakes. It can't be lit at the lights, and a button still held when
-- they go out has to be pressed again.
local function updateBoost(c, input, speed, dt)
  local spec = c.spec
  local pressed = input.boost and not c.boostHeld
  local braking = input.brake > 0.05
  c.boostHeld = input.boost
  if input.rev then return end
  if c.boostState == "active" then
    c.boostTank = max(0, c.boostTank - dt)
    c.boostFilling = false
    if pressed or braking or c.boostTank == 0 then c.boostState = "ready" end
  else
    local refill = spec.boostTime / spec.boostCooldown * dt
    c.boostFilling = dynamics.sliding(c, speed) and c.boostTank < spec.boostTime and not input.wrecked
    if c.boostFilling then refill = refill * K.SLIDE_REFILL end
    c.boostTank = min(spec.boostTime, c.boostTank + refill)
    if c.boostTank < K.BOOST_MIN_TANK then
      c.boostState = "cooldown"
    elseif pressed and not braking then
      c.boostState = "active"
    else
      c.boostState = "ready"
    end
  end
end

-- The most gas AUTO GAS gives right now (see K.AUTO_LIFT_FROM).
local function autoLift(c, vx, dt)
  local want = 1
  local steer = abs(c.steerInput)
  if vx > K.AUTO_LIFT_SPEED and steer > K.AUTO_LIFT_FROM and c.boostState ~= "active"
    and c.drift < 0.05 and c.hold == 0 and c.kick == 0 and c.slideAngle < K.HOLD_END_BETA then
    local share = (steer - K.AUTO_LIFT_FROM) / (1 - K.AUTO_LIFT_FROM)
    want = 1 - (1 - K.AUTO_LIFT_GAS) * share
  end
  local gas = c.autoGas or 1
  local rate = want < gas and K.AUTO_LIFT_OFF or K.AUTO_LIFT_ON
  c.autoGas = gas + max(-rate * dt, min(rate * dt, want - gas))
  return c.autoGas
end

-- Turn "accelerate / brake" pedals into drive and brake demands, handling
-- the shift into reverse when the car is stopped and the brake is held.
local function resolvePedals(c, input, vx, dt)
  local throttle, brake = ecu.throttle(c, input, input.throttle), input.brake
  if input.autoGas then throttle = min(throttle, autoLift(c, vx, dt)) end
  -- At the lights the brake only holds the car, for a burnout: no backing up.
  if input.rev then
    c.stoppedOnBrake = 0
    return 0, brake
  end
  if c.reverse then
    if throttle > 0.05 then
      c.reverse = false
    elseif vx < -0.5 or brake > 0.05 then
      return brake * K.REVERSE_THROTTLE, 0
    else
      return 0, 0
    end
  elseif brake > 0.05 and throttle < 0.05 and vx < 0.8 and not input.wrecked then
    c.stoppedOnBrake = c.stoppedOnBrake + dt
    if c.stoppedOnBrake > K.REVERSE_DELAY then
      c.reverse = true
      c.stoppedOnBrake = 0
      return brake * K.REVERSE_THROTTLE, 0
    end
    return 0, brake
  else
    c.stoppedOnBrake = 0
  end
  return throttle, brake
end

-- How hard the tyres are being lit up: 0, or the throttle doing it.
function dynamics.burnoutAmount(throttle, brake, speed, reverse)
  if reverse or speed > K.BURNOUT_MAX_SPEED then return 0 end
  if throttle < K.BURNOUT_PEDAL or brake < K.BURNOUT_PEDAL then return 0 end
  return throttle
end

-- A car someone else's game drives: its pedals, sent over, say whether it's in a
-- burnout, so its driven tyres smoke here too.
function dynamics.showBurnout(c, speed)
  local amount = dynamics.burnoutAmount(c.throttle, c.brake, speed, c.reverse)
  c.burnout = amount
  for _, w in ipairs(c.wheels) do
    w.spin = w.driven and K.BURNOUT_SPIN * amount or 0
  end
end

-- Out of the slide a moment and back on the gas in a gear far too tall to pull: no
-- reason left to hold it. Swinging from one slide into the next is over sooner.
function K.bogged(c, turning)
  return c.throttle > K.KICKDOWN and c.cornerHold < K.CORNER_HOLD_TIME - K.BOGGED_WAIT
    and turning * c.spec.gears[c.gear] < c.spec.redline * K.BOGGED
end

-- The automatic reads the driveline, as a real gearbox controller reads its
-- output shaft: spinning tyres rev the engine, so near the top of a gear it
-- shifts up off the limiter instead of waiting for the road to catch up. A
-- launch that spins its tyres keeps first.
-- It only shifts down once both the driven wheels and the road are slow, so
-- locked brakes and slides don't drag it down. A slide holds the gear, as a
-- sporty automatic's corner hold does, until the car is out of it and bogged
-- down. The driver can shift with the buttons in auto too: the box holds the
-- chosen gear a while before taking over again.
local function updateGearbox(c, input, vx, dt)
  local spec = c.spec
  local shiftTime = spec.shiftTime * c.assist.shift
  c.shiftTimer = max(0, c.shiftTimer - dt)
  c.shiftCooldown = max(0, c.shiftCooldown - dt)
  c.driverHold = max(0, (c.driverHold or 0) - dt)
  c.cornerHold = max(0, (c.cornerHold or 0) - dt)
  if c.reverse then
    c.gear = 1
    return
  end

  local perMs = spec.finalDrive * RPM_PER_RADS / spec.wheelRadius
  local roadRpm = abs(vx) * perMs
  local shaftRpm = abs(rotation.shaft(c)) * spec.wheelRadius * perMs

  if input.manual then
    if input.shiftUp and c.gear < #spec.gears and c.shiftTimer == 0 then
      c.gear = c.gear + 1
      c.shiftTimer = shiftTime
    elseif input.shiftDown and c.gear > 1 and c.shiftTimer == 0 then
      local jump = (roadRpm * spec.gears[c.gear - 1] - roadRpm * spec.gears[c.gear]) / spec.redline
      if c.assist.downshift > 0 and input.throttle < 0.1 and vx > 8 then
        c.engineBite = min(1, jump / K.BITE_JUMP) * c.assist.downshift
      end
      c.gear = c.gear - 1
      c.shiftTimer = shiftTime
    end
    return
  end

  -- The driver's own shifts. A downshift that would over-rev is refused.
  local turning = max(shaftRpm, roadRpm)
  if c.shiftTimer == 0 then
    if input.shiftUp and c.gear < #spec.gears then
      c.gear = c.gear + 1
      c.shiftTimer = shiftTime
      c.driverHold = K.DRIVER_HOLD
      return
    elseif input.shiftDown and c.gear > 1 and turning * spec.gears[c.gear - 1] < spec.redline then
      c.gear = c.gear - 1
      c.shiftTimer = shiftTime
      c.driverHold = K.DRIVER_HOLD
      return
    end
  end

  if (c.slideAngle or 0) > K.CORNER_HOLD_BETA and abs(vx) > K.SLIDE_MIN_SPEED then
    c.cornerHold = K.CORNER_HOLD_TIME
  end
  if c.shiftCooldown > 0 or c.burnout > 0 or c.rev or c.burnLaunch > 0 then return end

  local upAt = spec.redline * 0.965
  local ratio = spec.gears[c.gear]
  if c.gear < #spec.gears and shaftRpm * ratio > upAt and roadRpm * ratio > upAt * K.SPIN_UPSHIFT then
    c.gear = c.gear + 1
    c.shiftTimer = shiftTime
    c.shiftCooldown = 0.45
  elseif c.gear > 1 and c.driverHold == 0 and (c.cornerHold == 0 or K.bogged(c, turning)) then
    -- Drop a gear as soon as the lower one sits below the upshift point,
    -- with more eagerness under load so the car pulls out of corners.
    local downAt = spec.redline * (0.62 + 0.18 * c.throttle)
    if turning * spec.gears[c.gear - 1] < downAt then
      c.gear = c.gear - 1
      -- On the gas it goes straight to the gear it wants, as a kickdown does:
      -- one at a time, a car slowed by a slide or a wall takes seconds to pull.
      while c.throttle > K.KICKDOWN and c.gear > 1 and turning * spec.gears[c.gear - 1] < downAt do
        c.gear = c.gear - 1
      end
      c.shiftTimer = shiftTime * 0.7
      c.shiftCooldown = 0.3
    end
  end
end

-- Engine Nm through the selected ratio. Old force-based braking demands are
-- converted once at the wheel radius. The automatic shifts on road speed.
function K.drive(c, input, pedal, vx, dt)
  updateGearbox(c, input, vx, dt)
  local s = c.spec
  local ratio = (c.reverse and s.reverseGear or s.gears[c.gear]) * s.finalDrive
  local shaft = rotation.shaft(c)
  local coupled = abs(shaft) * ratio * RPM_PER_RADS
  local rev = c.rev or (c.burnout > 0 and c.burnout or nil)
  -- A moving spawn or a burnout release can exceed the limiter in first.
  -- Use the uncapped speed for the cut and bound the engine target.
  local cut = s.redline * engine.K.CUT_RPM
  local torque = engine.run(c, pedal, min(coupled, cut), dt, rev)
  if c.shiftTimer > 0 or rev then return 0 end
  if c.reverse and abs(vx) > K.REVERSE_TOP_SPEED then return 0 end
  local drag = 0
  if not c.reverse then drag = engine.braking(c, vx, pedal) * ratio * (shaft < 0 and -1 or 1) end
  if coupled > cut then return -drag end
  return torque * ratio * s.drivelineEfficiency * (c.reverse and -1 or 1) - drag
end

-- Main step -------------------------------------------------------------

-- Knocks the car off balance, by amount 0..1 (see K.UNSETTLE_GRIP).
function dynamics.unsettle(c, amount)
  c.unsettle = max(c.unsettle or 0, min(1, amount))
end

-- A wheel running onto a kerb fast strikes it. c.kerbStrike holds the hardest
-- strike until whoever shows it (camera, pad) reads and clears it.
function K.kerbStrikes(c, speed, dt)
  local hit = min(1, max(0, (speed - K.KERB_STRIKE_SPEED) / (K.KERB_STRIKE_FULL - K.KERB_STRIKE_SPEED)))
  for i = 1, 4 do
    local w = c.wheels[i]
    w.bump = max(0, w.bump - dt * K.KERB_STRIKE_FADE)
    local on = w.surface == "kerb"
    if on and not w.onKerb and hit > 0 then
      w.bump = max(w.bump, hit)
      c.kerbStrike = max(c.kerbStrike or 0, hit)
    end
    w.onKerb = on
    -- And one running off the road onto loose ground digs in.
    local surface = dynamics.SURFACES[w.surface]
    local loose = surface ~= nil and surface.loose == true
    w.dig = max(0, (w.dig or 0) - dt * K.DIG_FADE)
    if loose and not w.onLoose then
      local dig = min(1, max(0, (speed - K.DIG_SPEED) / (K.DIG_FULL - K.DIG_SPEED)))
      if dig > 0 then
        w.dig = max(w.dig, dig)
        c.kerbStrike = max(c.kerbStrike or 0, dig * K.DIG_JOLT)
        c.dugIn = max(c.dugIn or 0, dig)
      end
    end
    w.onLoose = loose
  end
end

-- No two brakes or patches of road are quite alike, so a hard stop pulls to
-- one side. Each stop picks its side and strength from the distance driven,
-- so it's the same on every replay, and it wanders a little through the stop.
function K.brakePull(c, input, brakeInput, speed, dt)
  c.travel = c.travel + speed * dt
  -- The AI's lines are its own; it doesn't fight the wheel.
  local amount = input.ai and 0 or c.assist.brakePull
  if amount == 0 or brakeInput < K.BRAKE_PULL_FROM or speed < 2 then
    if brakeInput < K.BRAKE_PULL_FROM then c.pull = 0 end
    return 0
  end
  if c.pull == 0 then
    local hash = math.sin(c.travel * 12.9898 + 4.1414) * 43758.5453
    hash = hash - math.floor(hash)
    c.pull = (hash < 0.5 and -1 or 1) * (0.5 + abs(hash - 0.5))
  end
  local wander = 0.7 + 0.5 * sin(c.travel * K.BRAKE_PULL_WANDER)
  -- Cornering, the weight on the outside wheels has the say; it's a straight-line thing.
  local fade = min(1, speed / 8) * max(0, 1 - abs(c.ay) / (K.BRAKE_PULL_CORNER * G))
  return c.pull * wander * fade * amount * brakeInput * c.spec.mass * G * c.spec.track / 2
end

-- What the car can corner on here, as a share of its tyres' grip on dry tarmac
-- with no wings: what its wheels stand on, and its downforce. The steering limit
-- and stability control go by it, or they'd ask for more than there is on grass
-- and less than a winged car has at speed.
function K.roadGrip(c, speed)
  local spec, wheels, sum = c.spec, c.wheels, 0
  for i = 1, 4 do
    local w = wheels[i]
    local surface = dynamics.SURFACES[w.surface] or dynamics.SURFACES.asphalt
    -- w.road: the grip its surface leaves the wheel, as a share of tarmac's.
    w.road = surface.grip
    if surface.loose then
      local grip = surface.grip * (spec.looseGrip or 1)
      w.road = grip + (1 - grip) * c.assist.offroad
    end
    sum = sum + w.road
  end
  return sum / 4 * (1 + 0.5 * 1.2 * spec.liftArea * speed * speed / (spec.mass * G))
end

function dynamics.step(c, input, vx, vy, r, dt)
  local spec = c.spec
  local assist = c.assist
  local wheels = c.wheels

  local speed = sqrt(vx * vx + vy * vy)
  c.gripNow = dynamics.tierGrip(assist, speed)
  -- What gutter walls add to the sideways grip, as a friction coefficient, so
  -- the steering and stability control let a hooked car turn tighter.
  local hooked = 0
  for i = 1, 4 do
    local w = wheels[i]
    if w.hookX then hooked = hooked + sqrt(w.hookX * w.hookX + w.hookY * w.hookY) end
  end
  c.hookGrip = hooked * K.GUTTER_HOLD / 4
  c.roadGrip = K.roadGrip(c, speed)
  K.kerbStrikes(c, speed, dt)
  c.unsettle = max(0, (c.unsettle or 0) - dt * K.UNSETTLE_FADE)
  updateBoost(c, input, speed, dt)
  updateDrift(c, input, vx, dt)
  -- The AI drives on its own map (modes.forAI), and its stability control
  -- catches as the mode always did. A driver on AUTO GAS gets the car's map,
  -- but all of the turn help (`turnHold`): there's no throttle to turn with.
  if input.ai and not c.assist.ai then
    c.assist = modes.forAI(c.assist); assist = c.assist
  elseif c.assist.ai and not input.ai then
    c.assist = modes.resolve(spec, c.assist.mode); assist = c.assist
  end
  c.plainArcade = input.ai and true or false
  updateSteering(c, input, vx, vy, r, dt)
  updateTurnIn(c, input, dt)
  K.updateEntries(c, input, speed, dt)
  updateHold(c, input, vx, dt)
  local entering = input.handbrake or c.kick > K.KICK_DRIFT

  local pedal, brakeInput = resolvePedals(c, input, vx, dt)
  c.rev = input.rev
  c.throttle, c.brake, c.handbrake = max(pedal, c.rev or 0), brakeInput, input.handbrake and true or false
  local burnout = input.wrecked and 0 or dynamics.burnoutAmount(c.throttle, brakeInput, speed, c.reverse)
  c.burnout = burnout
  if burnout > 0 then
    c.burnTime, c.burnLaunch = c.burnTime + dt, 0
  else
    if c.burnTime >= K.BURNOUT_ARM and pedal >= K.BURNOUT_PEDAL and not c.rev and not c.reverse
        and not input.wrecked then
      c.burnLaunch = K.BURNOUT_LAUNCH_TIME
      c.launch = max(c.launchTimer > 0 and c.launch or 0, K.BURNOUT_LAUNCH)
      c.launchTimer = K.LAUNCH_TIME
    elseif pedal < K.BURNOUT_PEDAL * 0.5 then
      c.burnLaunch = 0
    end
    c.burnTime = 0
    c.burnLaunch = max(0, c.burnLaunch - dt)
  end
  if input.handbrake then
    c.handbrakeHold = 1
  else
    c.handbrakeHold = max(0, c.handbrakeHold - dt / K.HANDBRAKE_RELEASE)
  end

  local boosting = c.boostState == "active"
  if boosting then pedal = max(pedal, 0.75) end
  -- An ARCADE handbrake drift keeps the engine pulling, as a brake-tap drift
  -- does on the gas, so a thumb off the trigger doesn't stall the slide.
  if input.handbrake and assist.drift > 0 and not c.reverse and vx > K.DRIFT_MIN_SPEED then
    pedal = max(pedal, K.DRIFT_HANDBRAKE_GAS * c.drift * assist.drift)
  end

  local steer = c.steer
  local cosS, sinS = cos(steer), sin(steer)
  local beta = speed > 2 and atan2(vy, max(abs(vx), 1)) or 0
  local betaRate = (beta - c.beta) / dt
  c.beta = beta
  -- A slide is the tail's. In a slow, tight turn the middle of the car runs at
  -- an angle to the nose while the rear tyres hardly slip; in a drift the tail
  -- slips further than the middle. So a slide is the lesser of the two.
  local rearBeta = speed > 2 and atan2(vy - r * c.b, max(abs(vx), 1)) or 0
  c.slideAngle = abs(rearBeta) < abs(beta) and abs(rearBeta) or abs(beta)

  -- Turn help, stability control and the drift springs -------------------
  local escMoment = 0
  c.escActive = 0
  local drift = c.drift * assist.drift
  local loose = max(drift, holdShare(c))
  local held = holdShare(c) * assist.hold
  if (assist.esc > 0 or assist.turn > 0 or drift > 0 or held > 0) and speed > 4 and vx > 0 then
    local yawLimit = (spec.grip * c.gripNow * c.roadGrip + c.hookGrip) * G / speed * 1.15
    local yawRef = max(-yawLimit, min(yawLimit, vx * math.tan(steer) / spec.wheelbase))
    local yawErr = r - yawRef
    escMoment = helpers.turnHelp(c, r, yawRef, speed, loose)
    if assist.esc > 0 then
      escMoment, pedal = ecu.stability(c, escMoment, pedal, yawRef, yawErr, beta, drift, loose)
    end
    escMoment = helpers.driftSprings(c, input, escMoment, yawErr, beta, betaRate, drift, held, entering)
    -- These are turning forces, not brakes as on a real car, so at walking pace
    -- a correction the tyres hold off pours energy into the car: it crabbed
    -- round a tight turn, gaining speed with no gas. They come in with speed,
    -- all there by the slowest a drift runs.
    escMoment = escMoment * min(1, (speed - 4) / (K.DRIFT_MIN_SPEED - 4))
  end

  -- Vertical loads -------------------------------------------------------
  local downforce = 0.5 * 1.2 * spec.liftArea * speed * speed
  local totalWeight = spec.mass * G + downforce
  -- Downforce splits by the aero balance, which may differ from the weight's.
  local aeroShift = downforce * ((spec.aeroFront or spec.weightFront) - spec.weightFront) / 2
  local staticF = totalWeight * spec.weightFront / 2 + aeroShift
  local staticR = totalWeight * (1 - spec.weightFront) / 2 - aeroShift
  local longShift = spec.mass * c.roadAx * spec.cgHeight / spec.wheelbase / 2 * assist.transfer
  local latTotal = spec.mass * c.roadAy * spec.cgHeight / spec.track * assist.transfer
  -- Off the gas, eased in, so a lift or a brake swings the tail but a car
  -- driven round on the throttle keeps its balance. It starts a slide rather
  -- than swinging one further, so it's gone by K.HOLD_ARM_BETA, in a drift (which
  -- has its own spring) and for a moment after one; and the AI never means to
  -- swing it.
  c.rollWait = max(drift, held) > 0 and K.ROLL_WAIT or max(0, (c.rollWait or 0) - dt)
  -- Feed load transfer back in progressively for the next bend.
  local ready = c.rollWait > 0 and 0 or 1
  local ramp = K.ROLL_WAIT * assist.rollReturn
  if ramp > 0 then ready = max(0, 1 - c.rollWait / ramp) end
  local off = input.ai and 0 or ready * max(0, 1 - c.throttle / K.ROLL_GAS)
    * max(0, 1 - (c.slideAngle or 0) / K.HOLD_ARM_BETA)
  local was = c.rollOff or 0
  c.rollOff = was + (off - was) * min(1, dt * (off > was and K.ROLL_EASE or K.ROLL_BACK))
  local rollBalance = max(0.1, spec.rollBalance - assist.rollRear * c.rollOff)
  local latF = latTotal * rollBalance
  local latR = latTotal * (1 - rollBalance)
  -- An axle can't shift more than it carries: past that its inside wheel is in
  -- the air, and a floor under it would add weight the car doesn't have. What
  -- one axle can't take, the other does, as far as it can.
  local roomF = max(0, staticF - longShift - 120)
  local roomR = max(0, staticR + longShift - 120)
  local spillF = max(0, abs(latF) - roomF) * (latF < 0 and -1 or 1)
  local spillR = max(0, abs(latR) - roomR) * (latR < 0 and -1 or 1)
  latF = max(-roomF, min(roomF, latF - spillF + spillR))
  latR = max(-roomR, min(roomR, latR - spillR + spillF))

  -- Cornering loads the outside wheels. Wheels 1 and 3 sit on the -y side,
  -- the outside of a turn towards +y (ay > 0).
  wheels[1].fz = max(120, staticF - longShift + latF)
  wheels[2].fz = max(120, staticF - longShift - latF)
  wheels[3].fz = max(120, staticR + longShift + latR)
  wheels[4].fz = max(120, staticR + longShift - latR)

  local brakeForce = brakeInput * spec.brakeForce * assist.brake
  local massPerWheel = spec.mass / 4
  -- Keep breakaway intact. Once the handbrake is off, let the rear
  -- tyres bend the path as well as the hold spring turning the nose.
  local rearCut = K.DRIFT_REAR_CUT
  if assist.holdSupport > 0 and held > 0 then
    local fast = max(0, min(1, (speed - 30) / 15))
    local settled = min(1, c.holdTime / 0.15)
    rearCut = rearCut - assist.holdSupport * fast * fast * (3 - 2 * fast) * settled * held
  end
  -- Read by the race log only (src/race_log.lua): what's left of the rear
  -- tyres' grip on tarmac, before load and the tyre curve.
  c.rearCutNow = max(max(drift, held) * rearCut, min(1, c.kick) * K.KICK_CUT)
  c.rearGripNow = assist.grip + (c.gripNow - assist.grip) * K.SPEED_GRIP_REAR
  local nominalLoad = spec.mass * G / 4

  local fxTotal, fyTotal, mzTotal = 0, 0, 0
  local slipSum, scrub = 0, 0
  c.tcActive, c.absActive = 0, 0

  for i = 1, 4 do
    local w = wheels[i]
    local surface = dynamics.SURFACES[w.surface] or dynamics.SURFACES.asphalt
    local tierGrip = c.gripNow
    -- Speed grip leans on the rear (see K.SPEED_GRIP_REAR).
    if i > 2 then tierGrip = assist.grip + (tierGrip - assist.grip) * K.SPEED_GRIP_REAR end
    local grip = w.grip * tierGrip * w.road
    if w.bump > 0 then grip = grip * (1 - K.KERB_STRIKE_GRIP * w.bump) end
    if c.unsettle > 0 then grip = grip * (1 - K.UNSETTLE_GRIP * c.unsettle) end
    local roll, drag = surface.roll, surface.drag
    if surface.loose then
      local forgiven = assist.offroad
      local penalty = (1 - forgiven) * spec.looseDrag
      if boosting then penalty = penalty * K.BOOST_LOOSE end
      roll = K.ASPHALT_ROLL + (roll - K.ASPHALT_ROLL) * penalty
      if w.dig > 0 then roll = roll + K.DIG_ROLL * w.dig * (1 - forgiven) * assist.dig end
      drag = drag * penalty
    end
    -- A drifting tail keeps enough grip to hold the angle, not to stop it.
    -- A kick loosens it for a moment, where no drift already has.
    if not w.front then
      local cut = surface.loose and K.DRIFT_REAR_CUT or rearCut
      grip = grip * (1 - max(max(drift, held) * cut, min(1, c.kick) * K.KICK_CUT))
    end

    local loadRatio = w.fz / nominalLoad
    local mu = grip * max(0.6, 1 - K.LOAD_SENSITIVITY * (loadRatio - 1))
    -- A broken-away tyre slides on less, except in a drift, which sets the
    -- tail's grip itself, and under the handbrake, which already has it sliding.
    local maxForce = mu * w.fz * (1 - assist.slideDrop * w.broken * (1 - loose) * (1 - c.handbrakeHold))

    -- Velocity of the contact patch in the tyre's own frame.
    local wvx = vx - r * w.y
    local wvy = vy + r * w.x
    local tvx, tvy = wvx, wvy
    if w.front then
      tvx = wvx * cosS + wvy * sinS
      tvy = -wvx * sinS + wvy * cosS
    end
    w.vx, w.vy = tvx, tvy

    local alpha = atan2(tvy, max(abs(tvx), K.MIN_SLIP_SPEED))
    w.alpha = alpha

    -- A burnout spins the driven tyres and the brakes hold the others still. A
    -- spinning tyre has little side grip left, which lets RWD swing its tail.
    local spinning = burnout > 0 and w.driven

    -- Lateral force, never enough to reverse the slip within one step.
    local fy = -maxForce * sin(c.tyreC * atan(w.tyreB * alpha))
    if spinning then fy = fy * K.BURNOUT_SIDE_GRIP end
    local stopY = abs(tvy) * massPerWheel / dt
    if fy > stopY then fy = stopY elseif fy < -stopY then fy = -stopY end

    rotation.contact(w, spec.wheelRadius, maxForce, fy)
    w.roll, w.drag = roll, drag
  end

  local torque = K.drive(c, input, pedal, vx, dt)
  rotation.allocate(c, torque, vx, r, dt)
  local bite = 0
  if c.engineBite > 0 and c.shiftTimer == 0 then
    c.engineBite = max(0, c.engineBite - dt / K.BITE_TIME)
    if abs(pedal) < 0.02 and vx > 3 then bite = K.BITE_G * c.engineBite end
  end

  for i = 1, 4 do
    local w = wheels[i]
    local braking = brakeForce * (w.front and spec.brakeBias or (1 - spec.brakeBias)) / 2
    -- Brake vectoring: the inside wheels brake harder in a corner, so braking
    -- turns the nose in rather than out, as the outside wheels' load would.
    if assist.vector > 0 and braking > 0 then
      local inside = w.y * c.ay > 0 and 1 or -1
      braking = braking * (1 + inside * assist.vector * min(1, abs(c.ay) / G))
    end
    if c.handbrakeHold > 0 and not w.front then
      braking = braking + spec.handbrakeForce / 2 * (1 - drift * (1 - K.DRIFT_HANDBRAKE)) * c.handbrakeHold
    end

    rotation.prepare(c, w, braking, bite, dt, K.BURNOUT_SPIN)
  end

  rotation.integrate(c, dt)
  for i = 1, 4 do
    local w = wheels[i]
    local tvx, alpha = w.vx, w.alpha
    local wvx, wvy = vx - r * w.y, vy + r * w.x
    local fx, fy, over = rotation.forces(w, spec.wheelRadius, dt)
    -- Line lock cancels the burning tyres' thrust. AWD can still creep.
    if burnout > 0 and w.driven then
      fx = 0
      if c.drivenCount == 4 and not c.rev then
        fx = massPerWheel * max(-K.CREEP_PUSH, min(K.CREEP_PUSH, (K.CREEP_SPEED * burnout - vx) * 2))
      end
    end

    local peak = w.peakSlip
    -- Past the limit a rear tyre breaks away; back under the peak it bites
    -- again. The fronts already lose grip past the peak, and losing more there
    -- would only make the car plough.
    if assist.slideDrop > 0 and not w.front then
      local target = w.breakTarget or 0
      if abs(alpha) > peak * K.BREAK_ENTER or over > K.BREAK_OVER then target = 1
      elseif abs(alpha) < peak * K.BREAK_EXIT and over == 0 then target = 0 end
      w.breakTarget = target
      w.broken = w.broken + (target - w.broken) * (1 - math.exp(-dt * K.BREAK_RATE))
    end
    w.slide = min(1, max(over * 1.5, (abs(alpha) - peak) / peak) )
    if w.slide < 0 then w.slide = 0 end
    if speed < 1.5 and over == 0 then w.slide = 0 end

    -- Chassis resistance is outside the tyre budget. A brake and rolling
    -- drag together cannot take the car through zero in one step.
    local rollForce = (w.roll + w.drag * abs(tvx)) * w.fz
    local stop = abs(tvx) * massPerWheel / dt
    local rollX = min(rollForce, stop) * (tvx > 0 and -1 or 1)
    if w.brakeDemand > 0 and burnout == 0 then
      if tvx >= 0 then fx = max(fx, -stop - rollX)
      else fx = min(fx, stop - rollX) end
    end

    local tfx, tfy = fx + rollX, fy
    local bfx, bfy = tfx, tfy
    if w.front then
      bfx = tfx * cosS - tfy * sinS
      bfy = tfx * sinS + tfy * cosS
    end

    -- In a gutter the wall stops the wheel sliding back out towards the road.
    -- hookX, hookY point away from the road, as long as the wall is firm.
    if w.hookX then
      local firm = sqrt(w.hookX * w.hookX + w.hookY * w.hookY)
      local hx, hy = w.hookX / firm, w.hookY / firm
      local back = -(wvx * hx + wvy * hy)
      if back > 0 then
        local wall = min(K.GUTTER_HOLD * firm * massPerWheel * G, back * massPerWheel / dt)
        bfx, bfy = bfx + wall * hx, bfy + wall * hy
      end
    end

    fxTotal = fxTotal + bfx
    fyTotal = fyTotal + bfy
    mzTotal = mzTotal + (w.x * bfy - w.y * bfx)
    -- The power this tyre's side force takes out of the car, sliding the tyre
    -- across the road. Measured at the wheel: at the middle of the car a side
    -- force that only turns it would count too, and giving that back as speed
    -- made energy out of nothing in slow, tight turns.
    if speed > 1 then
      local sideX = w.front and -tfy * sinS or 0
      local sideY = w.front and tfy * cosS or tfy
      scrub = scrub + max(0, -(sideX * wvx + sideY * wvy))
    end
    slipSum = slipSum + w.slide
  end

  -- What the road does to the car, which is what tips it: pushing at the tyres,
  -- below its middle. Everything added from here on (drag, boost, a drift's carry,
  -- a launch, a tow) pushes at its middle and leaves the weight where it is.
  local roadX, roadY = fxTotal, fyTotal

  -- Aero drag acts through the centre of the car
  local dragForce = 0.5 * 1.2 * spec.dragArea * speed * (1 - c.slipstream * K.SLIPSTREAM_DRAG_CUT)
  fxTotal = fxTotal - dragForce * vx
  fyTotal = fyTotal - dragForce * vy

  -- Corrections ease in and out, so the car is steered back and never snapped.
  -- Mid-drift they stay instant, or a fast drift would spin before they arrive.
  escMoment = escMoment * (1 - K.UNSETTLE_ASSIST * c.unsettle)
  local ease = entering and 1 or 1 - math.exp(-dt / K.ESC_LAG)
  c.escMoment = c.escMoment + (escMoment - c.escMoment) * ease
  mzTotal = mzTotal + c.escMoment
  -- A kerb's ridge snags the wheels that strike it: the car twitches that way,
  -- after the stability control, so it's felt.
  for i = 1, 4 do
    local w = wheels[i]
    if w.bump > 0 then mzTotal = mzTotal + K.KERB_STRIKE_TWIST * spec.inertia * w.bump * (w.y > 0 and 1 or -1) end
    if w.dig > 0 then
      mzTotal = mzTotal + K.DIG_TWIST * spec.inertia * w.dig * (1 - assist.offroad) * assist.dig * (w.y > 0 and 1 or -1)
    end
  end
  mzTotal = mzTotal + K.brakePull(c, input, brakeInput, speed, dt)
  -- Steered in a burnout, the car turns on the spot, pivoting on the held tyres
  -- as the spinning ones slide round: RWD most, as its steered fronts still
  -- grip, FWD least, as its steered tyres are the spinning ones. AWD pivots on
  -- its fronts.
  if burnout > 0 and not c.rev then
    local wanted = c.steer / spec.steerLock * K.BURNOUT_YAW * (K.BURNOUT_TURN[spec.drive] or 1) * burnout
    local axle = spec.drive == "FWD" and wheels[1].x or wheels[3].x
    local push = spec.inertia * (wanted - r) * K.BURNOUT_PIVOT / axle
    local limit = spec.mass * G * 0.8
    push = max(-limit, min(limit, push))
    fyTotal = fyTotal + push
    mzTotal = mzTotal + axle * push
  end
  if vx > 0 then
    local carry = assist.carry
    if assist.brakeCarry then carry = carry * (1 - (1 - assist.brakeCarry) * min(1, brakeInput * 2)) end
    -- Along the car, so the power given back is never more than `carry` of it.
    -- It stands for tyres that scrub less, so it's the road's too.
    local spared = scrub / max(speed, 1) * carry
    roadX = roadX + spared
    fxTotal = fxTotal + spared + spec.mass * assist.tow * c.slipstream * pedal
  end
  -- A launch is a shove, not more torque, so it isn't lost to wheelspin. It only
  -- lasts while the driver stays on the throttle.
  if c.launchTimer > 0 then
    c.launchTimer = max(0, c.launchTimer - dt)
    if not c.reverse then
      local fade = c.launchTimer / K.LAUNCH_TIME
      fxTotal = fxTotal + spec.mass * K.LAUNCH_PUSH * c.launch * fade * pedal
    end
  end
  -- Boost pushes the car itself. Sent through the tyres it would be cut by
  -- traction control just where it's wanted, in low gears and out of corners.
  local bites = boosting and not c.reverse
  if bites then
    fxTotal = fxTotal + spec.boostForce
    roadX = roadX + spec.boostForce * K.BOOST_TIP
  end
  -- A drift's carry (K.DRIFT_CARRY) works the same way, boost or not.
  local carry = 0
  -- Only on the handbrake or, let go, on the gas, and only once it's a slide:
  -- it would pull a kick straight before it got going.
  if assist.driftCarry > 0 and not c.reverse and (entering or (c.hold > 0 and input.throttle >= K.HOLD_THROTTLE)) then
    local slid = min(1, c.slideAngle / K.DRIFT_CARRY_SLIDE)
    local fast = max(0, min(1, (speed - K.DRIFT_CARRY_FROM) / (K.DRIFT_CARRY_TO - K.DRIFT_CARRY_FROM)))
    carry = K.DRIFT_CARRY * assist.driftCarry * loose * fast * fast * (3 - 2 * fast) * slid * slid
    if K.DRIFT_CARRY_HOLD > 0 then
      carry = carry * ((spec.driftHold or 2) / K.DRIFT_CARRY_HOLD) ^ K.DRIFT_CARRY_SPREAD
    end
  end
  c.carryNow = carry
  -- The bite: a push across the direction of travel, towards the nose. It
  -- leaves the nose alone, so the driver still has to point it somewhere.
  if (bites or carry > 0) and vx > 0 and speed > K.BOOST_BITE_MIN_SPEED then
    -- The larger of the two, not both: in a drift, boost is for speed.
    local most = carry
    if bites then most = max(most, K.BOOST_BITE_MAX + K.BOOST_BITE_DRIFT * drift) end
    local bite = spec.mass * min(most * G, speed * K.BOOST_BITE_RATE * abs(beta))
    if beta < 0 then bite = -bite end
    fxTotal = fxTotal + bite * vy / speed
    fyTotal = fyTotal - bite * vx / speed
  end

  c.slip = slipSum / 4

  -- Filtered accelerations drive next step's weight transfer: the road's share of
  -- them. The whole of them is for what the car and its driver feel.
  local k = 1 - math.exp(-dt / K.LOAD_LAG)
  c.ax = c.ax + (fxTotal / spec.mass - c.ax) * k
  c.ay = c.ay + (fyTotal / spec.mass - c.ay) * k
  c.roadAx = c.roadAx + (roadX / spec.mass - c.roadAx) * k
  c.roadAy = c.roadAy + (roadY / spec.mass - c.roadAy) * k

  return fxTotal, fyTotal, mzTotal
end

return dynamics
