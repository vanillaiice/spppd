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
   Its blurb in French goes in `src/text/fr.lua`, under `blurb`.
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
| `gt` | GT |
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
| `inertia` | worked out | 100-30000 | kg m². Yaw inertia. Left out, it's 1.05 × mass × (length² + width²) / 12, times what the layout does. Real road cars measure near 0.85 of that box; the game's carry a little more by choice. |
| `layout` | `front` | front, mid, rear | Where the engine sits. `mid` keeps the mass near the middle, so the car rotates sooner. `rear` leaves the inertia alone and lets `weightFront` carry the character. |
| `inertiaScale` | worked out | 0.5-1.5 | How far the mass is spread from the middle, overriding what `layout` does to the inertia: lower turns in sooner. |

### `suspension`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `rollBalance` | 0.55 | 0.2-0.8 | The front axle's share of the roll stiffness (springs and anti-roll bars), so of the sideways weight transfer. Higher pushes wide (understeer); lower lets the tail go (oversteer). |

### `tyres`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `compound` | `street` | see below | The tyres. Sets `grip`, `peakSlip`, `looseGrip` and `looseDrag`, unless the file gives its own. |
| `grip` | the compound's | 0.5-2 | Friction coefficient of all four tyres. |
| `peakSlip` | the compound's | 0.05-0.35 | Slip angle (rad) at peak grip. Lower is sharper and gives less warning. |
| `frontGrip`, `rearGrip` | worked out | 0.5-2 | Each axle's own grip, for staggered tyres. Set both and the car's overall `grip` becomes their average, weighed by `weightFront`. |
| `frontPeakSlip`, `rearPeakSlip` | worked out | 0.05-0.35 | Each axle's own peak slip angle. |
| `looseGrip` | the compound's | 0.2-2.5 | Grip multiplier on grass and gravel. Off-roaders sit above 1. |
| `looseDrag` | the compound's | 0-1 | Share of the off-road speed penalty the car pays. |

Compounds (`schema.TYRES`):

| Compound | grip | peakSlip | looseGrip | looseDrag |
| --- | --- | --- | --- | --- |
| `street` | 1.1 | 0.15 | 1 | 1 |
| `sport` | 1.22 | 0.15 | 1 | 0.85 |
| `semi` | 1.28 | 0.14 | 1 | 0.85 |
| `slick` | 1.3 | 0.12 | 1 | 1 |
| `allterrain` | 1.2 | 0.15 | 1.2 | 0.7 |
| `offroad` | 1.18 | 0.15 | 1.6 | 0.6 |

Pick the compound, then trim a car's own balance with the fields above: most cars
in the garage run a little stagger, more grip at the back than the front.

### `engine`

