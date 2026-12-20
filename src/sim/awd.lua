-- Powered AWD hardware. All transfer requests below are at the shafts (Nm).
local awd = {}
local min, max, abs = math.min, math.max, math.abs

local function approach(x, target, step)
  return x + min(step, max(-step, target - x))
end

-- Compare axle demands with the longitudinal grip left after turning.
-- Slip is measured against each patch's own path, including yaw and steer.
function awd.centre(c, torque, dt)
  local s, w, nominal = c.spec, c.wheels, c.nominalFront
  -- Keep the actuator moving smoothly through zero-torque limiter cuts.
  local target = nominal
  local span = torque > 0 and s.centreTorque / torque or 1
  if torque > 0 and c.burnout == 0 and c.handbrakeHold == 0 and c.brake == 0 then
    local front = (w[1].spare + w[2].spare) * s.wheelRadius
    local rear = (w[3].spare + w[4].spare) * s.wheelRadius
    local slip = (w[3].slipRatio + w[4].slipRatio - w[1].slipRatio - w[2].slipRatio) / 2
    local excess = max(0, torque * (1 - nominal) - rear) - max(0, torque * nominal - front)
    local bias = excess / torque + max(-0.1, min(0.1, slip * 0.4))
    if abs(bias) > 0.015 then target = nominal + bias end
  elseif torque == 0 and c.throttle > 0 and c.shiftTimer == 0 and c.burnout == 0 then
    target = c.frontShare
  end
  local demand = c.frontShare + (target - c.frontShare) * min(1, 20 * dt)
  local share = approach(c.frontShare, demand, s.centreRate * dt)
  if abs(share - target) < 0.0001 then share = target end
  share = min(s.centreMax, nominal + span, max(s.centreMin, nominal - span, share))
  if torque < 0 then share = nominal end
  c.frontShare = share
  c.centreTransfer = (share - nominal) * max(0, torque)
  return torque > 0 and share or nominal
end

-- Rear torque vectoring. +yaw is right; driving the left rear harder adds
-- positive moment via -y*Fx. Constants in dynamics.K (VECTOR_*).
--
-- It works alongside stability control and through drifts. Its target is the
-- yaw the steering asks for, held to a little past what the tyres carry, so it
-- reads a car running wide at the limit as wanting more turn. What the outside
-- wheel has no grip left to take is held back from the inside wheel, as a
-- brake-based yaw control would: that costs a little drive, as it does there.
function awd.vector(c, vx, yaw, dt)
  local s, w, K = c.spec, c.wheels, awd.K
  local l, r = w[3], w[4]
  local amount, moved, held = 0, 0, 0
  l.vector, r.vector = 0, 0
  local loose = max(c.drift, c.hold > 0 and 1 or 0)
  if K.VECTOR_ON > 0 and c.inputTorque > 0 and vx > 4 and c.throttle > 0 and c.brake == 0 and c.shiftTimer == 0
      and not c.reverse and c.handbrakeHold == 0 and c.burnout == 0 and c.burnLaunch == 0 then
    local grip = (w[1].maxForce + w[2].maxForce + l.maxForce + r.maxForce) / s.mass
    local limit = grip / vx * K.VECTOR_REACH
    local wanted = min(limit, max(-limit, vx * math.tan(c.steer) / s.wheelbase))
    local share = min(1, (vx - 4) / 6)
    if loose > 0 then
      wanted = (yaw >= 0 and 1 or -1) * limit
      share = share * K.VECTOR_DRIFT * c.throttle * loose
    else
      share = share * max(0, min(1, (K.VECTOR_BETA_OUT - abs(c.beta)) / (K.VECTOR_BETA_OUT - K.VECTOR_BETA)))
    end
    local err = wanted - yaw
    local cap = s.vectorTorque * s.vectorStrength
    local target = min(cap, max(0, abs(err) - K.VECTOR_DEAD) * cap / (K.VECTOR_FULL - K.VECTOR_DEAD)) * share
    if err < 0 then target = -target end
    amount = approach(c.vectorTransfer, target, cap * 6 * dt)
    local to, from = l, r
    if amount < 0 then to, from = r, l end
    local want = abs(amount)
    -- Into the outside tyre's friction circle if need be: drive it takes is
    -- sideways grip it gives up, and a rear tyre giving up grip swings the
    -- nose in as well. A wheel already spinning up is left alone, and then
    -- nothing moves: the car is turning on the gas already.
    if abs(to.slipRatio) <= K.VECTOR_SLIP then
      moved = max(0, min(from.driveTorque, want))
      held = max(0, min(from.driveTorque - moved, (want - moved) * K.VECTOR_HOLD_BACK))
    end
    to.driveTorque = to.driveTorque + moved
    from.driveTorque = from.driveTorque - moved - held
    -- Traction control lets the outside wheel keep what it was sent.
    to.vector = moved
    c.outputTorque = c.outputTorque - held
    if amount < 0 then moved, held = -moved, -held end
  end
  -- What reached the wheels: the next step ramps on from it.
  c.vectorTransfer = moved + held
end

-- An active transfer to a faster shaft costs power. Pay for it from the
-- input by reducing all outputs proportionally, preserving the split.
function awd.budget(c, torque, shaft)
  local w = c.wheels
  local power = 0
  for i = 1, 4 do power = power + w[i].driveTorque * w[i].omega end
  local available = max(0, torque * shaft)
  if power > available then
    local scale = available / power
    for i = 1, 4 do w[i].driveTorque = w[i].driveTorque * scale end
    c.outputTorque = torque * scale
    c.vectorTransfer = c.vectorTransfer * scale
    c.centreTransfer = c.centreTransfer * scale
  end
end

return awd
