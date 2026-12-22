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
--   brakePull share of the braking force pulling one side harder, as uneven
--             brakes and road camber do, so a hard stop needs a little steering.
--             Without ABS the locked rears can't hold it and the car swaps ends.
--             (never for the AI)
--
-- And the electronics, which each car's ECU map sets for itself (src/sim/ecu.lua,
-- `modes.ECU_FIELDS`). The values here are what the AI drives with, and what a
-- car gets when its map leaves one out.
local NEUTRAL = {
  turnHold = 1, escUnder = 1, tcSlide = 0, throttleMap = 1, steering = 1,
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
  grip = 1.4, tyreC = 1.15, transfer = 0.7, keyRate = 1.9, turn = 8, carry = 0.96,
  drift = 1, hold = 1, offroad = 0.45, brake = 1.25, shift = 0.5, tow = 0.9,
  slideDrop = 0.03, push = 0.4, brakeCarry = 0, brakeKick = 1, catchRate = 0.7, vector = 0.3, rollRear = 0.2,
  speedGrip = 0.8, holdGrace = 0.12, holdSupport = 0.2, awdSteer = 1, rollReturn = 2 / 3,
  brakePull = 0.12, driftCarry = 1,
  turnHold = 0.35, escUnder = 0,
}

-- Grip on SIM: more than real tyres, less than ARCADE's and SPORT's. The gap
-- is narrower than it was (1.15), so the aids arcade gives cost it time
-- against a good driver on sim.
local REAL_GRIP = 1.25