The engine as it's built. Everything else about it is worked out from these by
`src/sim/engine.lua`, and the physics and the sound both read the result, so what's
heard is what pulls.

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `type` | `v` | inline, v, flat, rotary, electric | How the cylinders sit. `flat` is a boxer. `electric` is a motor: full torque from a standstill, then constant power, no gears to hear and no pipes; it takes none of the other fields but `peakTorque`, `redline` and `speaker`. |
| `cylinders` | 8 | 3-16, rotors 1-4 | An inline has at most 6; a V or a boxer an even number. A rotary's are its rotors. |
| `crank` | `cross` | cross, flat | V8s only. A cross-plane crank fires each bank unevenly, the burble; a flat-plane one evenly, the scream. |
| `displacement` | 5 | 0.5-10 | Litres. A bigger engine holds the car back harder off the throttle. |
| `aspiration` | `na` | na, turbo, supercharged, twincharged | `turbo` has a fatter middle once it's on boost, after a lag. `supercharged` fills the low end at once. `twincharged` has both: flat nearly all the way. |
| `turbos` | 1 | 1, 2, 4 | Turbo only. How many, for the sound. |
| `turboSize` | 0.5 | 0-1 | Turbo only. 0 is small and quick: boost low in the revs and 0.1 s of lag. 1 is big: boost later and 0.35 s of lag. |
| `sequential` | false | | Turbo only, with two: the small one alone low down, then both. |
| `boostBar` | a guess | 0.1-4 | Turbo or blower. The real car's peak boost in bar, for the dash's boost gauge only: it changes nothing in how the car drives or sounds. Left out, the gauge guesses from `turboSize` (0.7-1.5 bar, 2.5 for a race engine), 0.6 for a blower, 1.4 twincharged. |
| `race` | false | | A race engine: it idles high, wails rather than rumbles, and its light internals spin freely, so it holds the car back half as much. |
| `speaker` | false | | Electric only: it plays a made-up two-litre four through speakers, over a little of the motor's whine, and drives as that engine would: its torque curve, tick-over, clutch and limiter, through whatever gears it's given, torque cut and all. |
| `headers` | the engine's own | equal, unequal | Piston engines only. `unequal`: one bank's pulses reach the pipe late and weaker, a rumble under the firing. Left out, the engine's own: a boxer four keeps a slight lag. A boxer six fires evenly with the other bank's pulses a bit weaker; an inline six is dead even. |
| `note` | `plain` | muffled, plain, howl | Piston engines only. `muffled` turns the short pipes and the rasp down before the saturation, and is quieter. `howl` rings the short pipes harder and the firing's harmonics near 1.3-2.4 kHz after the saturation: strident and metallic. |
| `lope` | 0 | 0-1 | Piston engines only. A big cam's lumpy idle: now and then a cylinder barely lights and the next hits hard. Full at tick-over, half as much low down on the gas. |
| `crackle` | 0 | 0-1 | Pops and bangs out of the tailpipes, seen and heard, after a lift from above 55% of the redline, for 1.3 s, up to 11 a second at 1. A hard upshift bangs too. Electric only with `speaker`. |
| `cam` | `fixed` | fixed, switch | Piston engines only, not a rotary, and not with a turbo or supercharger. `switch`: a mild cam that's soft up top, then past 69% of the redline a wild one, with a step in the pull and its own harder, howling note. Peak power still comes from `peakTorque` and `redline`. |
| `flywheel` | `stock` | light, stock, heavy | How quickly the engine revs free, at the lights or in a burnout: x1.5, x1 and x0.65. No effect in gear, so none on lap times. Electric only with `speaker`. |
| `whistle` | 0.5 | 0-1 | Turbo only. How loud the turbo is: each 0.5 either way is 6 dB, its blow-off half as much. Capped at full volume. |
| `blowoff` | by build | valve, flutter, none | Turbo only. Left out: `none` for a race engine, `flutter` for a sequential pair, otherwise `valve`. |
| `antilag` | false | | Turbo only. The turbo holds 85% of its spool off the throttle, so the pull comes back sooner. It never blows off; it bangs while the foot's off, which pairs well with `crackle`. |
| `peakTorque` | 400 | 30-4000 | Nm at the peak of the curve, on full boost. Peak power comes from this and `redline`. |
| `redline` | 7000 | 1500-25000 | rpm. |

Worked out from them:

- **Torque curve:** one shape per aspiration, all with the same top end, so the same peak power for the same `peakTorque` and `redline`. A turbo's low end moves up the revs with its size.
- **Turbo lag:** 0.1 s plus 0.25 s times `turboSize`. Off boost a turbo engine makes 65% of its torque. The pressure builds with the throttle and the revs, drops on a lift and while a gear goes in, and is what the whistle and the blow-off follow.
- **Tick-over:** 13% of the redline, from 700 to 1100 rpm; 20% for a race engine; none for a motor.
- **Engine braking:** 900 N from a 2-litre engine, growing with the litres to the power 0.3 (a rotary's count double, a race engine's half as much). A motor's regeneration matches a 2-litre engine.
### `drivetrain`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `drive` | `RWD` | RWD, FWD, AWD | Which wheels are driven. |
| `awdFront` | 0.4 | 0.05-0.95 | AWD only: share of the drive to the front axle. |
| `wheelInertia` | 1.2 | 0.3-8 | Effective kg·m² per wheel, including its share of rotating hardware. |
| `centreTorque` | 0 | 0-5000 | Nm available to move between axles. Positive fits an active centre on AWD. Zero keeps the fixed split. |
| `centreMin`, `centreMax` | 0.05, 0.95 | 0.05-0.95 | Front share limits on active AWD. They must include `awdFront`. |
| `centreRate` | 2 | 0.1-10 | Maximum change in front share per second on active AWD. |
| `vectorTorque` | 0 | 0-2000 | Rated Nm transferable between the rear shafts. Positive fits a vectoring unit on AWD with an unlocked rear axle. |
| `vectorStrength` | 0 | 0-1 | Fraction of that rating enabled. A positive setting requires the unit. Zero turns it off. |
| `gears` | { 3.6, 2.3, 1.7, 1.3, 1.03, 0.84 } | 0.2-8 each | 1 to 10 ratios, each taller (smaller) than the one before. |
| `finalDrive` | 3.6 | 1-10 | |
| `reverseGear` | 3.4 | 0.5-8 | |
| `diff` | `even` | even, open, lsd, locked | How an axle shares its drive between its wheels (see below). |
| `lsdLock` | 0.3 | 0-1 | How hard a limited-slip diff locks. |
| `efficiency` | 0.88 | 0.5-1 | Share of engine torque that reaches the wheels. |
| `wheelRadius` | 0.33 | 0.2-0.7 | m. |
| `shiftTime` | 0.11 | 0-1 | s with no drive during a shift. |

