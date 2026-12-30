# How to work on SPPPD by hand

Step-by-step guides for changing the game yourself. [ARCHITECTURE.md](../../ARCHITECTURE.md)
says how each part works; these say what to type, in what order, and what breaks if you
skip a step. [DEVELOPING.md](../../DEVELOPING.md) lists every tool and what to install.

| Guide | For |
| --- | --- |
| [Cars](cars.md) | A new car, how it handles, its drawing, its Blender model |
| [Physics](physics.md) | The handling every car shares, driving modes, the physics bench, finding out why a car slid |
| [Tracks](tracks.md) | The editor, shipping a built-in track, city maps |
| [AI](ai.md) | Drivers, difficulty levels, racing bots against each other |
| [Rendering](rendering.md) | The order of a frame, particles, props from Blender, shaders, speed |
| [Sound](sound.md) | Engines, recordings, new sounds, writing a song |
| [Menus](menus.md) | Screens, rows, text and languages, touch controls |
| [Online](online.md) | The relay on your computer, packets, storage, tests |
| [Releases](releases.md) | Builds, a release from start to end, the website, the browser version |
| [Recipes](recipes.md) | A mode, a setting, a sound, a theme, a control, a HUD readout, an online packet field, a relay change, a test |

## The loop

1. `git switch -c my-change`
2. Find the code (below) and make the smallest change that shows something.
3. `make run` to see it. Lua has no build step: quit, edit, run again.
4. Run the tests for that part: `./bin/love12 . --test "car files"`. The filter is plain
   text matched against "suite > test".
5. `make test` (about a minute on 16 cores), and `make test-server` if you touched `server/`.
6. `git diff`, read every line, `git commit`.

## Find the code for something on screen

Start from words you can see. All text is in `src/text/en.lua`, under a key.

    grep -n '"SLIPSTREAM"' src/text/en.lua       # the key is hud.slipstream
    grep -rn 'hud.slipstream' src                # who draws it
    grep -n 'drawSlipstream' src/hud.lua         # who calls that

Menu rows are the exception: a row with `id = "effects"` shows `row.effects` without
naming it, so search for the id: `grep -n '"effects"' src/menu.lua`.

For why a line is there, ask git:

    git log -S'WRECK_TIME = 1.6' -- src/sim/race.lua   # the commit that added it
    git blame -L 400,420 src/sim/race.lua

## Where a frame goes

`main.lua` `love.update` → `rm.update` (`src/race_manager.lua`) → `Race:step`
(`src/sim/race.lua`), 120 times a second → `Car:step` (`src/entities/car.lua`) →
`dynamics.step` (`src/sim/dynamics.lua`). Then `love.draw` → `rm.draw`.

Nothing under `src/sim/` draws or plays sound. That's what lets the tests run whole races
with no window. Keep it that way: work a number out in the sim, read it in the drawing.

## Debug

- **Read a traceback from the top.** The first line is the file, line and error. Then go
  down to the first file you changed.
- **"attempt to index a nil value (field 'x')"**: the thing *before* the dot-x lookup
  is missing. Print it one line earlier.
- **Print less.** The sim runs 120 steps a second, so
  `if race.time % 1 < 1/120 then print(car.model.rpm) end`.
- **Find the commit that broke it:** `git bisect start; git bisect bad; git bisect good v5.4.0`,
  then test and answer `good` or `bad` until it names one. `git bisect reset` ends it. With a
  test: `git bisect run ./bin/love12 . --test "the test"`.
- **See a screen without playing to it:**
  `SPPPD_CAR=smiley ./bin/hidden-display ./bin/love12 . --visual car car.png 30`. The scenes are
  the `SCENES` table in `tests/visual.lua`. The last line printed is where the picture went.
  If it never ends, the game crashed on the hidden display: put `timeout 40 stdbuf -oL` in
  front to read the error.
- **"function has more than 200 local variables"** in `src/audio.lua`: it's at Lua's limit.
  Hang new things on `audio.` or an existing table.

## What catches people out

- The browser build is LÖVE 11.4 on plain Lua 5.1: no JIT, no threads. Differences between
  LÖVE versions go through `src/compat.lua`.
- `--test` has no graphics or sound, so passing tests say nothing about how it looks.
- Some files are generated: `make car-stats` and `make lap-data` after a car or a built-in
  track changes. A test fails until you do.
- Never point a network test at the official relay. `make test-online` starts its own.
- One Blender at a time. `bin/safe` in `models/toys`, which its other scripts use, sees to it.
