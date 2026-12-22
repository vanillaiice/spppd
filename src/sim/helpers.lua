-- The game's driving help: what makes arcade arcade and has no real-car
-- equivalent. The handbrake drift and its hold on the gas, the weight-shift
-- entries (feint, lift, clutch kick, brake tap) and the turn-in help. How much
-- of each a mode gets is in its profile (src/sim/modes.lua); a car's own
-- `driftHold` and `driftAngle` say how its drifts run.
local engine = require("src.sim.engine")
local K = require("src.sim.constants")
local G = require("src.config").GRAVITY

local helpers = {}
local abs, min, max = math.abs, math.min, math.max

-- The handbrake starts a drift, and holding the throttle after letting go of
-- it keeps the drift going for a moment instead of snapping straight.
function helpers.updateDrift(c, input, vx, dt)
  if c.assist.drift == 0 then return end
  local rate = 1
  local target = 0
  if (input.handbrake or c.kick > K.KICK_DRIFT) and vx > K.DRIFT_MIN_SPEED then
    target, rate = 1, K.DRIFT_ENTRY
  elseif abs(c.beta) < 0.15 or input.throttle < 0.5 then
    rate = 2.5
  end
  local delta = max(-rate * dt, min(rate * dt, target - c.drift))
  -- A held drift keeps its loose tail until the hold lets go.
  c.drift = max(c.drift + delta, min(c.drift, c.hold))
end

-- Steering against the slide.
function helpers.countersteering(c)
  return c.beta * c.steerInput > 0 and abs(c.steerInput) > K.HOLD_STEER
end

-- Whether the driver is still holding a let-go drift: on the gas, not steering
-- into the corner. Boost is the way out of a slide, so lighting it lets go.
function helpers.holdingDrift(c, input, vx)
  if c.boostState == "active" then return false end
  if input.throttle < K.HOLD_THROTTLE or vx < K.DRIFT_MIN_SPEED or abs(c.beta) < K.HOLD_END_BETA then
    return false
  end
  local steer = c.steerInput
  if c.holdTime < c.assist.holdGrace or K.HOLD_INTO == 1 then return true end
  local into = c.beta * steer < 0 and abs(steer) > K.HOLD_STEER
  if K.HOLD_INTO == 2 then return into end
  return not into
end

function helpers.updateHold(c, input, vx, dt)
  local strength = c.assist.hold
  if strength == 0 then return end
  if input.handbrake or c.kick > K.KICK_DRIFT or c.hold == 0 then c.holdTime = 0 end
  if input.handbrake then
    -- How far this entry has thrown the car, from the press on.
    if c.handbrakeHold < 1 then c.entryPeak = 0 end
    c.entryPeak = max(c.entryPeak or 0, abs(c.beta))
    c.hold = 0
    c.holdArmed = vx > K.DRIFT_MIN_SPEED and abs(c.beta) > K.HOLD_ARM_BETA
    return
  end
  -- A kick is over before the tail has swung far, so it arms the hold whatever
  -- the angle; a slide that never comes is let go below K.HOLD_END_BETA.
  if c.kick > K.KICK_DRIFT then
    c.hold, c.entryPeak = 0, nil
    c.holdArmed = vx > K.DRIFT_MIN_SPEED
    return
  end
  if c.holdArmed then c.hold, c.holdArmed = 1, false end
  if c.hold == 0 then return end
  c.holdTime = c.holdTime + dt
  -- The swing an entry starts carries on a moment past the release, so the
  -- grade goes by the deepest angle until then.
  c.holdGrade = 1
  if K.HOLD_GRADE > 0 and c.entryPeak then
    if c.holdTime < K.HOLD_GRADE_TIME then c.entryPeak = max(c.entryPeak, abs(c.beta)) end
    local want = (c.driftBeta or K.DRIFT_HOLD_BETA) * K.HOLD_GRADE
    c.holdGrade = max(K.HOLD_GRADE_MIN, min(1, (c.entryPeak - K.HOLD_ARM_BETA) / max(0.01, want - K.HOLD_ARM_BETA)))
  end
  local rate = helpers.countersteering(c) and K.HOLD_CATCH * (c.assist.catchRate or 1) or K.HOLD_END
  if helpers.holdingDrift(c, input, vx) then
    rate = 1 / ((c.spec.driftHold or 2) * strength * (c.holdGrade or 1))
    if c.beta * c.steerInput < 0 and abs(c.steerInput) > K.HOLD_STEER then rate = rate / K.HOLD_INTO_TIME end
  end
  c.hold = max(0, c.hold - rate * dt)
end

-- 0..1 how much a let-go drift is still being held. Stability control lets it
-- run as wide as a handbrake drift; the tier's `hold` sets how hard the spring
-- holds it there.
function helpers.holdShare(c)
  if c.hold == 0 or c.assist.hold == 0 then return 0 end
  return min(1, c.hold * K.HOLD_FADE)