Wheel inertia controls how quickly the tyre spins up under power and slows
under braking. To compare cars at different wheel sizes, divide inertia by
`wheelRadius²` to get the equivalent moving mass in kg per wheel. A useful
starting point for this roster is about 3% of chassis mass across all four
wheels. Larger off-road tyres need more inertia to reach that share because
their radius is greater. Adjust for the wheels and hardware
the car carries. Check launches, braking and corner exits in ARCADE and SPORT.
The same hardware applies to every handling tier.

The selected diff acts on the driven axle, or the rear axle for AWD. The
AWD front shafts share torque equally.

- **even** splits torque equally with a speed governor on each spinning output.
- **open** gives equal torque to independent shafts. A light wheel can spin up
  to the engine limiter and cost both wheels drive.
- **lsd** moves torque from the faster shaft to the slower one under power.
  The difference in the paths through a turn is allowed for. `lsdLock` sets
  the transfer limit as a fraction of half the axle torque.
- **locked** holds both wheels at one speed. They scrub in tight turns.

BOXER is the trial car. Its centre can move up to 1200 Nm, from a nominal
41% front to between 24% and 68%. Its separate rear unit can transfer up to
80% of 420 Nm. Compare it with the fixed AWD of 4WD MONSTER. In the bench,
set `centreTorque` to zero for fixed drive and `vectorStrength` to zero for
no rear intervention. Each works without the other, even in SIM. The tier's
`vector` setting still controls inside-wheel braking.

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
| `bias` | 0.64 | 0.3-0.9 | Share of the braking on the front axle. A nose-heavy car stops shortest at 0.75-0.8, a mid- or rear-engined one at 0.6-0.65. Too far back wastes the front tyres; too far forward locks them early. |
| `handbrake` | 0.65 | 0-1.5 | Force on the rear wheels, as a multiple of the car's weight. |

### `steering`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `lock` | 34 | 10-60 | Degrees at full lock. |
| `speed` | 420 | 90-1200 | Degrees per second the wheels turn at a standstill. It slows with speed. |

### `boost`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `push` | 0.5 | 0-1.5 | g it pushes the car with, whatever it weighs. |
| `time` | 3 | 0.5-10 | Seconds of boost in a full tank. |
| `cooldown` | 10 | 1-60 | Seconds to fill the tank when not sliding. A slide fills it three times faster. |

### `handling`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `driftHold` | 2 | 0.2-8 | Seconds the gas holds a drift once the handbrake is let go, on ARCADE, and how far a drift carries the car round. How far stability control lets the tail out is the `ecu` map's. |
| `driftAngle` | 1 | 0.5-1.5 | How wide a held drift runs, on top of a little extra for more power for the weight. |

### `ecu`

The car's electronics on each handling mode: what a drive-mode button changes on
a real car. The game's own rules for a mode (its grip, the turn help, the drift
help) are the same for every car; these are the car's. A car picks a preset and
may change any value on any mode:

```lua
ecu = { preset = "sharp", sport = { escSlide = 10 }, sim = { blip = true } },
```

