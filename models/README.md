# Models

The game's 24 cars, 33 props and 12 plants, modelled in Blender. The scripts here are their
source: they write the pictures and `model.bin` files in `assets/`, so never edit those by hand.

| Folder | What's in it |
| --- | --- |
| `blender/cars/` | One script per car |
| `blender/kit.py` | The shapes the scripts share |
| `blender/skin.py` | Cuts a car's skin into panels, glass, lamps and mouths |
| `blender/props.py`, `blender/world.py` | Things beside the road; trees, bushes and rocks |
| `packs/` | The README that goes with each kind of `.glb` file |
| [`showroom/`](showroom/README.md) | Every car on one floor, to look them over: `bin/showroom` |
| [`diorama/`](diorama/README.md) | Drive the cars around a small platform: `bin/diorama` |

You need Blender 5.3, and Python with NumPy, SciPy and Pillow. The showroom and diorama need
Godot 4.7. From the top of the repository:

    bin/blender-cars rocket       # assets/cars/rocket/: pictures, model.bin, points.json
    bin/blender-props cone        # assets/props/cone.png
    bin/blender-world tree1       # assets/textures/tree1.png, a plant
    bin/blender-export rocket     # dist/models/cars/rocket.glb, rocket-low.glb and rocket-collision.glb

Without a name, each makes everything. `bin/blender-safe` runs one Blender at a time, with a
limit on its memory. `BLENDER` names another Blender program. The `.glb` files aren't committed,
and `make clean` deletes them with the rest of `dist/`.

A new car, or one with another size, needs its numbers changed in the game too: see
[docs/howto/cars.md](../docs/howto/cars.md).

## The `.glb` files

A car is an empty with its parts under it. Each has its own middle, so it can turn, be hidden or
fly off: `body`, `wheel_front_left` and the other three, and what the car has of `mirror_left`,
`mirror_right`, lamps (below), `exhaust_left`, `exhaust`,
`wing`, `wing_front`, `splitter`, `diffuser`, `bumper_front`, `bumper_rear`, `radiator`, `spare`, `rack`,
`snorkel`, `lights_roof`, `lights_grille` and `driver`.

The cars are cut into panels: `bonnet`, `boot` or `tailgate`, `bumper_front`, `bumper_rear`, and
`door_left` and `door_right`, or `door_front_left`, `door_rear_left` and so on. A door, bonnet or boot has its
middle on its hinge, so turning it opens it, and the body is closed and black behind it. OPEN WHEELER and FORMULA KID
have no panels. A panel is an outline in the car's script (`Skin` in `skin.py`), and the export says so when a part
has a hole in it, a decal is in shreds or something hangs in mid air. BUCKAROO, SAMURAI and WEDGE are reported as
longer than wanted: that's a spare wheel, a bull bar or the exhausts.

Fire comes out of `exhaust_tip_left_1`, `exhaust_tip_left_2`, `exhaust_tip_1` and so on: an empty at the end of each
tailpipe, counted from the middle of the car, under the exhaust it belongs to. Its +z points the way the fire goes, and
`radius` in its extras is the hole's, in metres.

In a car's script, `kit.label("wing")` says what the next pieces are.

### Lamps

The model says which lamp is which; colour, brightness and blinking are the game's. Each ends in `_left` or
`_right`, or in neither when it's one lamp across the car. A car only has those it's drawn with.

| Part | What it's for |
| --- | --- |
| `headlight` | Headlight |
| `tail_light` | Tail lamp: on with the headlights, brighter for the brakes |
| `turn_front`, `turn_rear` | Turn signal, orange |
| `brake_light` | A third brake light, on the roof spoiler |
| `reverse` | Reversing light, white |
| `fog` | Fog light |
| `marker` | Small orange lamp on the side |
| `popup` | A pop-up headlight's lid and housing, with its `headlight` in it |
| `lights_grille`, `lights_roof` | A truck's row of small orange lamps, never sided |

- Every closed car has `headlight`, `tail_light`, `turn_front` and `turn_rear` on both sides. ROCKET's and QUAD
  TURBO's `tail_light` is one lamp across the car, and CYBER has one between its two. The single-seaters only have a `tail_light`.
- TOFU RUNNER, APEX, SMILEY and WEDGE have pop-up headlights, shut in the file. `popup_left` and `popup_right` have
  their middle on the hinge, and the `headlight` is a child that moves with them. To open one, turn it by its `opens`
  (degrees, in the file's extras) about its own X axis, towards minus: `rotation.x = -deg_to_rad(opens)` in Godot.

`car-collision.glb` has a few convex solids, 48 corners each at most: `chassis` and `cabin`, or one for each
shell of a single-seater. Godot makes them collision shapes when it imports the file, from their
names' ending, `-convcolonly`. Wheels aren't in them.

## `points.json`

`bin/blender-cars` writes the same places for the game, in metres from the middle of the car on the floor: forward, left, up.
`exhaust` lists the pipes (`at`, `out` for the way the fire goes, and `radius`). Each lamp is there by its part's name,
with its middle and its `size`; a pop-up's are where it is when it's open.

## Crash pieces

A car whose script has `ENGINE = "front"`, `"rear"` or `"none"` also gets `pieces.json` and three `broken_*.png` from `bin/blender-cars`
(`pieces.py`): the car with its panels off, and each panel as it sits on the car and lying flat.

## Made with AI

The models were generated with AI: Claude, by Anthropic. Claude Opus 5.5 drew the game's
original sprites in code. Claude Opus 5.6, with Claude Sonnet on some of the cars, wrote the
Blender scripts that turn them into models. vanillaiice directed the work and chose the look.

## Licence

These differ from the rest of the game:

- **The models:** [CC0 1.0](LICENSE-CC0-1.0.txt), free of any conditions. That's what the scripts
  make: the pictures, `model.bin` and `.json` files in `assets/cars/`, the pictures of props in
  `assets/props/` and of plants in `assets/textures/`, the `.glb` files, and the shapes themselves.
  Use them anywhere, sold or free, changed or not. Credit isn't needed, but it's welcome: "SPPPD
  models by vanillaiice, https://spppd.xyz".
- **The code:** [BSD 3-Clause](LICENSE-BSD-3-Clause.txt). That's the scripts in `blender/`, the
  `bin/blender-*` scripts, `bin/showroom`, `bin/diorama`, and both Godot projects.
