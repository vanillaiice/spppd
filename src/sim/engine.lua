-- The engine: torque over the revs, turbo pressure, the revs themselves, the
-- clutch off the line, the limiter and engine braking. Everything it does comes
-- from the car's spec, and the physics and the sound read the same state, so
-- what's heard is what pulls.
--
-- It keeps its state on the car model `c` from src/sim/dynamics.lua:
--   c.rpm      engine speed
--   c.spool    0..1 how far a turbo is on boost (1 with none)
--   c.clutch   0..1 how far the clutch is slipping off the line
--   c.revCut   the rev limiter is cutting the sparks
--   c.limiting the engine is up against the limiter (for the sound)
local engine = {}

local abs, max, min, exp = math.abs, math.max, math.min, math.exp
local RPM_PER_RADS = 60 / (2 * math.pi)
engine.RPM_PER_RADS = RPM_PER_RADS

local REV_RISE, REV_FALL = 3, 1.5  -- how quickly a free engine gains and sheds rpm (per s)
-- Share of redline where the limiter cuts in and lets go, and the share above
-- which it's in charge. Far above the launch window, so that stays easy to hold.
local LIMITER_TOP, LIMITER_LOW, LIMITER_ZONE = 0.97, 0.92, 0.9
local LIMITER_RISE = 25            -- the revs snap back up off a cut (per s)
local COUPLED_RATE = 14            -- how quickly the revs follow the wheels in gear (per s)
local LAUNCH_RPM = 0.48            -- share of redline the clutch holds at full throttle
local DUMP_RPM = 0.75              -- out of a burnout the clutch slips at this share
local CUT_RPM = 1.02               -- no torque past this share of redline
local SPOOL_DROP = 4               -- how fast a turbo comes off boost on a lift (per s)
-- A turbo engine's boost builds over its `spool` seconds; off boost it makes this share.
local SPOOL_LOW = 0.65

-- Engine torque shape over rpm / redline.
local PISTON = {
  { 0.00, 0.55 }, { 0.20, 0.72 }, { 0.40, 0.92 }, { 0.60, 1.00 },
  { 0.80, 0.97 }, { 0.95, 0.86 }, { 1.05, 0.62 },
}

-- A turbo engine: the same top end, so the same peak power, with a fatter
-- middle once it's on boost.
local TURBO = {
  { 0.00, 0.5 }, { 0.20, 0.66 }, { 0.30, 0.86 }, { 0.40, 0.98 }, { 0.60, 1.00 },
  { 0.80, 0.97 }, { 0.95, 0.86 }, { 1.05, 0.62 },
}

-- A motor pulls flat out from a standstill, then holds constant power.
local MOTOR = {
  { 0.00, 1.00 }, { 0.30, 1.00 }, { 0.40, 0.75 }, { 0.50, 0.60 }, { 0.60, 0.50 },
  { 0.70, 0.43 }, { 0.80, 0.375 }, { 0.90, 0.333 }, { 1.05, 0.286 },
}

engine.CURVES = { piston = PISTON, turbo = TURBO, motor = MOTOR }

-- Share of peak torque at this share of redline.
function engine.shape(spec, ratio)
  local curve = spec.torqueCurve or engine.CURVES[spec.curve] or PISTON
  if ratio <= curve[1][1] then return curve[1][2] end
  for i = 1, #curve - 1 do
    local a, b = curve[i], curve[i + 1]
    if ratio <= b[1] then
      return a[2] + (b[2] - a[2]) * (ratio - a[1]) / (b[1] - a[1])
    end
  end
  return curve[#curve][2]
end

-- Peak power in W, on full boost.
function engine.peakPower(spec)
  local best = 0
  for ratio = 0.3, 1.0, 0.02 do
    local rpm = ratio * spec.redline
    best = max(best, spec.peakTorque * engine.shape(spec, ratio) * rpm / RPM_PER_RADS)
  end
  return best
end

-- Runs the engine for one step and returns its torque (Nm) for this pedal.
-- coupled is the rpm the wheels turn it at through the gears; rev is the
-- throttle on a free-spinning engine (at the lights, or in a burnout), else nil.
function engine.run(c, pedal, coupled, dt, rev)
  local spec = c.spec
  -- Clutch slips off the line so the engine stays in its power band.
  -- A motor has no clutch and needs no revs: it is geared straight to the wheels.
  local launch = spec.idleRpm + (spec.motor and 0 or pedal * (spec.redline * LAUNCH_RPM - spec.idleRpm))
  -- Out of a burnout the clutch drops on revs, and they only come down as it bites.
  if c.burnLaunch > 0 and not spec.motor then launch = max(launch, spec.redline * DUMP_RPM * pedal) end
  local target = max(coupled, launch)
  local rate = COUPLED_RATE
  if rev then
    -- A motor has no sparks to cut: it just holds its top speed.
    if c.rpm > spec.redline * LIMITER_TOP and not spec.motor then c.revCut = true
    elseif c.rpm < spec.redline * LIMITER_LOW then c.revCut = false end
    target = spec.idleRpm
    if not c.revCut then target = target + rev * (spec.redline - spec.idleRpm) end
    -- Slow enough that the revs can be held in the launch window by ear.
    rate = target > c.rpm and REV_RISE or REV_FALL
    if target > c.rpm and c.rpm > spec.redline * LIMITER_ZONE and not spec.motor then rate = LIMITER_RISE end
  end
  local follow = 1 - exp(-dt * rate)
  c.rpm = c.rpm + (target - c.rpm) * follow
  c.clutch = coupled < launch and 1 - coupled / launch or 0
  -- For the sound. In gear there's no cut to bounce off: the revs just stop climbing.
  local held = max(pedal, rev or 0) > 0.5
  c.limiting = held and not spec.motor and c.rpm > spec.redline * (rev and LIMITER_ZONE or 0.98)

  -- A turbo comes on boost over its spool time on the gas, and drops off it
  -- quickly on a lift.
  local spool = 1
  if (spec.spool or 0) > 0 then
    local want = max(pedal, rev or 0)
    local step = want > c.spool and 1 / spec.spool or SPOOL_DROP
    c.spool = c.spool + max(-step * dt, min(step * dt, want - c.spool))
    spool = SPOOL_LOW + (1 - SPOOL_LOW) * c.spool
  end

  local rpm = max(spec.motor and coupled or c.rpm, spec.idleRpm)
  local torque = spec.peakTorque * engine.shape(spec, rpm / spec.redline) * pedal * spool
  if rpm > spec.redline * CUT_RPM then torque = 0 end
  return torque
end

-- The force (N, against the way the car goes) the engine holds it back with
-- off the throttle.
function engine.braking(c, speed)
  local spec = c.spec
  return spec.engineBrake * min(1, abs(speed) / 8) * (c.rpm / spec.redline)
end

return engine
