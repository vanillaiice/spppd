-- Contact velocities in m/s, shaft speeds in rad/s, forces in N, torques in Nm.
local awd = require("src.sim.awd")
local wheels = {}
local abs, min, max, sqrt = math.abs, math.min, math.max, math.sqrt

function wheels.reset(c)
  local s = c.spec
  c.frontShare = s.drive == "AWD" and s.awdFront or s.drive == "FWD" and 1 or 0
  c.nominalFront = c.frontShare
  c.vectorTransfer, c.centreTransfer = 0, 0
  c.inputTorque, c.outputTorque, c.slip = 0, 0, 0
  c.tcActive, c.absActive, c.escActive, c.escMoment = 0, 0, 0, 0
  c.burnout, c.burnTime, c.burnLaunch, c.engineBite = 0, 0, 0, 0
  c.shiftTimer, c.shiftCooldown, c.stoppedOnBrake, c.handbrakeHold = 0, 0, 0, 0
  c.launchTimer, c.steerInput = 0, 0
  c.kick, c.rollOff, c.beta, c.slideAngle = 0, 0, 0, 0
  for i = 1, 4 do
    local w = c.wheels[i]
    w.inertia, w.omega, w.rolling = s.wheelInertia, 0, false
    -- Smoothed spin is presentation only, positive for wheelspin in either direction.
    w.spin, w.slipRatio, w.slide, w.broken, w.breakTarget = 0, 0, 0, 0, 0
    w.driveTorque, w.brakeTorque, w.tcTorque, w.tc, w.abs, w.vector = 0, 0, 0, 0, 0, 0
    w.fx, w.fy, w.bump, w.onKerb, w.maxForce = 0, 0, 0, false, nil
  end
end

local function slip(surface, road)
  return (surface - road) / max(3, abs(road), abs(surface))
end

function wheels.contact(w, radius, limit, lateral)
  if not w.rolling then
    w.omega, w.rolling = w.vx / radius, true
  end
  w.slipRatio = slip(w.omega * radius, w.vx)
  w.maxForce, w.lateral = limit, lateral
  w.spare = sqrt(max(0, limit * limit - lateral * lateral))
end

function wheels.shaft(c)
  local w, f = c.wheels, c.nominalFront
  return ((w[1].omega + w[2].omega) * f + (w[3].omega + w[4].omega) * (1 - f)) * 0.5
end

function wheels.allocate(c, torque, vx, yaw, dt)
  local f, w = c.nominalFront, c.wheels
  c.inputTorque, c.outputTorque = torque, torque
  if c.spec.centreTorque > 0 then f = awd.centre(c, torque, dt) end
  w[1].driveTorque, w[2].driveTorque = torque * f / 2, torque * f / 2
  w[3].driveTorque, w[4].driveTorque = torque * (1 - f) / 2, torque * (1 - f) / 2
  local s = c.spec
  local i = s.drive == "FWD" and 1 or 3
  local l, r = w[i], w[i + 1]
  if s.diff == "lsd" and torque > 0 then
    -- One-way clutch. Never transfer beyond synchronism in a free step.
    local cap = l.driveTorque * s.lsdLock
    local delta = r.omega - l.omega
    local excess = delta - (r.vx - l.vx) / s.wheelRadius
    local transfer = 0
    if delta * excess > 0 then
      local amount = min(cap, abs(delta) * l.inertia / (2 * dt), abs(excess) * 90)
      transfer = delta > 0 and amount or -amount
    end
    l.driveTorque, r.driveTorque = l.driveTorque + transfer, r.driveTorque - transfer
  end
  if s.vectorStrength > 0 then awd.vector(c, vx, yaw, dt) end
  if torque > 0 and (c.centreTransfer ~= 0 or c.vectorTransfer ~= 0) then
    awd.budget(c, torque, wheels.shaft(c))
  end
end

-- Solve the rising branch implicitly. With z = |end slip speed| / peak,
-- F = limit * (2z - z²), so free slip speed = peak*z + dt*r²/I * F.
-- The smaller quadratic root stays on the rolling branch even at rest.
-- Past the peak, ease down to sliding grip over the excess free speed.
local function contactForce(delta, peak, limit, response)
  local impulse = response * limit
  local d = abs(delta)
  local excess = d - peak - impulse
  local force
  if excess > 0 then
    force = limit * (1 - 0.14 * excess * excess / (peak * peak + excess * excess))
  else
    local b = peak + 2 * impulse
    local z = 2 * d / (b + sqrt(max(0, peak * peak - 4 * impulse * excess)))
    force = limit * z * (2 - z)
  end
  return delta < 0 and -force or force