modes.PROFILES = {
  arcade = profile(ARCADE),
  -- FULL is what the AI drives in SIM races; its firmer stability control
  -- keeps the AI's rear-engined cars on the road on the realistic grip.
  -- (In SPORT races the AI drives ARCADE: the same tyres as SPORT.)
  full  = profile({ tc = 1.0, abs = 1.0, esc = 1.6, steer = 1.0, caster = 0.85, slideDrop = 0.04,
    grip = REAL_GRIP, turn = 3, push = 0.4, carry = 0.5, brakeCarry = 0, dig = 0 }),
  -- SPORT is a faster, harder ARCADE: the same tyres, speed grip and quick
  -- shifts, so the pace is there, but less of the help. Less turn pull, a
  -- share of the handbrake drift (the car's ECU map says how much), a slide keeps less grip past the peak, and the car's
  -- electronics let the tail out further and push less on understeer (the
  -- ECU presets below). It is quick if you drive it well, not by itself.
  sport = profile({ tc = 0.8, abs = 1.0, esc = 0.55, steer = 0.9, caster = 0.75, offroad = 0.14, hold = 0.75,
    slideDrop = 0.05, downshift = 1,
    grip = ARCADE.grip, tyreC = 1.25, transfer = 0.85, keyRate = 1.5, speedGrip = ARCADE.speedGrip,
    turn = 5, turnHold = 0.2, push = 0.4, carry = 0.75, brakeCarry = 0, brakeKick = 0.6, drift = 0.5,
    brake = 1.15, shift = ARCADE.shift,
    vector = 0.3, rollRear = 0.2, brakePull = 0.1, driftCarry = 0.7 }),
  -- The car cards' bench (src/sim/car_stats.lua): SPORT as it was before it
  -- took ARCADE's tyres, kept so SPEED, ACCEL, BRAKE, HANDLING and TIRES
  -- measure on realistic tyres and a new mode tune doesn't move the bars.
  -- Never driven.
  bench = profile({ tc = 0.8, abs = 1.0, esc = 0.55, steer = 0.9, caster = 0.75, offroad = 0.14, hold = 0.75,
    slideDrop = 0.05, downshift = 1,
    grip = REAL_GRIP, turn = 3, push = 0.4, carry = 0.5, brakeCarry = 0, brakeKick = 0.6, vector = 0.3, rollRear = 0.15, brakePull = 0.15,
    driftCarry = 0.6 }),
  -- SIM is a skilled driver in a road car with the nannies off: no turn or
  -- drift help, but the steering is still held near the tyres' peak and the
  -- car's ABS still works (see the ECU presets below).
  sim   = profile({ tc = 0.0, abs = 1.0, esc = 0.0, steer = 0.75, caster = 0.6, slideDrop = 0.06, downshift = 1,
    grip = REAL_GRIP, carry = 0.3, brakeCarry = 0, brakePull = 0.1 }),
}

-- The electronics a car's ECU map sets, per mode. In a car file, under `ecu`:
--   tc        traction control: how much of the wheelspin it trims (0..1)
--   tcSlide   share of traction control a rear-drive car goes without until the
--             tail is out a few degrees (K.TC_SLIDE_FREE), so it steps out on
--             the gas and is then caught
--   esc       stability control: how hard it catches a slide or a spin
--   escSlide  degrees the tail may get out before stability control catches it
--   escUnder  share of stability control's push on an understeering car; 0
--             leaves understeer to the turn help (held to the front tyres) and
--             to the car's own hardware
--   abs       how much of a locking wheel's braking ABS lets off
--   blip      the car blips the throttle on a manual downshift, so it never
--             drags the driven wheels (sport and sim; arcade always does)
--   throttle  "soft", "linear" or "sharp": how quickly part pedal gives the power
--   steering  how fast the wheel turns, against the car's own steering speed
--   drift     how much of ARCADE's held handbrake drift the car gives (0..1):
--             a share holds a handbrake slide at the car's own angle
--             (driftAngle, power) instead of letting it swing round and back
modes.ECU_FIELDS = {
  drift = { min = 0, max = 1 },
  tc = { min = 0, max = 1 }, tcSlide = { min = 0, max = 1 }, esc = { min = 0, max = 2 },
  escSlide = { min = 2, max = 30 }, escUnder = { min = 0, max = 1 }, abs = { min = 0, max = 1 },
  blip = { bool = true }, throttle = { oneOf = { "soft", "linear", "sharp" } },
  steering = { min = 0.5, max = 2 },
}
modes.THROTTLE = { soft = 1.35, linear = 1, sharp = 0.8 }

-- The maps cars come with. How tame a car is on each mode: a hot hatch or a
-- family SUV catches every twitch (nanny), a sports car lets a little go
-- (road), a mid-engined exotic or a big-power muscle car lets a lot go
-- (sharp), and a racing car barely has any (race). Sim switches traction and
-- stability control off on all of them; only a racing car has no ABS there.
-- A car file picks one (`ecu.preset`) and may change any value on any mode;
-- one that picks none gets one by its drive, layout and power (modes.preset).
modes.PRESETS = {
  nanny = {
    arcade = { tc = 0.9, esc = 0.7, escSlide = 3.5, escUnder = 0, tcSlide = 0, abs = 1 },
    sport = { tc = 0.9, esc = 0.7, escSlide = 7, escUnder = 0.3, tcSlide = 0, abs = 1, drift = 0.6 },
    bench = { tc = 0.9, esc = 0.65, escSlide = 5.5, escUnder = 1, tcSlide = 0, abs = 1 },
    sim = { tc = 0, esc = 0, abs = 1, throttle = "linear", steering = 1.1 },
  },
  road = {
    arcade = { tc = 0.9, esc = 0.7, escSlide = 6, escUnder = 0, tcSlide = 0.55, abs = 1 },
    sport = { tc = 0.8, esc = 0.65, escSlide = 9, escUnder = 0.2, tcSlide = 0.25, abs = 1, drift = 0.5 },
    bench = { tc = 0.8, esc = 0.55, escSlide = 7, escUnder = 0.7, tcSlide = 0.25, abs = 1 },
    sim = { tc = 0, esc = 0, abs = 1, throttle = "sharp", steering = 1.15 },
  },
  sharp = {
    arcade = { tc = 0.85, esc = 0.7, escSlide = 7.5, escUnder = 0, tcSlide = 0.7, abs = 1 },
    sport = { tc = 0.6, esc = 0.62, escSlide = 11, escUnder = 0.1, tcSlide = 0.45, abs = 1, drift = 0.4 },
    bench = { tc = 0.6, esc = 0.45, escSlide = 9, escUnder = 0.4, tcSlide = 0.45, abs = 1 },
    sim = { tc = 0, esc = 0, abs = 1, throttle = "sharp", steering = 1.15 },
  },
  race = {
    arcade = { tc = 0.85, esc = 0.7, escSlide = 7, escUnder = 0, tcSlide = 0.6, abs = 1 },
    sport = { tc = 0.55, esc = 0.58, escSlide = 11, escUnder = 0, tcSlide = 0.5, abs = 1, drift = 0.3 },
    bench = { tc = 0.55, esc = 0.4, escSlide = 9, escUnder = 0, tcSlide = 0.5, abs = 1 },
    sim = { tc = 0, esc = 0, abs = 0, throttle = "sharp", steering = 1.2 },
  },
}
modes.PRESET_NAMES = { "nanny", "road", "sharp", "race" }

-- The map a car gets when its file names none: front drive and all-wheel
-- drive are tame, unless an all-wheel-drive car has a lot of power for its
-- weight; rear drive is sharp with the engine behind the driver or a lot of
-- power; racing cars are race.
modes.SHARP_POWER = 280   -- W/kg
function modes.preset(spec)
  if spec.ecuPreset then return spec.ecuPreset end
  if spec.class == "formula" then return "race" end
  local power = require("src.sim.engine").peakPower(spec) / spec.mass
  if spec.drive == "FWD" then return "nanny" end
  if spec.drive == "AWD" then return power >= modes.SHARP_POWER and "road" or "nanny" end
  if spec.layout ~= "front" or power >= modes.SHARP_POWER then return "sharp" end
  return "road"
end

-- A mode's name, or the default for one this game doesn't know.
function modes.name(mode)
  return modes.PROFILES[mode] and mode or modes.DEFAULT
end

-- The car's electronics on a mode, as the model reads them: its preset's map
-- with the car file's own values on top.
local RAD = math.pi / 180
function modes.ecuMap(spec, mode)
  local out = {}
  local preset = modes.PRESETS[modes.preset(spec)][mode]
  -- The bench reads a car's own SPORT changes, as SPORT did when it was the bench.
  local own = spec.ecu and spec.ecu[mode == "bench" and "sport" or mode]
  for _, from in ipairs({ preset or {}, own or {} }) do
    for k, v in pairs(from) do out[k] = v end
  end
  if out.escSlide then out.escSlide = out.escSlide * RAD end
  if out.throttle then out.throttleMap, out.throttle = modes.THROTTLE[out.throttle], nil end
  if out.blip ~= nil then
    if out.blip then out.downshift = 0 end
    out.blip = nil
  end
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
  -- The AI's own mode has no car map: it's tuned to what the AI can drive.
  local t = mode == "full" and {} or modes.ecuMap(spec, mode)
  t.mode = mode
  setmetatable(t, { __index = p })
  byMode[mode] = t
  return t
end

-- The AI drives a mode on the profile's own electronics, whatever the car's
-- map: it's tuned to what the AI can handle, and its lines are its own.
local aiCache = {}
function modes.forAI(t)
  local mode = t.mode
  if not aiCache[mode] then
    aiCache[mode] = setmetatable({ mode = mode, ai = true }, { __index = modes.PROFILES[mode] })
  end
  return aiCache[mode]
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
  aiCache = {}
end

return modes
