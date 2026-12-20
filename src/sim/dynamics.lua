-- Four-wheel vehicle model in SI units. Given the chassis velocity it works
-- out tyre forces, and returns the net force and yaw moment in the body frame.
-- It knows nothing about Box2D or LÖVE, so it can be tested on its own.
--
-- Body frame: +x forward, +y to the driver's right, +yaw clockwise on screen.
-- Wheels: 1 front-left, 2 front-right, 3 rear-left, 4 rear-right.
local config = require("src.config")
local engine = require("src.sim.engine")

local rotation = require("src.sim.wheels")

local dynamics = {}
dynamics.resetWheels = rotation.reset

local G = config.GRAVITY
local abs, sqrt, atan, atan2, sin, cos, tan, min, max =
  math.abs, math.sqrt, math.atan, math.atan2, math.sin, math.cos, math.tan, math.min, math.max
local RPM_PER_RADS = engine.RPM_PER_RADS

-- The model's constants share one table, K: `step` is at Lua's limit of upvalues,
-- and the physics bench (`make physics`) tunes them live through dynamics.K.
local K = {}
dynamics.K = K
-- The AWD hardware reads its constants here, where the physics bench and the
-- race log see them.
require("src.sim.awd").K = K
require("src.sim.awd").G = config.GRAVITY