end

function wheels.prepare(c, w, braking, bite, dt, burnSpeed)
  local radius, assist = c.spec.wheelRadius, c.assist
  local limit, road = w.maxForce, w.vx
  local drive = w.driveTorque
  local ratio = w.slipRatio * (road < 0 and -1 or 1)
  local spinning = c.burnout > 0 and w.driven
  local guard = min(1, abs(road) / 3)
  -- Feed forward today's friction budget. Release pressure/drive on measured
  -- slip, then restore it more slowly as the wheel comes back into rolling.
  -- Tighter locking needs earlier intervention as cornering unloads a tyre.
  local target = 0.065
  if c.spec.diff == "lsd" then
    target = target - c.spec.lsdLock * 0.065 * min(1, abs(c.ay) / 8)
  end
  local tc = guard * min(1, max(0, (ratio - target) * 12))
  local lock = guard * min(1, max(0, (-ratio - 0.08) * 10))
  w.tc = max(tc, w.tc - 5 * dt)
  w.abs = max(lock, w.abs - 5 * dt)
  -- TC acts downstream of the diff, keeping the commanded shaft split intact.
  local trim = 0
  -- A rear-drive tail gets out a little on the gas before it's caught: part
  -- of the traction control stands back until the slide passes TC_SLIDE_FREE,
  -- all of it back by TC_SLIDE_FULL. How much stands back goes by the car's
  -- driftHold, as the stability control's catch does, and comes in with the
  -- cornering (K.TC_SLIDE_AY). Not on boost, whose bite does its own pulling.
  local tc = assist.tc
  if assist.tcSlide > 0 and c.spec.drive == "RWD" and not c.plainArcade and c.boostState ~= "active" then
    local K = awd.K
    local out = max(0, min(1, ((c.slideAngle or 0) - K.TC_SLIDE_FREE) / (K.TC_SLIDE_FULL - K.TC_SLIDE_FREE)))
    local share = min(1, assist.tcSlide * (c.spec.driftHold / K.ESC_SLIDE_HOLD) ^ K.ESC_SLIDE_SPREAD)
    -- In a corner only: a straight-line launch keeps all of it.
    share = share * min(1, abs(c.ay or 0) / (K.TC_SLIDE_AY * awd.G))
    tc = tc * (1 - share * (1 - out))
  end
  if tc > 0 and drive * (c.reverse and -1 or 1) > 0 and not spinning then
    -- Torque vectoring's share is asked for on purpose (src/sim/awd.lua).
    local cap = max(w.spare, limit * 0.2) * radius * (1 - 0.55 * w.tc) + (w.vector or 0)
    if abs(drive) > cap then
      c.tcActive = 1
      trim = ((drive < 0 and -cap or cap) - drive) * tc
    end
  end
  if assist.abs > 0 and braking > 0 and (w.front or c.handbrakeHold == 0) then
    local cap = sqrt(limit * limit - w.lateral * w.lateral * 0.75) * (1 - 0.6 * w.abs)
    if braking > cap then
      c.absActive = 1
      braking = braking + (cap - braking) * assist.abs
    end
  end
  -- On tiers without drift assistance the handbrake is a locking lever.
  if not w.front and c.handbrakeHold > 0 and assist.drift == 0 and c.spec.handbrakeForce > 0 then
    braking = max(braking, (2 * limit + max(0, drive / radius)) * c.handbrakeHold)
  end
  if bite > 0 and w.driven then
    braking = braking + bite * limit * 1.65 * (w.front and c.frontShare or 1 - c.frontShare)
  end

  -- The legacy even splitter has independently governed outputs. An open
  -- axle instead lets one unloaded wheel run up to the shaft limiter.
  if c.spec.diff == "even" and drive > 0 and ratio > 0.25 then
    braking = braking + drive / radius * min(1, (ratio - 0.25) * 8)
  end
  local response = dt * radius * radius / w.inertia
  local peak = max(3, abs(road)) * 0.09
  w.tcTorque = trim
  local free = w.omega * radius + (drive + trim) * response / radius
  local brake = braking * radius
  local lateral = w.lateral
  local capacity = limit / sqrt(1 + (lateral / limit)^2)
  -- Burnouts use the game's line lock and a slipping clutch. The clutch
  -- supplies the torque to hold a target tread speed even on low-power cars.
  if spinning then
    capacity = limit * 0.15
    drive = radius * (capacity + (road + c.burnout * burnSpeed - w.omega * radius) * 10 * w.inertia / (radius * radius))
    free, brake = w.omega * radius + drive * response / radius, 0
  end
  w.driveTorque, w.brakeDemand = drive, brake
  w.free, w.peak, w.capacity = free, peak, capacity
