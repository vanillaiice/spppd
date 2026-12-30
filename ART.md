# Art

What to draw for SPPPD, and the sizes, layers and file names it needs. No code is
needed: send the pictures, and wiring them in is the project's job.
[CONTRIBUTING.md](CONTRIBUTING.md) has the rules, the licence and how to send your work,
and [SOUND.md](SOUND.md) is the same guide for sound.

The game draws everything in code today. A car, a tree or a puff of smoke in `assets/`
takes the drawn one's place, and [you can see yours in the game](#see-it-in-the-game)
before you send it. Ground, props and liveries aren't loaded from files yet. One car or one
tree is a whole contribution.

## In short

- Everything is seen **from straight above**.
- Send **PNG**, 8 bits a channel, sRGB, with a transparent background, plus the
  **layered source file**.
- Cars point **right**, at **44 pixels per metre**, in two layers: white paint, and
  everything else.
- **Don't draw shadows on the ground.** The game casts them, from the shape of your
  picture.
- Keep to flat colour, solid shapes and crisp edges. For another style, agree on it
  first, on the [Discord](https://discord.gg/gPCvjny3qW) or in an issue, so the cars and
  the ground still match.

## See what's there now

Download the `.love` file from the
[latest release](https://github.com/vanillaiice/spppd/releases/latest). It's a zip: rename
it to `.zip` and open it. The game's current pictures are inside, at their real size:

- `imagecache/sprites/`: each car's `paint`, `detail` and `shadow` layers.
- `imagecache/textures/`: trees, bushes, smoke and the rest.

Draw over them, or start from nothing. A car newer than the release isn't in there yet.
From the source on Linux, `LOVE=./bin/love12 ./bin/bake dist/templates` writes the same
folders for the code as it stands.

## See it in the game

This needs 5.4 or newer, or the source. The game looks in its save folder
before its own files, so put your pictures there under the names in [Files](#files):

    assets/cars/wedge/paint.png
    assets/cars/wedge/detail.png
    assets/textures/tree1.png

MUSIC FOLDER, in FREESTYLE's setup, opens `music` inside the save folder: `assets` goes
next to it. Start the game again to see a change. If a picture can't be used, the game draws
its own instead, and `asset-problems.txt` in the save folder says why. Take your files out
again to go back.

With the source, put them in the repository's own `assets/`. `make art-check` lists what's
wrong with them, and `make garage` shows each car beside the one it replaces.

## Scale

Everything is measured in metres. On screen, a metre is about 26 pixels in a 1080p window
with the camera at its closest, about 11 on a small phone, and fewer as the camera
pulls back at speed. On that phone a car is about 50 pixels long: strong shapes read, and
thin lines vanish. Look at your work at a quarter of its size before you send it.

You can draw bigger than the sizes here and scale down. Keep the big one as the source. A
finished car may be anything from 40 to 100 pixels per metre, its margin in proportion.

## Cars

![The WEDGE's two layers, and the two together in the game, painted red](docs/car-layers.png)

Two PNGs of the same size, which line up exactly:

| File | What's on it |
| --- | --- |
| `paint.png` | The body, in white and light greys. The game multiplies it by the player's colour, so white comes out as the pure colour and grey as a darker one |
| `detail.png` | Everything that keeps its own colour: glass, lights, grille, vents, wing, stripes, tailpipes. Black at low opacity makes panel gaps and creases |

A third is optional: `normal.png`, the same size, says which way each spot of the car faces,
so the sun falls on its real shape. Red is how far it leans to the nose and green how far to
the bottom of the picture (half is upright), and blue is how the light breaks: full for
hard-edged tones, none for an even fade. Without it the game shades the car as a shallow
dome. A 3D program makes one easily, and nobody has to paint it by hand.

- **Nose to the right,** with the car centred on the canvas.
- **Canvas:** the car's length and width at 44 pixels per metre, plus 16 pixels clear on
  every side. The table below has each one. Mirrors, wings and tailpipes may reach into
  the margin.
- **No light from one side.** Cars turn, and the game shades the paint as they do, so a
  highlight or shadow painted on one side would turn with the car. A slightly darker edge
  all the way round is fine: today's is about 2.5 pixels of light grey.
- **Leave out the wheels, the shadow and the lights' glow.** The game draws the wheels
  under the body, 0.68 x 0.26 m each, and turns the front ones, so an open-wheeled car
  needs clear space where they show. Lamps are drawn unlit.
- **Crashes** tear and dent your picture by themselves. No damaged version is needed.
- **No real badges, names or number plates.**

`points.json`, also optional, says where the car's fire and light come from, in metres from the
middle of the car on the floor: forward, left, up.

```json
{
 "exhaust": [{"at": [-2.3, -0.49, 0.27]}],
 "headlight_left": {"at": [2.1, 0.6, 0.6], "size": [0.1, 0.3, 0.1]}
}
```

`exhaust` has the end of every tailpipe, or nothing for an electric car. The game also uses
`headlight`, `tail_light` and `reverse`, each with `_left` and `_right` (or neither for one lamp across
the car), and `brake_light`. For the cars modelled in Blender it's written by itself, with more lamps than the
game lights so far.

`pieces.json` and the three `broken_*.png` are what a crash knocks off the car: the car without its
panels, and every panel by itself. `bin/cars` makes them for a car whose script says where its `ENGINE` is, so far only
ROCKET. A car without them tears along jagged lines instead.

Without `points.json` the lamps get usual places, and tailpipes sit at the back bumper. Distances are
from the centre line, as a share of half the car's width:

| Tailpipes | Where |
| --- | --- |
| `center` | One, in the middle |
| `corner` | One, 55% out on the car's right, the bottom of the picture |
| `split` | One each side, 60% out |
| `quad` | Two each side, 50% and 74% out |
| `none` | None |

All 24 cars are modelled in Blender, in the `models` repository, under `toys/`. Each has
a file in its `blender/cars/`, and `bin/cars <car>` there makes the three pictures and the
`model.bin` the GARAGE screen shows. Here, `bin/import-models` copies them into `assets/`,
and `bin/blender-sheet <car> out.png` puts it all in one picture, beside the car the game
draws in code. Change a model there, never its files here.

The garage:

| Car | File name | Length x width | Canvas at 44 px/m | Tailpipes |
| --- | --- | --- | --- | --- |
| HOT HATCH | `hot_hatch` | 4.20 x 1.72 m | 216 x 107 | corner |
| TARTAN | `tartan` | 4.27 x 1.79 m | 219 x 110 | split |
| 4WD MONSTER | `4wd_monster` | 4.49 x 1.78 m | 229 x 110 | corner |
| BOXER | `boxer` | 4.58 x 1.80 m | 233 x 111 | quad |
| ROCKET | `rocket` | 4.25 x 1.74 m | 219 x 108 | split |
| SIX SHOOTER | `six_shooter` | 4.35 x 1.76 m | 223 x 109 | corner |
| KAIJU | `kaiju` | 4.60 x 1.78 m | 234 x 110 | corner |
| ZIGZAG | `zigzag` | 4.31 x 1.81 m | 221 x 111 | split |
| MUSCLE MONSTER | `muscle_monster` | 5.00 x 1.95 m | 252 x 117 | split |
| SCREAMER | `screamer` | 4.68 x 2.02 m | 237 x 120 | quad |
| SAMURAI | `samurai` | 4.90 x 1.98 m | 247 x 119 | corner |
| BIG BULL | `big_bull` | 5.10 x 2.02 m | 256 x 120 | quad |
| CYBER | `cyber` | 4.97 x 1.96 m | 250 x 118 | none |
| ZAPPER | `zapper` | 4.45 x 1.88 m | 227 x 114 | none |
| WEDGE | `wedge` | 4.20 x 2.00 m | 216 x 120 | quad |
| QUAD TURBO | `quad_turbo` | 4.46 x 2.00 m | 228 x 120 | quad |
| BAJA BEAST | `baja_beast` | 5.90 x 2.20 m | 291 x 128 | split |
| BUCKAROO | `buckaroo` | 4.41 x 1.93 m | 226 x 116 | corner |
| OPEN WHEELER | `open_wheeler` | 5.30 x 2.00 m | 265 x 120 | center |
| FORMULA KID | `formula_kid` | 4.40 x 1.70 m | 225 x 106 | center |
| SMILEY | `smiley` | 3.97 x 1.68 m | 206 x 105 | corner |
| TOFU RUNNER | `tofu_runner` | 4.20 x 1.64 m | 216 x 104 | corner |
| APEX | `apex` | 4.29 x 1.76 m | 220 x 109 | split |
| KILLER B | `killer_b` | 3.85 x 1.74 m | 201 x 108 | center |

If this and a car's file in `src/entities/vehicles/` disagree, the file is right. A new
car is welcome too: give its length and width, and see [CARS.md](CARS.md) for the rest.

**Liveries** are planned, and none ship yet. A livery is a third layer over the paint, on
the same canvas, in white: the game gives it a colour of its own. Keep it inside the body.

## Trees and scenery

Seen from above, centred, filling a square canvas. The size in metres is the usual one:
each is placed at 0.75 to 1.45 times that.

| File | What | Across | Canvas |
| --- | --- | --- | --- |
| `tree1`, `tree2`, `tree3` | Round trees, three greens | 8.5 m | 256 x 256 |
| `conifer` | Spruce | 8 m | 256 x 256 |
| `pine` | Umbrella pine | 10 m | 256 x 256 |
| `palm` | Palm | 7 m | 256 x 256 |
| `cypress` | Cypress | 3.6 m | 128 x 128 |
| `oleander` | Bush in pink flower | 3.2 m | 128 x 128 |
| `heather` | Heather | 3.2 m | 128 x 128 |
| `shrub` | Desert shrub | 3 m | 128 x 128 |
| `gorse` | Bush in yellow flower | 3 m | 128 x 128 |
| `rock` | Boulder | 2.6 m | 128 x 128 |

- **Light comes from the top left** on all of these except `palm` and `conifer`. The game
  turns those two at random, so light them evenly.
- **Solid middles, crisp edges.** The shadow is the picture's own shape in black.
- They stand by the hundred, so a tree has to look good next to copies of itself.
- **Other sizes** work if they're square, with sides of 32, 64, 128, 256 or 512 pixels.

Today's are modelled in Blender: in `models/toys`, the shapes are in `blender/world.py` and
the colours in `blender/world_ink.py`, and `bin/world <name>` makes them.

## Buildings and props

In `assets/props/`, 16 to 64 pixels to the metre; today's are mostly at 32. Any scale will
do as long as the shape of the canvas is right.

| File | What | Canvas |
| --- | --- | --- |
| `stand` | Grandstand with a crowd, its front row at the top | 62.4 x 8.6 m |
| `container` | Shipping container, **white**: the game paints it | 12.5 x 2.8 m |
| `cone`, `tyres` | Traffic cone, and a stack of tyres 4.8 m across | 1.6 x 1.6, 5 x 5 m |
| `gantry` | One bay of the truss over the start, top and bottom joining up | 1.5 x 2.4 m |
| `lights` | Its panel of five lamps, unlit, 1.1 m apart | 1.4 x 6 m |
| `crane`, `shed`, `tank`, `bollard` | The quay | 13 x 24.6, 30.8 x 12.8, 8.6 x 8.6, 2 x 2 m |
| `tent_red`, `tent_blue`, `lodge`, `hut`, `table` | By the lake | 6.8 x 7.8 (both tents), 18 x 10, 10.8 x 6.8, 3.2 x 2.6 m |
| `jetty`, `lilies`, `buoy` | On the lake. `buoy` is **white** | 7.6 x 13, 4.8 x 3.8, 1.2 x 1.2 m |
| `villa`, `fountain`, `searock`, `lounger` | The coast. `lounger` is **white** | 28 x 13, 8.4 x 8.4, 6 x 6, 1.5 x 3 m |
| `parasol_red`, `_orange`, `_blue`, `_pink` | Parasols | 3.8 x 3.8 m |
| `roof_ac`, `roof_fans`, `roof_hut`, `roof_tank` | On the city's roofs | 3.4 x 2.8, 4.8 x 2.8, 4.6 x 3.8, 3.8 x 3.8 m |
| `roof_glass`, `roof_solar`, `roof_vents` | The same | 5 x 3.2, 6.2 x 4.2, 3 x 3 m |

- **The top of the picture faces the road** on buildings, and they turn with it. So one side
  of a roof can be darker, but paint no shadows on them: they'd point the wrong way.
- **Light comes from the top left** on `tank`, `fountain`, `searock`, `bollard`, the parasols
  and everything on a roof, which never turn.
- The game adds the shadow on the ground.

Today's are modelled in Blender: in `models/toys`, `blender/props.py` has the shapes,
`blender/props_ink.py` the colours, and `bin/props <name>` makes them.

Boards carry supporters' names in the game's own lettering, so they need no logos.

## Ground

Square tiles that repeat with no visible seam, **512 x 512 pixels covering 16 x 16 m**,
with no transparency. The sides have to be powers of two, which the browser version needs.

| Theme | The ground now | Tracks |
| --- | --- | --- |
| `meadow` | Bright mown grass in stripes | ARDENNES, MARATHON, TEMPLE |
| `lake` | The same, quieter | BOAT |
| `desert` | Orange sand in waves | MIRAGE, OASIS, SPEEDWAY |
| `quay` | Blue-grey paving slabs | HARBOUR |
| `coast` | Sandstone flagstones | PROVING, RIVIERA |
| `forest` | Moss and muddy needles | HIGHLANDS |
| `woods` | An even, dark forest floor | TOUGE |
| `moor` | Heather and moss | Players' own tracks |

Also wanted: `asphalt`, `gravel` for the sand traps, `kerb` and `concrete`.

- **Quiet, and even in brightness.** A bright patch in a tile shows as a grid across the
  whole field, and the road, the kerbs and the cars have to stand out from it. Check it
  repeated 4 by 4.
- **Colours close to today's,** which are in `src/render/environment.lua`.
- **Asphalt** in neutral grey, with no lines, cracks or skid marks: the game paints the
  lines and tints it for each track.
- **Kerb:** 4 m long by 1 m wide, 128 x 32 pixels, half red and half white, repeating
  along its length.
- **No light or shadow** from one side.

## Smoke, sparks and glows

White on transparent: the game colours them, and layers many at once.

| File | What | Canvas |
| --- | --- | --- |
| `smoke` | One soft puff, used for tyre smoke, dust, steam, soot and fire | 64 x 64 |
| `spark` | A streak, its tail to the left and its bright end to the right. This one keeps its colours | 32 x 8 |
| `blob` | A round glow for lamps, fading to nothing before the edge | 64 x 64 |
| `beam` | A headlight's pool: the lamp at the middle of the left edge, spreading right | 256 x 128 |

Keep these sizes. They cover a lot of the screen at once, which is what slows a phone.

## The app icon

1024 x 1024, square, without rounded corners, and readable at 32 pixels. Send the
background and the subject as separate layers, and the subject once more as a flat
one-colour shape: Android needs all three. Keep what matters inside the middle two thirds,
because Android crops the rest.

## Files

Put finished PNGs under `assets/`, which goes into every build, and source files under
`art/`, which doesn't:

    assets/cars/wedge/paint.png
    assets/cars/wedge/detail.png
    assets/textures/tree1.png
    assets/ground/meadow.png
    art/cars/wedge.kra
    art/textures/tree1.kra

Names are lower case, with underscores. A car goes by its file name in the table above.
Link to a source file over 20 MB instead of adding it.

## Before you send it

- [ ] Drawn by you, with no AI, no real brands and nothing traced from another game.
- [ ] The size is the one in the table, and the background is transparent.
- [ ] A car points right, its two layers line up, and `paint.png` has no colour in it.
- [ ] No ground shadow, and light only where this page asks for it.
- [ ] A ground tile repeats 4 by 4 with no seam or pattern jumping out.
- [ ] It still reads at a quarter of its size.
- [ ] The source file is there, and you've said what it replaces and the name to credit.
