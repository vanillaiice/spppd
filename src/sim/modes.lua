-- The driving modes: arcade, sport and sim, and full, which the AI drives in
-- sport and sim races. A mode is two things:
--
--   * the game's rules for it (`PROFILES`), the same for every car: how much
--     grip the tyres get, the turn help, the drift help, the off-road
--     forgiveness. These have no real-car equivalent and are what make arcade
--     arcade.
--   * the car's electronics for it (its ECU map, see src/sim/ecu.lua): traction
--     control, stability control, ABS, the throttle map. Each car brings its
--     own, so a hot hatch's arcade catches its tail sooner than a mid-engined
--     exotic's, and sim switches the nannies off on every car.
--
-- `modes.resolve(spec, mode)` puts the two together into the table the model
-- reads as `c.assist`. It falls through to the profile for everything the car
-- doesn't set, so the physics bench can tune a profile live.
local modes = {}

-- Slip-angle curve shape (Pacejka). C sets how much grip survives past the
-- peak: sin(C * pi/2) = 0.86 here, so a slide is recoverable but not free.
local TYRE_C = 1.35

-- The game's rules. `steer` is how strongly the wheels are held at the tyre's
-- peak slip angle, `caster` how far they self-align towards the direction of
-- travel. Both exist on real cars; turning them down makes a mode harder.
--
-- The rest is arcade tuning and has no real-car equivalent. Left out, each
-- value below leaves the physics alone:
--   grip      multiplies tyre friction
--   tyreC     slip curve shape; lower keeps more grip past the peak
--   transfer  how much of the weight transfer the tyres feel
--   keyRate   how fast keyboard steering winds on
--   turn      pulls yaw towards what the steering asks for (per second)
--   carry     share of cornering scrub given back as speed
--   drift     handbrake starts a held drift instead of locking the rear
--   hold      how firmly the gas keeps a handbrake slide going once it's let go
--   driftCarry how much a drift swings the car's travel towards its nose (K.DRIFT_CARRY)
--   offroad   how much of the grass and gravel penalty is forgiven
--   dig       share of the tug a wheel running off onto grass gives (K.DIG_TWIST);
--             none for the AI's FULL, whose lines it only pulls further off
--   brake     multiplies brake force
--   shift     multiplies gearshift time
--   tow       extra pull from a full slipstream under power (m/s^2)
--   slideDrop share of grip a rear tyre loses once it breaks away
--   push      how firmly the turn help is held to what the front tyres carry
--   brakeKick a quick tap of the brake while steering hard kicks the car into a drift
--   brakeCarry share of `carry` left on the brake: braking for a corner isn't cut short
--   vector    share of an axle's braking moved to the inside wheel in a corner,
--             so braking turns the nose in (off for the AI's FULL: it brakes in
--             corners and would swing about)
--   rollRear  share of the sideways weight transfer moved from the front axle to the
--             rear off the gas, so a lift or a brake swings the tail as a tail-happy
--             setup's would (off for SIM and the AI's FULL)
--   speedGrip grip added with speed, as downforce would (see K.SPEED_GRIP_FROM)
--   catchRate how fast a countersteered hold lets go, against the rest: stickier
--             tyres catch harder, so need a gentler hand
--   holdGrace   seconds to unwind steering after a drift entry
--   holdSupport rear grip restored in a fast, settled slide
--   awdSteer    share of progressive steering on powered AWD entries
--   rollReturn  fraction of the post-drift wait spent easing roll bias back in
--   turnHold  share of the turn help left mid-corner, once the steering has
--             stopped winding on (K.TURN_IN_TIME); 1 keeps it all the way round
--             (never for the AI or on AUTO GAS: they get all of it)
--   escChar   stability control lets a car slide as far as its driftHold says
--             before catching it (K.ESC_SLIDE_HOLD)
--   brakePull share of the braking force pulling one side harder, as uneven
--             brakes and road camber do, so a hard stop needs a little steering.
--             Without ABS the locked rears can't hold it and the car swaps ends.
--             (never for the AI)
--
-- And the electronics, which each car's ECU map sets for itself (the values
-- here are what a car gets when its map leaves one out):
--   tc        traction control: how much of the wheelspin it trims
--   tcSlide   share of traction control a rear-drive car goes without until the
--             tail is out a few degrees (K.TC_SLIDE_FREE), so it steps out on
--             the gas and is then caught
--   esc       stability control: how hard it catches a slide or a spin
--   escSlide  the slide (rad) stability control lets the tail out to before
--             it catches it (K.ESC_SLIDE when left out)
--   escUnder  share of stability control's push on an understeering car; 0
--             leaves understeer to the turn help (held to the front tyres) and
--             to the car's own hardware
--   abs       how much of a locking wheel's braking ABS lets off
--   downshift how hard a manual downshift off the gas drags the driven wheels;
--             real, but a car that blips the throttle for the driver has none
--   (escSlide, escUnder and tcSlide are the tier as it was for the AI)
local NEUTRAL = {
  turnHold = 1, escUnder = 1, escChar = 0, tcSlide = 0,
  holdGrace = 0, holdSupport = 0, awdSteer = 0, rollReturn = 0, brakePull = 0,
  grip = 1, tyreC = TYRE_C, transfer = 1, keyRate = 1, turn = 0, carry = 0, driftCarry = 0,
  drift = 0, hold = 0, offroad = 0, brake = 1, shift = 1, tow = 0,
  slideDrop = 0, push = 0, downshift = 0, brakeKick = 0, vector = 0, rollRear = 0, speedGrip = 0,
  dig = 1,
}

