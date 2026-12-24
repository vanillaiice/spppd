# SPPPD Sound

How to make a sound for the game, then the style guide, the measurements behind it and
what the 2026-11 pass changed.

Every sound is synthesised by `src/audio.lua` and cached; the builds ship the cache
already made. A sound's parameters are its source. A file in `assets/sounds/` takes a
sound's place (`src/sound_files.lua`): the tyres' `squeal` and `burnout` do. Sounds
recorded or made by people are wanted, to replace these a piece at a time: start with
[Making a sound for the game](#making-a-sound-for-the-game).

## Making a sound for the game

This section is for anyone who wants to record or make a sound: what's wanted, how long,
and in what format. No code is needed: send the files, and wiring them in and setting
their levels is the project's job. [CONTRIBUTING.md](CONTRIBUTING.md) has the rules, the
licence and how to send your work, and [ART.md](ART.md) is the same guide for art.

You can skip the rest of this page, except [Rulings from play](#rulings-from-play), which
says what has been tried and disliked. You can [hear yours in the
game](#hear-it-in-the-game) before you send it, except an engine: those aren't loaded from
files yet. One engine, or one sound, is a whole contribution.

### Hear what's there now

Download the `.love` file from the
[latest release](https://github.com/vanillaiice/spppd/releases/latest). It's a zip: rename
it to `.zip` and open it. The recorded ones are in `assets/sounds/`, and every sound the game
makes is in `soundcache/` as a WAV, under the names used
here, and the songs are in `musiccache/`. Engines go by how they're built instead of by
car: `engineflat4cross_5450_123_unequal_2.wav` is a flat four's `mid`, with `_1` its `low`
and `_3` its `high`. From the source on Linux, this writes them for
the code as it stands:

    ./bin/love12 . --sounds new dist/sfx/new

### Hear it in the game

This needs 5.4 or newer, or the source. The game looks in its save folder
before its own files, so put your sounds there under the names below:

    assets/sounds/squeal.wav
    assets/sounds/impact2_1.wav
    assets/sounds/impact2_2.wav
    assets/music/night_shift.ogg

MUSIC FOLDER, in FREESTYLE's setup, opens `music` inside the save folder: `assets` goes
next to it. Start the game again to hear a change. Your sound plays as loud as the one it
replaces, however loud the file is, and a one-shot with several versions plays them at
random. A song shows up in SETTINGS, SONG. If a file can't be used, the game plays its own
instead, and `asset-problems.txt` in the save folder says why. Take your files out again to
go back.

With the source, `make sound-check` lists what's wrong with your files, there or in the
repository's own `assets/`. Files in the repository play as they are, so run
`make sound-level` on them first: it writes them again, in place, as loud as they have to
be, sounds as WAV and songs as Ogg Vorbis (with `ffmpeg`). Keep your originals.

### Format

- **WAV or FLAC, 44.1 kHz, 16-bit or 24-bit, mono.** Music can be stereo.
- **Dry:** no reverb, echo or room.
- **Clean:** no clipping, hum, voices, birds or wind on the microphone. Peaks at about
  -1 dBFS. Don't compress it to make it loud: the game sets how loud each sound plays.
- **One-shots** start at once, with no silence in front, and fade to nothing over at least
  the last 30 ms.
- **Loops** repeat with no click, dip or swell where they join, and nothing in them stands
  out enough to be heard coming round again.
- **Leave out the changes of speed.** The game raises and lowers a loop's pitch and volume
  as the car speeds up, so a loop holds one steady speed or effort.
- **Check it on a phone's speaker.** Many people play on one, and it has almost nothing
  under 300 Hz.
- **Send the longer, uncut recording too,** if there is one.

### Engines

The most wanted of all. An engine is a set of steady recordings, each held at one RPM. The
game fades from one to the next as the revs change, and shifts each one's pitch to fit in
between.

| File | What | Length |
| --- | --- | --- |
| `idle` | Ticking over, no throttle | 1 to 2 s, loop |
| `low`, `mid`, `high` | Pulling, on the throttle, held at that RPM | 1 to 2 s each, loop |
| `overrun` | Off the throttle, at the `mid` RPM | 1 to 2 s, loop |
| `limiter` | Bouncing off the rev limiter | 1 to 2 s, loop |
| `blip` | One quick stab of the throttle, for a downshift | About 0.35 s |
| `pop_1`, `pop_2` | A small pop from the exhaust after a lift | About 0.15 s |
| `bang_1`, `bang_2` | A bigger one, for a hard upshift | About 0.3 s |

`idle`, `low`, `mid`, `high` and `overrun` make a usable engine. The rest can come later,
or stay as they are.

- **Name each file with its real RPM,** such as `mid_3150.wav`. Within 10% of the table is
  fine, and what matters is that the number is right.
- **Hold the revs still.** A drift of 50 rpm can be heard in a loop. Put a whole number of
  engine cycles, two turns of the crank each, in the loop.
- **Under load is best:** on a dynamometer, or pulling up a hill in a high gear. An engine
  revved in neutral sounds thin. Use the same microphone, place and level for the whole set.
- **Record the exhaust,** about a metre from the pipe and off to one side, out of the blast.
  A second track from the engine bay is welcome, as a file of its own.
- **Turbo and supercharger noise** plays from its own files (below), so the less of it
  here, the better.
- **`mid` matters most.** It's also what the cars around you play.
- **Be safe and legal.** Record on private ground or a dyno, with somebody else driving.

The RPMs, by car. An engine of the same layout and about the same size will do, and so
will one built in a synth:

| Car | File name | Engine | Idle | Low | Mid | High | Limiter |
| --- | --- | --- | --- | --- | --- | --- | --- |
| HOT HATCH | `hot_hatch` | 1.8 L inline four, a wilder cam from 69% of the redline | 1,100 | 1,700 | 4,750 | 7,550 | 8,600 |
| TARTAN | `tartan` | 2.0 L inline four, one turbo | 900 | 1,350 | 3,050 | 5,450 | 6,800 |
| 4WD MONSTER | `4wd_monster` | 2.0 L inline four, one turbo, anti-lag | 900 | 1,400 | 3,150 | 5,600 | 7,000 |
| BOXER | `boxer` | 2.5 L flat four, unequal headers, one turbo | 900 | 1,350 | 3,050 | 5,450 | 6,800 |
| ROCKET | `rocket` | 3.8 L flat six, two turbos, strident | 1,000 | 1,550 | 3,500 | 6,250 | 7,800 |
| SIX SHOOTER | `six_shooter` | 3.0 L inline six, one turbo | 950 | 1,450 | 3,250 | 5,750 | 7,200 |
| KAIJU | `kaiju` | 2.6 L inline six, two turbos, strident | 1,050 | 1,600 | 3,600 | 6,400 | 8,000 |
| ZIGZAG | `zigzag` | 3.5 L V6, unequal headers | 1,000 | 1,500 | 3,400 | 6,000 | 7,500 |
| MUSCLE MONSTER | `muscle_monster` | 6.2 L V8, cross-plane crank, supercharged, lumpy idle | 850 | 1,300 | 2,900 | 5,100 | 6,400 |
| SCREAMER | `screamer` | 5.5 L V8, flat-plane crank, strident | 1,100 | 1,700 | 3,850 | 6,900 | 8,600 |
| SAMURAI | `samurai` | 5.7 L V8, cross-plane crank, muffled | 800 | 1,250 | 2,800 | 4,950 | 6,200 |
| BIG BULL | `big_bull` | 4.0 L V8, cross-plane crank, two turbos | 900 | 1,350 | 3,050 | 5,450 | 6,800 |
| ZAPPER | `zapper` | Electric, playing a made-up 2.0 L four through speakers | 900 | 1,400 | 3,150 | 5,600 | 7,000 |
| WEDGE | `wedge` | 6.5 L V12, strident | 1,100 | 1,700 | 3,850 | 6,800 | 8,500 |
| QUAD TURBO | `quad_turbo` | 8.0 L V16, four turbos | 850 | 1,300 | 2,900 | 5,100 | 6,400 |
| BAJA BEAST | `baja_beast` | 6.2 L V8, cross-plane crank, supercharged, lumpy idle | 800 | 1,250 | 2,800 | 4,950 | 6,200 |
| BUCKAROO | `buckaroo` | 2.7 L V6, two turbos | 800 | 1,200 | 2,700 | 4,800 | 6,000 |
| OPEN WHEELER | `open_wheeler` | 1.6 L V6, one turbo, race engine | 2,500 | 2,500 | 5,650 | 10,000 | 12,500 |
| FORMULA KID | `formula_kid` | 1.6 L inline four, one turbo, race engine | 1,450 | 1,450 | 3,250 | 5,750 | 7,200 |
| SMILEY | `smiley` | 1.8 L inline four | 1,000 | 1,500 | 3,400 | 6,000 | 7,500 |
| TOFU RUNNER | `tofu_runner` | 1.6 L inline four, strident | 1,050 | 1,650 | 3,700 | 6,550 | 8,200 |
| APEX | `apex` | 1.3 L 2-rotor rotary, two turbos in sequence | 1,100 | 1,700 | 3,850 | 6,800 | 8,500 |
| KILLER B | `killer_b` | 1.8 L inline four, one turbo, supercharged, anti-lag, race engine | 1,700 | 1,700 | 3,800 | 6,700 | 8,400 |

CYBER has no engine: its electric whine is `motor`, below. If this table and a car's file
in `src/entities/vehicles/` disagree, the file is right.

### Everything else

"Pitched" is how far the game shifts a loop's pitch as it plays, 1 being as recorded. Make
sure it still sounds right at both ends.

**Tyres and road,** all loops:

| File | What | Length | Pitched |
| --- | --- | --- | --- |
| `squeal` | Tyres well past their grip: a few rough notes that wander and clash round 900 Hz, not one clean one. Held for seconds at a time | 1.5 to 3 s | 0.94 to 1.1 |
| `burnout` | Tyres spinning on the spot: denser and higher than the squeal, about 1130 Hz. Held for seconds | 1.5 to 3 s | 0.9 to 1.1 |
| `scrub` | Tyres starting to slide: a dull rub | 1.5 to 3 s | 0.9 to 1.1 |
| `road` | Tyres rolling on asphalt: a dark rumble with no hiss | 1.5 to 3 s | 0.7 to 1.4 |
| `loose` | Grass, sand and dirt: soft | 1.2 to 3 s | 0.75 to 1.1 |
| `kerb` | Tyres rattling over a ribbed kerb, about 19 ribs a second | 1 s | 0.5 to 1.9 |
| `wind` | Air over the car, low, in slow gusts | 3 to 5 s | 0.85 to 1.3 |
| `grind` | Metal dragged along a barrier | 1.2 to 3 s | 0.75 to 1.3 |

**Crashes,** one-shots. They have to sound like different sizes with your eyes shut, and
two or three versions of each are welcome:

| File | What | Length |
| --- | --- | --- |
| `chirp` | A tyre letting go all at once: one short squeak, about 1200 to 1300 Hz. Several versions | 0.17 to 0.25 s |
| `scrape` | The lightest touch. Knocked-over cones use it too | 0.06 s |
| `impact1` | A tap | 0.2 s |
| `impact2` | A hit | 0.4 s |
| `impact3` | A crash, with bits falling off after it | 0.85 s |

The loudest moment comes in the first 10 ms. Metal is dead and dull: nothing rings.

**Turbo, supercharger and boost:**

| File | What | Length | Pitched |
| --- | --- | --- | --- |
| `turbo1`, `turbo2`, `turbo4` | One, two or four turbos at speed: air, with a faint whistle under it | 1.7 to 3 s, loop | 0.65 to 1.35 |
| `turboboost1`, `turboboost2`, `turboboost4` | The rush on top while boost is on, brightest around 2 kHz | 1.7 to 3 s, loop | 0.9 to 1.1 |
| `blower` | A supercharger's whine: one clean, round note, at about 1 kHz | 1.7 to 3 s, loop | 0.35 to 1.65 |
| `motor` | An electric motor's whine, low, at about 210 Hz | 1.5 to 3 s, loop | 0.5 to 2.2 |
| `boostgas` | Boost on a car with no turbo: a can slowly letting out air, under pressure | 1.7 to 3 s, loop | 0.9 to 1.1 |
| `flame` | Fire roaring out of the exhaust | 1.5 to 3 s, loop | 0.9 to 1.1 |
| `blowoff` | The valve letting go of the pressure: psssh | 0.55 s | |
| `vent` | The flutter with no valve: stu-tu-tu | 0.6 s | |

**The car and the game:**

| File | What | Length |
| --- | --- | --- |
| `horn` | A two-note car horn, held. Pitched 0.7 to 1.25, lower on a heavier car | 0.5 to 1 s, loop |
| `shift` | The clunk of a gear going in | 0.14 s |
| `whoosh` | A trackside board flicking past at speed | 0.55 s |
| `startup` | The splash screen: a V8 flaring up | 1.7 s |
| `beep` | Each red start light | 0.23 s |
| `go` | Lights out: the same voice, an octave up | 0.64 s |
| `lap` | A lap done | 0.4 s |
| `finish` | Crossing the line | 0.95 s |
| `click`, `select` | Moving in a menu, and choosing | 0.02 s, 0.07 s |

`beep` to `select` are the game talking, not the car, and share one voice: chiptune today.
Replace them as a set, so they still match.

**Music** plays in the menus, as a loop of 30 seconds to 2 minutes. Mono or stereo, any
style that sits behind menu clicks and can be heard for ten minutes without wearing out.
Give it a name: it gets a row in SETTINGS, SONG. Original music only, not a cover.

### Files

Put finished files under `assets/`, which goes into every build, and projects and uncut
recordings under `art/`, which doesn't:

    assets/sounds/squeal.wav
    assets/sounds/engines/boxer/idle_900.wav
    assets/sounds/engines/boxer/mid_3050.wav
    assets/music/night_shift.ogg
    art/sounds/boxer_uncut.flac

Several versions of a one-shot end in `_1`, `_2` and so on. A song's name is up to 16 small
letters, digits and `_`, and it can come as WAV, FLAC or Ogg. Link to anything over 20 MB
instead of adding it.

### Before you send it

- [ ] Recorded or made by you, with no AI and no sample packs, beyond what
      [CONTRIBUTING.md](CONTRIBUTING.md) allows.
- [ ] 44.1 kHz, mono, dry, and peaking at about -1 dBFS with nothing clipped.
- [ ] A loop played for a minute shows no join and doesn't tire you.
- [ ] A one-shot starts at once and ends in silence.
- [ ] Engine files have their RPM in the name.
- [ ] You've heard it on a phone.
- [ ] You've said how you made it, what it replaces, and the name to credit.

**To measure it the way the project does,** put your files in a folder and run
`pip install -r tests/sound/requirements.txt`, then
`python3 tests/sound/analyze.py <folder>`. It prints levels, spectrum and envelopes, and
takes every file for a one-shot. It's optional.

## Reading the rest

**How to read the numbers.** "Measured" means a tool produced the figure from the
rendered samples or from the real `audio.update`. "Inferred" means it's reasoning from
those. By ear, the pass's first version of the speed, slide and boost sounds failed,
and the numbers had called them fine. What replaced them was picked by ear on the
bench, out of three takes of each, but hasn't been judged in a race. Nothing else here
says a sound is better. [What to listen for](#what-to-listen-for)
lists what only ears can settle.

## Style guide

Every new sound has to meet this.

### Format

44.1 kHz, 16-bit, mono, rendered in Lua. The target feel is a cohesive, believable
arcade car, not samples of a real one.

The menu music (`src/music.lua`) is the one exception: 22.05 kHz, because everything in
it is low-passed under 3 kHz and it's 30 s long. It renders a slice a frame while the
menu is up, never in `audio.load`, and keeps its own cache folder, `musiccache/`, so a
change to either file leaves the other's renders alone.

### Palette

| Ingredient | Used for |
| --- | --- |
| Square waves, plain sfxr | Anything that's the game talking: lights, lap, menus, finish |
| Stepped noise (sfxr's sample-and-hold) | Crunch, grit, anything mechanical breaking |
| White noise through a low-pass and a high-pass, moving | Air and rubber: road, wind, off-road, scrub, boost, turbo |
| Noise ringing in resonators | Pipes, dead metal. Never a clean sine for a mechanical sound |
| Sines a little off each other, each wandering and flickering, over a band of noise | Rubber stick-slipping: the squeal |
| Sines | Only things that really whine: thump under a crash, and a turbo's faint whistle, which must wander |
| A sine with a touch of its 2nd and 3rd harmonics | The supercharger's whine, and nothing else |
| Slides that fall, noise that coarsens as it dies | How things end |
| Pulse lead, saw bass, sine-drop kick, noise drums, all low-passed | The menu music, and nothing else |

### Rulings from play

These came from the user playing the game. Measurements don't overrule them.

- Metal stays dead. "Sound pans hitting each others. Horrible", and "sounds like a
  clank". No long clean partials: a tail's strongest partial stays within about 18 dB
  of the band around it, and `a crash is dead metal` tests that it doesn't repeat.
- Off-road stays soft. It was "too rough" once. `loose` keeps its smoothness test.
- CYBER doesn't sound like a UFO: no clean partials sliding together.
- SAMURAI was "too distorted". Add top end after the saturation, never by driving it.
- NA engines aim at the startup's flare. Compare octave by octave at the same rpm.
- More cylinders are rougher, against real physics, by choice.
- Braking doesn't make the tyres sound: it would nag every corner.
- A downshift off the gas gets one clean rev blip, and nothing else: no clunk. This
  replaces an earlier ruling that downshifts stay silent. The startup stays as it is.
- Speed isn't static. "Horrible and static/white noise" was road and wind, which were
  white noise with a gentle slope, pitched up as the car went faster. No steady sound
  is broadband, and speed must not brighten one.
- A slide isn't noise either, and it has to last. It was "horrible, especially when
  higher". A real drift pins `slide` at 1, so the top of the range is what a slide
  sounds like for seconds at a time. Judge it held, not as a moment.
- Boost is "smooth like a can slowly releasing air, but with pressure", never "too
  strident". Smooth roll-off, a chest under it, a swell in, a slow sigh out.
- The takes picked by ear, each out of three: speed is rumble and air, not mostly air
  and not rumble alone. Slide was a low rubber howl until 2026-12-23 (below), not a higher squeal and not a
  scuff alone. Boost is gas with a chest, not a deeper push and not an airier can.

- The squeal has to be heard over the engine. Raising it alone wasn't enough (2026-12-23):
  the two share a band. So the engine and what feeds it give up to 40% (`audio.SQUEAL_DUCK`) while it lasts. A burnout squeals too, and
  so do the two nearest rivals, panned and with Doppler (`audio.RIVAL_SQUEAL`).

- The squeal is built like a real one (2026-12-23). The buzzy 490 Hz howl was "too high
  pitched", yet two recordings of real tyres sit higher, at 900 to 1050 Hz: what read as
  shrill was one steady note with a clean ladder of harmonics. Out of three takes the one
  at the real pitch was picked over two lower ones. It sinks as the slide deepens.

- Boost sounds like what feeds the engine, not one sound for every car. An NA car keeps
  the gas. A supercharger's whine and CYBER's motor get louder and climb. A turbo car
  was "barely" different with its own loop turned up, because that loop sits in the
  exhaust's band: it added 2 dB at 4 kHz where the gas added 10. What reads as boost is
  the lift around 2 kHz. So a turbo car gets a layer of its own there, air and a noise
  whistle, picked by ear out of whistle, roar and both. Check where a change lands
  before turning anything up.
- On boost a forced engine pushes too: a turbo or supercharged car's exhaust and
  limiter come up 25% (about 2 dB), where the exhaust used to step back 18% for the
  turbo's layer. The user asked for "the turbo and engine sounds" both boosted. The
  layer still stands out, because the exhaust lives below 2 kHz. NA cars and CYBER
  keep their engine level: the gas and the motor say boost there.

- The turbo sounded "like a robot screaming" and too high: a near-pure tone at 1.1 to
  1.7 kHz, sliding up a 3:1 range to 2.3 kHz. It's now air with a faint wandering whistle
  under it, picked by ear on the bench out of three, and pressure lifts it by about half
  an octave. Don't put a clean tone or a wide sweep back.
- The supercharger is the opposite case: a clean note, and the note dominates. Three
  rounds of takes failed for keeping it low and buried in noise and detuning:
  "missing that signature whine", "it's like piiiiin". The bright 20% pulse picked
  then, climbing to 1650 Hz, turned out "too strident" in play (2026-12-22): half its
  energy at full revs was over 2.5 kHz. It's now nearly a sine, 350 to 1350 Hz, about
  3 dB quieter, picked by ear over a twin screw's whirr and a lower whine with intake.
  Don't bury it, and don't brighten it.
- The same day turbos were called "a ghost or hollow can or wind", but three
  replacements (a steady hiss with no note, a high thin whistle, air chopped by the
  exhaust pulses) were all "trash", and the user kept the turbo as it is.
- APEX's rotary tone is a street engine's, smooth and buzzy: picked by ear out of
  three, over a bridge port and a higher, harder race port. But with no brap at all it
  was "not it, it needs more brap". The brap on it was picked out of three: at idle, on
  a lift and low down on the gas, gone by about 6,000 rpm. Not idle alone, and not
  everywhere but the top. Its blow-off is the compressor chopping the air with no valve, stu-tu-tu,
  over the last of a hiss, picked over a bright valve psssh and over both together.
  Both still want judging in a race.
- Engines didn't sound like the cars they're drawn from: the user named a boxer's
  uneven rumble, a flat six's strident roar and a big single turbo. Each is now an
  engine field (CARS.md), and each was picked by ear out of three, all C: unequal
  headers gallop, every other pulse early and weaker, over one bank arriving late,
  mildly or hard; a howl screams, its harmonics ringing hard around 1.5 and 2.4 kHz
  through shorter pipes, over a plain metal edge and a milder ring; a loud turbo has
  more whistle in its own spool sample, over louder alone and louder with a flutter.
  `CHARACTER` in `src/audio.lua` holds them.

### Who owns which band

Sounds that share a band mask each other, so each thing that has to be heard gets a
place of its own. Inferred from the spectra. The tyres are the exception: their note
was picked by ear and shares the engine's band, so what separates them is being a
different kind of sound.

| Band | Owner |
| --- | --- |
| 60 Hz to 1 kHz | Engine. Crash thumps pass through. Road and wind sit under it, quietly |
| 300 Hz to 1 kHz | The engine's phone presence. Keep this strong. The tyres' notes sit at the top of it, at about 980 Hz, and so does the turbo's whistle, at 470 to 680 Hz under full pressure |
| 1 to 2.5 kHz | The squeal's second harmonic, the turbo's air, menus, the top of the boost |
| 3 kHz and up | Nothing steady. Only crash edges and other things that are over quickly |

### Levels

Files have rules, but what counts is the level as played, because `audio.update`
scales everything. These are as played, at full VOLUME, from `mix.py`, as full range
then through the assumed phone corner. The VOLUME setting defaults to 0.8, -1.9 dB.

| Category | LUFS |
| --- | --- |
| Whole mix, cruising | -14 ±2, phone -17 ±2 |
| Engine, at cruise | -15 ±2, phone -19 ±3 |
| Engine, idling | -25 ±2, phone -33 to -38. Electric is exempt: it's silent at rest |
| Engine, lift off | At least 3 dB under cruise |
| Tyres in a full drift | -27.5, phone -27.5 |
| Grinding along a wall | -22, phone -22 |
| Road | -29 at 40 m/s, -24 at 70 |
| Wind | -28 at 70 m/s, -36 at 40 |
| Off-road | -28, phone -29 |
| Boost, NA | -20 full, -24 near empty |
| Boost, added to a turbo car | +10 to +14 dB around 2 kHz against no boost, bigger with more turbos. Under 6% above 4 kHz |
| Shift | -23, phone -29 |
| Lights, lap, finish | -14 to -21 |
| Menus | -29 to -33 |
| Menu music | -21 as played (`LEVEL` 0.8 on files rendered to -19.4), phone about -22.5. Every take renders to the same RMS, so they match within 0.1 dB |

Crashes are measured by how far they lift the loudness over a steady drive, in 400 ms
windows: graze under 1 dB, tap about 1, hit 2 to 4, crash 5 or more. Sizes must not
overlap, and harder must never be quieter.

Car to car, a scene's mix stays within about 4 dB, on either kind of speaker.

### File rules

- Peak at or under -0.5 dBFS. Engine loops stop at `LOOP_PEAK`, -0.9 dBFS.
- DC under 1%. Anything with firing pulses or saturation gets `dcBlock`.
- Nothing reaches `soundData`'s clamp at ±1, which clips in silence. Scaling a clipped
  signal down afterwards hides it from every peak meter, so check the crest factor:
  at least 7 dB for noise, and at least 11 dB for a crash. `atan` tops out at 1.57, so
  scale it.
- First sample near zero, and at least 30 ms of fade at the end of a one-shot.
- **Nothing that plays for seconds is static.** As played, at the highest pitch it
  gets: spectral flatness under 0.35 from 200 Hz to 8 kHz, and at most about 5% of its
  energy above 4 kHz. Look at those two, not only loudness. The old boost read 0.93 and
  about two thirds, and passing every level target said nothing about that. Read `flat` and `high`
  in `analyze.py`'s spectrum table as faults, not as notes. `blower` was once let
  off, at 21% above 4 kHz at full revs, and was "too strident". It's under 1% now.
- A steady noise moves, by `wander` or `swell`. Fresh noise that doesn't is a fault on
  the line, not a sound.

### Envelopes

| Kind | Attack | Body | End |
| --- | --- | --- | --- |
| Crash | Loudest within 10 ms | Falls away at once, no plateau | Gone by its length, 0.2 to 0.85 s by size |
| Menus and lights | Under 1 ms | Held, sfxr's decay | About 20 ms to 0.6 s |
| Gas and air one-shots | About 15 ms | Falling pitch | Up to 0.6 s |
| Loops | None: faded in `audio.update`. Boost swells in over 0.1 s and sighs out over 0.3 s | No step at the join. Only what's meant to move may move: wind gusts on purpose | |

### Loops

Whole cycles of whatever repeats, then `crossfade` with how much of the sound is
unrelated noise: 0 for engines and the squeal, 1 for noise, 0.5 for the motor. Getting
that wrong dips or swells at the join once per loop.

### Variation

Repeated one-shots vary in pitch: 6% for crashes (plus a little level), 7% for shifts
and blow-offs, 3% for menus. The start lights and the finish don't: they're signals.

### Cost

First launch renders everything, on phones with no JIT. `love . --sounds new <folder>`
prints the time with the JIT off. It's at 2.4 to 2.8 s now, run to run, which is over budget: keep it
within 10% of 1.9 s, which took about 12 s on the Galaxy A04. Compare several runs, as
one is too noisy to judge a small change. The supercharger takes about 0.04 s and the
three turbos about 0.33 s, and shortening their 1.7 s loops is the first place to save. Anything longer has to pay for itself: shorten a loop, or drop
oversampling somewhere it isn't doing anything.

The menu music isn't part of that budget: it renders in 4 ms slices over menu frames,
0.25 to 0.6 s a take with the JIT off, so a first launch opens on a quiet menu for a
moment. `--sounds new` prints its times separately.

## Inventory

| Sound | Made by | When | How it plays |
| --- | --- | --- | --- |
| `engine<voice>_1..3` | `engineData` | Always, by car | Loops at rpm / rendered rpm, handing over by rpm, volume by revs and throttle |
| `engine<voice>_idle` | `engineData` | Near idle, throttle shut | Loop, pitch follows rpm |
| `engine<voice>_overrun` | `engineData` | Throttle shut | Loop, pitch follows rpm |
| `engine<voice>_limiter` | `engineData` | `model.limiting` | Loop, fades in at 30 per second |
| `engine<voice>_blip` | `blipData` | A downshift off the gas | One-shot, pitched to the revs the gear lands at, the engine ducked under it |
| `turbo1,2,4` | `turboData` | On power, by car | Loop, pitch and volume from pressure |
| `blower` | `blowerData` | Supercharged cars | Loop, pitch and volume from revs |
| `motor` | `motorData` | CYBER, and a rival CYBER | Loop, pitch from revs |
| `scrub` | `bandNoise` | Sliding, off the brakes or over 10 degrees sideways, or in a burnout, or slipping under heavy braking at speed | Loop, volume from slide, pitch from speed |
| `squeal` | `squealData` | Well past the limit, off the brakes or over 10 degrees sideways, or in a burnout | Loop, volume from slide, pitch from speed and slide |
| `grind` | `grindData` | Touching a barrier or car | Loop, volume from contact and speed |
| `road` | `bandNoise` | Moving | Loop, pitch and volume from speed |
| `wind` | `bandNoise` | Over 18 m/s | Loop, from speed and slipstream |
| `loose` | `bandNoise` | Grass, gravel | Loop, from share of wheels and speed |
| `kerb` | `kerbData` | Kerbs and gutters | Loop, pitch and volume from speed |
| `boostgas` | `bandNoise` | Boost on an NA car | Loop, pitch and level sag as the tank empties |
| `turboboost1`, `2`, `4` | `bandNoise` | Boost on a turbo car | Loop, pitch and level sag as the tank empties, with a blow-off when it stops |
| `flame` | `flameData` | The top-gear fire, and the flame cheat | Loop, volume from the fire |
| `horn` | `hornData` | H, B, Circle or the HORN button | Loop, pitch from mass. Rival has its own |
| `impact1,2,3` | `crashData` | Crash, by strength | One-shot, 2 voices each, ±6% pitch, pitch from mass |
| `scrape` | sfxr | A graze, strength under 0.15 | One-shot, 2 voices, ±6% pitch |
| `shift` | model | Upshift | One-shot at 0.55, ±7% pitch |
| `blowoff` | model | Pressure dumped | One-shot, volume from pressure, pitch from turbos, ±7% |
| `vent` | model | Pressure dumped with no valve (`blowoff = "flutter"`) | One-shot, as `blowoff` |
| `whoosh` | model | A board passing at speed, and the race intro | One-shot, volume, pitch and side from the pass |
| `pop<car>_<n>` | model | Crackle, after a lift | One-shot, each car its own (`audio.backfireOf`): a ripple of pulses spaced as its cylinders fire, through its own pipes; a turbo dulls it, anti-lag rings, a big engine whumps. Two takes each |
| `bang<car>_<n>` | model | Anti-lag, a hard upshift, the top-gear fire | One-shot: the car's ripple hit harder through bigger pipes, then again behind it (three times with anti-lag) |
| `beep`, `go` | sfxr | Start lights | One-shot at 0.6 and 0.7 |
| `lap` | sfxr | A lap, except the last | One-shot at 0.5 |
| `finish` | model | Crossing the line | One-shot at 0.6, lower if not first |
| `click`, `select` | sfxr | Menus, and `select` on a respawn | One-shot at 0.3, ±3% (0.5 on a respawn) |
| `startup` | model | The splash | One-shot at 0.8 |
| `music_a`, `b`, `c` | `src/music.lua` | Menu screens, while MUSIC is on, the one SONG picks | Loop at 0.8, fades in over 1.2 s and out over 0.35 s, pauses at zero and resumes where it was |

All are static sources. The radio is the only stream. Loops pause at zero volume, and
`audio.play` restarts its source, so a sound can't pile up on itself.

## What the pass found and did

Ranked by how much each should change the feel of the game. That order is judgement.
The numbers in it are measured.

| # | Issue | Measured before | Change | Measured after |
| --- | --- | --- | --- | --- |
| 1 | Crashes sound the same at any strength | Crash strength runs 0.17 to 27, but volume was `min(1, 0.25 + s)`, full by 0.75. Lift +0.8 to +1 dB at every size. One sample, flat for its first 80 ms | Three sizes on a log scale, a graze, a real hit at the start, engine ducks on a big one, pitch by mass | Lift +0.1 graze, +1.4 tap, +2.1 and +4.4 hit, +5.4 and +6.4 crash |
| 2 | A drift can barely be heard | Tyres -33.9 LUFS, 18 dB under the engine and 8 under road noise. 7 to 18 dB under everything else at 1 to 2.5 kHz, by car | A low rubber howl over a duller scrub, once well past the limit. The first version was narrow noise, and failed by ear | Tyres -27.1. From 12 dB under everything else at 1 to 2.5 kHz to 2 dB under, by car, and QUAD TURBO's whistle sits in that band |
| 3 | The engine vanishes on a phone | 80 to 96% of its energy under 200 Hz. Lost 8.8 dB through the phone corner. Blower 3.5 dB over its own engine there | A rasp from each burst, a shelf after the saturation, loops levelled by what's above 300 Hz, blower down 2.5 dB | Same -15.4 on full range, -20.9 on a phone, +3.3 dB. Loses 5.5 dB. Blower 2.3 dB under the engine |
| 4 | Cars vary widely on a phone | Spread 6.3 dB cruising, 10.9 on the limiter | The same levelling | 3.8 and 4.3 dB |
| 5 | Dragging along a wall is silent | `postSolve` drops under 200 N·s, which at 120 Hz is any force under 24 kN. Only BAJA BEAST got through, as a 63 ms blip every 120 ms | A `grind` loop from any contact | -21.6 LUFS while touching, and silent when stopped |
| 6 | Idle is nearly silent | -28 to -32 LUFS. -37 to -50 on a phone. Only pitched-down loops played | A loop of its own for each engine, ticking over | -25, and -33 to -38 on a phone |
| 7 | Revs dip at every crossover | Mean -3.2 dB. Worst sweep dip 4 dB, on OPEN WHEELER | Handover by power, and much narrower | Worst sweep dip 2.3 dB, and brief. See limits |
| 8 | Noise loops breathe | -1.2 to -2.2 dB at the join, 1.6 to 3.1 dB of ripple | `crossfade` by how much is noise | No dip left but the motor's -1.2. What ripple remains is texture put there on purpose |
| 9 | A hard hit could be lost | The gap was shared, so a light contact could swallow the big one straight after it, even in the same step | Only the hardest contact of a step plays, and a bigger hit gets through the gap | Tested in `impactLevel` and by reading. Not exercised in a live crash |
| 10 | Engines sit off centre | DC up to 6.1% | `dcBlock` | 0.23% at most, on any sound |
| 11 | The menus repeat exactly | No variation | ±3% pitch | |

### What listening overturned

The first report said road, wind, off-road, boost and scrub had "kept their loudness and
spectrum", as if that were a pass. It was the fault. Measured as played, before and
after the rebuild, for the same moment in a race:

| Sound | Centre of energy | Flatness, 1 is white noise | Energy above 2 kHz | LUFS |
| --- | --- | --- | --- | --- |
| Road, 70 m/s | 2455 > 358 Hz | 0.48 > 0.00 | 34% > 0.3% | -24.7 > -23.8 |
| Wind, 70 m/s | 4603 > 725 Hz | 0.80 > 0.02 | 65% > 1.5% | -28.4 > -27.9 |
| Boost, full tank | 5546 > 1625 Hz | 0.93 > 0.31 | 87% > 32% | -17.4 > -20.3 |
| Scrub, slide 1 | 1395 > 815 Hz | 0.24 > 0.04 | 21% > 4% | -30.6 > -29.7 |
| Squeal, slide 1 | 1457 > 776 Hz | 0.02 > 0.00 | Two thin noise bands > a note and its harmonics, 3% | -25.0 > -29.2 |
| Off-road | 2290 > 449 Hz | 0.43 > 0.01 | 29% > 0.6% | -26.1 > -27.7 |

- **Road and wind** went from white noise with a gentle slope to a dark rumble and low,
  gusting air. Speed used to nearly double their pitch, which is what made them hiss
  more the faster you went. Now it moves pitch far less, road keeps getting louder up
  to 70 m/s where it used to stop at 31, and the road's texture is what speeds up.
- **The squeal** was noise through two thin bands, and a real drift holds it at its
  loudest. It's now a note at about 520 Hz with its harmonics, 4 dB quieter. It's
  still 5 to 6 dB over the original at 1 to 2.5 kHz. Against the first version of the
  squeal, that band is 4 to 6 dB lower.
- **Boost** was the loudest noise in the game and 87% over 2 kHz. It now has a -12 dB per
  octave roll-off from 2.4 kHz, a chest under 320 Hz, a 0.1 s swell in, a 0.3 s sigh out,
  and loses up to 30% of its level as the tank empties.
- **Engine.** The rasp raised the noise above 1 kHz by 6 to 7 dB at the top of the revs,
  and making the rasp repeat with the engine cycle barely helped, because most of that
  noise was the bursts' own, run together and lifted by the shelf. So the bursts use the
  same repeating grain up high, and low revs keep their roughness. At the V8's top
  loop the noise fell from -10.1 dB of the whole sound to -15.5, against -11.0 originally.
  Above 1 kHz it's -21.6, against -16.4 at first and -23.2 originally.
- **Off-road** was the same fault, though nobody had complained. Left as it was, it
  would have become the one hiss left, so it went with the rest and got softer, which
  is what its ruling asks for.

### Left alone

Measured identical, so not touched by accident: `beep`, `go`, `click`, `select`, `lap`,
`finish`, `horn`, `blowoff`, `startup`. These already fit the family, and the
user had played most of them. `turbo1,2,4` and `blower` were left alone too, and failed
by ear later: see the rulings.

Boost and scrub stopped being sfxr presets: at their settings sfxr's noise is plain
white, so eightfold oversampling did nothing measurable and took 22% of the first
launch. They use sfxr's filters directly, for about a fifth of the cost.

### Still to check
- The pause menu still cuts the loops off with `audio.silence`. OpenAL Soft fades a
  stopped source, from memory of its code, so this probably doesn't click. Not tested.

## Before and after

### One file at a time

| | Before | After |
| --- | --- | --- |
| Sounds | 57 | 68 |
| Sample rate, depth, channels | 44.1 kHz, 16-bit, mono | Same |
| Largest DC offset | 6.10% | 0.23% |
| Clamped samples | 0 | 0 |
| Highest peak | -0.7 dBFS | -0.5 dBFS |
| Engine speed loops, LUFS | -16.6 to -9.0 | -13.4 to -9.2 |
| Worst dip at a noise loop's join | -2.2 dB | -1.2 dB |
| Worst unplanned ripple in a noise loop | 3.1 dB | 2.6 dB, the road's texture. Wind's 6.9 dB is its gusts |

| New sound | Peak | LUFS | Phone | Crest | Attack | Length |
| --- | --- | --- | --- | --- | --- | --- |
| `impact1` | -1.5 | -18.3 | -19.8 | 14.8 dB | 2 ms | 0.20 s |
| `impact2` | -1.1 | -14.7 | -17.3 | 13.0 dB | 4 ms | 0.40 s |
| `impact3` | -0.5 | -11.2 | -12.2 | 11.4 dB | 6 ms | 0.85 s |
| `squeal` | -3.1 | -15.3 | -15.4 | 12.0 dB | Loop | 1.5 s |
| `grind` | -3.1 | -11.2 | -11.9 | 7.8 dB | Loop | 1.2 s |

### The mix, all twelve cars

Median, as played. Spread is loudest car against quietest.

| Scene | Phone LUFS | Full LUFS | Spread, phone |
| --- | --- | --- | --- |
| Idle | -46.7 > -34.4 | -29.9 > -25.1 | 12.7 > 14.7 (only because CYBER stays silent) |
| Cruise | -18.3 > -18.1 | -14.4 > -14.6 | 6.3 > 4.6 |
| Drift | -18.2 > -17.5 | -14.3 > -14.2 | 7.0 > 3.9 |
| Off-road | -17.7 > -17.7 | -14.0 > -14.3 | 6.2 > 4.1 |
| Lift off | -22.0 > -22.6 | -19.5 > -19.0 | 3.4 > 3.2 |
| Limiter | -16.8 > -16.8 | -12.7 > -14.2 | 10.9 > 4.3 |
| Rev sweep | -20.2 > -19.2 | -15.9 > -15.0 | 6.5 > 4.1 |
| Everything at once | -14.1 > -14.4 | -11.9 > -12.2 | 3.8 > 2.7 |

Car-to-car spread is a little worse than the first version of the pass at cruise, at
4.6 dB against 3.8. Road and wind no longer put the same bright layer under every car,
so the differences between engines show more. That's slightly over the 4 dB target.

The V8 against the startup's flare, at 6600 rpm, each aligned on its own loudest band:

| Octave from | 63 | 125 | 250 | 500 | 1k | 2k | 4k |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Flare | -3.6 | 0 | -7.8 | -9.5 | -14.5 | -21.3 | -27.4 |
| V8 before | -7.0 | 0 | -6.1 | -12.2 | -17.6 | -27.7 | -36.1 |
| V8 after | -10.8 | 0 | -5.8 | -7.1 | -12.2 | -18.9 | -24.6 |

So the top end now sits about 2.5 dB over the flare where it was 3 to 9 dB under, and
the deep bass is 3.8 dB lighter than it was. That's the trade made for a phone.

## Limits

- **The phone figures assume a speaker.** They use a 300 Hz high-pass, not a
  measurement of the Galaxy A04 or any other phone.
- **`mix.py` is arithmetic, not a recording.** It sums the samples at the volumes and
  pitches the real `audio.update` asked for. It isn't OpenAL, and the scenes are
  scripted, not driven.
- **Crossovers can still cancel.** Two loops at one speed share every harmonic, and how
  they line up depends on when each started. At the middle of a crossover that moved
  the level by 6 to 10 dB across random starts, and no gain law fixes it. The handover
  is now narrower, so a pull passes through instead of living there. Locking the phase
  would need OpenAL's pitch steps to agree exactly, and they drift apart within a
  minute (inferred from its fixed-point stepping).
- **The largest crash peaks over full scale at full VOLUME.** 1.21 at most, on QUAD
  TURBO, for a few milliseconds, and 0.97 at the default 0.8. OpenAL Soft limits its
  output by default, so it shouldn't clip, but that's from its documentation. Steady
  scenes peak at 1.02 at worst, up from 0.97.
- **Not run on a phone.** The A04's first launch was about 14.5 s in total. With the
  JIT off here, rendering takes 2.14 s against 1.87 s, 14% longer and over the 10% this
  guide allows. At the ratio seen before, that's about 1.7 s more on the A04.
- **Road almost disappears on a phone.** Its energy is mostly under the assumed 300 Hz
  corner. Wind, at about 700 Hz, is what's left there to say how fast you're going.

## What to listen for

`make listen` starts on BOXER and compares the working copy of `src/audio.lua` with
the common ancestor of HEAD and master. Use `make listen BASE=<commit>` to pick
another revision. Both sides use the current supporting modules and vehicle specs,
except that OLD reads 4WD MONSTER’s lift-off crackle rate from that revision when available.
The historical comparison in `make sound-report` still uses the November baseline.

Use A for the engine sweep, W to build pressure and release it, 7 for an upshift,
D for a downshift blip, L for the limiter and O for lift-off pops. J runs over a
kerb and Y sends the selected car past on the right. In a single-player race the
two nearest engines pan with their positions and change pitch with closing
speed. Throttle and revs raise their level, which falls to zero at about 42 m.
Pops and bangs follow the exhaust events of every rival within 30 m.
In `make fx`, 4 and 9 trigger a pop and bang, 7 plays a hit with sparks and 1
starts the top-gear fire. Use `SPPPD_CAR=4wd_monster make fx` for the rally car.

TAB swaps old and new at any moment, on
the same car at the same rpm. `[` and `]` change car.

1. **Speed, slide and boost in a race.** These were picked on the bench, away from a
   real lap. Does a long drift wear? `SQUEAL_MAX` sets it. Does the howl carry over a
   loud engine, and does the engine's dip under it (`audio.SQUEAL_DUCK`) sound natural? Does boost still feel like a
   reward over a flat-out engine? `BOOST_GAS_LEVEL` sets it.
2. **Crashes:** keys 1 to 6, on SAMURAI then TOFU RUNNER. Can you tell a tap from a hit
   from a crash with your eyes shut? Does anything ring like a pan? `CRASHES` and
   `IMPACT_TIERS` in `src/audio.lua` hold all of it.
3. **The V8:** `X`, then TAB back and forth on SAMURAI, and again at full REVS. It should
   stay a V8, closer to the splash, and less hissy up top. High up its noise now repeats
   with the engine cycle, which could read as buzzy. `fresh` in `engineData` sets that.
4. **Idle:** `Z` on several cars. Is the tick-over believable, or too present? Does it
   hand over cleanly as you drag REVS up from 0? `IDLE_LEVEL` sets it.
5. **Rev sweep:** `A`, on BAJA BEAST and SAMURAI, which show the deepest dip, around 60%
   of the revs. Does a hole or a change of tone show as it passes? `BLEND_WIDTH` trades
   the two: wider is a longer overlap and a smoother change of tone.
6. **Off-road and wall:** `G` and `B`. Off-road changed without being asked, to stay
   with the road. The wall is quite noisy on purpose. `GRIND_MAX` sets it.
7. **In a race:** the bench can't show how these sit against a real lap, so drive one
   and put a car into a wall. Hear whether crashes startle more than they should.
8. **Turbo in a race:** picked on the bench, away from a real lap. It's quieter than the
   old whistle and its note shares the engine's band, so does it still come through on
   a straight? `TURBO_RMS` and `TURBO_WHISTLE` set that, and `turboPitch` sets the rise.
9. **Supercharger in a race:** the rounder note was picked on the bench. It's meant to dominate, so the
   question is a whole lap: is a held note this loud still good on MUSCLE MONSTER and
   BAJA BEAST, or tiring? The volume is the `blower` line in `audio.engineMix`, and
   `blowerPitch` sets the climb.
10. **Menu music:** three songs, all kept by the user's word, picked with SETTINGS >
   SONG: PIT LANE (chiptune, A minor, 132 BPM, the default), NIGHT DRIVE (synthwave,
   D minor, 112 BPM), SUNDAY CUP (bouncy, C major, swung, 140 BPM). The user liked all
   three in the menu. Still open: do they sit right under the menu clicks, and on a
   phone? `LEVEL` in `src/music.lua` sets the volume.
11. **APEX in a race:** the brap and the flutter blow-off were picked on the bench,
   which opens on APEX (`Z` idle, `W` held low in the revs, `A` the sweep through the
   second turbo coming in at 55% of the revs, `C` a lift). Still open: all of it over a
   real lap, among other cars. The brap's gaps make it about 1 dB quieter low down on
   the gas than a smooth rotary; everything stays under 2% above 2 kHz.
12. **Boost on a forced engine in a race:** ROCKET, APEX, QUAD TURBO, MUSCLE MONSTER.
   The exhaust now comes up under boost instead of stepping back. Does the engine feel
   like it's pushing, and does the turbo's rush or the whine still come through over
   it? `ENGINE_BOOST_LIFT` in `src/audio.lua` sets it.
13. **Engine character (2026-12-12):** the rumble, the howl and the loud turbo were
   picked on the bench (see the rulings) but not yet in a race. The other cars'
   character values (crackle, lope, muffled, flywheel, whistle, blow-off) wait for one.
   On `make listen`, `P` plays one pop and `O` a lift's worth of crackle. HOT HATCH is
   now a 1.8 L high-revver with a cam switch, its note harder and howling past it.

## Recordings in the game

| Sound | Made from | By | Licence |
| --- | --- | --- | --- |
| `burnout` | [Nissan Maxima burnout](https://freesound.org/people/audible-edge/sounds/71740/), its steady part, slowed to about 1130 Hz | [thaighaudio](https://freesound.org/people/thaighaudio/) (Tom Haigh), who was audible-edge | CC0 |
| `squeal` | [screeching tyres / tires](https://freesound.org/people/johnnydekk/sounds/614627/), a hot water bottle dragged over tiles: two stretches laid over each other, evened out, with a dull rub under them | johnnydekk | CC0 |
| `chirp` | The same, four short squeaks of it. Played when a tyre lets go at once (`audio.chirpStep`): the handbrake, a hard launch, a shift | johnnydekk | CC0 |

`python3 tests/sound/tyre_loops.py` cuts them again from the uncut files. Without the loops
in `assets/sounds/`, the game's own squeal plays for both.

Picked on 2026-12-24, in races, over both recordings at their own pitch and over the
synthesised squeal, then turned down 7% (15% was too quiet).

## Real sounds measured

Recordings the game's own sounds were checked against. Nothing of these is in the game:
they were measured, and the sound was then made from scratch in `src/audio.lua`. Thanks
to the people who recorded and shared them.

| For | Reference | What it told us |
| --- | --- | --- |
| Tyre squeal | [Car tire squeal skid loop](https://opengameart.org/content/car-tire-squeal-skid-loop) by audible-edge (Tom Haigh), CC BY 3.0 | Several rough notes at once, the strongest at 914, 1418 and 1840 Hz, with noise between them and little over 2.5 kHz |
| Tyre squeal | [Car tire skid squealing](https://opengameart.org/content/car-tire-skid-squealing) by Mike Koenig (SoundBible), CC BY 3.0 | One main note at about 1010 Hz that flutters in level, and a weaker second harmonic |
| Tyre squeal | [US patent 8078300](https://patents.google.com/patent/US8078300B2/en), squealing sounds for a driving game | More load on a tyre makes it louder and lower, so ours sinks as a slide deepens |

## Measuring again

    pip install -r tests/sound/requirements.txt
    make sound-report

`love . --sounds new <folder>` writes every sound the real `audio.load` renders, with
render times, then replays `tests/sound/scenes.lua` through the real `audio.update`
and logs each frame. `analyze.py` measures the files. `mix.py` adds up the logs.
`analyze.py` works at each file's own pitch, so judge a loop that gets pitched up, as
road and wind do, at the pitch `audio.update` gives it.

`tests/sound/audio_original.lua` is the module before this pass, byte for byte as it
was in commit `c88f172`. It's the backup, it's what `old` means in those commands, and
it's what `love . --visual listen` compares with. It lives under `tests/` because `assets/` goes
into every build, and because the originals were always code rather than files.