end

-- The slip angle a let-go drift is sprung towards, on the side it's sliding,
-- and whether the driver is still holding it.
-- How wide this car's held drift runs: its own `driftAngle`, and a little
-- wider for more power against its weight.
function helpers.driftBeta(c)
  if not c.driftBeta then
    local spec = c.spec
    local ratio = engine.peakPower(spec) / spec.mass / K.DRIFT_POWER_REF
    local power = max(-1, min(1, math.log(ratio) / math.log(2)))
    c.driftBeta = K.DRIFT_HOLD_BETA * (spec.driftAngle or 1) * (1 + K.DRIFT_POWER_SPREAD * power)
  end
  return c.driftBeta
end

function helpers.holdAngle(c, input)
  if not helpers.holdingDrift(c, input, 1e9) then return 0, false end
  -- The gas sets the angle; countersteer trims it.
  local side = c.beta > 0 and 1 or -1
  local steer = abs(c.steerInput)
  local ease = K.HOLD_EASE > 0 and min(1, c.hold * K.HOLD_EASE) or 1
  return side * helpers.driftBeta(c) * (0.5 + 0.5 * input.throttle) * (1 - 0.5 * steer) * ease, true
end

-- How much of the turn help is left (K.TURN_IN_TIME): all of it while the
-- steering winds on, easing to the tier's `turnHold` once it's been still.
function helpers.updateTurnIn(c, input, dt)
  local hold = c.assist.turnHold
  if hold >= 1 or c.plainArcade or input.autoGas then
    c.turnIn = 1
    return
  end
  local steer = c.steerInput or 0
  local was = c.turnInSteer or 0
  c.turnInSteer = steer
  -- A kick is a drift entry, thrown on purpose: it gets the help as well. So
  -- does a lift, the driver asking the car to turn: all of it with the gas under
  -- TURN_IN_LIFT, and a share of it up to TURN_IN_GAS.
  local lift = abs(steer) > 0.3
    and max(0, min(1, (K.TURN_IN_GAS - (input.throttle or 0)) / (K.TURN_IN_GAS - K.TURN_IN_LIFT))) or 0
  if abs(steer) - abs(was) > K.TURN_IN_RATE * dt or (steer * was < 0 and abs(steer) > 0.05) or c.kick > 0
      or lift == 1 then
    c.turnInWait = K.TURN_IN_TIME
    c.turnInShare = 1
  else
    c.turnInWait = max(0, (c.turnInWait or 0) - dt)
    if c.turnInWait == 0 then c.turnInShare = max(lift, (c.turnInShare or 0) - dt / K.TURN_IN_FADE) end
  end
  local u = c.turnInShare or 0
  c.turnIn = hold + (1 - hold) * u * u * (3 - 2 * u)
end

-- Kicks ------------------------------------------------------------------

function K.kick(c, amount)
  c.kick = max(c.kick, amount)
end

-- Watches the driver's hands for a feint, a lift or a clutch kick.
function K.updateEntries(c, input, speed, dt)
  c.kick = max(0, c.kick - dt / K.KICK_TIME)
  local assist, spec = c.assist, c.spec
  if assist.brakeKick > 0 and not input.ai then
    if input.brake > K.TAP_ON then
      c.tapTime = (c.tapTime or 0) + dt
    elseif input.brake < K.TAP_OFF and c.tapTime then
      if c.tapTime < K.TAP_TIME and speed > K.ENTRY_SPEED and not c.reverse and not input.handbrake
        and abs(c.steerInput) > K.TAP_STEER and abs(c.beta) < K.HOLD_ARM_BETA and c.hold == 0
        and c.drift < K.KICK_DRIFT then
        K.kick(c, K.KICK_TAP * assist.brakeKick)
      end
      c.tapTime = nil
    end
  end
  if input.ai or input.autoGas or (assist.drift == 0 and assist.hold == 0) then return end
  local clock = c.clock + dt
  c.clock = clock
  local steer = c.steerInput
  -- Not already sliding: lifting out of a drift isn't a lift into one.
  local able = speed > K.ENTRY_SPEED and not c.reverse and not input.handbrake and input.brake < 0.3
    and abs(c.beta) < K.HOLD_ARM_BETA and c.hold == 0 and c.drift < K.KICK_DRIFT

  -- A feint: out of steady steering, a short spell past FEINT_IN one way, then
  -- quickly past it the other.
  local side = steer > K.FEINT_IN and 1 or steer < -K.FEINT_IN and -1 or 0
  if side ~= c.side then
    if c.side ~= 0 then c.lastSide, c.lastIn, c.lastOut, c.lastCalm = c.side, c.sideIn, clock, c.sideCalm end
    if side ~= 0 then
      if able and c.lastSide == -side and clock - c.lastOut < K.FEINT_GAP
        and c.lastOut - c.lastIn < K.FEINT_HOLD and c.lastCalm >= K.FEINT_CALM then
        K.kick(c, K.KICK_FEINT)
      end
      c.sideIn = clock
      c.sideCalm = c.side == 0 and clock - c.zeroSince or 0
    else
      c.zeroSince = clock
    end
    c.side = side
  end

  -- A lift: from full gas to none at once, cornering near the limit.
  local throttle = input.throttle
  if throttle >= K.LIFT_FROM then
    c.fullAt = clock
  elseif throttle <= K.LIFT_TO and c.fullAt then
    local limit = spec.grip * c.gripNow * G
    if able and clock - c.fullAt < K.LIFT_TIME and abs(steer) > 0.4 and abs(c.ay) > K.LIFT_LOAD * limit then
      K.kick(c, K.KICK_LIFT)
    end
    c.fullAt = nil
  end

  -- A clutch kick: shift down on the gas, steering into a corner.
  if input.shiftDown and throttle >= 0.8 and able and abs(steer) > 0.3 then
    local rear = spec.drive == "RWD" and 1 or spec.drive == "AWD" and 1 - spec.awdFront or 0
    if rear > 0 then
      K.kick(c, K.KICK_CLUTCH * rear)
    end
  end