local function profile(values)
  for k, v in pairs(NEUTRAL) do
    if values[k] == nil then values[k] = v end
  end
  return values
end

modes.DEFAULT = "arcade"
-- The ones a player picks, in the order the menu shows them.
modes.LIST = { "arcade", "sport", "sim" }

local ARCADE = {
  tc = 0.9, abs = 1.0, esc = 0.7, steer = 1.0, caster = 0.85,
  grip = 1.4, tyreC = 1.15, transfer = 0.7, keyRate = 1.9, turn = 8, carry = 0.9,
  drift = 1, hold = 1, offroad = 0.45, brake = 1.25, shift = 0.5, tow = 0.9,
  slideDrop = 0.03, push = 0.4, brakeCarry = 0, brakeKick = 1, catchRate = 0.7, vector = 0.3, rollRear = 0.2,
  speedGrip = 0.8, holdGrace = 0.12, holdSupport = 0.2, awdSteer = 1, rollReturn = 2 / 3,
  brakePull = 0.12, driftCarry = 1,
  turnHold = 0.35, escUnder = 0, escChar = 1, tcSlide = 0.6,
}

-- Grip on the realistic modes: more than real tyres, less than ARCADE's.
local REAL_GRIP = 1.15

modes.PROFILES = {
  arcade = profile(ARCADE),
  -- The others get a share of ARCADE's tyres and corner help. FULL is what
  -- the AI drives in SPORT and SIM races, so all three share one grip; its
  -- firmer stability control keeps the AI's rear-engined cars on the road on
  -- that grip. SIM keeps only the grip and a little carry: no driver aids.
  full  = profile({ tc = 1.0, abs = 1.0, esc = 1.6, steer = 1.0, caster = 0.85, slideDrop = 0.04,
    grip = REAL_GRIP, turn = 3, push = 0.4, carry = 0.5, brakeCarry = 0, dig = 0 }),
  sport = profile({ tc = 0.8, abs = 1.0, esc = 0.55, steer = 0.9, caster = 0.75, offroad = 0.14, hold = 0.75,
    slideDrop = 0.05, downshift = 1,
    grip = REAL_GRIP, turn = 3, push = 0.4, carry = 0.5, brakeCarry = 0, brakeKick = 0.6, vector = 0.3, rollRear = 0.15, brakePull = 0.15,
    driftCarry = 0.6 }),
  sim   = profile({ tc = 0.0, abs = 0.0, esc = 0.0, steer = 0.0, caster = 0.35, slideDrop = 0.06, downshift = 1,
    grip = REAL_GRIP, carry = 0.3, brakeCarry = 0, brakePull = 0.1 }),
}

-- A mode's name, or the default for one this game doesn't know.
function modes.name(mode)
  return modes.PROFILES[mode] and mode or modes.DEFAULT
end

-- The car's electronics on a mode: only what differs from the profile.
local function ecuMap(spec, mode, p)
  local K = modes.K
  local out = {}
  local ratio = ((spec.driftHold or 2) / K.ESC_SLIDE_HOLD) ^ K.ESC_SLIDE_SPREAD
  out.escSlide = p.escChar > 0 and K.ESC_SLIDE * (1 + (ratio - 1) * p.escChar) or K.ESC_SLIDE
  if p.tcSlide > 0 then out.tcSlide = math.min(1, p.tcSlide * ratio) end
  return out
end

local cache = setmetatable({}, { __mode = "k" })

-- The table the model drives by: the mode's profile, with the car's ECU map
-- on top. One per car and mode, so cars on the same mode share it.
function modes.resolve(spec, mode)
  mode = modes.name(mode)
  local byMode = cache[spec]
  if not byMode then byMode = {}; cache[spec] = byMode end
  if byMode[mode] then return byMode[mode] end
  local p = modes.PROFILES[mode]
  local t = ecuMap(spec, mode, p)
  t.mode = mode
  setmetatable(t, { __index = p })
  byMode[mode] = t
  return t
end

-- Every value of a resolved mode in one plain table (for the race log).
function modes.flat(t)
  local out = {}
  local p = getmetatable(t) and getmetatable(t).__index or {}
  for k, v in pairs(p) do out[k] = v end
  for k, v in pairs(t) do out[k] = v end
  return out
end

-- Which mode a resolved table is.
function modes.of(t)
  return t and t.mode
end

-- Forget resolved modes (after a car file or the K constants change).
function modes.reset()
  cache = setmetatable({}, { __mode = "k" })
end

return modes
