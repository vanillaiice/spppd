# Four-wheel handling checks

Run `luajit tests/handling_report.lua` at the repository root. It uses the
same rotating free body as `test_dynamics.lua`. To compare a different revision,
run the same report and `tests/free_body.lua` against that revision's modules.
Every row runs twice and must match at the printed precision.

## Conditions

Each manoeuvre starts with a new SPORT car on asphalt, in first with automatic
shifts, engine at idle, straight ahead with no lateral speed or yaw. Inputs
are analogue, with unlisted pedals and steering at zero. Each tick is 1/120 s.

| Columns | Start and inputs | End measurement |
| --- | --- | --- |
| v5s, spin, rpm, N | Rest, full throttle for 600 ticks | Forward m/s, peak positive wheel spin signal in m/s over the run, final RPM and number of shifts |
| stop | 100 km/h, full brake to below 0.05 m/s or 600 ticks | Distance in m |
| coast | 30 m/s, lift for 360 ticks | Forward m/s |
| turn, exit | 18 m/s, 25% throttle and 38% steer for 360 ticks, then 80% throttle and 25% steer for 90 ticks | Speed before exit in m/s and final yaw rate in rad/s |
| grass | Rest, left wheels on grass, full throttle for 180 ticks | Yaw rate in rad/s |
| front, rear | Rest, one axle on gravel, full throttle for 180 ticks | Forward m/s for each axle case |

## Before and after

Baseline at `1d5c39d`

```text
SPORT         v5s stop coast  turn  exit  spin   rpm N grass front  rear
hot_hatch    29.60 32.5 26.81 18.75 +0.534  1.81  6605 2 -0.074  3.72  7.89
rocket       39.89 27.9 26.98 21.16 +0.454  0.64  6780 2 -0.184 14.15  3.83
4wd_monster  36.72 31.7 27.44 19.85 +0.506  0.62  5405 3 -0.099 13.63 12.50
samurai      33.33 33.8 27.42 19.31 +0.479  0.75  5515 2 -0.051 11.67 12.29
cyber        46.79 28.8 28.83 22.69 +0.365  0.61  8308 0 -0.115 11.13 10.37
boxer        35.63 32.4 27.46 19.11 +0.503  0.18  6373 2 -0.116 12.91 10.71
```

With the wheel model and production Boxer settings

```text
SPORT         v5s stop coast  turn  exit  spin   rpm N grass front  rear
hot_hatch    29.64 33.4 26.90 18.75 +0.520  1.71  7746 2 -0.065  3.05  7.73
rocket       38.45 28.5 27.07 20.70 +0.463  3.84  6738 2 -0.161 12.92  3.05
4wd_monster  36.08 32.2 27.52 19.51 +0.482  1.19  5423 3 -0.097 13.43 12.01
samurai      32.71 34.4 27.51 19.33 +0.436  1.21  5502 2 -0.048 11.50 12.13
cyber        45.64 29.6 28.86 22.59 +0.338  2.15  8303 0 -0.119 10.80  9.98
boxer        34.94 33.0 27.54 18.90 +0.512  0.93  6349 2 -0.115 14.26 11.67
```

The regression suite allows 5% either way in v5s and stopping distance for
each reference. The largest speed change was Rocket at −3.6%. Stops grew by
0.5 to 0.9 m. The launch aid rose from 7.5 to 7.8 m/s² to preserve the existing
two-second launch advantage with rotating wheels. The spin column used to be
inferred from force saturation. It now measures filtered tread speed relative
to the road. Shift counts match, though timing differs. Hot Hatch crosses
into third close to the five-second sample.

## Isolating the controllers

Run `./bin/test-parallel "dynamics wheels"`. The Boxer comparisons hold all
other hardware constant. With rear vectoring off, the same gravel launches
as above gave these speeds at 180 ticks.

| Tier and gravel axle | Fixed 41% front | Active centre |
| --- | ---: | ---: |
| SPORT front | 12.73 | 14.26 |
| SPORT rear | 10.14 | 11.67 |
| SIM front | 7.23 | 10.50 |
| SIM rear | 4.35 | 8.56 |

For the mirrored SIM exits, start in second at 20 m/s, steer ±10% and hold
15% throttle for 120 ticks, then 60% for 60 ticks. The reference yaw rate is
forward speed times the tangent of wheel angle divided by wheelbase, below
the grip cap in this case. Fixed and centre-only drive both missed the target
by 0.145 rad/s. Rear vectoring reduced that to 0.123 rad/s with ±163 Nm of
transfer and less than 0.01 m/s change in forward speed. The test checks
shaft power and torque sums, the friction circle, over-rotation from an
initial 0.8 rad/s and cut-outs on braking, lift, shift and saturation.

## Wheel inertia and Arcade balance

Each vehicle file now sets its own effective inertia. These are handling
calibrations for the game. The comparison below uses the same four-wheel
solver, first with 1.2 kg·m² on every car and then with the individual values.
ARCADE starts from rest with full throttle and no launch bonus. For the stop,
start at 100 km/h and hold full brake until speed falls below 0.05 m/s.

| Car | kg·m² per wheel | 0–100 km/h in s, before → after | Stop in m, before → after |
| --- | ---: | ---: | ---: |
| Formula Kid | 0.52 | 3.22 → 3.10 | 25.58 → 24.52 |
| Open Wheeler | 0.85 | 2.96 → 2.95 | 24.09 → 23.73 |
| Tofu Runner | 0.85 | 4.17 → 4.12 | 25.76 → 25.60 |
| Muscle Monster | 1.50 | 3.16 → 3.18 | 25.84 → 25.93 |
| Cyber | 1.70 | 2.50 → 2.52 | 23.81 → 24.02 |
| Buckaroo | 2.65 | 4.16 → 4.22 | 27.40 → 27.66 |
| Baja Beast | 3.60 | 3.91 → 3.97 | 26.03 → 26.30 |

Run `./bin/test-parallel "fast arcade corners"` for the cornering trade-off.
Accelerate through the gears to 35 m/s, then hold full steering for two
seconds. Across the roster, easing to 20% throttle turns the direction of
travel 1.0–4.6° further. Full throttle earns 2.9–9.1 m/s more exit speed.
The checks also cover steering range, drift entry and catching a slide.
The tier's steering, grip, traction control and drift settings are unchanged.

## Local CPU time

The original solver comparison used uniform 1.2 kg·m² wheel inertia.
The report alternates full throttle and 50% throttle with 30% steering on a
480-tick cycle, using two of each car for 12,000 ticks each. The timed loop
includes the free-body integrator and excludes Box2D, track queries, AI
planning, graphics and audio. Runs alternated between revisions on the
same development machine.

| Command | Runs each | Baseline median | New median |
| --- | ---: | ---: | ---: |
| `luajit tests/handling_report.lua` | 5 | 0.435 s | 0.321 s |
| `luajit -joff tests/handling_report.lua` | 3 | 1.717 s | 2.295 s |

JIT timings varied across processes. With compilation disabled, the added
cost was about 0.048 ms per 12-car tick here. Phone frame time remains
unmeasured.
