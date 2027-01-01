# How to: physics and handling

[ARCHITECTURE.md, section 6](../../ARCHITECTURE.md#6-the-vehicle-model) says what the model
does, and [PHYSICS.md](../PHYSICS.md) teaches the theory with worked numbers. This is how to
change it. For one car's handling, start with [cars](cars.md): most fixes belong there.

| File | What it's for |
| --- | --- |
| `src/sim/dynamics.lua` | One step of one car: `dynamics.step`, and `SURFACES`, the grip and drag of grass and gravel |
| `src/sim/constants.lua` | `K`, the numbers every car shares, each with why it's that |
| `src/sim/modes.lua` | ARCADE, SPORT and SIM, and the electronics each car comes with |
| `src/sim/ecu.lua` | Traction control, ABS and stability control |
| `src/sim/helpers.lua` | Turn help and the springs that hold a drift |
| `src/sim/engine.lua` | Torque, turbo, revs, limiter, engine braking |
| `src/sim/wheels.lua`, `awd.lua` | Wheel spin, and splitting drive between wheels |

## Pick the right place first

| You want | Change |
| --- | --- |
| One car to slide more, grip more, turn faster | Its file in `src/entities/vehicles/` |
| One car's electronics on one mode | `ecu = { sport = { esc = 0.5 } }` in its file |
| Every tame, sporty, sharp or racing car | `modes.PRESETS` |
| ARCADE, SPORT or SIM as a whole | `modes.PROFILES` |
| How the model itself behaves | `constants.lua`, then `dynamics.lua` |

Work down the list only when the row above can't do it. A change in the last two moves 24 cars,
and what helps one hurts another.

## What a step does

120 times a second, `dynamics.step(c, input, vx, vy, r, dt)` takes the car's speed forward,
sideways and turning, and returns two forces and a twist. Box2D moves the body with them and
handles contact. Nothing else.

1. Boost, drift state and the steering angle.
2. Pedals: reverse, burnouts, the handbrake.
3. The slide angle `beta`, then the help: turn, stability, drift springs.
4. Load on each wheel, from weight, last step's acceleration and downforce.
5. For each wheel: how it moves over the ground, how much grip it has, how much is asked.
6. Engine and gearbox, drive split to the wheels, brakes.
7. Tyre forces, sideways and lengthways sharing one limit. Drag.
8. Acceleration, smoothed, kept for the next step's load.

Units are metres, seconds, newtons and radians. In the car's own frame +x is forward and +y is
the driver's right. Wheels are 1 front left, 2 front right, 3 rear left, 4 rear right.

## Tune by driving

    SPPPD_CAR=boxer SPPPD_TRACK=mirage make physics

The AI laps while you change numbers.

1. F2 takes the wheel, F4 speeds time up, F8 hides the line.
2. Pick a page: the car's fields, TIER (the mode), CORE and ENGINE CORE (`K`).
3. Change one number. F3 swaps between saved (A) and yours (B), each with its own best lap.
4. F6 saves. The car's changes go into its file. TIER and CORE go to `physics_tuning.txt` in
   the save folder (`~/.local/share/love/spppd/`), for you to copy over.

Change one thing at a time, and drive it with what players use: keys, pad and touch feel
different.

## Find out why a car did something

1. `make run-log`, and press F9 when it feels right, F10 when it doesn't.
2. `make drift-report` lists every slide: speed, angle, inputs, how it ended.
3. `make replay` plays it back. Space pauses, the arrows seek, 1 to 4 set the speed.
4. `make racelog-art ART=slide` draws the lap coloured by slide angle.
5. `make swap` puts the same hands on every car: is it the car, or the driver?

All of them take `LOG=<file>`, or the newest.

`make replay LOG=<file>` uses the commit stored in the log, or the release tag
for a log that only stores the game version. Run it from the current checkout.
For a before-and-after capture, run the same log with `REF=v5.4.0` and
`REF=v5.5.0`. Use `REF=working-tree` to try local changes. The replay viewer
first shipped in v5.4.0.

## Measure without a window

`tests/free_body.lua` runs a car in plain LuaJIT, on flat ground, with no LÖVE. Save this as
`/tmp/coast.lua` and run `luajit /tmp/coast.lua` from the repository:

```lua
package.path = "./?.lua;" .. package.path
local body = require("tests.free_body")
local garage = require("src.entities.garage")
for _, spec in ipairs(garage) do
  local s = body.sim(spec, "arcade")
  s.vx = 30                                      -- m/s
  for _ = 1, 360 do s:step(body.input()) end     -- 3 s, off the gas
  print(spec.id, string.format("%.1f km/h", s.vx * 3.6))
end
```

`body.input({ throttle = 1, steer = 0.3 })` sets the hands, and `s.c` is the model (`s.c.rpm`,
`s.c.gear`, `s.c.wheels[1].spin`). Run it before and after a change. `luajit
tests/handling_report.lua` prints a fuller table, and `make identity` says how much of each car's
character the modes leave.

## A new mode field

COAST: how hard the engine holds the car back off the gas, gentler on ARCADE.

1. `src/sim/modes.lua`, in `NEUTRAL`: `coast = 1`. That's the value that changes nothing, and
   every mode that doesn't set it gets it.
2. In `ARCADE`: `coast = 0.6`.
3. Describe it in the comment above, with the others.
4. Read it where it acts, from `c.assist`. In `dynamics.lua`:

   ```lua
   if not c.reverse then drag = engine.braking(c, vx, pedal) * ratio * c.assist.coast * (shaft < 0 and -1 or 1) end
   ```

5. Run the snippet above: after 3 s off the gas from 108 km/h, SMILEY was doing 98.7 on ARCADE
   and 95.8 on SPORT.
6. `make car-stats`, or the "car stats" test fails: the bars in the menu are measured.

To let each car set it for itself, add it to `modes.ECU_FIELDS` with its limits.

## A new constant

Put it in `constants.lua` as `K.NAME`, with a comment saying what it does and how you picked it,
and read `K.NAME`. Don't make a `local` for it at the top of `dynamics.lua`: `dynamics.step` is
at Lua's limit of outside locals (upvalues), and one more is a compile error. As `K`, the bench can
change it live.

## Before you call it done

- `make car-stats`, then `make test-full`: every car, every track, both ways round.
- `luajit tests/handling_report.lua` against `tests/handling.md`.
- Drive a front, a rear and a four-wheel-drive car, on ARCADE and SIM.
- Race the AI. It drives the same model, so more grip for you is more for them.
- Lap boards hold laps driven on the old handling. Say so if a change makes cars faster.

## When it goes wrong

| What you see | Usually |
| --- | --- |
| The car shakes or flies off | A force that grows with its own result. Lower it, or bring it in with speed |
| It's fine at speed and odd at a crawl | A division by speed. See how the others use `max(abs(vx), 1)` |
| `nan` on screen | Print each value in turn until one is `nan`. `x ~= x` is only true for it |
| It works for you and the AI crashes | The AI drives `modes.forAI`, without the car's map, and SIM races on `full` |
| A constant changes nothing | Some are read once, as the car is built. Restart |
| A test about one car fails | Read its message: most say which figure moved and what it was |
