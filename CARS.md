# Cars

Every car in SPPPD is one data file in `src/entities/vehicles/`. The file is a plain
table grouped into sections, with angles in degrees. It holds no code: no `require`,
no `math`, no functions. Because of that, the same format can one day come from
players. `src/entities/vehicles/schema.lua` checks a file, fills in whatever it leaves
out, and turns it into the spec that the physics, sound and drawing read.

## Adding a car

1. Copy `src/entities/vehicles/_template.lua` to `src/entities/vehicles/<id>.lua`.
   The template lists every field at its default.
2. Give it an `id` (letters, digits and `_`), a `name` (20 characters at most), a
   `class` and a `blurb`. Then delete every line you don't need to change: a field you
   leave out takes its default.
3. Add the id to `FILES` in `src/entities/garage.lua`. The garage shows the cars class
   by class, so where it goes in `FILES` only orders it among its own class.
4. Run `make car-stats` to measure the race setup's bars, then `make test`.

A mistake in a file stops the game at load with one message that names the car and
every bad field, for example:

```
car "my_car": chassis.mas isn't a field this section has; tyres.grip must be from 0.5 to 2, got 3
```

## Classes

`class` puts the car in a group. The garage shows the groups in this order, and the
car card names the group:

| Class | On the card |
| --- | --- |
| `hot_hatch` | HOT HATCH |
| `awd` | AWD MONSTER |
| `rwd` | RWD ROCKET |
| `american` | AMERICAN |
| `suv` | FAST SUV |
| `electric` | ELECTRIC |
| `supercar` | SUPERCAR |
| `offroad` | OFF ROAD |
| `formula` | FORMULA |
| `lightweight` | CORNER DEMON |
| `exotic` | EXOTIC |

## Fields

Defaults are what a field takes when the file leaves it out. "Worked out" means the
schema computes it from other fields.

### `chassis`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `mass` | 1400 | 200-6000 | kg. Heavier cars accelerate, brake and turn more slowly for the same grip. |
| `weightFront` | 0.52 | 0.3-0.7 | Share of the weight on the front axle. More at the front means stable and pushes wide; less means the tail is livelier. |
| `cgHeight` | 0.52 | 0.1-1.5 | m. A higher centre of gravity moves more weight on braking, lifting and cornering. |
| `wheelbase` | 2.65 | 1.5-5 | m. Longer is calmer, shorter turns in sooner. |
| `track` | 1.6 | 1-2.5 | m between the wheels across. Wider moves less weight from side to side. |
| `length`, `width` | 4.5, 1.85 | 2-8, 1-3 | m. The body's size on screen and in collisions. |
| `inertia` | worked out | 100-30000 | kg m². Yaw inertia. Left out, it comes from the size, the mass and the layout. |
| `layout` | `front` | front, mid, rear | Where the engine sits. `mid` keeps the mass near the middle, so the car rotates sooner. `rear` leaves the inertia alone and lets `weightFront` carry the character. |
| `inertiaScale` | worked out | 0.5-1.5 | Overrides what `layout` does to the inertia. |

### `suspension`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `rollBalance` | 0.55 | 0.2-0.8 | Share of the sideways weight transfer the front axle takes. Higher pushes wide (understeer); lower lets the tail go (oversteer). |

### `tyres`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `grip` | 1.1 | 0.5-2 | Friction coefficient of all four tyres. |
| `peakSlip` | 0.15 | 0.05-0.35 | Slip angle (rad) at peak grip. Lower is sharper and gives less warning. |
| `frontGrip`, `rearGrip` | worked out | 0.5-2 | Each axle's own grip, for staggered tyres. Set both and the car's overall `grip` becomes their average, weighed by `weightFront`. |
| `frontPeakSlip`, `rearPeakSlip` | worked out | 0.05-0.35 | Each axle's own peak slip angle. |
| `looseGrip` | 1 | 0.2-2.5 | Grip multiplier on grass and gravel. Off-roaders sit above 1. |
| `looseDrag` | 1 | 0-1 | Share of the off-road speed penalty the car pays. |

### `engine`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `curve` | `piston` | piston, turbo, motor | Torque shape. `turbo` has the same top end and peak power as `piston` with a fatter middle. `motor` is an electric motor: full torque from a standstill, then constant power. It needs `sound.cylinders = 0`. |
| `peakTorque` | 400 | 30-4000 | Nm at the peak of the curve. Peak power comes from this and `redline`. |
| `redline` | 7000 | 1500-25000 | rpm. |
| `idleRpm` | 900 | 0-4000 | rpm. |
| `engineBrake` | 900 | 0-6000 | N holding the car back off the throttle. |
| `spool` | 0 | 0-1.5 | s for a turbo to come on boost after the throttle goes down. Off boost it makes 65% of its torque. |