| Preset | For | ARCADE | SPORT | SIM |
| --- | --- | --- | --- | --- |
| `nanny` | Hot hatches, family AWD, SUVs, off-roaders | Catches the tail at 3.5° | At 7°, pushes an understeering car round a little | No TC or ESC; ABS |
| `road` | Front-engined sports cars, rally AWD, AWD supercars | At 6°, TC lets a rear-drive tail out a little | At 9° | Same, sharper throttle |
| `sharp` | Mid- and rear-engined cars, big-power rear drive | At 7.5°, more tail on the gas | At 11°, lighter aids | Same, sharper throttle |
| `race` | Single-seaters | At 7° | At 11°, lighter aids | No ABS either |

Left out, the preset goes by the car: front and all-wheel drive get `nanny`
(all-wheel drive past 280 W/kg gets `road`), rear drive `road`, or `sharp` with
the engine behind the driver or past 280 W/kg, and the `formula` class `race`.

| Field | Range | What it does |
| --- | --- | --- |
| `tc` | 0-1 | How much of the wheelspin traction control trims. |
| `tcSlide` | 0-1 | Share of traction control a rear-drive car goes without in a corner until the tail is out a few degrees. |
| `esc` | 0-2 | How hard stability control catches a slide. ARCADE keeps 0.7 on every preset: weaker, light cars snap. |
| `escSlide` | 2-30 | Degrees the tail may get out before stability control catches it. The main difference between presets. |
| `escUnder` | 0-1 | Share of stability control's push on an understeering car. |
| `abs` | 0-1 | How much of a locking wheel's braking ABS lets off. |
| `blip` | true/false | The car rev-matches a manual downshift (a twin-clutch or automatic box), so it never drags the driven wheels. |
| `throttle` | soft, linear, sharp | How much power part pedal gives. Only a person's pedal: never the AI's or AUTO GAS's. |
| `steering` | 0.5-2 | How fast the wheel turns, against the car's own `steering.speed`. |
| `drift` | 0-1 | Share of ARCADE's held handbrake drift (SPORT: nanny 0.6, road 0.5, sharp 0.4, race 0.3). More holds a handbrake slide steadier at the car's own angle; less lets it swing. |

The AI drives each mode on the mode's own map, not the car's. The car card's
CONTROL bar shows how forgiving the car is on the driver's mode, from EASY to
EXPERT (`make car-stats` measures it with clumsy hands).

### `looks`

| Field | Default | Range | What it does |
| --- | --- | --- | --- |
| `body` | `4wd_monster` | see below | Which car's drawing it wears. |
| `color` | { 0.8, 0.1, 0.1 } | 0-1 each | Default paint, as red, green, blue. |
| `exhaust` | `split`, `none` if electric | see below | The tailpipes, where boost blows its air out. |

Bodies: every car is drawn by hand from above, and its drawing goes by the car's id:
hot_hatch, 4wd_monster, rocket, muscle_monster, samurai, big_bull, cyber, wedge,
quad_turbo, baja_beast, open_wheeler, formula_kid, smiley, tofu_runner, apex,
six_shooter, boxer, tartan, screamer, killer_b, buckaroo, zapper, kaiju, zigzag. The
drawings are in `src/render/car_plans.lua`; a new car can wear any of them.

Exhausts: `none`, `center` (one in the middle), `corner` (one at a rear corner),
`split` (one each side), `quad` (two each side).

## Tuning

A player's tune is a table of the same sections and fields as a car file, limited to
`schema.TUNABLE`:

| Section | Fields |
| --- | --- |
| `drivetrain` | `gears`, `finalDrive`, `lsdLock`, `awdFront` (active centre), `vectorStrength` (rear vectoring unit) |
| `suspension` | `rollBalance` |
| `brakes` | `bias` |
| `aero` | `liftArea`, `front` |
| `tyres` | `compound` |
| `engine` | `turboSize` (turbo engines only) |

`garage.tuned(id, tune)` builds the car file again with the tune on top
(`schema.define(data, tune)`), so whatever is worked out from a tuned field follows:
a smaller turbo also lags less and makes its boost sooner. The same checks and ranges
apply as to a file. Another compound keeps the car's own trim: each grip the file
sets moves by the ratio of the two compounds' grips, and the new tyres' off-road
manners replace the old. No screen offers tuning yet, and a tuned car's stat bars
are still the stock car's.