end

-- Arcade cars rotate on to the line sooner than their tyres alone would: a
-- yaw moment towards what the steering asks for (`turn`), never asking for
-- more than the front tyres can carry (`push`). Stability control isn't held
-- to that: it never stops a car turning.
function helpers.turnHelp(c, r, yawRef, speed, loose)
  local spec, assist, wheels = c.spec, c.assist, c.wheels
  local helpRef = yawRef
  if assist.push > 0 then
    -- The front axle carries b/L of the sideways force a yaw rate needs.
    local front = (wheels[1].maxForce or 0) + (wheels[2].maxForce or 0)
    for i = 1, 2 do
      local w = wheels[i]
      if w.hookX then front = front + K.GUTTER_HOLD * math.sqrt(w.hookX ^ 2 + w.hookY ^ 2) * spec.mass / 4 * G end
    end
    local frontYaw = front * K.PUSH_SLACK * spec.wheelbase / (spec.mass * c.b * speed)
    if frontYaw < abs(helpRef) then
      helpRef = helpRef + ((helpRef > 0 and frontYaw or -frontYaw) - helpRef) * assist.push
    end
  end
  local helpErr = r - helpRef
  if assist.turn > 0 and helpRef * helpErr < 0 then
    local help = spec.inertia * abs(helpErr) * assist.turn * c.turnIn
    help = min(help, spec.mass * G * spec.wheelbase * 0.5) * (1 - loose)
    return helpRef > 0 and help or -help
  end
  return 0
end

-- The drift's springs, on top of stability control: a let-go drift bleeds its
-- rotation off gradually, a held one is sprung towards its angle, and a let-go
-- one held on the gas towards the hold's.
function helpers.driftSprings(c, input, escMoment, yawErr, beta, betaRate, drift, held, entering)
  local spec = c.spec
  -- Letting go of a drift bleeds its rotation off gradually, which stops the
  -- tail swinging straight past the middle and out the other way.
  if drift > 0 and not entering then
    local rate = max(-3, min(3, betaRate))
    local settle = spec.inertia * (yawErr * K.DRIFT_SETTLE - rate * K.DRIFT_LET_GO) * drift
    local limit = spec.mass * G * spec.wheelbase * 0.4
    escMoment = escMoment - max(-limit, min(limit, settle))
  end

  -- Held and steered into the slide, the car stays in it. Steering against the
  -- slide is the driver catching it, so that is left to the tyres.
  local steerInput = c.steerInput or 0
  if drift > 0 and entering and beta * steerInput <= 0 then
    local wanted = -steerInput * helpers.driftBeta(c)
    local rate = max(-3, min(3, betaRate))
    local hold = spec.inertia * (K.DRIFT_HOLD_DAMP * rate - K.DRIFT_HOLD_PULL * (wanted - beta))
    local limit = spec.mass * G * spec.wheelbase * 0.5
    escMoment = max(-limit, min(limit, hold)) * drift
  elseif held > 0 and not entering then
    -- Let go, the gas keeps it sprung towards the hold's angle, or towards
    -- straight once the driver stops holding it, handing back to the other
    -- corrections as the hold runs out.
    local wanted, holding = helpers.holdAngle(c, input)
    local rate = max(-3, min(3, betaRate))
    local damp = K.DRIFT_HOLD_DAMP
    if not holding and helpers.countersteering(c) then damp = damp * K.HOLD_CATCH_DAMP end
    local hold = spec.inertia * (damp * rate - K.DRIFT_HOLD_PULL * (wanted - beta))
    local limit = spec.mass * G * spec.wheelbase * 0.5
    escMoment = escMoment * (1 - held) + max(-limit, min(limit, hold)) * held
  end
  return escMoment
end

return helpers
