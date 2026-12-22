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

-- The constants share one table, so the physics bench (`make physics`) can tune
-- them live through engine.K. Most are read when a car's spec is built.
local K = {}
engine.K = K

K.REV_RISE, K.REV_FALL = 3, 1.5  -- how quickly a free engine gains and sheds rpm (per s)
-- Share of redline where the limiter cuts in and lets go, and the share above
-- which it's in charge. Far above the launch window, so that stays easy to hold.
K.LIMITER_TOP, K.LIMITER_LOW, K.LIMITER_ZONE = 0.97, 0.92, 0.9
K.LIMITER_RISE = 25            -- the revs snap back up off a cut (per s)
K.COUPLED_RATE = 14            -- how quickly the revs follow the wheels in gear (per s)
K.LAUNCH_RPM = 0.48            -- share of redline the clutch holds at full throttle
K.DUMP_RPM = 0.75              -- out of a burnout the clutch slips at this share
K.CUT_RPM = 1.02               -- no torque past this share of redline
K.SPOOL_DROP = 4               -- how fast a turbo comes off boost on a lift (per s)
-- A turbo engine's boost builds over its `spool` seconds; off boost it makes this share.
K.SPOOL_LOW = 0.65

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

-- A supercharger is driven by the crank, so its boost is there from the bottom:
-- a flat, fat low end, with the same top end as the engine without it.
local SUPERCHARGED = {
  { 0.00, 0.62 }, { 0.20, 0.82 }, { 0.40, 0.96 }, { 0.60, 1.00 },
  { 0.80, 0.97 }, { 0.95, 0.86 }, { 1.05, 0.62 },
}

-- A supercharger low down and a turbo once it's spinning: flat nearly all the way.
local TWINCHARGED = {
  { 0.00, 0.62 }, { 0.20, 0.84 }, { 0.30, 0.94 }, { 0.40, 0.99 }, { 0.60, 1.00 },
  { 0.80, 0.97 }, { 0.95, 0.86 }, { 1.05, 0.62 },
}

-- Two cams: a mild one that's soft up top, then past CAM_SWITCH of the redline a
-- wild one that pulls hard to the limiter. The step is the kick in the back.
engine.CAM_SWITCH = 0.69
local CAM = {
  { 0.00, 0.52 }, { 0.20, 0.66 }, { 0.40, 0.80 }, { 0.60, 0.84 }, { 0.67, 0.83 },
  { 0.71, 0.99 }, { 0.80, 1.00 }, { 0.90, 0.97 }, { 1.00, 0.86 }, { 1.05, 0.66 },
}

engine.CURVES = { piston = PISTON, turbo = TURBO, motor = MOTOR, supercharged = SUPERCHARGED, twincharged = TWINCHARGED,
  cam = CAM }

engine.TYPES = { "inline", "v", "flat", "rotary", "electric" }
engine.ASPIRATIONS = { "na", "turbo", "supercharged", "twincharged" }
engine.CRANKS = { "cross", "flat" }
engine.HEADERS = { "equal", "unequal" }
engine.NOTES = { "muffled", "plain", "howl" }
engine.CAMS = { "fixed", "switch" }
engine.FLYWHEELS = { "light", "stock", "heavy" }
engine.BLOWOFFS = { "valve", "flutter", "none" }

