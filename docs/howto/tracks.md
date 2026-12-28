# How to: tracks and city maps

You draw a track in the game's own editor. Code only comes in when it ships with the game.
[ARCHITECTURE.md, section 7](../../ARCHITECTURE.md#7-track-geometry) says how a track is built
from its nodes.

| File | What it's for |
| --- | --- |
| `src/editor.lua`, `editor_model.lua`, `editor_map.lua` | The editor's screen, its document, city maps |
| `src/tracks/manifest.lua` | The built-in tracks |
| `src/tracks/catalog.lua` | `BUILTIN`, the list, and finding saved ones |
| `src/sim/track.lua` | Nodes to road, kerbs, fences and racing line |
| `src/tracks/wire.lua` | A track as text, for codes and online |
| `src/maps/` | City maps |

## Draw one

Main menu, TRACK EDITOR.

| Key | Does |
| --- | --- |
| Click, drag | Add or move a node |
| Tab, Delete | Next node, delete it |
| Enter | Start line at the selected node |
| T | Test drive |
| F, G | Fit the view, snap to the grid |
| Ctrl+S, Ctrl+Z, Ctrl+Y | Save, undo, redo |
| Esc | Back |

1. Rough out the loop with 8 to 15 nodes. The road is a smooth curve through them.
2. Fewer nodes make smoother bends. For a straight, put two nodes at its ends and one a little
   before each bend.
3. Set the widths. 18 to 140 units, 4 units to a metre: 60 to 85 is a normal road.
4. Put the start line on a straight, with room for the grid behind it.
5. T, and drive it. Then drive it with the AI, in RACE.
6. Fix what the editor warns about: under 300 m, under 7 m wide, crossing itself, or two parts
   of the road too close.

It saves to `~/.local/share/love/spppd/tracks/<name>.lua`. Kerbs, gravel, fences and the racing
line come from the shape, so to change a kerb you change the bend.

What makes a good one: a long straight into a slow corner (that's where people pass), one fast
bend you can nearly take flat, and one place to slide. Look at it at racing speed: a bend that
looks gentle in the editor may not be at 200 km/h.

## Ship it as a built-in

LOOP, added to try these steps.

1. Copy the table from the saved file into `src/tracks/manifest.lua`:

   ```lua
   tracks["loop"] = {
     title = "LOOP",
     theme = "forest",
     nodes = {
       {x = 0, y = 0, wl = 36, wr = 36},
       {x = 624, y = 0, wl = 36, wr = 36},
       -- ...
     },
     startPoint = {x = 200, y = 0, angle = 0},
   }
   ```

   `wl` and `wr` are the widths left and right of the node.
2. Add `"loop"` to the **end** of `BUILTIN` in `src/tracks/catalog.lua`.
3. `make lap-data`, so the relay knows it.
4. `./bin/love12 . --test sponsors` prints a line like `loop: 23 boards, 504365686`, then fails.
   Copy the two numbers into `FROZEN` in `tests/test_sponsors.lua`: `loop = { 23, 504365686 }`.
5. `make board-maps` adds it to the site's maps of the boards. Then `git diff --stat
   site/`: only the new track may change. Boards on the others may be sold.
6. `./bin/love12 . --test "track >"`, then `make test-full`.
7. Look at it: `SPPPD_TRACK=loop ./bin/hidden-display ./bin/love12 . --visual midnight loop.png`

A built-in has to be over 500 m, with at least two real corners and 15 sponsor boards. The first
LOOP was 459 m with 6 boards, and failed on all three.

**Quick matches** pick from `matchTracks` in `server/match.go`, with a number of laps. A game
without the track can't race on it, so leave it out of there until everyone has the version
that brought it, or raise `network.FEATURES`.

## Change a built-in

| You change | What follows |
| --- | --- |
| Its scenery or colours | Nothing. Lap boards stay |
| Its shape or width | The hash changes, so its lap board starts empty, and online an old game has another road under the same name. The 5.0 redraw needed a new `FEATURES` level and `oldTracks` in `server/match.go` |
| Anything that moves a sponsor board | Don't, once boards are sold. The `FROZEN` test stops you |

Often a new track is less work.

## A new theme

It's in [recipes](recipes.md#a-track-theme).

## City maps

The editor's NEW offers a map: a grid of 40 m cells. Keys 1 to 9 pick a brush, clicking paints,
and roads join up by themselves. Clicking a prop again removes it. Key 9 sets the start, on a road.
LAKE, QUAY and COAST are further along the bar.
It saves to `maps/<name>.map` in the save folder, as text you can read:

    map 1
    title VILLAGE
    size 10 7
    start 3 3 1
    row ##########
    row #BB#..#BB#
    prop tree 180.0 60.0 0

`#` road, `B` building, `.` park, `=` plaza. `start` is the cell across, the cell down (from 0)
and a direction in quarter turns. A prop is in metres.

To ship one, copy the file to `src/maps/builtin/` and add its name to `BUILTIN` in
`src/maps/catalog.lua`. Look at it with `SPPPD_MAP=village ./bin/hidden-display ./bin/love12 .
--visual city village.png 40`. The tests only know DOWNTOWN, so they won't notice a start in a
park. Maps are for FREESTYLE only.

## When it goes wrong

| What you see | Usually |
| --- | --- |
| The track isn't in the list | Not in `BUILTIN`, or a syntax error in the saved file, which is skipped silently. `luajit -bl <file> > /dev/null` finds it |
| Fences cut across the road | Two parts of the track too close together |
| The AI brakes on a straight | A small kink: two nodes too near each other |
| "a new track: add it to FROZEN" | Step 4 |
| "the relay knows these tracks and cars" fails | `make lap-data` |
