# How to: cars

[CARS.md](../../CARS.md) says what every field does. This is the order to do things in.
The example, PEBBLE, was built this way and passed the whole test suite.

| File | What it's for |
| --- | --- |
| `src/entities/vehicles/_template.lua` | Every field with its default |
| `src/entities/vehicles/<id>.lua` | One car, plain data only: no `require`, `math` or functions |
| `src/entities/vehicles/schema.lua` | Checks a car file and works out the rest |
| `src/entities/garage.lua` | `FILES`, the list of cars |
| `src/render/car_plans.lua` | Drawings made in code, one per body |
| `blender/cars/<body>.py` in `../models/toys` | The model |

## Add a car

1. Write `src/entities/vehicles/pebble.lua`. Leave out whatever matches the template.

   ```lua
   return {
     id = "pebble", name = "PEBBLE", class = "hot_hatch",
     blurb = "Small, light, and happy to be thrown at a corner.",
     chassis = { mass = 1050, weightFront = 0.61, cgHeight = 0.5, wheelbase = 2.45,
       track = 1.48, length = 4.2, width = 1.72 },
     suspension = { rollBalance = 0.5 },
     tyres = { compound = "sport", grip = 1.25 },
     engine = { type = "inline", cylinders = 4, displacement = 1.6, peakTorque = 230,
       redline = 7800, flywheel = "light" },
     drivetrain = { drive = "FWD", gears = { 3.5, 2.2, 1.6, 1.25, 1.02, 0.86 },
       finalDrive = 4.2, diff = "lsd", lsdLock = 0.3 },
     brakes = { brakeG = 1.3, bias = 0.72 },
     looks = { body = "hot_hatch", color = { 0.95, 0.75, 0.1 }, exhaust = "corner" },
   }
   ```

2. Add `"pebble"` to `FILES` in `garage.lua`.
3. Add its blurb in French to `blurb` in `src/text/fr.lua`. English comes from the car file.
4. In `tests/test_schema.lua`, raise the count in `h.assertEq(#garage, 24)`.
5. `make car-stats`, then `make lap-data`.
6. `make test`. The race tests now lap the car on several tracks and print its times, time
   off the road and crashes. Before merging, `make test-full` laps it everywhere.

**Borrowing a body:** `looks.body` can name another car's, but its art only fits a car
of the same `length` and `width`. At another size the art is refused ("isn't this car's
shape") and a test fails. Match the size, or give the car its own body.

## Change how it handles

Change the car, not the shared model, so the others stay as they are.

| It does this | Try |
| --- | --- |
| Pushes wide | Lower `suspension.rollBalance`, or more `tyres.frontGrip` |
| Tail too loose | Raise `rollBalance`, or more `tyres.rearGrip` |
| Caught too early in a slide | Raise `ecu.arcade.escSlide` (degrees) |
| Spins its wheels off the line | Taller first gear, less `peakTorque`, or `diff = "lsd"` |
| Slow to turn in | Less weight, or a shorter `wheelbase` |

1. `SPPPD_CAR=pebble make physics`. The AI laps while you change values on the panels.
2. Change **one** value and let it finish a clean lap. F3 swaps the stored car and yours.
3. F2 to drive it yourself. The AI can't tell you how it feels.
4. F6 writes only what you changed into the car's file. Then `make car-stats`.

To measure something exactly, put it on a bare road with no track:

```sh
luajit - <<'LUA'
local free = require("tests.free_body")
local spec = require("src.entities.garage").byId("smiley")
for _, mode in ipairs({ "arcade", "sport", "sim" }) do
  local s, t = free.sim(spec, mode), 0
  while s.vx < 100 / 3.6 and t < 20 do s:step(free.input({ throttle = 1 })) t = t + 1 / 120 end
  print(mode, ("0-100 in %.2f s"):format(t))
end
LUA
```

## Give it its own body

1. Add `"pebble"` to `schema.BODIES`, and set `looks.body = "pebble"`.
2. Give it a drawing in code, before `return plans` in `car_plans.lua`. To start with:
   `plans.pebble = plans.hot_hatch`.
3. The models are in their own repository, `models`, checked out beside this one. In
   its `toys/`, copy the nearest: `cp blender/cars/hot_hatch.py blender/cars/pebble.py`.
4. Still there, `bin/cars pebble` (about 20 s) writes `paint.png`, `detail.png`, `normal.png`,
   `model.bin` and `points.json` (where its fire and light come from) to `cars/pebble/`. It should print `MADE pebble ... corners`.
5. Back here, `bin/import-models --draft`, and `bin/blender-sheet pebble sheet.png` puts every
   view in one picture.
6. `make art-check`.
7. When it's right, commit it in `models`, then `bin/import-models` here and commit
   `assets/` with `MODELS.lock`.

`pieces.json` and the three `broken_*.png` are the panels a crash knocks off. `bin/cars` in the models repo makes them
when the car's script has an `ENGINE` line (`"front"`, `"rear"` or `"none"`), and `src/render/car_pieces.lua` picks which ones go.

### Reading a model file

Metres: x to the nose, y to the car's **left**, z up. In `build()`:

- `rows` are slices of the body from nose to tail: x, sill half-width, widest half-width,
  then the heights of the floor, widest point and shoulder, shoulder half-width, deck height.
- `kit.cabin(base, roof, top)` joins two half outlines, point for point.
- `kit.soften` rounds them off. That shrinks them, so `kit.fit` stretches back to `SIZE`.
- `kit.arches` cuts the wheel arches. `kit.surface(...)` picks what decals land on.
- `across` (over the middle), `both` (each side) and `line` lay glass, lamps and seams on
  that surface from the `top`, `left`, `front`, `back` or `quarter`.

The race's pictures are taken of the 3D model from straight above, so they always match. Lamps an upright
nose or tail would hide are folded over the edge (`fold` in `paint.py`). `assembled` cuts the panels:

- `Skin(body, cabin)` joins the shells into one skin. `s.done()` does the cutting, so decals come after it.
- `s.panel("door", outline, "left", both=True)` cuts a panel out, with a gap round it.
- Keep 3 cm of paint between a panel's gap and a window: a door is drawn from the side and a windscreen from above, so
  they can cross without looking it. `bin/export` says "a gap 0 mm from the seal" when they do.
- `s.glass`, `s.pocket` (a mouth or vent), `s.insert` (a lamp in its pocket) and `s.handle` go in the same skin.
  `s.lamp` is an insert with a dark housing round it. Lamps are named by colour and end of the car;
  `name="fog"`, `"marker"` or `"brake_light"` overrides that.
- `s.popup(outline)` makes a pop-up headlight each side: lid, housing and lamp on a hinge. `up=True` shows it open in GARAGE.
- `s.paint` is a stripe: the skin itself in another colour. Make it before the glass and mouths it runs up to.
- An outline has to land on one surface. If it runs over an edge, the build stops and says `in pieces`.
- Keep a door's front edge behind the windscreen: seen from the side, the screen's corner is there too.
- `bin/export pebble` checks the result: `OK`, or what has a hole or hangs in mid air.

**Changing `SIZE` alone isn't enough.** It only stretches the shell. Lamps, spoilers and
tailpipes keep their own coordinates and stick out, and a test says the painted body isn't
the car's size. Move those coordinates too.

A new material goes in `kit.py`, `paint.py` and `src/render/car_model.lua`, in the same order.
