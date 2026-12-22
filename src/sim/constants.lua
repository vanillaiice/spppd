-- The driving model's constants, in one table: `dynamics.step` is at Lua's
-- limit of upvalues, and the physics bench (`make physics`) tunes them live
-- through dynamics.K. src/sim/dynamics.lua, helpers.lua, ecu.lua and awd.lua
-- all read them here.
local K = {}

K.MIN_SLIP_SPEED = 2.0
K.LOAD_SENSITIVITY = 0.09
K.LOAD_LAG = 0.07
-- Where full steering puts the front tyres, against their peak slip angle. Their grip
-- is nearly flat past it, so a little over costs nothing in a steady corner, and
-- it leaves room to turn in: held right at the peak, the wheels follow the tail as
-- it comes round and braking into a corner no longer tightens the line.
K.STEER_PEAK = 1.3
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
-- Boost blows out of the tailpipes, below the car's middle, so it sits the car on
-- its tail by this share of what tyres pushing as hard would. It keeps a boosted
-- car from turning in tighter than it does off boost.
K.BOOST_TIP = 0.6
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
-- A lift gives the help back: all of it with the gas under LIFT, none over GAS.
K.TURN_IN_LIFT, K.TURN_IN_GAS = 0.1, 0.3
-- Stability control's catch comes in at a slide of ESC_SLIDE (rad) for the AI
-- and any map that doesn't say; each car's ECU map sets its own (`escSlide`).
K.ESC_SLIDE = 0.11
-- Traction control on a rear-drive car, on maps with `tcSlide`: that share of
-- it stands back until the slide passes TC_SLIDE_FREE (rad), all of it back by
-- TC_SLIDE_FULL, so the tail steps out on the gas and is then caught.
K.TC_SLIDE_FREE, K.TC_SLIDE_FULL = math.rad(4), math.rad(12)
K.TC_SLIDE_AY = 0.6                 -- g of cornering it takes for all of it
-- Rear torque vectoring, on cars that have it (src/sim/awd.lua): the rear diff
-- drives the outside wheel harder so the car turns on the gas. It aims at the
-- yaw the steering asks for, held to VECTOR_REACH times what the tyres can
-- carry, so a car running wide at the limit still asks it for more.
K.VECTOR_ON = 1             -- 0 switches it off (as it was before 2026-12-20)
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
K.KICKDOWN = 0.5                           -- pedal past which the automatic drops straight to the gear it wants
K.BOGGED = 0.5                             -- share of the redline under which it stops holding a gear after a slide
K.BOGGED_WAIT = 0.3                        -- s after the slide before it does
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

return K