-- What a turbo's size does: a bigger one makes its boost later in the revs and
-- takes longer to spool. At this size the curve is TURBO as written.
K.TURBO_LAG_MIN, K.TURBO_LAG_SPAN = 0.1, 0.25  -- s, smallest turbo and what the biggest adds
K.KNEE_MIN, K.KNEE_SPAN = 0.8, 0.4             -- the low end's rpm, scaled, smallest to biggest
K.KNEE_TO = 0.4                              -- the turbo curve's points up to here move with it
-- Engine braking: friction and pumping, so it grows with the engine's size: this
-- many Nm at the crank from a 2-litre engine at its redline. A rotary's litres
-- count double, as its rotors fire every turn, and a race engine's light
-- internals spin far more freely. An electric motor's regeneration holds the car
-- back like a 2-litre engine.
K.ENGINE_BRAKE, K.BRAKE_LITRES, K.BRAKE_POWER, K.RACE_BRAKE = 48, 2, 0.3, 0.5
K.BRAKE_PEDAL = 0.1                          -- throttle by which the engine has stopped holding back
-- How quickly an engine revs free, against a stock flywheel's: a light one snaps
-- up and drops, a heavy one swells and sags.
K.FLYWHEEL = { light = 1.5, stock = 1, heavy = 0.65 }
-- Anti-lag keeps the turbo lit off the throttle: it holds this share of its spool.
K.ANTILAG_HOLD = 0.85
-- Tick-over, as a share of the redline, within these; a race engine idles high.
K.IDLE_SHARE, K.IDLE_LOW, K.IDLE_HIGH, K.RACE_IDLE = 0.13, 700, 1100, 0.2

-- The torque curve of an engine with this aspiration and turbo size.
function engine.curveFor(aspiration, turboSize)
  if aspiration ~= "turbo" then return engine.CURVES[aspiration] end
  local knee = K.KNEE_MIN + K.KNEE_SPAN * turboSize
  local out = {}
  for i, p in ipairs(TURBO) do
    out[i] = { p[1] <= K.KNEE_TO and p[1] * knee or p[1], p[2] }
  end
  return out
end

-- Works out everything the engine table leaves to the engine itself: the torque
-- curve, the turbo's lag, tick-over, engine braking, and what the sound reads.
-- An electric car with speakers drives as the engine they play: a plain four's
-- curve, tick-over, clutch and limiter, with no cylinders or pipes of its own.
function engine.build(spec)
  local electric = spec.engineType == "electric"
  local motor = electric and not spec.speaker
  local turbo = spec.aspiration == "turbo" or spec.aspiration == "twincharged"
  spec.motor = motor
  spec.curve = motor and "motor" or spec.cam == "switch" and "cam" or spec.aspiration == "na" and "piston"
    or spec.aspiration
  spec.torqueCurve = motor and MOTOR or spec.curve == "cam" and CAM
    or engine.curveFor(spec.curve == "piston" and "piston" or spec.aspiration, spec.turboSize)
  spec.revRate = K.FLYWHEEL[spec.flywheel or "stock"]
  spec.spool = turbo and K.TURBO_LAG_MIN + K.TURBO_LAG_SPAN * spec.turboSize or 0
  spec.turboKnee = turbo and K.KNEE_MIN + K.KNEE_SPAN * spec.turboSize or nil
  if not turbo then spec.turbos, spec.sequential, spec.antilag = 0, false, false end
  -- What's heard when the throttle shuts on boost: a race engine's wastegate just
  -- opens, and a sequential pair's compressor chops the air.
  spec.blowoff = turbo and (spec.blowoff or spec.race and "none" or spec.sequential and "flutter" or "valve") or "none"
  if electric then spec.cylinders = 0 end
  spec.rotary = spec.engineType == "rotary"
  spec.supercharged = spec.aspiration == "supercharged" or spec.aspiration == "twincharged"
  spec.raceExhaust = spec.race
  if motor then
    spec.idleRpm = 0
  elseif spec.race then
    spec.idleRpm = spec.redline * K.RACE_IDLE
  else
    spec.idleRpm = max(K.IDLE_LOW, min(K.IDLE_HIGH, spec.redline * K.IDLE_SHARE))
  end
  local litres = electric and K.BRAKE_LITRES or spec.displacement * (spec.rotary and 2 or 1)
  spec.engineBrake = K.ENGINE_BRAKE * (litres / K.BRAKE_LITRES) ^ K.BRAKE_POWER * (spec.race and K.RACE_BRAKE or 1)
  return spec
end

-- Share of peak torque at this share of redline.
function engine.shape(spec, ratio)
  local curve = spec.torqueCurve or PISTON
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

-- A turbo's spool (c.spool, 0..1) for one step towards want, the throttle.
function engine.spoolStep(c, want, dt)
  local step = want > c.spool and 1 / c.spec.spool or K.SPOOL_DROP
  c.spool = c.spool + max(-step * dt, min(step * dt, want - c.spool))
