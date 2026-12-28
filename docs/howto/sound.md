# How to: sound and music

Nearly every sound is made by code the first time the game starts, then kept. No sample packs.
[SOUND.md](../../SOUND.md) says what a sound has to be like, and
[ARCHITECTURE.md, section 12](../../ARCHITECTURE.md#12-sound) how it's all mixed.

| File | What it's for |
| --- | --- |
| `src/audio.lua` | Every sound: making it, and mixing it as you drive (`audio.update`) |
| `src/music.lua` | The menu's songs, and the player that turns notes into sound |
| `src/sound_files.lua` | Files that replace a made sound |
| `src/sound_cache.lua`, `sound_worker.lua` | Keeping what was made, and making it on every core |
| `src/speed_cues.lua` | How loud road and wind are at a speed |
| `tests/sound/` | The listening bench, and the measuring scripts |

## Listen first

    make listen                 # your version against master's
    make listen BASE=v5.4.0     # against any version

- TAB swaps old and new while it plays. This is the most useful key there is.
- `[` and `]` change car. A sweeps the revs, W is the gas, 7 an upshift, L the limiter, O the
  pops off the gas.
- Then drive. A sound that's nice alone can be tiring after three laps, or vanish under the
  engine. Try a phone's speaker too: it has almost nothing under 300 Hz.

## Change an engine's sound

Do it in the car's file, not in `audio.lua`. Cylinders, layout, size, redline, turbos and header
all change the sound, because it's made from them.

1. Change the `engine` table in `src/entities/vehicles/<id>.lua`. The fields are in
   [CARS.md](../../CARS.md).
2. `make listen`, `[` or `]` to the car, A.
3. The engine table feeds the physics too. If only the sound should change, look for the
   sound's own fields there first: `note` (muffled, plain or howl) and `lope`.
4. `make car-stats` if the power moved.

To change how every engine is made, it's `audio.engineData`: a burst of noise for each firing,
through four resonators for the pipes, then softened. Change one number, listen to a four, a six
and a V8, and to a race car.

## Replace a sound with a recording

No code needed.

1. Record or make it: WAV or FLAC, 44.1 kHz, mono, dry. SOUND.md's tables say how long.
2. Name it after the sound, like `squeal.wav`, and put it in the save folder:
   `~/.local/share/love/spppd/assets/sounds/`.
3. Start the game. If it isn't used, `asset-problems.txt` there says why.
4. When it's right, put it in the repository's `assets/sounds/`, and run `make sound-level`. It
   sets the file's loudness to match the one it replaces, in place, so keep your original.
5. `make sound-check`, and `./bin/love12 . --test "sound files"`.

Several takes of a one-shot end in `_1`, `_2`, and one is picked each time. Engines can't come
from files yet.

A loop has to meet itself. In Audacity: cut at a zero crossing, then crossfade the last 50 ms
into the first 50. Play it for a minute.

## A new sound

A short one is in [recipes](recipes.md#a-sound). For a loop that follows the car:

1. Write a function that makes one, next to the likes of `bandNoise` in `src/audio.lua`, and
   finish with the `crossfade` the others use.
2. Add it to `audio.jobs()`, so it's made with the rest on the first start.
3. Load it in `audio.load`, start it looping at volume 0.
4. Set its volume and pitch each frame in `audio.update`, from the car. Ease towards the value,
   or it clicks.
5. `make sound-level` levels aren't for made sounds: match it by ear on `make listen`, then
   `make sound-report` measures it.

"function has more than 200 local variables": `audio.lua` is at Lua's limit. Hang new things
on `audio.` or an existing table.

## A song

A song is text: 16 bars, in four sections of four. Each bar is 16 steps.

1. In `src/music.lua`, after the last one:

   ```lua
   local D = {
     name = "LONG STRAIGHT", bpm = 118, swing = 0,
     drums = {
       kick = "x.....x.x.......", snare = "....x.......x...", hat = "x.x.x.x.x.x.x.x.",
       fill = "....x.....x.x.xx",
     },
   }
   do
     local hook = {
       "E5 - - - D5 - B4 - - - . . B4 - D5 -",
       "C5 - - - - - E5 - G5 - - - E5 - . .",
       "D5 - - - B4 - G4 - - - . . B4 - D5 -",
       "D5 - - - - - F#5 - A5 - - - . . . .",
     }
     local bass = "R - . R . . O - R - . R . . F ."
     D.sections = {
       { chords = "Em C G D", bass = bass, lead = hook },
       { chords = "Em C G D", bass = bass, lead = hook, arp = "1 . 2 . 3 . 4 . 3 . 2 . 1 . 2 .", fill = true },
       -- and two more
     }
   end
   ```

2. Add it to `music.TAKES` as `d = D` and to `music.ORDER` as `"d"`.
3. `./bin/love12 . --test music` checks the notes, the lengths and the level.
4. SETTINGS, SONG, to hear it.

| Part | Written as |
| --- | --- |
| `lead` | A note (`A4`, `C#5`, `Bb4`), `-` holds it, `.` is silence |
| `bass` | `R` the chord's root, `O` an octave up, `F` its fifth |
| `arp` | `1 2 3` the chord's notes, `4 5` the first two an octave up |
| `drums` | `x` is a hit. `fill` plays instead of the snare in a section's last bar |
| `chords` | One a bar |

Write the bass and chords first and let them loop, then hum over them. Three bars the same and a
fourth that differs makes a tune people remember. Leave gaps.

A song made elsewhere goes in `assets/music/<name>.ogg` and gets a row in SETTINGS by itself.

## When it goes wrong

| What you hear | Usually |
| --- | --- |
| Nothing | Not in `SHOT_NAMES` or `audio.jobs()`. Playing an unknown sound does nothing, silently |
| The old sound still | You're hearing a file in `assets/sounds/` or the save folder, not the code |
| A click once a loop | The ends don't meet. Crossfade |
| A click when it starts or stops | The volume jumps. Ease it |
| A buzz or fizz | It clips. Lower the level before the last stage |
| Fine on the PC, gone on a phone | It's all under 300 Hz |
| A slow first start | A new sound that takes long to make. `make zip` ships it ready made |
