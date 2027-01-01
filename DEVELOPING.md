# Developing

How to build, run, test and tune SPPPD from source. Read
[CONTRIBUTING.md](CONTRIBUTING.md) first for what's wanted and the rules a change has
to follow. [ARCHITECTURE.md](https://github.com/vanillaiice/spppd/blob/master/ARCHITECTURE.md)
explains how the game works inside.
The [how-to guides](https://github.com/vanillaiice/spppd/blob/master/docs/howto/README.md)
go through common changes step by step.

Everything runs through `make`. Run each target from the repository's root.

## What you need

| For | Needs |
| --- | --- |
| The race log tools | Go 1.25 |
| Running the game and `make test` | Linux, `curl`. `bin/love12` fetches the LÖVE 12 build the game is pinned to the first time |
| `make car-stats` | LuaJIT |
| The relay, `make test-server`, `make test-online` | Go 1.25 |
| `make test-visual`, `make test-online-visual` | Xvfb |
| The website and the browser version | Node 24, `zip`, `unzip` |
| `make zip` and the desktop builds | Go 1.25, Python 3 (macOS) |
| `make apk` | `zip`, the Android SDK and NDK, JDK 17, and the `android/love-android` submodule (`git submodule update --init`) |
| `make sound-report` | Python 3 and `pip install -r tests/sound/requirements.txt` |
| `bin/icons` | ImageMagick and Pillow |
| `bin/blender-*` | Blender 5.3, and Python with NumPy, SciPy and Pillow |
| `bin/showroom`, `bin/diorama` | Godot 4.7, and the models from `bin/blender-export` |

`make test LOVE=love` (or any other target) uses the system's LÖVE instead of
`bin/love12`. That's how to check the code still runs on LÖVE 11, which the browser
version uses.

## The repository

| Path | What's in it |
| --- | --- |
| `main.lua`, `conf.lua` | LÖVE's entry points, and the command-line modes below |
| `src/sim/` | Track geometry, car dynamics, the engine model, car stats |
| `src/tracks/` | The track catalogue, and sharing tracks online |
| `src/entities/` | The car object, the garage, and one plain-data file per car in `vehicles/` (see [CARS.md](https://github.com/vanillaiice/spppd/blob/master/CARS.md)) |
| `src/render/` | Everything drawn: cars, tracks, scenery, effects |
| `src/menus/`, `src/ui/`, `src/menu.lua`, `src/hud.lua` | Menus, the UI kit and the HUD |
| `src/modes/` | Race modes |
| `src/maps/` | The city maps |
| `src/audio.lua`, `src/music.lua` | Synthesised sound and music (see [SOUND.md](https://github.com/vanillaiice/spppd/blob/master/SOUND.md)) |
| `src/network_manager.lua`, `src/account.lua` | Online play, through the relay |
| `src/text/` | Everything the game says, in English and French |
| `assets/` | Fonts and the icon, and art, sounds and songs that replace the ones the game makes |
| `src/config.lua` | The version, and the game's constants |
| `server/` | The relay, in Go: rooms, quick match, drivers, rankings, lap boards, the track server, the dashboard |
| `ART.md`, `SOUND.md`, `CARS.md` | What art, sounds and cars need to be to fit the game |
| `models/` | The Blender scripts for the cars, props and plants, and two Godot projects to look at them in (see [its README](https://github.com/vanillaiice/spppd/blob/master/models/README.md)) |
| `tests/` | Test suites, visual scenes and the dev benches |
| `bin/` | Scripts the Makefile runs |
| `android/` | The Android build |
| `site/` | This website, in Astro |
| `web/` | The browser version's page code |

## Running the game

    make run                  # the game
    make run-phone            # the phone game at the Galaxy A04's 853x384, the mouse as one finger

`make run-phone` takes `SIZE=852x393` for another screen, and
`SAFE=left,top,right,bottom` to fake a notch.

To play online against a relay of your own:

    make server
    ./dist/relay -addr :8080 -status :8081 -laps -ranked -tracks

Then point the game at it under ONLINE. `./dist/relay -h` lists every flag. Online features
are behind flags of their own and are off unless asked for.

## Tests

Run `make test` before every pull request. Run the others when a change touches what
they cover.

| Command | What it runs | Needs |
| --- | --- | --- |
| `make test` | The Lua suites in `tests/test_*.lua` on every core, in about a minute. The lap tests drive a fixed share of the garage on each track (every car still laps every way on several) | Nothing |
| `make test-full` | The same with every car lapping every track every way, in a few minutes. Run it before merging a change to the driving or the cars | Nothing |
| `make test-serial` | The same in one process, in order | Nothing |
| `make test-visual` | `tests/flow.lua`: the real game through its real input handlers, on a hidden display with no sound | Xvfb |
| `make text-check` | Every screen drawn at desktop, small window and phone sizes, hidden, listing text that wraps, is cut off or lands on other text, in every language, and English left in the others, in about 50 seconds. Then the same with every line longer, as a translation might be: those are only warnings. `ARGS=pause` for the scenes with that in their name, `ARGS=--unseen` for the lines no scene shows | Xvfb |
| `make test-server` | `go vet`, then the relay's tests with the race detector | Go |
| `make test-online` | Up to five clients racing through a real relay on this machine, with packet loss | Go |
| `make test-online-visual` | `tests/flow_online.lua`: the real game hosting and joining against bots, hidden and silent | Go, Xvfb |

- **Run one suite or test** with a filter, matched against the suite and test names:
  `./bin/test-parallel dynamics` or `./bin/love12 . --test "slipstream"`.
- **Watch the visual tests** with `VISIBLE=1 make test-visual`.
- **Test on real OpenGL ES**, which catches shader errors desktop GL lets through:
  `LOVE_GRAPHICS_USE_OPENGLES=1 ./bin/hidden-display ./bin/love12 . --visual flow`.
- **A test that hangs** fails after `SPPPD_TEST_LIMIT` seconds (120 by default), with
  a traceback.
- **`--test` has no audio or graphics**, so a change to drawing needs a visual scene
  (below) to check it.
- **Never point the network tests at the official relay.** Their rooms and races
  end up in its stats. `make test-online` starts a relay of its own.

## Dev tools

| Command | What it is |
| --- | --- |
| `make bench-server` | The relay under load on this machine, in under a minute: races of simulated games, from an empty server to a full one, with stalls, web traffic and race log uploads. It shows how late updates arrive, how many are lost, and the CPU, memory and disk it took. `BASE=master` runs that version through the same load and shows both (about five minutes). `ARGS="-only stall"` runs one scenario, `ARGS=-list` lists them. Linux only (`server/bench`) |
| `make physics` | The physics bench: the AI laps a car while you change its car file, its handling tier and the model's constants as it drives. F3 swaps between the car as stored and as tuned, and F6 writes the changes back. `SPPPD_CAR` and `SPPPD_TRACK` pick what it opens with. See [CARS.md](https://github.com/vanillaiice/spppd/blob/master/CARS.md#the-physics-bench) |
| `make run-log` | Plays the game with every race logged (`src/race_log.lua`): your hands and the car's state each physics step, the field at 30 Hz, events, and marks you set with F9 (good) and F10 (bad), or R3 and D-pad left on a pad. Logs go to the save folder's `racelogs/`. `SPPPD_RACELOG=lite` logs less, and an empty `racelog.on` file in the save folder turns logging on in any build. Off otherwise, and never sent anywhere |
| `make drift-report` / `racelog-csv` / `racelog-art` / `replay` | Read a log (`LOG=<file>`, or the newest): every slide with its speed, angle, inputs and how it ended; CSV for training; the lap drawn on its track as SVG (`ART=slide` colours it by slide angle); or the race played back in the game, with Space, the arrow keys and 1-4 to pause, seek and set the speed. `make racelog` lists the logs |
| `make swap` | A log's hands on every car, to see how much of a slide was the car and how much the driver (`tests/swap.lua`) |
| `make identity` | How much of each car's character the handling tiers keep (`tests/identity_bench.lua`) |
| `make ai ARGS="league rookie,pro,ace"` | Races AI drivers with no window, on every core, to compare and tune them (see [ai-training.md](https://github.com/vanillaiice/spppd/blob/master/docs/ai-training.md)) |
| `make garage` | The cars side by side with an older version's, from `BASE=<ref>`. `make garage-sheet` writes both as pictures to `dist/garage/` |
| `make fx` | The car effects bench, on the lot: boost, fire, pops, smoke and sparks, set off and tuned by hand (`tests/fx_bench.lua`) |
| `make shading` | How the cars take the light: outline, paint, window streaks and shadow on sliders, over cars parked in six paints, at any time of day. Tab goes from close up to race size to driving, F3 compares with the saved numbers, and F6 writes them into `src/render/car_look.lua` (`tests/shading_bench.lua`) |
| `make art-check` | Lists what's wrong with the art in `assets/`, and in the game's save folder: sizes, layers that don't match, colour in a car's paint, files the game won't use. `make test` runs it too, on `assets/` (see [ART.md](https://github.com/vanillaiice/spppd/blob/master/ART.md)) |
| `make sound-check` | The same for the sounds and songs: lengths, clipping, loops that click, levels, files the game won't use (see [SOUND.md](https://github.com/vanillaiice/spppd/blob/master/SOUND.md#hear-it-in-the-game)) |
| `make sound-level` | Writes the sounds and songs in `assets/` again, in place, as loud as the ones they replace. Songs need `ffmpeg` |
| `make text` | For changing what the game says. The game, reading `src/text/en.lua` again whenever it's saved, with text that doesn't fit boxed in red. Point at a text to see its key. F2 changes language and then makes every line longer, F3 changes size (desktop, small window, phone), F4 hides the bar. `SCENE=pause` opens a scene from `tests/visual.lua` (`tests/text_bench.lua`) |
| `make listen` | Old and new sounds side by side, with the engine on a slider |
| `make sound-report` | Writes every sound out as a WAV and measures each one and the mix, old against new (see [SOUND.md](https://github.com/vanillaiice/spppd/blob/master/SOUND.md)) |
| `./bin/love12 . --visual <scene> [out.png] [frames]` | Opens a scripted scene and saves a screenshot: a race at each time of day, the menus, the editor, the phone layouts and more. The scenes are the `SCENES` table in `tests/visual.lua`. `SPPPD_SIZE=853x384` sets the window, and `SPPPD_CAR` and `SPPPD_TRACK` pick the car and track in scenes that read them. Wrap it in `./bin/hidden-display` to keep it off the screen |
| `./bin/love12 . --perf` | Drives an AI through nine cases, day to midnight, low and high effects and sustained boost, and prints fps, frame times, draw calls, garbage and time per subsystem |
| `make apk-perf` | An APK that runs `--perf` when it opens, for measuring on a phone. Read it with `adb logcat \| grep PERF` |
| `bin/showroom`, `bin/diorama` | Every car on one floor to look over, and a small platform to drive them on |
| `bin/icons [take]` | Draws the app icon with the game and makes every size the builds and the site use |

![The physics bench: the setup page on the left, the AI lapping MIRAGE in the HOT HATCH, and the live readouts and car stats on the right](site/public/media/dev/physics.webp)

*`make physics`: the AI laps while the panels change the car. The right side shows
the live forces, the laps for A and B, and the car stats.*

![The effects bench: the WEDGE on the lot with its top-gear fire held, and the bang and stage sliders](site/public/media/dev/fx.webp)

*`make fx`: number keys set off each effect, and the sliders tune the fire while it
burns.*

![The sound bench: the engine sliders for the BOXER, and the keys for each situation and event](site/public/media/dev/listen.webp)

*`make listen`: one key per situation or event, TAB for old against new.*

![Two visual scenes: a midnight race with headlights, and the track editor](site/public/media/dev/scenes.webp)

*`--visual midnight` and `--visual editor`.*

![Two scenes at phone size: the touch buttons in a race, and the race setup](site/public/media/dev/phone-pair.webp)

*`--visual touchbuttons` and `--visual setup` with `SPPPD_SIZE=853x384`, the Galaxy
A04's screen.*

Performance is measured against mid-range phones with 60 Hz screens. The Galaxy A04
is the slowest phone the game has to stay playable on.

## Generated files

Some files in the repository are made by code, and a test fails until they're made
again after a change.

| Command | Makes | Run it after changing |
| --- | --- | --- |
| `make car-stats` | `src/sim/car_stats_data.lua`, the car stats in the race setup, measured through the real dynamics | A car, or the handling |
| `make lap-data` | `server/lapdata.json`, what the relay's lap boards know of the tracks and cars | A built-in track, or the cars |
| `make board-maps` | The numbered sponsor board maps for the [support](/support/) page | The sponsor boards. Never once one is sold |

`bin/bake` (run by `make zip`) makes what the game would otherwise make on its first
launch, the sounds, songs, textures, car sprites and built tracks, so every build
ships with them. Its folders are named after a hash of the code that makes them, so
a stale one is never read.

## Builds

| Command | Makes, in `dist/` |
| --- | --- |
| `make zip` | `spppd-<version>.love`, which every other build packs. Tests stay out |
| `make win64` | The Windows zip |
| `make linux` | The AppImage. It fetches appimagetool once |
| `make macos` | The macOS app, unsigned |
| `make apk` | An Android APK signed with a local test key. The first build compiles LÖVE for Android, about 1 GB; after that it takes seconds |
| `make aab` | The bundle Google Play takes, signed with the upload key |
| `make web` | The browser version, into `site/public/play/` |
| `make server` | `dist/relay` |
| `make all` | `clean`, which wipes `dist/`, then the `.love` and the desktop builds |

The `.love` and the desktop builds are made by `bin/spppd`, a small Go program in
`tools/`, which those targets call. `bin/spppd build win64 linux` does the same. It
also runs the tests against a relay (`bin/spppd test`), the race log tools
(`bin/spppd log`), the old-against-new benches (`bin/spppd compare`), the relay's
load bench (`bin/spppd bench`) and a release's uploads (`bin/spppd release`, with
`-dry-run` to only see what would go up). Each lists what it takes with `-h`. `make test-tools` runs its tests.

The iPhone build is an unsigned IPA made by the `ipa` workflow on a GitHub macOS
runner. F-Droid builds the APK from source itself, from `android/fdroid.yml`.

The version lives in `src/config.lua`, as `VERSION` and `VERSION_CODE`. The Makefile,
the Android build and this website all read it from there.

## The website

`site/` is an Astro site. The guide, the changelog, the roadmap, the contributing
guide, this page and the privacy policy are the repository's own Markdown files,
read at build time.

    make site-dev             # the site on a local server, reloading as you edit

It shows this version's downloads with their sizes, so it needs the release builds
in `dist/` first (`make zip win64 linux macos apk`), or a `site/src/downloads.json`
for the current version.

## Releases and deploys

`make deploy-relay`, `make deploy-site`, `make itch`, `make ipa`, `make check-relay` and
`make deploy-backup` publish the official builds and run the official servers. They
need the maintainer's keys and aren't needed for contributing.

## Before a pull request

- `make test`, and the other tests for what you changed.
- Rerun any generated file your change affects (above).
- Add what changed for players to [the changelog](CHANGELOG.md), under Unreleased.
- If how the game works changed, update ARCHITECTURE.md, and CARS.md or SOUND.md if
  it touched cars or sound.
