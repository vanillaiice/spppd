# How SPPPD cars move

Why can the engine race while the car barely accelerates? The engine turns
the wheels. The tyres push against the road. If the tread moves much faster
than the road beneath it, more torque can spin the wheel faster while the
car gains very little speed. The spinning wheel also feeds its speed back
to the engine, so you hear the revs rise.

SPPPD models one rigid car body moving in a plane and four wheels that can
rotate independently. The game calculates tyre forces, load transfer and
drivetrain behaviour in Lua. LÖVE's Box2D world moves the body and resolves
collisions. Pitch and roll affect handling through calculated wheel loads.
There are no four separate suspension bodies bouncing in a 3D world.

## Follow one physics tick

The simulation runs at **120 Hz**. At 60 frames per second, a typical frame
contains two physics ticks. The renderer interpolates between the last two
poses so the car can move smoothly at other frame rates too.

| Where to look | What happens |
| --- | --- |
| [Race manager](../src/race_manager.lua) | Accumulates elapsed time and advances the race in fixed steps of 1/120 s. |
| [Race](../src/sim/race.lua) | Updates drivers, steps the cars, advances the shared world, then reads back the new poses. |
| [Car](../src/entities/car.lua) | Samples the surface under each wheel and converts body velocity to forward and sideways speeds. Remote cars get their motion from the network. |
| [Dynamics](../src/sim/dynamics.lua) | Resolves inputs, steering, assists and wheel loads. Calls the engine and wheel models, then sums forces and turning moments. |
| [Car](../src/entities/car.lua) | Rotates the result into world coordinates and applies force and torque to the body before the world advances. |

Start at `Car:step` to see the boundary. The key call is
`dynamics.step(model, input, vx, vy, r, dt)`. It updates the model in place
and returns forward force, sideways force and yaw moment. **Yaw** is the
car turning around its vertical axis.

Inside the model, positive x points forward, positive y points right and
positive yaw turns right. Distances are metres, speeds are m/s and angular
speeds are radians/s. [Config](../src/config.lua) sets 12 world pixels per
metre. The car adapter multiplies force by 12 and torque by 12² because
torque also includes a lever arm.

## From throttle to wheel torque

A [car file](../src/entities/vehicles/boxer.lua) describes the hardware.
The [vehicle schema](../src/entities/vehicles/schema.lua) fills in defaults
and calls [engine.build](../src/sim/engine.lua). The resulting specification
holds values such as the torque curve, ratios and tyre radius.
`dynamics.new` creates the changing state for one car, including RPM,
turbo spool, the selected gear and four wheel speeds.

### How the wheels set engine speed

`wheels.shaft` averages the left and right wheel speeds on each axle, then
weights the two axles by the nominal front drive share. A rear-drive car
therefore follows its rear wheels. For AWD the nominal split stays fixed
in this calculation even when the controller redistributes torque.

For a forward gear with the clutch engaged, the target speed is

```text
overall ratio = gear ratio × final drive
coupled RPM   = |shaft speed in rad/s| × overall ratio × 60 / (2π)
```

Take BOXER in third at 90 km/h. With no slip, its tyres roll at 25 m/s.
Divide by the 0.33 m radius to get 75.76 rad/s. Third gear and the final
drive multiply that by 1.60 × 3.90, giving about **4,514 RPM**.

Two details explain what you hear in a race.

- `engine.run` eases RPM towards its target. Clutch slip lets a combustion
  engine rev above the coupled speed when launching. An electric motor
  uses coupled speed directly for its torque calculation.
- The automatic gearbox estimates shift points from forward road speed.
  A spinning tyre can raise engine RPM without immediately triggering an
  upshift. Drive torque cuts out briefly during a shift.

### How the engine turns the wheels

The engine samples a torque curve at a fraction of redline. Throttle scales
the result. On a turbo car, pressure takes time to build, so flooring it
after a lift can give less torque than holding the same pedal position.
Anti-lag keeps some spool through a lift.

For ordinary forward acceleration, `K.drive` computes

```text
wheel torque before splitting = engine torque × overall ratio × driveline efficiency
```

If BOXER is making 400 N·m in third, that gives 400 × 6.24 × 0.88 ≈
**2,196 N·m** across the driven wheels. At its nominal 41% front split,
about 900 N·m goes to the front axle. How much of that turns into forward
force depends on the tyres. Lifting the throttle in gear sends negative torque
through the same ratio as engine braking: `engine.braking` gives the engine's drag
at the crank, so first gear holds the car back far harder than sixth. It fades out
over the first 10% of the pedal.

## What each tyre feels

The wheels are ordered **front left, front right, rear left, rear right**.
The outside wheels travel farther through a corner. For a wheel at position
`(x, y)` relative to the centre of mass, dynamics first computes

```text
forward speed  = vx − yaw rate × y
sideways speed = vy + yaw rate × x
```

For the front wheels it then rotates those speeds into the direction the
tyre points. This matters when the driver countersteers. The car can be
moving sideways while its front tyres point nearly along their own paths.

### Slip and wheel inertia

[Wheels](../src/sim/wheels.lua) compares tread speed with the forward
speed of the contact patch along the road.

```text
tread speed = wheel angular speed × radius
slip ratio  = (tread speed − road speed) / max(3, |road speed|, |tread speed|)
```

The 3 m/s floor keeps the ratio stable near rest. Rolling forward at 40 m/s
with tread speed 38 m/s gives **−5% slip**. The tyre is braking even though
it is still rotating. A fully locked wheel at that speed gives −100%.