The factory file describes stock equipment. Inertia, ratings, centre limits
and rate belong to the author. Players can move `awdFront` within the fitted
limits and reduce `vectorStrength` from its installed value to zero. A tune
cannot fit hardware. Omitting a field restores the equipment default.
`garage.tuned(id)` returns stock. Neither call writes a car file.

A future setup save should contain a format version, stable car ID, equipment
IDs and sparse overrides. Resolve equipment first, then validate overrides
again on load and after any equipment change. Report incompatible fields and
keep the saved setup intact. There is no inventory or setup save yet.

## Shaping a car's handling

- **Understeer (pushes wide):** more `weightFront`, a higher `rollBalance`, less
  `frontGrip` than `rearGrip`, a `locked` diff.
- **Oversteer (tail out):** less `weightFront`, a lower `rollBalance`, more power on
  an `lsd`, a `mid` layout.
- **Stable at speed:** `aero.front` below `weightFront`, with real `liftArea`.
- **Drift car:** RWD, `lsd`, light, a long `driftHold` and a `driftAngle` above 1.
- **Measure, don't guess.** Grip is what sets lap times. After a change, run
  `make car-stats` and look at the five bars, then drive the car.

## The physics bench

`make physics` opens a bench where the AI laps a track in one car while you change it.
SPPPD_CAR and SPPPD_TRACK set what it opens with.

- **SETUP:** the track, the car, the handling tier, and the controls the AI drives
  with. PAD is analogue, KEYS is digital, and TOUCH BUTTONS adds the arrows' steering
  rate. AUTO GAS can be on with any of them. The SETUP page also sets the AI's skill,
  and whether the dynamics see the driver as the AI. That second setting matters
  because a person's hands get the weight-shift kicks and the AI's don't.
- **CHASSIS to HANDLING:** every field of the car file except `looks`, the sound's
  fields included. A value the file leaves out shows what the spec works out, marked
  `~`.
- **TIER:** the handling mode's numbers (`dynamics.ASSISTS`, the profiles in `src/sim/modes.lua`). A car's own `ecu` values win over the profile's.
- **CORE and ENGINE CORE:** the model's constants (`dynamics.K` and `engine.K`).

On DRIVETRAIN, the right panel shows the current front share and signed
rear transfer in Nm (positive adds to the left). Each wheel shows rad/s,
signed slip as a percentage, commanded drive Nm before traction control,
and load, forward and lateral contact forces in N. FL, FR, RL and RR are
in driver order. Positive rotation rolls forward.

A change goes onto the car while it drives. F3 swaps between the car as stored (A)
and as tuned (B), and each side keeps its own best lap. Only whole laps count for that:
a flying lap the AI drove from start to finish with nothing changed during it. The
SPORT car stats show A next to B. F2 takes the wheel and F4 runs at 2, 4 or 8 times
speed. The AI's racing line is painted on the road for this car, a reference
when you drive too: green where it holds or gains speed, red where it brakes. F8
hides it. F6 writes the car's changes into its file, changing only the values you
touched. It writes the tier's and the constants' changes to `physics_tuning.txt` in
the save folder, to be copied into the source. After saving a car, run
`make car-stats`.

### Comparing car artwork

Run `make garage` to compare the working tree with its branch point on master.
Use `make garage BASE=a0a910c` for the original 22 cars after the sound changes.
The bench uses the current vehicle dimensions on both sides, with the selected
revision's plans, sprites, damage and view on the left. Use trusted revisions
because the bench executes their Lua code. Cars that revision didn't have are left out.

Left and right select a car. Space switches between full-size views and Tab
restores the pair. Drag or hold A/D to turn, scroll or hold up/down to zoom.
P cycles paints, L changes the studio tint, shadows and lamps, B holds the
brakes, X toggles a dent and R resets the setup. Esc closes the bench.

`make garage-sheet` writes both rosters to `dist/garage/` as `<base commit>.png`
and `current.png`. Use `make fx` for live particles and backfires.