end

local function integrate(w, radius, response)
  local free, brake = w.free, w.brakeDemand
  local peak, capacity, limit, road = w.peak, w.capacity, w.maxForce, w.vx
  local fx, tread
  if brake > 0 then
    -- A locked contact slides along its velocity. Use only enough torque
    -- to hold it if possible, otherwise oppose the impending rotation.
    local speed = sqrt(road * road + w.vy * w.vy)
    local locked = contactForce(-road, peak, limit, 0)
    if speed > 0 then locked = locked * abs(road) / speed end
    local hold = (locked - free / response) * radius
    if abs(hold) <= brake then
      brake, tread, fx = hold, 0, locked
    else
      brake = hold < 0 and -brake or brake
      free = free + brake * response / radius
    end
  end
  if not tread then
    fx = contactForce(free - road, peak, capacity, response)
    tread = free - response * fx
    if brake ~= 0 and tread * brake > 0 then
      tread, fx = 0, free / response
    end
  end
  w.brakeTorque = brake
  w.fx, w.tread = fx, tread
end

-- On a spool both contact forces act on a single inertia. Starting with
-- independent predictions, solve for the constraint impulse using the
-- local slope of both tyres. Symmetric running needs no correction.
local function constrain(l, r, radius, response)
  if l.tread == r.tread then return end
  local free = (l.free + r.free + (l.brakeTorque + r.brakeTorque) * response / radius) * 0.5
  local speed = (l.tread + r.tread) * 0.5
  local span = (l.capacity + r.capacity) * response / 2
  local low, high = free - span, free + span
  for i = 1, 12 do
    local dl, dr = speed - l.vx, speed - r.vx
    local fl = contactForce(dl, l.peak, l.capacity, 0)
    local fr = contactForce(dr, r.peak, r.capacity, 0)
    local slope = max(0, 1 - abs(dl) / l.peak) * l.capacity / l.peak
                + max(0, 1 - abs(dr) / r.peak) * r.capacity / r.peak
    local error = speed - free + (fl + fr) * response / 2
    l.fx, r.fx = fl, fr
    if abs(error) < 1e-7 then break end
    if error > 0 then high = speed else low = speed end
    speed = speed - error / (1 + slope * response)
    if speed <= low or speed >= high then speed = (low + high) / 2 end
  end
  speed = free - (l.fx + r.fx) * response / 2
  local transfer = ((speed - l.free) / response + l.fx) * radius - l.brakeTorque
  l.driveTorque, r.driveTorque = l.driveTorque + transfer, r.driveTorque - transfer
  l.tread, r.tread = speed, speed
end

function wheels.integrate(c, dt)
  local w, s = c.wheels, c.spec
  local response = dt * s.wheelRadius^2 / s.wheelInertia
  for i = 1, 4 do integrate(w[i], s.wheelRadius, response) end
  if s.diff == "locked" then
    local i = s.drive == "FWD" and 1 or 3
    constrain(w[i], w[i + 1], s.wheelRadius, response)
  end
end

function wheels.forces(w, radius, dt)
  local tread, road, fx, brake = w.tread, w.vx, w.fx, w.brakeTorque
  local limit, lateral = w.maxForce, w.lateral
  w.omega = tread / radius
  w.slipRatio = slip(tread, road)
  local slide = max(0, abs(w.slipRatio) - 0.09)
  local spare = sqrt(max(0, limit * limit - fx * fx))
  local fy = min(spare, max(-spare, lateral)) / (1 + slide * 5 + 0.2 * abs(w.slipRatio))
  if tread == 0 and brake ~= 0 then
    local side = limit * w.vy / max(0.1, sqrt(road * road + w.vy * w.vy))
    local allowed = min(spare, abs(lateral))
    fy = min(allowed, max(-allowed, -side))
  end
  w.fx, w.fy = fx, fy
  local spin = (tread - road) * (road < 0 and -1 or 1)
  w.spin = w.spin + (spin - w.spin) * min(1, dt * 16)
  return fx, fy, slide * 3
end

return wheels