Wheel inertia measures how hard it is to change the wheel's rotation.
Drive torque spins it up, the brakes slow it down and the road pushes back
through the contact patch. For the same net torque, doubling inertia halves
angular acceleration. The solver estimates the free tread speed, then
solves for road force and final tread speed together. This keeps the wheel
from bouncing between too fast and too slow near rolling speed.

### Why braking changes steering

Each contact has a limited force budget. Braking transfers load towards the
front and cornering transfers load towards the outside. Downforce adds
load as speed rises. Surface, compound and load sensitivity all affect how
much force that load buys.

The model estimates sideways demand from the tyre's slip angle, the angle
between where it points and where it travels. Once the wheel solver finds
longitudinal force, the remaining sideways force is bounded by

```text
sideways force available ≤ √max(0, force limit² − longitudinal force²)
```

A tyre with a 5,000 N limit using 4,000 N for braking has at most 3,000 N
left for cornering. Sliding can reduce that further. This is why easing
off the brake can help the front tyres turn the car into a bend.

## Differentials and AWD

`wheels.allocate` splits drive torque across the axles and then between
left and right. The differential determines what happens when the wheels
want to turn at different speeds.

| Setting | Behaviour |
| --- | --- |
| `open` | Equal axle-side torque lets an unloaded wheel spin up freely. |
| `even` | Equal split with extra braking to rein in excessive driven-wheel slip. |
| `lsd` | Under power, a limited-slip clutch transfers torque when a speed difference exceeds what the wheels' different paths explain. |
| `locked` | Both wheels on the driven axle must turn together. They scrub through tight corners because their paths differ in length. |

On equipped cars, [AWD](../src/sim/awd.lua) adds two controls. BOXER is
a useful example.

- **Centre coupling** compares front and rear slip and remaining grip.
  If the rear tyres spin on gravel while the fronts still grip asphalt,
  the controller can move torque forward. Transfer capacity, rate and
  front-share limits prevent an instant jump to all-front drive.
- **Rear torque vectoring** compares actual yaw with the turn requested
  by steering. In a right turn, driving the left rear harder can help the
  nose turn right. The receiving tyre needs grip to spare. Braking,
  drifting and stability intervention disable the transfer.

Moving torque to a faster wheel can increase power because power equals
torque times angular speed. `awd.budget` scales the outputs down if an
active transfer would exceed available shaft power.

## Handling modes and feedback

Arcade, Sport and Sim share the wheel solver. The tier tables in
[modes.lua](../src/sim/modes.lua) change how much help surrounds it.

- **Traction control** trims drive at a wheel that risks spinning.
- **ABS** reduces brake demand to keep a tyre rolling.
- **Stability control** compares actual and requested yaw. The game can
  apply a corrective turning moment directly and reduce throttle.

Arcade adds steering and drift assistance while the tyres still share
their grip between braking, turning and acceleration. Sport retains ABS
and traction control with less stability help. Sim turns traction and
stability control off and keeps ABS, except on the racing cars. Car hardware such as BOXER's centre coupling still works.

After the tyre forces rotate back into the car frame, each wheel contributes
`x × Fy − y × Fx` to the yaw moment. Dynamics also accounts for drag,
boost and handling assists before returning the totals to the car.

The [camera and sound cues](../src/speed_cues.lua), [car effects](../src/render/car_view.lua)
and [audio mixer](../src/audio.lua) read the resulting state. For example,
`w.spin` is a smoothed tread speed difference in m/s. Under heavy braking
at speed it drives light asphalt marks and tyre scrub. A locked tyre can
leave a darker mark and smoke. The solver uses `w.slipRatio` for slip
feedback, so changing the appearance of a mark leaves braking distance alone.

## Try it yourself

Run this from the repository root with LuaJIT. The [test harness](../tests/free_body.lua)
runs the same dynamics with a simple body integrator, without a window,
track or collisions. Start BOXER at 48 m/s and brake for half a second.

```sh
luajit - <<'LUA'
local body = require("tests.free_body")
local boxer = require("src.entities.garage").byId("boxer")
for _, tier in ipairs({"arcade", "sim"}) do
  local car = body.sim(boxer, tier)
  car.vx = 48
  for tick = 1, 60 do
    car:step(body.input({brake = 1}))
  end
  local w = car.c.wheels
  print(string.format("%s  %.1f m/s  front %.1f%%  rear %.1f%%",
    tier, car.vx, 100 * w[1].slipRatio, 100 * w[3].slipRatio))
end
LUA
```

| Mode | Speed after 0.5 s | Front left slip | Rear left slip |
| --- | ---: | ---: | ---: |
| Arcade | 39.4 m/s | −5.5% | −6.4% |
| Sim | 41.2 m/s | −5.8% | −7.9% |

ABS keeps every wheel rolling a little slower than the road, near the slip where
the tyre grips best. Try changing `brake = 1` to `brake = 0.25` and watch the slip
shrink. The modes also differ in brake strength, grip and load transfer, so the
speed difference alone cannot isolate one of them.

For live experiments, run `SPPPD_CAR=boxer make physics`. See the
[physics bench](../CARS.md#the-physics-bench) for controls,
[handling checks](../tests/handling.md) for repeatable comparisons and
[ARCHITECTURE.md](../ARCHITECTURE.md) for the rest of the game.