-- Slip-angle curve shape (Pacejka). C sets how much grip survives past the
-- peak: sin(C * pi/2) = 0.86 here, so a slide is recoverable but not free.
local TYRE_C = 1.35
K.MIN_SLIP_SPEED = 2.0
K.LOAD_SENSITIVITY = 0.09
K.LOAD_LAG = 0.07
K.KEY_STEER_RATE = 7.0      -- units/s at a standstill
K.KEY_STEER_FADE = 22       -- speed (m/s) at which that rate halves
K.KEY_STEER_RELEASE = 9.0
-- AUTO GAS eases off in a hard turn, as a driver would: held flat, the car
-- picks up speed through the corner and the turn opens out. It lifts as the
-- steering goes past LIFT_FROM, down to LIFT_GAS at full lock. A slide keeps
-- the gas (a held drift runs on it), and so does lit boost.
K.AUTO_LIFT_FROM = 0.6
K.AUTO_LIFT_GAS = 0.15
K.AUTO_LIFT_SPEED = 12      -- m/s; slower than this it stays flat
K.AUTO_LIFT_OFF, K.AUTO_LIFT_ON = 4, 3  -- how fast the gas comes off and back (per s)
-- Speed grip, on the tiers with `speedGrip`: grip grows with the square of the
-- speed past K.SPEED_GRIP_FROM, as downforce would, so a fast car still turns.
-- `speedGrip` is the share added at K.SPEED_GRIP_FROM + K.SPEED_GRIP_SPAN.
K.SPEED_GRIP_FROM, K.SPEED_GRIP_SPAN = 25, 35  -- m/s: from 90 km/h, full share at 216
K.SPEED_GRIP_MAX = 1.8
-- The rear tyres get this much more of it, as a real car's wing does: an even
-- gain snaps the tail round when a fast car changes direction.
K.SPEED_GRIP_REAR = 1.4
K.DRIFT_MIN_SPEED = 9       -- below this the handbrake just stops the car
K.DRIFT_MAX_BETA = 0.7      -- stability control lets a drift get this far
K.REVERSE_DELAY = 0.25      -- hold the brake this long at a stop to back up
K.REVERSE_THROTTLE = 0.6
K.REVERSE_TOP_SPEED = 11
K.SLIPSTREAM_DRAG_CUT = 0.3  -- share of aero drag a full slipstream removes
K.ESC_LAG = 0.06            -- seconds stability control takes to lean in or let go
K.HANDBRAKE_RELEASE = 0.15  -- seconds for the rear wheels to free up again
K.DRIFT_CATCH = 0.5         -- share of the anti-spin moment left after the handbrake is let go
K.DRIFT_CATCH_FADE = 3      -- the catch is at full strength until the drift is down to 1/3
K.DRIFT_SETTLE = 3         -- how firmly a released drift gives up its rotation (per s)
-- A held drift: full steering asks for this slip angle (rad), and the tail is
-- sprung (per s^2) and damped (per s) towards it, so it settles instead of
-- swinging out, snapping straight and swinging out again.
K.DRIFT_HOLD_BETA = 0.7
K.DRIFT_LET_GO = 2.5         -- damps the tail on its way back after a long hold (per s)
K.DRIFT_HOLD_PULL, K.DRIFT_HOLD_DAMP = 24, 8.5
K.DRIFT_ENTRY = 15           -- how fast the handbrake takes the car into a drift (per s)
K.DRIFT_HANDBRAKE = 0        -- share of the handbrake's braking left once it's drifting
K.DRIFT_HANDBRAKE_GAS = 0.5  -- the least gas a handbrake drift runs on, whatever the pedal
K.DRIFT_REAR_CUT = 0.6      -- share of rear grip a full drift takes away
K.DRIFT_LOCK = 0.55          -- share of the extra steering lock a drift opens up
K.DRIFT_KEYS = 1.5           -- key and arrow steering winds on this much faster in a drift
-- Let go of the handbrake mid-slide and the gas keeps the drift going, as on a
-- real car: the gas sets the angle, and the stick holds it as HOLD_INTO says.
-- It lasts about the car's `driftHold` seconds (less for a shallow entry, see
-- HOLD_GRADE) and then eases out rather than snapping straight. Lifting or
-- letting go with the stick ends it sooner, also eased.
K.HOLD_ARM_BETA = math.rad(15) -- the slide the handbrake must have made
K.HOLD_END_BETA = math.rad(8)  -- a slide this small is over
K.HOLD_THROTTLE = 0.5
K.HOLD_END = 1.5               -- how fast a hold lets go once it's ended (per s)
-- Caught with countersteer, it lets go slower and damps the tail harder, or the
-- car's rotation carries it out the other side.
K.HOLD_CATCH, K.HOLD_CATCH_DAMP = 0.7, 1.6
K.HOLD_STEER = 0.15            -- steering past this counts as into or out of the slide
-- How the stick holds a let-go drift on the gas. 0: at rest or countersteering
-- holds it, into the corner ends it. 1: anything holds it. 2: into the corner
-- holds it, and centring the stick or countersteering lets it go.
K.HOLD_INTO = 2
-- A hold steered into the corner lasts this share of the car's `driftHold`,
-- and as it runs out its angle eases to straight over the last 1/HOLD_EASE of
-- it (0: it keeps the full angle to the end), so it ends settled, not swinging.
K.HOLD_INTO_TIME = 1
-- A handbrake entry earns its hold: one thrown in to HOLD_GRADE of the car's
-- own drift angle (driftBeta) holds for all of the car's `driftHold`, a
-- shallower one for less, down to HOLD_GRADE_MIN of it (0: every entry gets
-- all of it).
K.HOLD_GRADE, K.HOLD_GRADE_MIN = 0.95, 0.3
K.HOLD_GRADE_TIME = 0.3        -- s after the release the entry is still judged
K.HOLD_EASE = 0
K.HOLD_FADE = 2.5              -- a hold is at full strength until it's down to 1/2.5
K.LAUNCH_FADE = 0.15        -- share of redline over which a launch goes from full to none
K.LAUNCH_PUSH = 7.8           -- extra pull from a perfect launch (m/s^2), fading away
K.LAUNCH_TIME = 1.2
K.BOOST_MIN_TANK = 0.25     -- seconds of boost needed to light it again
-- Boost takes the car where its nose points: the way it's travelling is swung
-- towards the nose, faster the further apart they are, up to this much
-- sideways g. Speed is kept, so a slide becomes forward speed, not scrub.
K.BOOST_BITE_RATE = 4       -- per second, times the slip angle
K.BOOST_BITE_MAX = 0.9      -- g
-- A drift is a bigger slide than the tyres alone get into, so boost gets this
-- much more to pull one straight with, fading out with the drift.
K.BOOST_BITE_DRIFT = 0.5    -- g
K.BOOST_BITE_MIN_SPEED = 5  -- m/s
-- A drifting tail takes the car round the corner, as the bite does: the way it
-- travels is swung towards the nose, up to this much sideways g in a full
-- drift (times the tier's `driftCarry`), so a fast drift carries its speed
-- through the bend instead of sliding on wide. On the handbrake it needs no
-- gas; let go, the gas keeps it.
K.DRIFT_CARRY = 2.6         -- g
-- It's for fast drifts: none below FROM, all of it from TO (m/s). A slow
-- drift has grip enough to turn, and the carry would only pull it straight.
K.DRIFT_CARRY_FROM, K.DRIFT_CARRY_TO = 25, 45
K.DRIFT_CARRY_SLIDE = math.rad(15)  -- rad: the slide it takes for all of it
-- Each car carries as much as its drifts last: the carry is times its
-- `driftHold` over this one's (3.1 is ROCKET and APEX). A car that holds a
-- drift longer carries more of it round; 0 gives every car the same.
K.DRIFT_CARRY_HOLD = 3.1
-- How far apart that sets the cars: the ratio is raised to this power, so 0.5
-- is its square root, and the cars sit closer together than 1 has them.
K.DRIFT_CARRY_SPREAD = 0.5
-- Turn-in help (the tier's `turnHold`): the turn help is all there while the
-- steering winds on, for TURN_IN_TIME s after it stops, then eases over
-- TURN_IN_FADE s down to `turnHold` of itself, so the car turns in on the
-- arcade's terms and goes round the rest of the bend on its own. Winding on
-- is the stick or the keys moving further from the middle faster than
-- TURN_IN_RATE (share of full lock per second), or crossing it.
K.TURN_IN_TIME = 0.4
K.TURN_IN_FADE = 0.4
K.TURN_IN_RATE = 0.5
K.TURN_IN_LIFT = 0.2
-- Stability control's catch comes in at a slide of ESC_SLIDE (rad), and on the
-- tiers with `escChar` sooner or later by the car: times its driftHold over
-- ESC_SLIDE_HOLD, raised to ESC_SLIDE_SPREAD. TOFU's tail gets out further
-- than HOT HATCH's before it's caught.
K.ESC_SLIDE = 0.11
K.ESC_SLIDE_HOLD = 3.1
K.ESC_SLIDE_SPREAD = 0.5
-- Traction control on a rear-drive car, on the tiers with `tcSlide`: that share
-- of it (times the car's driftHold over ESC_SLIDE_HOLD, to ESC_SLIDE_SPREAD)
-- stands back until the slide passes TC_SLIDE_FREE (rad), all of it back by
-- TC_SLIDE_FULL, so the tail steps out on the gas and is then caught.
K.TC_SLIDE_FREE, K.TC_SLIDE_FULL = math.rad(4), math.rad(12)
K.TC_SLIDE_AY = 0.6                 -- g of cornering it takes for all of it
-- Rear torque vectoring, on cars that have it (src/sim/awd.lua): the rear diff
-- drives the outside wheel harder so the car turns on the gas. It aims at the
-- yaw the steering asks for, held to VECTOR_REACH times what the tyres can
-- carry, so a car running wide at the limit still asks it for more.
K.VECTOR_ON = 1             -- 0 switches it off (the OLD take in src/sim/takes.lua)
K.VECTOR_REACH = 1.25
K.VECTOR_DEAD = 0.01        -- rad/s of yaw error it lets be
K.VECTOR_FULL = 0.08        -- rad/s of yaw error for all it has
-- Out of a drift it works on to a slide of VECTOR_BETA, gone by VECTOR_BETA_OUT.
K.VECTOR_BETA, K.VECTOR_BETA_OUT = math.rad(14), math.rad(22)
-- In a drift or a hold, on the gas, it keeps the car rotating the way it's
-- turning, at this share of its strength times the throttle.
K.VECTOR_DRIFT = 0.5
-- What the outside wheel can't take is held back from the inside one instead,
-- as a brake-based yaw control would: up to this share of the transfer.
K.VECTOR_HOLD_BACK = 1
K.VECTOR_SLIP = 0.15        -- slip ratio past which the outside wheel takes no more
K.BOOST_LOOSE = 0.5         -- share of the grass and gravel drag left while boosting
K.SLIDE_REFILL = 3          -- how many times faster the tank fills in a slide
-- Hard cornering on the racing line reaches 18 degrees; a held drift sits past 25.
K.SLIDE_MIN_BETA = math.rad(20)
K.SLIDE_MIN_SPEED = 7       -- m/s; below this a slide is just a spin
-- Gas and brake held together near a stop light up the tyres. The brakes hold the
-- axle the engine doesn't drive, so RWD spins its rears and FWD its fronts. AWD
-- spins all four, and its brakes can only slow it to a crawl.
K.BURNOUT_PEDAL = 0.5       -- both pedals at least this far down
K.BURNOUT_MAX_SPEED = 4     -- m/s; faster than this it's braking, not a burnout
K.BURNOUT_SPIN = 30         -- slip speed (m/s) of a spinning tyre at full throttle
K.BURNOUT_SIDE_GRIP = 0.3   -- share of side grip a spinning tyre keeps
K.BURNOUT_YAW = 1.4         -- rad/s at full lock: RWD swings its tail round the fronts
K.BURNOUT_TURN = { RWD = 1, FWD = 0.25, AWD = 0.6 }  -- of that, by drive
K.BURNOUT_PIVOT = 10        -- how firmly the turn is pushed towards that (per s)
K.CREEP_SPEED, K.CREEP_PUSH = 1.5, 1.5  -- AWD's crawl (m/s) and how hard it gets there (m/s^2)
-- Let off the brake with the gas still down and a burnout becomes a launch: the
-- clutch drops on revs, the car goes in first with its tyres still smoking, and
-- gets a launch's shove. Only after a real burnout, not a dab of the brake.
K.BURNOUT_ARM = 0.3          -- seconds of burnout before letting go launches
K.BURNOUT_LAUNCH = 0.8       -- launch quality it gives: good, not perfect
K.BURNOUT_LAUNCH_TIME = 0.8  -- seconds the tyres smoke on and the box stays down

-- A rear tyre pushed past its limit breaks away: it slides on less grip than it
-- held at the peak until its slip comes back under the peak. The tier's `slideDrop`
-- is how much less. Entering and leaving at different points stops it flickering.
K.BREAK_ENTER, K.BREAK_EXIT = 2, 1.2      -- slip angle against the peak
K.BREAK_OVER = 0.2                         -- or this much excess longitudinal slide
K.BREAK_RATE = 14                          -- how fast it breaks or bites again (per s)
-- Corner entry: the arcade turn help never asks for more yaw than the front
-- tyres can carry, from the load and grip they have now. A
-- corner taken too fast pushes wide; braking loads the fronts and brings the
-- nose back in. `push` is how much of that limit a tier applies.
K.PUSH_SLACK = 1.1                         -- the front limit, with this much to spare
-- A held drift runs wider on a car with more power for its weight.
K.DRIFT_POWER_REF = 200                -- W/kg at which the angle is the car's own
K.DRIFT_POWER_SPREAD = 0.12            -- +/- share of the angle power can add
-- Weight-shift entries. Besides the handbrake, a drift starts the ways drivers
-- start one on a mountain road, each a brief kick that takes grip from the
-- rear tyres:
--   a feint: a short flick away from the corner, then straight into it, so the
--     weight swinging back across unsticks the tail;
--   a lift: off the gas all at once while cornering near the limit, which takes
--     weight off the rear;
--   a clutch kick: the shift-down button on the gas mid-corner, which snaps the
--     driven rear tyres loose (rear and four-wheel drive only).
-- ARCADE takes a kick into a held drift, as it does a handbrake; SPORT gets a
-- loose tail and its hold on the gas. SIM and FULL leave it to the tyres. Only
-- a person's hands kick: never the AI, nor AUTO GAS, whose gas would hold every
-- stray kick in a drift.
K.FEINT_IN = 0.6                           -- steering past this counts as one side
K.FEINT_HOLD = 0.35                        -- s: a feint is short, or it was a corner
K.FEINT_CALM = 0.1                         -- s of steady steering before it, or it was a slalom
K.FEINT_GAP = 0.45                         -- s from leaving the feint to the other side
K.ENTRY_SPEED = 14                         -- m/s
K.LIFT_FROM, K.LIFT_TO, K.LIFT_TIME = 0.9, 0.1, 0.15  -- full gas to none, this quickly
K.LIFT_LOAD = 0.7                          -- share of its grip the car must be cornering on
K.KICK_FEINT, K.KICK_LIFT, K.KICK_CLUTCH = 1.6, 0.6, 1  -- past 1 a kick lasts longer, no harder
K.KICK_TIME = 0.3                          -- s a kick of 1 lasts
K.KICK_CUT = 0.45                          -- share of rear grip a full kick takes
K.KICK_DRIFT = 0.3                         -- a kick past this takes the car into a drift
-- A brake tap (tiers with `brakeKick`): the brake on and off again quickly
-- while steering hard. Unlike the others it's a pedal pressed on purpose, so it
-- works with AUTO GAS too.
K.TAP_ON, K.TAP_OFF = 0.3, 0.1             -- brake pressed past this, then let go below this
K.TAP_TIME = 0.4                           -- s: held longer, it was braking for the corner
K.TAP_STEER = 0.5
K.KICK_TAP = 1.4
-- Downshift bite (SPORT and SIM, manual box): a downshift off the gas spins the
-- engine up through the driven wheels. A big jump in revs drags them past their
-- grip for a moment, and on rear drive the tail steps out.
K.DRIVER_HOLD = 2.5                        -- s the automatic keeps a gear the driver picked
K.CORNER_HOLD_BETA = math.rad(12)          -- slide angle that holds the automatic's gear
K.SPIN_UPSHIFT = 0.8                       -- share of the upshift point the road must reach for spin to shift up
K.CORNER_HOLD_TIME = 0.6                   -- s it keeps holding once the slide is over
K.BITE_JUMP = 0.15                         -- share of redline the revs jump for a full bite
K.BITE_G = 1                               -- how fully a full bite takes the driven tyres over
K.BITE_TIME = 0.35                         -- s the clutch takes to let it go
-- Gutters: a concrete channel on the inside of a tight corner. The road-side
-- wall holds a wheel dropped into it from sliding back out, whatever weight is
-- on it, so a car hooked in can carry more speed round than its tyres alone.
K.ROLL_GAS = 0.2                           -- throttle above which rollRear is gone
K.ROLL_EASE = 15                           -- /s rollRear comes in off the pedal
K.ROLL_WAIT = 1                            -- s after a drift before it comes back
K.ROLL_BACK = 1                            -- /s, and slower back out on it, so the tail swung stays loose to catch
K.GUTTER_HOLD = 3                          -- g one wheel's wall can take, of a quarter of the car
-- Kerbs are raised and ridged: a wheel hitting one fast skips for a moment.
K.KERB_STRIKE_SPEED = 18                   -- m/s where a kerb starts to bite
K.KERB_STRIKE_FULL = 45                    -- m/s where it bites hardest
K.KERB_STRIKE_GRIP = 0.3                   -- of that wheel's grip lost at the hardest strike
K.KERB_STRIKE_FADE = 7                     -- /s, how fast the wheel settles
K.KERB_STRIKE_TWIST = 6                    -- rad/s² a struck wheel twists the car towards its side
-- A knock that unsettles the car (a hard fence hit short of a wreck): for a
-- moment the tyres hold less and the turn help and stability control let go, so
-- the car is thrown about by it instead of snapped straight.
-- Running onto grass or gravel fast, a wheel digs in: it drags hard for a
-- moment, which tugs the car towards the side that went off, and the car jolts
-- (camera and pad, through c.kerbStrike). The driving tier forgives the drag as
-- it forgives the rest of the loose ground (assist.offroad).
K.DIG_SPEED = 12                           -- m/s where a wheel starts to dig in
K.DIG_FULL = 40                            -- m/s where it digs in hardest
K.DIG_ROLL = 0.22                          -- extra rolling drag on a fully dug-in wheel, as a share of its load
K.DIG_TWIST = 5                            -- rad/s² a dug-in wheel turns the car towards its side
K.DIG_FADE = 2.2                           -- /s, how fast it settles
K.DIG_JOLT = 0.6                           -- of a kerb strike's knock, at the same speed
K.UNSETTLE_GRIP = 0.35                     -- of the grip lost at a full knock
K.UNSETTLE_ASSIST = 0.85                   -- of the turn help and stability control let go
K.UNSETTLE_FADE = 2.5                      -- /s, how fast it wears off
K.BRAKE_PULL_FROM = 0.3                    -- brake pedal past which a stop picks its pull
K.BRAKE_PULL_WANDER = 0.35                 -- rad/m the pull wanders as the car travels
K.BRAKE_PULL_CORNER = 0.4                  -- g of cornering that fades the pull out

K.ASPHALT_ROLL = 0.014

dynamics.SURFACES = {
  asphalt = { grip = 1.00, roll = K.ASPHALT_ROLL, drag = 0.0 },
  kerb    = { grip = 0.90, roll = 0.020, drag = 0.0 },
  gutter  = { grip = 0.95, roll = 0.020, drag = 0.0 },
  grass   = { grip = 0.48, roll = 0.070, drag = 0.022, loose = true },
  gravel  = { grip = 0.42, roll = 0.180, drag = 0.060, loose = true },
}

-- Handling tiers. `steer` is how strongly the wheels are held at the tyre's
-- peak slip angle, `caster` how far they self-align towards the direction of
-- travel. Both exist on real cars; turning them down is what makes SIM hard.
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
--   downshift how hard a manual downshift off the gas drags the driven wheels;
--             real, but the other tiers blip the throttle for the driver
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
--   escUnder  share of stability control's push on an understeering car; 0
--             leaves understeer to the turn help (held to the front tyres) and
--             to the car's own hardware
--   escChar   stability control lets a car slide as far as its driftHold says
--             before catching it (K.ESC_SLIDE_HOLD)
--   tcSlide   share of traction control a rear-drive car goes without until the
--             tail is out a few degrees (K.TC_SLIDE_FREE), by its driftHold
--   (the last four never for the AI or on AUTO GAS: the tier as it was)
--   brakePull share of the braking force pulling one side harder, as uneven
--             brakes and road camber do, so a hard stop needs a little steering.
--             Without ABS the locked rears can't hold it and the car swaps ends.
--             (never for the AI)
local NEUTRAL = {
  turnHold = 1, escUnder = 1, escChar = 0, tcSlide = 0,
  holdGrace = 0, holdSupport = 0, awdSteer = 0, rollReturn = 0, brakePull = 0,
  grip = 1, tyreC = TYRE_C, transfer = 1, keyRate = 1, turn = 0, carry = 0, driftCarry = 0,
  drift = 0, hold = 0, offroad = 0, brake = 1, shift = 1, tow = 0,
  slideDrop = 0, push = 0, downshift = 0, brakeKick = 0, vector = 0, rollRear = 0, speedGrip = 0,
  dig = 1,
}

local function tier(values)
  for k, v in pairs(NEUTRAL) do
    if values[k] == nil then values[k] = v end
  end
  return values
end

-- Where the revs should sit when the lights go out, as a share of redline.
dynamics.LAUNCH_LOW, dynamics.LAUNCH_HIGH = 0.62, 0.82

dynamics.DEFAULT_ASSIST = "arcade"
local ARCADE = {
  tc = 0.9, abs = 1.0, esc = 0.7, steer = 1.0, caster = 0.85,
  grip = 1.4, tyreC = 1.15, transfer = 0.7, keyRate = 1.9, turn = 8, carry = 0.9,
  drift = 1, hold = 1, offroad = 0.45, brake = 1.25, shift = 0.5, tow = 0.9,
  slideDrop = 0.03, push = 0.4, brakeCarry = 0, brakeKick = 1, catchRate = 0.7, vector = 0.3, rollRear = 0.2,
  speedGrip = 0.8, holdGrace = 0.12, holdSupport = 0.2, awdSteer = 1, rollReturn = 2 / 3,
  brakePull = 0.12, driftCarry = 1,
  turnHold = 0.35, escUnder = 0, escChar = 1, tcSlide = 0.6,
}

-- Grip on the realistic tiers: more than real tyres, less than ARCADE's.
local REAL_GRIP = 1.15

dynamics.ASSISTS = {
  arcade = tier(ARCADE),
  -- The others get a share of ARCADE's tyres and corner help. FULL is what
  -- the AI drives in SPORT and SIM races, so all three share one grip; its
  -- firmer stability control keeps the AI's rear-engined cars on the road on
  -- that grip. SIM keeps only the grip and a little carry: no driver aids.
  full  = tier({ tc = 1.0, abs = 1.0, esc = 1.6, steer = 1.0, caster = 0.85, slideDrop = 0.04,
    grip = REAL_GRIP, turn = 3, push = 0.4, carry = 0.5, brakeCarry = 0, dig = 0 }),
  sport = tier({ tc = 0.8, abs = 1.0, esc = 0.55, steer = 0.9, caster = 0.75, offroad = 0.14, hold = 0.75,
    slideDrop = 0.05, downshift = 1,
    grip = REAL_GRIP, turn = 3, push = 0.4, carry = 0.5, brakeCarry = 0, brakeKick = 0.6, vector = 0.3, rollRear = 0.15, brakePull = 0.15,
    driftCarry = 0.6 }),
  sim   = tier({ tc = 0.0, abs = 0.0, esc = 0.0, steer = 0.0, caster = 0.35, slideDrop = 0.06, downshift = 1,
    grip = REAL_GRIP, carry = 0.3, brakeCarry = 0, brakePull = 0.1 }),
}


function dynamics.new(spec, assist)
  local a = spec.wheelbase * (1 - spec.weightFront)
  local b = spec.wheelbase * spec.weightFront
  local t = spec.track / 2
  local tiers = dynamics.ASSISTS
  local handling = tiers[assist or dynamics.DEFAULT_ASSIST] or tiers[dynamics.DEFAULT_ASSIST]
  local c = {
    spec = spec,
    assist = handling,
    spool = 1,          -- 0..1 how far a turbo is on boost
    unsettle = 0,       -- 0..1 knocked off balance (dynamics.unsettle)
    a = a, b = b,
    peakSlip = spec.frontPeakSlip or spec.peakSlip or 0.15,
    tyreC = handling.tyreC,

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
  local shape = math.tan(math.pi / (2 * handling.tyreC))
  for _, w in ipairs(c.wheels) do
    -- Each axle has its own tyres.
    w.grip = (w.front and spec.frontGrip or spec.rearGrip) or spec.grip
    w.peakSlip = (w.front and spec.frontPeakSlip or spec.rearPeakSlip) or spec.peakSlip or 0.15
    w.tyreB = shape / w.peakSlip
    w.surface = "asphalt"
    w.dig = 0
    w.fz = spec.mass * G / 4
    w.alpha = 0
    w.vx = 0
    w.vy = 0
  end

  c.drivenCount = spec.drive == "AWD" and 4 or 2
  rotation.reset(c)

  -- Handy derived numbers for the HUD and the AI.
  c.maxPower = dynamics.peakPower(spec)
  return c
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

-- Steering --------------------------------------------------------------

-- The steering angle a full input asks for at this speed. With assists on
-- that is the angle that puts the front tyres right at peak grip.
function dynamics.steerLimit(c, speed)
  local spec = c.spec
  local lock = spec.steerLock
  local limit = lock
  if speed > 3 then
    local grip = spec.grip * dynamics.tierGrip(c.assist, speed) + (c.hookGrip or 0)
    local turnIn = atan(spec.wheelbase * grip * G / (speed * speed)) + c.peakSlip * 0.9
    limit = min(lock, turnIn)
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

-- The handbrake starts a drift, and holding the throttle after letting go of
-- it keeps the drift going for a moment instead of snapping straight.
local function updateDrift(c, input, vx, dt)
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
local function countersteering(c)
  return c.beta * c.steerInput > 0 and abs(c.steerInput) > K.HOLD_STEER
end

-- Whether the driver is still holding a let-go drift: on the gas, not steering
-- into the corner. Boost is the way out of a slide, so lighting it lets go.
local function holdingDrift(c, input, vx)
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

local function updateHold(c, input, vx, dt)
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
  local rate = countersteering(c) and K.HOLD_CATCH * (c.assist.catchRate or 1) or K.HOLD_END
  if holdingDrift(c, input, vx) then
    rate = 1 / ((c.spec.driftHold or 2) * strength * (c.holdGrade or 1))
    if c.beta * c.steerInput < 0 and abs(c.steerInput) > K.HOLD_STEER then rate = rate / K.HOLD_INTO_TIME end
  end
  c.hold = max(0, c.hold - rate * dt)
end

-- 0..1 how much a let-go drift is still being held. Stability control lets it
-- run as wide as a handbrake drift; the tier's `hold` sets how hard the spring
-- holds it there.
local function holdShare(c)
  if c.hold == 0 or c.assist.hold == 0 then return 0 end
  return min(1, c.hold * K.HOLD_FADE)
end

-- The slip angle a let-go drift is sprung towards, on the side it's sliding,
-- and whether the driver is still holding it.
-- How wide this car's held drift runs: its own `driftAngle`, and a little
-- wider for more power against its weight.
local function driftBeta(c)
  if not c.driftBeta then
    local spec = c.spec
    local ratio = dynamics.peakPower(spec) / spec.mass / K.DRIFT_POWER_REF
    local power = max(-1, min(1, math.log(ratio) / math.log(2)))
    c.driftBeta = K.DRIFT_HOLD_BETA * (spec.driftAngle or 1) * (1 + K.DRIFT_POWER_SPREAD * power)
  end
  return c.driftBeta
end

local function holdAngle(c, input)
  if not holdingDrift(c, input, 1e9) then return 0, false end
  -- The gas sets the angle; countersteer trims it.
  local side = c.beta > 0 and 1 or -1
  local steer = abs(c.steerInput)
  local ease = K.HOLD_EASE > 0 and min(1, c.hold * K.HOLD_EASE) or 1
  return side * driftBeta(c) * (0.5 + 0.5 * input.throttle) * (1 - 0.5 * steer) * ease, true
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

  local rate = spec.steerSpeed / (1 + speed * 0.018)
  local delta = target - c.steer
  local maxStep = rate * dt
  if abs(steerInput) < 0.01 then maxStep = maxStep * 1.6 end
  if delta > maxStep then delta = maxStep elseif delta < -maxStep then delta = -maxStep end
  c.steer = c.steer + delta
end

-- How much of the turn help is left (K.TURN_IN_TIME): all of it while the
-- steering winds on, easing to the tier's `turnHold` once it's been still.
local function updateTurnIn(c, input, dt)
  local hold = c.assist.turnHold
  if hold >= 1 or c.plainArcade then
    c.turnIn = 1
    return
  end
  local steer = c.steerInput or 0
  local was = c.turnInSteer or 0
  c.turnInSteer = steer
  -- A kick is a drift entry, thrown on purpose: it gets the help as well. So
  -- does a lift (under TURN_IN_LIFT), the driver asking the car to turn.
  local lifted = K.TURN_IN_LIFT > 0 and (input.throttle or 0) < K.TURN_IN_LIFT and abs(steer) > 0.3
  if abs(steer) - abs(was) > K.TURN_IN_RATE * dt or (steer * was < 0 and abs(steer) > 0.05) or c.kick > 0
      or lifted then
    c.turnInWait = K.TURN_IN_TIME
    c.turnInShare = 1
  else
    c.turnInWait = max(0, (c.turnInWait or 0) - dt)
    if c.turnInWait == 0 then c.turnInShare = max(0, (c.turnInShare or 0) - dt / K.TURN_IN_FADE) end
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
  local throttle, brake = input.throttle, input.brake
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

-- The automatic reads the driveline, as a real gearbox controller reads its
-- output shaft: spinning tyres rev the engine, so near the top of a gear it
-- shifts up off the limiter instead of waiting for the road to catch up. A
-- launch that spins its tyres keeps first.
-- It only shifts down once both the driven wheels and the road are slow, so
-- locked brakes and slides don't drag it down. A slide holds the gear, as a
-- sporty automatic's corner hold does. The driver can shift with the buttons
-- in auto too: the box holds the chosen gear a while before taking over again.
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
  elseif c.gear > 1 and c.cornerHold == 0 and c.driverHold == 0 then
    -- Drop a gear as soon as the lower one sits below the upshift point,
    -- with more eagerness under load so the car pulls out of corners.
    local downAt = spec.redline * (0.62 + 0.18 * c.throttle)
    if turning * spec.gears[c.gear - 1] < downAt then
      c.gear = c.gear - 1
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
  if abs(pedal) < 0.02 and not c.reverse then
    return -engine.braking(c, vx) * s.wheelRadius * (shaft < 0 and -1 or 1)
  end
  if coupled > cut then return 0 end
  return torque * ratio * s.drivelineEfficiency * (c.reverse and -1 or 1)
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
  K.kerbStrikes(c, speed, dt)
  c.unsettle = max(0, (c.unsettle or 0) - dt * K.UNSETTLE_FADE)
  updateBoost(c, input, speed, dt)
  updateDrift(c, input, vx, dt)
  -- The AI, and a driver on AUTO GAS who has no throttle to drive the car's
  -- character with, get the ARCADE help as it was: see `turnHold`.
  c.plainArcade = (input.ai or input.autoGas) and true or false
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

  -- Stability control ----------------------------------------------------
  local escMoment = 0
  c.escActive = 0
  local drift = c.drift * assist.drift
  local loose = max(drift, holdShare(c))
  local held = holdShare(c) * assist.hold
  if assist.esc > 0 and speed > 4 and vx > 0 then
    local yawLimit = (spec.grip * c.gripNow + c.hookGrip) * G / speed * 1.15
    local yawRef = max(-yawLimit, min(yawLimit, vx * tan(steer) / spec.wheelbase))
    local yawErr = r - yawRef

    -- Arcade cars rotate on to the line sooner than their tyres alone would.
    -- The help never asks for more than the front tyres can carry
    -- (stability control isn't held to that: it never stops a car turning).
    local helpRef = yawRef
    if assist.push > 0 then
      -- The front axle carries b/L of the sideways force a yaw rate needs.
      local front = (wheels[1].maxForce or 0) + (wheels[2].maxForce or 0)
      for i = 1, 2 do
        local w = wheels[i]
        if w.hookX then front = front + K.GUTTER_HOLD * sqrt(w.hookX ^ 2 + w.hookY ^ 2) * spec.mass / 4 * G end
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
      escMoment = helpRef > 0 and help or -help
    end

    -- A drift is allowed to run wide of what stability control would accept.
    local allow = K.ESC_SLIDE
    if assist.escChar > 0 and not c.plainArcade then
      allow = allow * (1 + ((spec.driftHold / K.ESC_SLIDE_HOLD) ^ K.ESC_SLIDE_SPREAD - 1) * assist.escChar)
    end
    local slide = max(0, c.slideAngle - (allow + (K.DRIFT_MAX_BETA - allow) * loose)) / 0.3
    local over = max(0, abs(yawErr) - 0.18 - loose * 2)
    if over > 0 or slide > 0 then
      local amount = min(1, over * 1.1 + slide)
      local moment = spec.mass * G * spec.wheelbase * 0.42 * amount * assist.esc
      if drift == 0 then moment = moment * (1 - max(c.handbrakeHold, min(1, c.kick)) * 0.85) end
      -- Short of the yaw the steering asks for, and not sliding: that's
      -- understeer, and on some tiers the car is left to it.
      -- A gutter's wall still turns it: that's what the hook is for.
      if yawRef * yawErr < 0 and slide == 0 and not c.plainArcade then
        moment = moment * max(assist.escUnder, min(1, c.hookGrip / (K.GUTTER_HOLD / 4)))
      end
      escMoment = yawErr > 0 and -moment or moment
      -- Past the drift limit, turn the nose back towards the direction of travel.
      -- It hands back to plain stability control as the drift runs out, rather
      -- than all at once, or the yaw jolts as a released drift ends.
      if drift > 0 and slide > 0 then
        local catch = K.DRIFT_CATCH + (1 - K.DRIFT_CATCH) * c.handbrakeHold
        moment = spec.mass * G * spec.wheelbase * min(1, slide * 3) * catch
        local share = min(1, drift * K.DRIFT_CATCH_FADE)
        escMoment = escMoment * (1 - share) + (beta > 0 and moment or -moment) * share
      end
      pedal = pedal * (1 - min(0.8, slide * 1.4) * assist.esc)
      c.escActive = amount * assist.esc
    end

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
      local wanted = -steerInput * driftBeta(c)
      local rate = max(-3, min(3, betaRate))
      local hold = spec.inertia * (K.DRIFT_HOLD_DAMP * rate - K.DRIFT_HOLD_PULL * (wanted - beta))
      local limit = spec.mass * G * spec.wheelbase * 0.5
      escMoment = max(-limit, min(limit, hold)) * drift
    elseif held > 0 and not entering then
      -- Let go, the gas keeps it sprung towards the hold's angle, or towards
      -- straight once the driver stops holding it, handing back to the other
      -- corrections as the hold runs out.
      local wanted, holding = holdAngle(c, input)
      local rate = max(-3, min(3, betaRate))
      local damp = K.DRIFT_HOLD_DAMP
      if not holding and countersteering(c) then damp = damp * K.HOLD_CATCH_DAMP end
      local hold = spec.inertia * (damp * rate - K.DRIFT_HOLD_PULL * (wanted - beta))
      local limit = spec.mass * G * spec.wheelbase * 0.5
      escMoment = escMoment * (1 - held) + max(-limit, min(limit, hold)) * held
    end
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
  local longShift = spec.mass * c.ax * spec.cgHeight / spec.wheelbase / 2 * assist.transfer
  local latTotal = spec.mass * c.ay * spec.cgHeight / spec.track * assist.transfer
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
    local grip = w.grip * tierGrip * surface.grip
    if w.bump > 0 then grip = grip * (1 - K.KERB_STRIKE_GRIP * w.bump) end
    if c.unsettle > 0 then grip = grip * (1 - K.UNSETTLE_GRIP * c.unsettle) end
    local roll, drag = surface.roll, surface.drag
    if surface.loose then
      if spec.looseGrip then grip = grip * spec.looseGrip end
      local forgiven = assist.offroad
      grip = grip + (w.grip * tierGrip - grip) * forgiven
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
    fxTotal = fxTotal + scrub / max(speed, 1) * carry + spec.mass * assist.tow * c.slipstream * pedal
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
  if bites then fxTotal = fxTotal + spec.boostForce end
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

  -- Filtered accelerations drive next step's weight transfer.
  local k = 1 - math.exp(-dt / K.LOAD_LAG)
  c.ax = c.ax + (fxTotal / spec.mass - c.ax) * k
  c.ay = c.ay + (fyTotal / spec.mass - c.ay) * k

  return fxTotal, fyTotal, mzTotal
end

return dynamics
