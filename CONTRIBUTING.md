# Contributing

SPPPD is free and open source, and help is welcome. What it needs most is **art and
sound** made by people.

Questions, ideas and work in progress go on the
[Discord](https://discord.gg/gPCvjny3qW) or in a
[GitHub issue](https://github.com/vanillaiice/spppd/issues).

## Most wanted: art and sound

Today the game draws and synthesises everything itself, in code, and much of that code
was written with AI. It works, but it doesn't look or sound like something people drew
and recorded. The plan is to replace it a piece at a time with real art and sound. One
car, one ground texture or one engine is a whole contribution.

You don't need to write any code. Say what your work replaces, and wiring it in is the
project's job.

### Art

What the game draws now, and where:

| What | Where it's drawn now |
| --- | --- |
| Cars: a drawing for each, seen from above | `src/render/car_plans.lua`, `src/render/car_sprites.lua` |
| Ground: asphalt, kerbs, grass, sand, dirt | `src/render/textures.lua`, `src/render/track_renderer.lua` |
| Trees, shrubs, palms, buildings | `src/render/textures.lua`, `src/render/environment.lua`, `src/render/map_renderer.lua` |
| Sponsor boards on the fences | `src/render/boards.lua` |
| Smoke, sparks, dirt | `src/render/textures.lua` |
| The app icon | `icons/` |

To fit the game:

- **Seen from straight above.** The camera looks straight down at the track.
- **PNG with a transparent background**, plus the source file (Krita, Aseprite, GIMP,
  Inkscape, or whatever you drew it in), so someone else can change it later.
- **Cars** at 44 pixels per metre or more. Each car's length and width are in its
  file in `src/entities/vehicles/`. Put the body in white or light grey on a layer of
  its own, so the game can paint it any colour, and put the glass, lights and
  details on a second layer.
- **Ground textures** tile seamlessly, at power-of-two sizes such as 256 or 512 pixels
  square, which the browser version needs.
- **Phones come first.** The Galaxy A04 is the slowest phone the game has to run
  well on, so keep sizes modest.

A new look for the whole game is fine too. Agree on the style first on the Discord or
in an issue, so the cars, the ground and the trees still match each other.

### Sound

Every sound is synthesised in `src/audio.lua`.
[SOUND.md](https://github.com/vanillaiice/spppd/blob/master/SOUND.md) is the style
guide: what each sound is for, and the levels it has to sit at in the mix.

Engines are wanted most, then tyre squeal, crashes, boost and turbo, the menu sounds,
and music.

- **WAV or FLAC**, 44.1 kHz, 16-bit or better, mono. Music can be stereo.
- **Dry and clean:** no reverb, no clipping, and the silence trimmed.
- **Loops** that loop seamlessly: road noise, wind, a held engine note.
- **Engines** as steady recordings held at known RPMs, several from idle to the
  redline, both on and off the throttle. Write down each one's RPM. The game blends
  between them as the revs change.

Recording a real car is fine if you recorded it, and so is a synth if you made the
sound.

### Rules for art and sound

- **Made by you, a person.** No AI-generated images or audio: replacing those is the
  point.
- **Nothing taken** from other games, films, sample packs or stock sites, unless its
  licence is CC0, CC BY or CC BY-SA, and you say where it came from.
- **No real brands or logos.** The sponsors on the boards are made up.
- **Licence:** you release your work under
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) or
  [CC0](https://creativecommons.org/publicdomain/zero/1.0/). You're credited by the
  name you give, in the README and in the changelog of the release it ships in. The
  [store grant](#all-your-code-are-belong-to-us) below applies too.

**To send it,** open a pull request that adds the files under `assets/`, saying what
they replace. If you don't use git, post it on the Discord or attach it to an issue.

## Code, tracks and cars

These are welcome too. Everything in SPPPD has to stay true to what it is: an open
source game that anyone can build, change and run themselves, including its server.

- **Everything builds from this repository.** `make` makes every build, with no closed
  tools, assets or SDKs.
- **Everything online can be self-hosted.** Online features live in the relay, in
  `server/`, which anyone can run with `make server` and point the game at (see
  [Online](README.md#online)). The game doesn't depend on anyone else's service: no
  accounts elsewhere, no cloud APIs, no analytics or ad SDKs, no payments. A new
  server feature goes behind a flag of its own, as `-tracks`, `-laps` and `-ranked`
  do, and stays off unless asked for.
- **Everything is reproducible.** Whatever code generates, a `make` target can
  generate again: the baked sounds and pictures, and the lap boards' track data.
- **Keep it simple.** Build what players need, not every option. Phones are the floor,
  and the browser version runs on LÖVE 11.4, so the code has to keep working there.
- **Privacy:** a feature that keeps anything about players says so in
  [PRIVACY.md](PRIVACY.md).

For anything big, talk it over first, and check the [roadmap](ROADMAP.md), including
what's not planned. [DEVELOPING.md](DEVELOPING.md) covers building, testing and every
dev tool. To make a car, see
[CARS.md](https://github.com/vanillaiice/spppd/blob/master/CARS.md), and to learn how
the game works,
[ARCHITECTURE.md](https://github.com/vanillaiice/spppd/blob/master/ARCHITECTURE.md).
Tracks made in the editor can be sent to the track server from inside the game.

Before a pull request:

- Run `make test`. For changes to `server/`, run `make test-server` too, and for
  online play, `make test-online`. See [DEVELOPING.md](DEVELOPING.md#tests) for the rest.
- Words the game shows go in `src/text/en.lua`, not in the code. `make text` shows them
  as you edit, and `make text-check` finds any that don't fit. Put new ones in
  `src/text/fr.lua` too, or say you can't, and we will. See
  [ARCHITECTURE.md](ARCHITECTURE.md#text).
- Add what changed for players to [the changelog](CHANGELOG.md), under Unreleased, in
  players' words. If how the game works changed, update ARCHITECTURE.md.
- Code is under the [GPL-3.0](LICENSE), and the relay in `server/` under the
  [AGPL-3.0](server/LICENSE). Your contribution is released under the same licence,
  and under the [store grant](#all-your-code-are-belong-to-us) below.

## All your code are belong to us

SPPPD may one day ship on app stores, such as Apple's App Store, whose terms don't fit
the GPL or CC BY-SA. So that one contribution can't block that, sending one also means
this:

- You keep the copyright to your work, and it stays released under the licence above.
- You also give the project's maintainer (vanillaiice) a permanent, worldwide,
  non-exclusive, royalty-free licence to use, change and distribute your contribution,
  as part of SPPPD, under other terms as well, including those of app stores.
- You confirm the work is yours to give, as the rules above ask.

The source stays open either way: every version of SPPPD on a store is built from this
repository, under the GPL.

## Bugs

Report a bug on the Discord or in an issue. Say which version you were playing (it's
on the main menu) and on what device, what you did, and what happened.
