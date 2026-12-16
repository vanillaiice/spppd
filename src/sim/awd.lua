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

-- +yaw is right. Driving the left rear harder adds positive moment via -y*Fx.
function awd.vector(c, vx, yaw, dt)
  local s, w = c.spec, c.wheels
  local l, r = w[3], w[4]
  local amount = 0
  if c.inputTorque > 0 and vx > 4 and c.throttle > 0 and c.brake == 0 and c.shiftTimer == 0 and not c.reverse
      and c.handbrakeHold == 0 and c.burnout == 0 and c.burnLaunch == 0 and c.kick == 0
      and c.drift == 0 and c.hold == 0 and c.escActive == 0 and abs(c.beta) < 0.22 then
    local grip = (w[1].maxForce + w[2].maxForce + l.maxForce + r.maxForce) / s.mass
    local limit = grip / vx
    local wanted = min(limit, max(-limit, vx * math.tan(c.steer) / s.wheelbase))
    local error = wanted - yaw
    local fade = min(1, (vx - 4) / 6, (0.22 - abs(c.beta)) / 0.12)
    local cap = s.vectorTorque * s.vectorStrength
    local target = min(cap, max(0, abs(error) - 0.025) * cap * 5) * fade
    if error < 0 then target = -target end
    amount = approach(c.vectorTransfer, target, cap * 6 * dt)
    local to, from = l, r
    if amount < 0 then to, from = r, l end
    local room = to.spare * s.wheelRadius - to.driveTorque
    local available = max(0, min(room, from.driveTorque))
    if abs(to.slipRatio) > 0.08 or to.tc > 0 then available = 0 end
    amount = max(-available, min(available, amount))
  end
  l.driveTorque, r.driveTorque = l.driveTorque + amount, r.driveTorque - amount
  c.vectorTransfer = amount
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