### `drivetrain`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `drive` | `RWD` | RWD, FWD, AWD | Which wheels are driven. |
| `awdFront` | 0.4 | 0.05-0.95 | AWD only: share of the drive to the front axle. |
| `gears` | { 3.6, 2.3, 1.7, 1.3, 1.03, 0.84 } | 0.2-8 each | 1 to 10 ratios, each taller (smaller) than the one before. |
| `finalDrive` | 3.6 | 1-10 | |
| `reverseGear` | 3.4 | 0.5-8 | |
| `diff` | `even` | even, open, lsd, locked | How an axle shares its drive between its wheels (see below). |
| `lsdLock` | 0.3 | 0-1 | How hard a limited-slip diff locks. |
| `efficiency` | 0.88 | 0.5-1 | Share of engine torque that reaches the wheels. |
| `wheelRadius` | 0.33 | 0.2-0.7 | m. |
| `shiftTime` | 0.11 | 0-1 | s with no drive during a shift. |

Diffs:

- **even:** each wheel gets half, whatever its grip. This is how every car drove before diffs existed.
- **open:** both wheels get only what the lighter one can take, so the inside wheel spins out of tight corners. Traction control brakes the spinning wheel and gives most of the drive back.
- **lsd:** on the gas, drive moves to the loaded outside wheel (`lsdLock` of it). That's more traction, and the power turns the car in. Off the gas it shares evenly (one-way), so a lift stays calm. On AWD it acts on the rear axle only.
- **locked:** both wheels turn together. The car resists turning off the power and shoves on with it. Suits trucks.

### `aero`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `dragArea` | 0.68 | 0.1-3 | Cd × A. Sets the top speed with the power. |
| `liftArea` | 0.15 | 0-5 | Downforce coefficient × A. More grip the faster the car goes. |
| `front` | `weightFront` | 0-1 | Share of the downforce on the front axle. Below `weightFront`, the car grows more stable as speed rises. |

### `brakes`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `brakeG` | 1.35 | 0.5-3 | Peak brake force as a multiple of the car's weight. |
| `bias` | 0.64 | 0.3-0.9 | Share of the braking on the front axle. |
| `handbrakeForce` | 9000 | 0-40000 | N on the rear wheels. |

### `steering`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `lock` | 34 | 10-60 | Degrees at full lock. |
| `speed` | 420 | 90-1200 | Degrees per second the wheels turn at a standstill. It slows with speed. |

### `boost`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `power` | 150000 | 0-500000 | W of push at 22 m/s. |
| `time` | 3 | 0.5-10 | Seconds of boost in a full tank. |
| `cooldown` | 10 | 1-60 | Seconds to fill the tank when not sliding. A slide fills it three times faster. |

### `handling`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `driftHold` | 2 | 0.2-8 | Seconds the gas holds a drift once the handbrake is let go, on ARCADE. |
| `driftAngle` | 1 | 0.5-1.5 | How wide a held drift runs, on top of a little extra for more power for the weight. |

### `sound`

These change the sound only.

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `cylinders` | 8 | 0-16 | 0 is electric. A rotary's rotors. |
| `turbos` | 0 | 0, 1, 2, 4 | |
| `supercharged` | false | | Blower whine. |
| `raceExhaust` | false | | A race engine's smooth wail, whatever the cylinders. |
| `rotary` | false | | Rotary pulses and brap. |
| `sequential` | false | | Two turbos: the small one alone low down, then both. |

### `looks`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `body` | `4wd_monster` | see below | Which car's drawing it wears. |
| `color` | { 0.8, 0.1, 0.1 } | 0-1 each | Default paint, as red, green, blue. |
| `exhaust` | `split`, `none` if electric | see below | The tailpipes, where boost blows its air out. |

Bodies: every car is drawn by hand from above, and its drawing goes by the car's id:
hot_hatch, 4wd_monster, rocket, muscle_monster, samurai, big_bull, cyber, wedge,
quad_turbo, baja_beast, open_wheeler, formula_kid, smiley, tofu_runner, apex. The
drawings are in `src/render/car_plans.lua`; a new car can wear any of them.

Exhausts: `none`, `center` (one in the middle), `corner` (one at a rear corner),
`split` (one each side), `quad` (two each side).

## Shaping a car's handling

- **Understeer (pushes wide):** more `weightFront`, a higher `rollBalance`, less
  `frontGrip` than `rearGrip`, a `locked` diff.
- **Oversteer (tail out):** less `weightFront`, a lower `rollBalance`, more power on
  an `lsd`, a `mid` layout.
- **Stable at speed:** `aero.front` below `weightFront`, with real `liftArea`.
- **Drift car:** RWD, `lsd`, light, a long `driftHold` and a `driftAngle` above 1.
- **Measure, don't guess.** Grip is what sets lap times. After a change, run
  `make car-stats` and look at the five bars, then drive the car.