end

-- Runs the engine for one step and returns its torque (Nm) for this pedal.
-- coupled is the rpm the wheels turn it at through the gears; rev is the
-- throttle on a free-spinning engine (at the lights, or in a burnout), else nil.
function engine.run(c, pedal, coupled, dt, rev)
  local spec = c.spec
  -- Clutch slips off the line so the engine stays in its power band.
  -- A motor has no clutch and needs no revs: it is geared straight to the wheels.
  local launch = spec.idleRpm + (spec.motor and 0 or pedal * (spec.redline * K.LAUNCH_RPM - spec.idleRpm))
  -- Out of a burnout the clutch drops on revs, and they only come down as it bites.
  if c.burnLaunch > 0 and not spec.motor then launch = max(launch, spec.redline * K.DUMP_RPM * pedal) end
  local target = max(coupled, launch)
  local rate = K.COUPLED_RATE
  if rev then
    -- A motor has no sparks to cut: it just holds its top speed.
    if c.rpm > spec.redline * K.LIMITER_TOP and not spec.motor then c.revCut = true
    elseif c.rpm < spec.redline * K.LIMITER_LOW then c.revCut = false end
    target = spec.idleRpm
    if not c.revCut then target = target + rev * (spec.redline - spec.idleRpm) end
    -- Slow enough that the revs can be held in the launch window by ear.
    rate = (target > c.rpm and K.REV_RISE or K.REV_FALL) * (spec.revRate or 1)
    if target > c.rpm and c.rpm > spec.redline * K.LIMITER_ZONE and not spec.motor then rate = K.LIMITER_RISE end
  end
  local follow = 1 - exp(-dt * rate)
  c.rpm = c.rpm + (target - c.rpm) * follow
  c.clutch = coupled < launch and 1 - coupled / launch or 0
  -- For the sound. In gear there's no cut to bounce off: the revs just stop climbing.
  local held = max(pedal, rev or 0) > 0.5
  c.limiting = held and not spec.motor and c.rpm > spec.redline * (rev and K.LIMITER_ZONE or 0.98)

  -- A turbo comes on boost over its spool time on the gas, and drops off it
  -- quickly on a lift, or while a gear goes in with the throttle shut.
  local spool = 1
  if (spec.spool or 0) > 0 then
    local want = c.shiftTimer > 0 and 0 or max(pedal, rev or 0)
    if spec.antilag then want = max(want, K.ANTILAG_HOLD) end
    engine.spoolStep(c, want, dt)
    spool = K.SPOOL_LOW + (1 - K.SPOOL_LOW) * c.spool
  end

  local rpm = max(spec.motor and coupled or c.rpm, spec.idleRpm)
  local torque = spec.peakTorque * engine.shape(spec, rpm / spec.redline) * pedal * spool
  if rpm > spec.redline * K.CUT_RPM then torque = 0 end
  return torque
end

-- 0..1 the boost pressure a turbo is making: what it pulls with, and what's
-- heard whistling. It builds with the throttle over the turbo's lag, and with
-- the revs up to where the torque curve has its boost; 0 with no turbo.
K.PRESSURE_REVS = 1.4  -- full pressure from 1/1.4 of redline, for a mid-size turbo
function engine.pressure(c)
  local spec = c.spec
  if not spec.turboKnee then return 0 end
  return c.spool * min(1, c.rpm / spec.redline * K.PRESSURE_REVS / spec.turboKnee)
end

-- The torque (Nm at the crank) the engine holds the car back with off the
-- throttle: its friction and the vacuum it pulls. It goes through the gears like
-- any other, so a low gear holds the car back hardest. It's handed over to the
-- engine's pull as the pedal goes down (K.BRAKE_PEDAL), not switched off at once.
function engine.braking(c, speed, pedal)
  local spec = c.spec
  local closed = max(0, 1 - pedal / K.BRAKE_PEDAL)
  return spec.engineBrake * min(1, abs(speed) / 8) * (c.rpm / spec.redline) * closed
end

return engine
