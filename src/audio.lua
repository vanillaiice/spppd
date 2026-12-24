-- Sound is synthesised, on the first launch only, and src/sound_cache.lua keeps the
-- results. A file somebody made, in assets/sounds, takes the place of one
-- (src/sound_files.lua). The player's own music is src/radio.lua's.
-- A piston engine is the startup's engine model rendered at a few speeds for each
-- cylinder count, so it keeps its exhaust note at any rpm. Turbos, a supercharger
-- or an electric motor are layers worked out from the car's spec.
-- The tones and small effects are built with sfxr, an arcade effects synth, from the
-- settings below. The sounds that have to feel mechanical (startup, gear change,
-- blow-off, crashes) are modelled here instead, out of the same parts: stepped noise,
-- simple filters, slides and short envelopes.
-- SOUND.md is the style guide: the levels and conventions a new sound has to meet.
local sfxr = require("src.lib.sfxr")
local speedCues = require("src.speed_cues")
local cache = require("src.sound_cache")
local garage = require("src.entities.garage")
local engine = require("src.sim.engine")
local unpack = unpack or table.unpack

local audio = { ready = false, spool = 0, duck = 0, files = require("src.sound_files") }
local voices = {}  -- audio.voiceOf's results, by key

local RATE = 44100
local SCRUB_MAX = 0.2
local SCRUB_RISE = 0.42    -- volume per unit of slide past the grip limit
-- A real drift sits at slide 1 for as long as it lasts, so this is what a slide
-- sounds like for seconds at a time.
local SQUEAL_MAX = 0.7
local SQUEAL_FROM, SQUEAL_RISE = 0.55, 1.95
audio.SQUEAL_DUCK = 0.4     -- the share of the engine that gives way to a full squeal
audio.RIVAL_SQUEAL = 0.8   -- a rival's squeal right alongside, against your own
audio.BRAKE_SLIDE = math.rad(10)  -- on the brakes, tyres are heard from this far sideways
-- Tyres letting go all at once chirp: slide past CHIRP_AT within CHIRP_RISE seconds of
-- gripping, after CHIRP_REST of grip, and CHIRP_GAP since the last. On seven logged
-- races that's about 8 a minute, two thirds of them the handbrake's.
audio.CHIRP_GRIP, audio.CHIRP_AT, audio.CHIRP_RISE = 0.35, 0.7, 0.1
audio.CHIRP_REST, audio.CHIRP_GAP = 0.8, 2
audio.CHIRP_LEVEL = 0.6
audio.CHIRP_DUCK = 0.3
local GRIND_MAX = 0.32     -- bodywork dragging along a wall at speed
local GRIND_IN, GRIND_OUT = 14, 6  -- its fade per second
local LOOSE_MAX = 0.2      -- off-road layer at full speed with all four wheels off
local LOOSE_IN, LOOSE_OUT = 1.2, 0.8  -- its fade per second: about 0.2 s, 0.25 s
local IMPACT_GAP = 0.12    -- seconds; only a bigger hit gets through inside this
local BOOST_GAS_LEVEL = 0.4
local BOOST_GAS_IN, BOOST_GAS_OUT = 4, 1.2  -- its fade per second: a swell on, a slow sigh off
local BOOST_SAG = 0.3      -- the share of its level that goes as the bottle empties
local BOOST_IN, BOOST_OUT = 10, 3  -- per second, matching the gas's swell and sigh
local HORN_LEVEL = 0.5
local HORN_FADE = 40       -- per second, so it starts and stops like a button
local HORN_HZ = { 420, 500 }  -- the classic two trumpets, a little under a third apart
local HORN_MASS = 1400     -- a car this heavy plays the horn at its written pitch
-- The tune horn cheat: the opening of La Cucaracha, in semitones from the horn's own
-- pitch and seconds. A false note is a rest. It loops for as long as it's held.
local HORN_TUNE = {
  { -5, 0.13 }, { -5, 0.13 }, { -5, 0.13 }, { 0, 0.39 }, { 4, 0.26 }, { false, 0.26 },
  { -5, 0.13 }, { -5, 0.13 }, { -5, 0.13 }, { 0, 0.39 }, { 4, 0.26 }, { false, 0.26 },
  { 0, 0.13 }, { 0, 0.13 }, { -1, 0.13 }, { -1, 0.13 }, { -3, 0.13 }, { -3, 0.13 }, { -5, 0.52 }, { false, 0.39 },
}
local HORN_GAP = 0.2       -- the share at the end of each note that's silent, so repeats part
local FLAME_LEVEL = 0.45   -- the flame cheat's roar
local FLAME_IN, FLAME_OUT = 10, 3
local FLAME_FADE = 0.4     -- seconds the roar takes to die with the fire
local SPOOL_DOWN = 7        -- how fast a turbo dumps (per s)
local BLOWOFF_SPOOL = 0.55 -- turbo pressure needed to be heard venting
local BLOWOFF_LENGTH = 0.55
local SHIFT_LENGTH = 0.14
audio.SHIFT_LEVEL = 0.55
local STARTUP_PRESS = 0.08 -- the start button going down
local STARTUP_CATCH = 0.35 -- seconds before the engine fires
audio.STARTUP_PEAK = 1.1   -- the rev flare tops out and the turbo vents
audio.STARTUP_LENGTH = 1.7
local STARTUP_REDLINE = 7000
-- Where each cylinder of a V8 fires in the cycle, and how hard its pulse reaches
-- the tailpipe. The unevenness is what gives it its lope. audio.voice works these
-- out for other engines.
local V8_FIRING = { 0.02, 0.13, 0.27, 0.36, 0.52, 0.61, 0.77, 0.86 }
local V8_LEVEL = { 1, 0.72, 0.9, 0.62, 0.95, 0.7, 0.84, 0.66 }
local LUMP = 0.85                         -- how far a rough engine's firing dips
-- A big cam's lope: the chance, per pulse at full lope, that a cylinder barely
-- lights (to miss), and how hard the next one hits for it.
local LOPE = { chance = 0.3, miss = 0.3, hit = 1.15 }
local ENGINE_RPMS = { 1300, 3000, 5400 }  -- the speeds a voice's loops are rendered at
local RACE_RPMS = { 4000, 8000, 12000 }   -- a race engine lives far higher up
local ENGINE_LOOP, ENGINE_FADE = 0.7, 0.1  -- seconds, before rounding to whole engine cycles
local IDLE_RPM, RACE_IDLE_RPM = 900, 2400   -- what each voice's idle is rendered at
local IDLE_LOOP = 0.45     -- seconds: seven more loops, so they stay short
local BRAP_IDLE_LOOP = 1.3
local IDLE_LEVEL = 0.3
-- Two loops at one engine speed share every harmonic, so where they overlap they
-- can cancel, by up to 10 dB depending on how they happen to line up. Keeping the
-- overlap narrow means a pull passes through it instead of living in it.
local BLEND_WIDTH = 1.16   -- either side of the middle of two speeds, as a ratio
-- How strong each kind of engine loop comes out, as its level above 300 Hz: the part
-- every speaker can play, so every car is as present on a phone. Bass goes on top of
-- that, which is why the big engines sound bigger on anything with a woofer.
local LOOP_LEVEL = { speed = 0.52, overrun = 0.14, idle = 0.3, limiter = 0.46 }
local LOOP_PEAK = 0.9      -- whatever that asks for, nothing goes past this

-- What an engine's character (src/sim/engine.lua) does to its sound, each picked by
-- ear out of three on the bench.
--   unequal: unequal headers. Every other pulse leaves lag early, as a share of a
--     four's cycle, and at level, so they come in pairs, a gallop once a turn. Over
--     one bank arriving late, mildly or hard.
--   howl: the short pipes scaled by pipes, the rasp and fresh noise cut, and the
--     firing's harmonics ringing near each of rings' pitches, { Hz, level }, through
--     pipes shorter by shorter. Over a plain metal edge and a milder ring.
--   loudWhistle: a loud turbo (engine.whistle over 0.5) has its own spool sample
--     with this share of whistle in the air, not just the stock one turned up. Over
--     louder alone and louder with a flutter.
local CHARACTER = {
  unequal = { lag = 0.09, level = 0.7 },
  howl = { pipes = { 3, 4.2 }, rasp = 0.5, fresh = 0.4, rings = { { 1500, 4 }, { 2400, 3 } }, shorter = 1.2 },
  loudWhistle = 0.55,
}

-- The cut pulses of a gear change, as { seconds, level }: uneven, or it's a buzz.
local SHIFT_PULSES = {
  { 0.012, 1 }, { 0.024, 0.6 }, { 0.04, 0.85 }, { 0.053, 0.5 }, { 0.07, 0.7 }, { 0.09, 0.42 }, { 0.112, 0.3 },
}
-- How hard each exhaust resonance rings. A shift leaves the bass to the engine.
local ENGINE_PIPES = { 1, 0.8, 0.5, 0.28 }
local SHIFT_PIPES = { 0.1, 0.9, 0.8, 0.4 }
local RACE_PIPES = { 0.15, 0.7, 0.9, 0.6 }  -- no bass in a short, wide-open pipe

-- Crashes come in as impulse / 9000: a bumper tap is about 0.2, a 70 m/s head-on
-- into a wall 27. That range is why these work on its logarithm. quiet and loud
-- are the volume at from and at to. A crash also pulls the engine down for a
-- moment, duck being the share taken off it.
local IMPACT_TIERS = {
  { from = 0.15, to = 0.6, quiet = 0.5, loud = 0.9, duck = 0 },
  { from = 0.6, to = 3, quiet = 0.7, loud = 1, duck = 0.3 },
  { from = 3, to = 20, quiet = 0.75, loud = 1, duck = 0.6 },
}
audio.IMPACT_TIERS = IMPACT_TIERS
local GRAZE_LEVEL = 0.35   -- a touch too small for any of those
local KNOCK_LEVEL = 0.45   -- a cone, at its loudest
local KNOCK_PITCH = 1.7
local KNOCK_GAP = 0.08     -- seconds
local DUCK_RECOVERY = 3.5  -- per second, so the engine is back within 0.3 s
local IMPACT_MASS = 1400   -- a car this heavy plays a crash at its written pitch

-- One hit at three sizes. The metal is dead, not ringing: long clean partials are the
-- sound of saucepans. On a phone the thump is gone, so the crunch has to carry it.
-- thump is a sine that sags at thumpFall. crunch is stepped noise held for holdFrom
-- samples, and holdBy more per second, so it coarsens as it dies. snap is the share of
-- it that dies fast. debris is how many bits fall off afterwards.
local CRASHES = {
  { seconds = 0.2, seed = 61, peak = 0.84, drive = 1.6,
    thump = 0.5, thumpHz = 165, thumpFall = 240, thumpDecay = 34, crack = 0.3, crackDecay = 500,
    crunch = 1.3, crunchDecay = 26, snap = 0.2, tone = 0.3, holdFrom = 2, holdBy = 20,
    metal = 0, ring = 0.97, debris = 0 },
  { seconds = 0.4, seed = 71, peak = 0.88, drive = 2.2,
    thump = 0.8, thumpHz = 118, thumpFall = 90, thumpDecay = 15, crack = 0.3, crackDecay = 420,
    crunch = 1.3, crunchDecay = 9, snap = 0.25, tone = 0.42, holdFrom = 1, holdBy = 22,
    metal = 0.5, ring = 0.982, debris = 3 },
  { seconds = 0.85, seed = 83, peak = 0.94, drive = 2.8,
    thump = 0.9, thumpHz = 88, thumpFall = 34, thumpDecay = 8, crack = 0.3, crackDecay = 300,
    crunch = 1.5, crunchDecay = 4.6, snap = 0.25, tone = 0.5, holdFrom = 1, holdBy = 24,
    metal = 0.8, ring = 0.986, debris = 8 },
}
-- Far from any simple ratio, so no pitch comes out of them.
local METAL_HZ = { 587, 1033, 1741, 2953 }
local METAL_LEVEL = { 1, 0.8, 0.6, 0.4 }

local NOISE, SQUARE = sfxr.WAVEFORM.NOISE, sfxr.WAVEFORM.SQUARE

-- White noise through sfxr's low-pass and high-pass, as Hz, its damping (1 / Q) and
-- a gain. bandNoise says why these aren't sfxr presets any more. Nothing steady lives
-- much above 2 kHz: white noise held there for seconds is static, whatever it's
-- meant to be. What tells them apart is what moves. wander swings the low-pass and
-- swell the level, as { cycles of the loop, share }, and a sound that doesn't move at
-- all reads as a fault on the line. body lifts everything under bodyHz by that much.
-- The road's texture is the tread going by, so it speeds up with the car.
local ROAD = { lowHz = 300, damping = 1.1, highHz = 45, gain = 3.2,
  wander = { { 4, 0.12 }, { 9, 0.08 } }, swell = { { 21, 0.2 }, { 34, 0.14 } } }
-- Air in gusts, low, with nothing like a hiss in it.
local WIND = { lowHz = 620, damping = 0.75, highHz = 170, gain = 1.3,
  wander = { { 2, 0.24 }, { 5, 0.14 }, { 11, 0.07 } }, swell = { { 1, 0.11 }, { 3, 0.17 }, { 7, 0.1 } } }
local LOOSE = { lowHz = 560, damping = 1.2, highHz = 60, gain = 2.0,
  wander = { { 5, 0.22 }, { 13, 0.12 } }, swell = { { 17, 0.2 }, { 29, 0.16 } } }
-- Rubber dragging: the tyre's own chatter on top of a dull rub.
local SCRUB = { lowHz = 950, damping = 1.2, highHz = 130, gain = 1.3,
  wander = { { 6, 0.14 }, { 19, 0.06 } }, swell = { { 37, 0.22 }, { 61, 0.14 } } }
-- The flame cheat's fire: a low ragged roar that flutters as the gas catches.
local FLAME = { lowHz = 520, damping = 1.0, highHz = 40, gain = 0.8, body = 1.4, bodyHz = 110,
  wander = { { 3, 0.15 } }, swell = { { 23, 0.35 }, { 41, 0.25 }, { 67, 0.15 } } }
-- Boost is a can of gas let go slowly, with pressure behind it. A smooth roll off
-- the top, so it's never sharp, and a chest under it, so it pushes.
local BOOST_GAS = { lowHz = 2400, damping = 1.1, highHz = 100, gain = 0.8, body = 1.1, bodyHz = 320,
  wander = { { 2, 0.05 }, { 5, 0.03 } }, swell = { { 4, 0.07 }, { 11, 0.04 } } }
-- Past its limit a tyre grabs and lets go hundreds of times a second. Built after two
-- recordings of real ones: a few rough notes a little apart, each wandering, a second
-- harmonic nearly as strong, rubbing between them and almost nothing over 2.5 kHz.
-- One steady buzzy note, the first version, sounded electronic and shrill. Whose
-- recordings, and what they measured: SOUND.md, "Real sounds measured".
local SQUEAL = { hz = { 790, 925, 1010 }, second = 0.7, third = 0.12, rub = 1.65, rubHz = 1300, low = 0.8, lowHz = 210,
  top = 2300, level = 0.16 }

-- A frequency f plays at 3528 * f^2 Hz and an envelope stage e lasts 2.27 * e^2
-- seconds. Keep a lowpass cutoff under 0.3 or noise stays a bright hiss.
local SHOTS = {
  beep = { waveform = SQUARE, frequency = { start = 0.353 }, envelope = { sustain = 0.2, decay = 0.25 } },
  go = { waveform = SQUARE, frequency = { start = 0.5 }, envelope = { sustain = 0.35, decay = 0.4 } },
  click = { waveform = SQUARE, frequency = { start = 0.56 }, envelope = { sustain = 0.05, decay = 0.08 } },
  select = { waveform = SQUARE, frequency = { start = 0.43 }, envelope = { sustain = 0.08, decay = 0.15 } },
  lap = {
    waveform = SQUARE, frequency = { start = 0.545 }, envelope = { sustain = 0.15, decay = 0.4 },
    change = { speed = 0.6, amount = 0.45 },
  },
  scrape = {
    waveform = NOISE, frequency = { start = 0.5 }, envelope = { sustain = 0.04, decay = 0.16 },
    lowpass = { cutoff = 0.25 }, highpass = { cutoff = 0.1 },
  },
}

-- By number of turbos. One small turbo spools fast and sits a little higher. More
-- are bigger and lower. size scales the sound's pitch, and vent is the blow-off's
-- volume and pitch against a pair's.
local TURBOS = {
  [1] = { size = 1.18, level = 0.75, spoolUp = 2.6, ventLevel = 0.8, ventPitch = 1.2, boost = 0.5, hiss = 0.28 },
  [2] = { size = 1, level = 1, spoolUp = 1.8, ventLevel = 1, ventPitch = 1, boost = 0.61, hiss = 0.34 },
  [4] = { size = 0.8, level = 1.3, spoolUp = 1.2, ventLevel = 1.25, ventPitch = 0.78, boost = 0.75, hiss = 0.42 },
}
-- Sequential turbos: the small one alone low down, then the pair past SEQUENTIAL_FROM
-- of the redline. As the second opens the first's pressure dips for a moment, and its
-- note with it, by HANDOVER_DIP, coming back at HANDOVER_FADE a second.
local SEQUENTIAL_FROM = 0.55
local HANDOVER_DIP, HANDOVER_FADE = 0.12, 3

-- Boost drives whatever already feeds the engine harder, so each kind of car sounds
-- like itself under it. Only a car with nothing else to drive hears the gas.
-- TURBOS[n].boost is the loop's volume at full boost: -20 LUFS for one turbo, which
-- is where the gas sits, then -18.5 and -17. The whine and the motor only add to their
-- level, because they're already forward in the mix.
local BOOST_BLOWER, BOOST_MOTOR = 0.2, 0.14
local BOOST_CLIMB = { turbo = 1.12, blower = 1.15, motor = 1.2 }
-- A turbo's own air sits in the band the exhaust fills, so more of it can't be heard.
-- What says boost is above the exhaust, around 2 kHz, where the gas put it. Under
-- boost a turbo car gets a layer of its own up there: rushing air, plus a whistle of
-- noise ringing at one pitch for each turbo. The pitch is TURBO_RING scaled by the
-- turbo's size, so more turbos sit lower, and they're spread by TURBO_RING_SPREAD so
-- they beat. Noise rather than a tone, because a clean one was "a robot screaming".
local TURBO_RING = 2200
local TURBO_RING_SPREAD = 0.07
local TURBO_RING_WIDTH = 0.16
local TURBO_ROAR = { lowHz = 2000, damping = 0.75, highHz = 700, gain = 0.8,
  wander = { { 2, 0.06 }, { 5, 0.04 } }, swell = { { 3, 0.1 }, { 7, 0.07 } } }
-- A forced engine itself pushes harder on boost too, turbo or blower: its exhaust
-- and limiter come up by this share (about 2 dB). The layer above still stands
-- out, because the exhaust lives below it.
local ENGINE_BOOST_LIFT = 0.25
-- A turbo is air being forced through a housing, with a faint low whistle in it. A
-- clean tone sliding up over the air is a theremin, which is what an earlier version
-- sounded like, so the whistle wanders and never sits on a note. TURBO_WHISTLE is
-- its Hz and its share of the mix.
local TURBO_AIR = { lowHz = 1000, damping = 0.8, highHz = 240, gain = 0.8,
  wander = { { 2, 0.14 }, { 5, 0.08 } }, swell = { { 3, 0.1 }, { 7, 0.07 } } }
local TURBO_WHISTLE = { 520, 0.3 }
local TURBO_DRIFT = { { 3, 0.05 }, { 5, 0.03 }, { 11, 0.015 } }
local TURBO_SECONDS, TURBO_RMS = 1.7, 0.2
-- A supercharger is one clean note that climbs with the revs, and that note is the
-- sound: the engine goes under it. BLOWER_PARTS is { harmonic, level }, nearly a sine:
-- the thin bright pulse it was before had half its energy over 2.5 kHz at full revs,
-- and was "too strident".
local BLOWER_SECONDS, BLOWER_PEAK = 1.7, 0.36
local BLOWER_HZ = 1000
local BLOWER_PARTS = { { 1, 1 }, { 2, 0.26 }, { 3, 0.07 } }
-- { harmonic, level }. Close-packed, because a few clean partials sliding up
-- together is the sound of a flying saucer.
local MOTOR_PARTIALS = { { 1, 0.3 }, { 2, 0.22 }, { 3, 0.2 }, { 4, 0.14 }, { 6, 0.14 }, { 9, 0.1 }, { 13, 0.06 } }
local MOTOR_HZ = 210

local function chip(settings)
  local sound = sfxr.newSound()
  sound.volume.master = 0.4  -- sfxr's own default clips anything noisy
  sound.envelope.attack = 0.02  -- under a millisecond, enough to lose the click at the start
  for group, values in pairs(settings) do
    if type(values) == "table" then
      for key, value in pairs(values) do sound[group][key] = value end
    else
      sound[group] = values
    end
  end
  return (sound:generateSoundData(RATE, 0))
end

-- Filled in below: sounds modelled here, not built with sfxr.
local MODELLED = {}

function audio.shotData(name)
  return MODELLED[name] and MODELLED[name]() or chip(SHOTS[name])
end

local function soundData(seconds, fn)
  local samples = math.floor(seconds * RATE)
  local data = love.sound.newSoundData(samples, RATE, 16, 1)
  for i = 0, samples - 1 do
    local v = fn(i / RATE, i, samples)
    data:setSample(i, math.max(-1, math.min(1, v)))
  end
  return data
end

-- A horn is a vibrating diaphragm: bright, buzzy and hard-edged, so it cuts through
-- an engine. Half a second holds a whole number of cycles of both notes.
function audio.hornData()
  return soundData(0.5, function(t)
    local total = 0
    for _, hz in ipairs(HORN_HZ) do
      for harmonic = 1, 8 do
        total = total + math.sin(t * math.pi * 2 * hz * harmonic) / harmonic
      end
    end
    return math.atan(total * 1.2) * 0.5
  end)
end

-- Cross-fade the tail over the head so the loop has no click. Two stretches of
-- noise are unrelated, so they add by power: a straight fade dips by 3 dB halfway
-- and the loop breathes. An engine's cycles line up across the join, so they add
-- as they stand and a fade by power would swell. noise is how much of the sound is
-- unrelated, 0..1, and picks the fade between those two. gain scales the result.
local function crossfade(base, seconds, fadeTime, noise, gain)
  gain = gain or 1
  local curve = 1 - (noise or 0) * 0.5
  local n = math.floor(seconds * RATE)
  local fade = math.min(math.floor(fadeTime * RATE), base:getSampleCount() - n)
  return soundData(seconds, function(_, i)
    local v = base:getSample(i)
    if i < fade then
      local t = i / fade
      v = v * t ^ curve + base:getSample(n + i) * (1 - t) ^ curve
    end
    return v * gain
  end)
end

local function highpass(hz)
  local leak = math.exp(-math.pi * 2 * hz / RATE)
  local lastIn, lastOut = 0, 0
  return function(x)
    lastOut = (lastOut + x - lastIn) * leak
    lastIn = x
    return lastOut
  end
end

-- Anything below 30 Hz is no use to any speaker, and a wave sitting off centre wastes
-- headroom and thumps when it starts or stops.
local function dcBlock()
  return highpass(30)
end

-- A two-pole low-pass, the kind sfxr's is. The second function moves its cutoff.
local function lowpass(damping)
  local b0, b1, a1, a2, x1, x2, y1, y2 = 0, 0, 0, 0, 0, 0, 0, 0
  local function run(x)
    local y = b0 * (x + x2) + b1 * x1 - a1 * y1 - a2 * y2
    x2, x1, y2, y1 = x1, x, y1, y
    return y
  end
  local function tune(hz)
    local w = math.pi * 2 * hz / RATE
    local alpha = math.sin(w) * damping / 2
    local norm = 1 + alpha
    b1, a1, a2 = (1 - math.cos(w)) / norm, -2 * math.cos(w) / norm, (1 - alpha) / norm
    b0 = b1 / 2
  end
  return run, tune
end

-- A slow movement over a loop, from { cycles of the loop, share } pairs. Whole cycles,
-- so it comes back to where it started. phase sets different ones apart.
local function wobble(parts, t, seconds, phase)
  local total = 0
  for _, part in ipairs(parts) do
    total = total + part[2] * math.sin(t * math.pi * 2 * part[1] / seconds + (phase or 0))
  end
  return total
end

-- Scales a rendered sound so its loudest sample reaches peak.
local function normalised(data, peak)
  local n, top = data:getSampleCount(), 0
  for i = 0, n - 1 do top = math.max(top, math.abs(data:getSample(i))) end
  local gain = peak / math.max(top, 1e-6)
  for i = 0, n - 1 do data:setSample(i, data:getSample(i) * gain) end
  return data
end

-- A two-pole resonance: something ringing at hz.
local function resonator(hz, r)
  local y1, y2 = 0, 0
  local a = 2 * r * math.cos(hz * math.pi * 2 / RATE)
  local gain = 1 - r
  return function(x)
    local y = a * y1 - r * r * y2 + x * gain
    y2, y1 = y1, y
    return y
  end
end

-- sfxr's noise: a random value held for some samples. The longer the hold, the
-- coarser and more digital it sounds.
local function steppedNoise(rng)
  local value, left = 0, 0
  return function(hold)
    left = left - 1
    if left <= 0 then value, left = rng:random() * 2 - 1, hold end
    return value
  end
end

-- A rough whine: the motor's harmonics, half clean and half noise ringing at the
-- same pitches, so there's no pure tone in it. It repeats whole cycles to loop.
function audio.motorData()
  local period = math.floor(RATE / MOTOR_HZ + 0.5)
  local fadeTime = period * 30 / RATE
  local seconds = period * 300 / RATE
  local rng = love.math.newRandomGenerator(23)
  local rings = {}
  for i, partial in ipairs(MOTOR_PARTIALS) do rings[i] = resonator(MOTOR_HZ * partial[1], 0.997) end
  local block = dcBlock()
  local base = soundData(seconds + fadeTime, function(_, i)
    local white = rng:random() * 2 - 1
    -- Rotor ripple adds sidebands to the upper orders. One turn every six
    -- periods divides both the loop and its crossfade exactly.
    local ripple = 0.18 * math.sin(i * math.pi * 2 / (period * 6))
    local total = 0
    for k, partial in ipairs(MOTOR_PARTIALS) do
      local hz = RATE / period * partial[1]
      total = total + (math.sin(i / RATE * math.pi * 2 * hz + ripple * (partial[1] - 1)) * 0.5 + rings[k](white) * 7) * partial[2]
    end
    return block(math.atan(total * 1.6) * 0.5)
  end)
  return crossfade(base, seconds, fadeTime, 0.5)
end

-- Boost and the scrub were sfxr presets, and are still its filters on its noise. But
-- at their settings its noise is plain white, so its eightfold oversampling was five
-- times the render for nothing the ear could get at, and a phone pays that on first
-- launch.
local function bandNoise(settings, seconds, fadeTime)
  local rng = love.math.newRandomGenerator(settings.lowHz)
  local filter, tune = lowpass(settings.damping)
  local cut = highpass(settings.highHz)
  local wander, swell = settings.wander or {}, settings.swell or {}
  local body, chest = settings.body or 0, 1 - math.exp(-math.pi * 2 * (settings.bodyHz or 300) / RATE)
  local gain, low = settings.gain, 0
  local level = 1
  local base = soundData(seconds + fadeTime, function(t, i)
    if i % 32 == 0 then  -- far slower than audio, so it needn't be worked out each sample
      tune(settings.lowHz * (1 + wobble(wander, t, seconds)))
      level = 1 + wobble(swell, t, seconds)
    end
    local y = cut(filter(rng:random() * 2 - 1))
    low = low + (y - low) * chest
    return (y + low * body) * gain * level
  end)
  return crossfade(base, seconds, fadeTime, 1)
end

function audio.roadData()
  return bandNoise(ROAD, 1.5, 0.25)
end

-- A board flicking past: air rushing up to it, then its pitch
-- falling away as it goes by.
local WHOOSH_SECONDS, WHOOSH_PEAK = 0.55, 0.7
MODELLED.whoosh = function()
  local rng = love.math.newRandomGenerator(4242)
  local filter, tune = lowpass(0.9)
  local cut = highpass(250)
  return normalised(soundData(WHOOSH_SECONDS, function(t, i)
    local k = t / WHOOSH_SECONDS
    if i % 32 == 0 then tune(1900 - 1200 * k) end
    local env = k < 0.6 and (k / 0.6) ^ 2 or ((1 - k) / 0.4) ^ 1.5
    return cut(filter(rng:random() * 2 - 1)) * env
  end), WHOOSH_PEAK)
end

function audio.flameData()
  -- Leave headroom through the crossfade, then round the peaks of the roar.
  local bed = bandNoise(FLAME, 1.5, 0.25)
  return soundData(1.5, function(_, i) return 0.69 * math.atan(5.6 * bed:getSample(i)) end)
end

function audio.hornTuneLength()
  local length = 0
  for _, note in ipairs(HORN_TUNE) do length = length + note[2] end
  return length
end

-- Where the tune horn is, t seconds into the song: the pitch as a ratio of the
-- horn's own, and whether a note is sounding.
function audio.hornTuneNote(t)
  t = t % audio.hornTuneLength()
  for _, note in ipairs(HORN_TUNE) do
    if t < note[2] then
      if not note[1] then return 1, false end
      return 2 ^ (note[1] / 12), t < note[2] * (1 - HORN_GAP)
    end
    t = t - note[2]
  end
  return 1, false
end

-- Steps one car's horn and leaves what it plays in car.hornRatio and
-- car.hornSounding. With the tune on, a press plays the whole song, a press during
-- it changes nothing, and a horn still held at the end plays it again.
function audio.hornStep(car, dt)
  if not car.hornTune then
    car.tuneTime = nil
    car.hornRatio, car.hornSounding = 1, car.horn
    return
  end
  if not car.tuneTime then
    if not car.horn then
      car.hornRatio, car.hornSounding = 1, false
      return
    end
    car.tuneTime = 0
  end
  car.hornRatio, car.hornSounding = audio.hornTuneNote(car.tuneTime)
  car.tuneTime = car.tuneTime + dt
  if car.tuneTime >= audio.hornTuneLength() then car.tuneTime = car.horn and 0 or nil end
end

-- Air, then a whistle for each turbo. Each has a whole number of cycles in the loop
-- and they sit a little apart, so it joins up and the bigger cars beat slowly.
function audio.turboData(turbos, whistle)
  local size = TURBOS[turbos].size
  local settings = {}
  for key, value in pairs(TURBO_AIR) do settings[key] = value end
  settings.lowHz, settings.highHz = TURBO_AIR.lowHz * size, TURBO_AIR.highHz * size
  local air = bandNoise(settings, TURBO_SECONDS, 0.25)
  local hz, share = TURBO_WHISTLE[1] * size, whistle or TURBO_WHISTLE[2]
  local cycles, drift, breath = {}, {}, {}
  for k = 1, turbos do cycles[k] = math.floor(hz * (1 + (k - 1) * 0.012) * TURBO_SECONDS + 0.5) end
  local mixed = soundData(TURBO_SECONDS, function(t, i)
    local total = 0
    for k = 1, turbos do
      if i % 32 == 0 then
        drift[k] = wobble(TURBO_DRIFT, t, TURBO_SECONDS, k * 1.7) * 9
        -- Each compressor surges at a slightly different rate.
        breath[k] = 1 + 0.13 * math.sin(2 * math.pi * (3 + k) * t / TURBO_SECONDS + k)
      end
      total = total + breath[k] * math.sin(t * math.pi * 2 * cycles[k] / TURBO_SECONDS + drift[k])
    end
    return air:getSample(i) * (1 - share) + total / math.sqrt(turbos) * share * 0.3
  end)
  local sum, count = 0, mixed:getSampleCount()
  for i = 0, count - 1 do sum = sum + mixed:getSample(i) ^ 2 end
  local gain = TURBO_RMS / math.sqrt(sum / count)
  return soundData(TURBO_SECONDS, function(_, i) return mixed:getSample(i) * gain end)
end

-- The layer over the exhaust while a turbo car is on boost. See TURBO_RING.
function audio.turboBoostData(turbos)
  local size = TURBOS[turbos].size
  local roar = {}
  for key, value in pairs(TURBO_ROAR) do roar[key] = value end
  roar.lowHz, roar.highHz = TURBO_ROAR.lowHz * size, TURBO_ROAR.highHz * size
  local air = bandNoise(roar, TURBO_SECONDS, 0.25)
  local rings = {}
  for k = 1, turbos do
    local spread = 1 + (k - (turbos + 1) / 2) * TURBO_RING_SPREAD
    rings[k] = bandNoise({ lowHz = TURBO_RING * size * spread, damping = TURBO_RING_WIDTH,
      highHz = TURBO_RING * size * spread * 0.6, gain = 0.5,
      wander = { { 2, 0.04 }, { 5, 0.025 } }, swell = { { 3, 0.12 }, { 11, 0.06 } } }, TURBO_SECONDS, 0.25)
  end
  local mixed = soundData(TURBO_SECONDS, function(_, i)
    local ringing = 0
    for k = 1, turbos do ringing = ringing + rings[k]:getSample(i) end
    return air:getSample(i) + ringing / math.sqrt(turbos)
  end)
  local sum, count = 0, mixed:getSampleCount()
  for i = 0, count - 1 do sum = sum + mixed:getSample(i) ^ 2 end
  local gain = TURBO_RMS / math.sqrt(sum / count)
  return soundData(TURBO_SECONDS, function(_, i) return mixed:getSample(i) * gain end)
end

-- Whole cycles, so the note joins up by itself.
function audio.blowerData()
  local cycles = math.floor(BLOWER_HZ * BLOWER_SECONDS + 0.5)
  return normalised(soundData(BLOWER_SECONDS, function(t)
    local turn = t * math.pi * 2 / BLOWER_SECONDS
    -- Belt ripple between the teeth, locked to the loop boundary.
    local phase = turn * cycles + 0.08 * math.sin(turn * 85)
    local note = 0
    for _, part in ipairs(BLOWER_PARTS) do note = note + math.sin(phase * part[1]) * part[2] end
    return note * 0.6
  end), BLOWER_PEAK)
end

function audio.windData()
  return bandNoise(WIND, 3, 0.25)
end

-- A soft rumble of dirt under the tyres.
function audio.looseData()
  return bandNoise(LOOSE, 1.2, 0.2)
end

-- Repeated tyre strikes on a ribbed edge. A short suspension knock
-- follows the tread. Whole ribs per loop keep the beat across the seam.
function audio.kerbData()
  local bed = bandNoise(LOOSE, 1, 0.2)
  return normalised(soundData(1, function(t, i)
    local phase = (t * 19) % 1
    local strike = math.exp(-phase * 9)
    local rebound = phase > 0.24 and 0.45 * math.exp(-(phase - 0.24) * 6) or 0
    return bed:getSample(i) * (0.12 + strike + rebound)
  end), 0.78)
end

function audio.scrubData()
  return bandNoise(SCRUB, 1.7, 0.25)
end

function audio.boostGasData()
  return bandNoise(BOOST_GAS, 1.7, 0.25)
end

-- Noise that moves no faster than hz, about 1 either way.
function audio.slowNoise(rng, hz)
  local k = 1 - math.exp(-math.pi * 2 * hz / RATE)
  local scale = math.sqrt((2 - k) / k * 6)
  local y, z = 0, 0
  return function()
    y = y + ((rng:random() * 2 - 1) - y) * k
    z = z + (y - z) * k
    return z * scale
  end
end

-- White noise in, a broad band of it round hz out.
function audio.noiseBand(hz)
  local w = math.pi * 2 * hz / RATE
  local alpha = math.sin(w) / 1.6
  local a0, x1, x2, y1, y2 = 1 + alpha, 0, 0, 0, 0
  return function(x)
    local y = (alpha * (x - x2) + 2 * math.cos(w) * y1 - (1 - alpha) * y2) / a0
    x2, x1, y2, y1 = x1, x, y1, y
    return y
  end
end

-- Tyres letting go: the notes and the rubbing SQUEAL describes.
function audio.squealData()
  local seconds, fadeTime = 3, 0.4
  local rng = love.math.newRandomGenerator(SQUEAL.hz[1])
  local slow = audio.slowNoise
  local notes = {}
  for k, hz in ipairs(SQUEAL.hz) do
    notes[k] = { hz = hz, phase = rng:random() * 2 * math.pi, wander = slow(rng, 3), rough = slow(rng, 45),
      swell = slow(rng, 5), grab = slow(rng, 60) }
  end
  local rub, chest, flutter = audio.noiseBand(SQUEAL.rubHz), audio.noiseBand(SQUEAL.lowHz), slow(rng, 25)
  local smooth = 1 - math.exp(-math.pi * 2 * SQUEAL.top / RATE)
  local one, two, power = 0, 0, 0
  local base = soundData(seconds + fadeTime, function()
    local total = 0
    for _, note in ipairs(notes) do
      note.phase = note.phase + 2 * math.pi * note.hz * (1 + 0.025 * note.wander() + 0.035 * note.rough()) / RATE
      local size = math.max(0, 1 + 0.45 * note.swell() + 0.4 * note.grab())
      total = total + size * (math.sin(note.phase) + SQUEAL.second * math.sin(2 * note.phase + 0.6)
        + SQUEAL.third * math.sin(3 * note.phase))
    end
    local noise = rng:random() * 2 - 1
    total = total * 0.33 + (rub(noise) * SQUEAL.rub + chest(noise) * SQUEAL.low) * (1 + 0.35 * flutter())
    one = one + (total - one) * smooth
    two = two + (one - two) * smooth
    return two * 0.4
  end)
  local data = crossfade(base, seconds, fadeTime, 1)
  -- To a set loudness, with only the rare tallest peaks rounded off.
  local n = data:getSampleCount()
  for i = 0, n - 1 do power = power + data:getSample(i) ^ 2 end
  local gain = SQUEAL.level / math.sqrt(power / n)
  for i = 0, n - 1 do
    local v = data:getSample(i) * gain
    local size = math.abs(v)
    if size > 0.6 then v = v / size * (0.6 + 0.35 * math.tanh((size - 0.6) / 0.35)) end
    data:setSample(i, v)
  end
  return data
end

-- One squeak of a tyre, for when its recordings aren't there.
function audio.chirpData()
  local seconds = 0.2
  local rng = love.math.newRandomGenerator(1250)
  local rough, rub, phase = audio.slowNoise(rng, 45), audio.noiseBand(1300), 0
  return soundData(seconds, function(t)
    local u = t / seconds
    phase = phase + 2 * math.pi * (1280 - 180 * u) * (1 + 0.03 * rough()) / RATE
    local size = math.min(1, t / 0.004) * math.cos(math.min(1, math.max(0, 2 * u - 1)) * math.pi / 2) ^ 2
    return 0.3 * size * (math.sin(phase) + 0.4 * math.sin(2 * phase + 0.6) + 0.8 * rub(rng:random() * 2 - 1))
  end)
end

-- Bodywork dragging along a wall: coarse noise through a few broad bands, chattering
-- as the panels catch and let go.
function audio.grindData()
  local seconds, fadeTime = 1.2, 0.15
  local rng = love.math.newRandomGenerator(73)
  local noise = steppedNoise(rng)
  local a, b, c = resonator(640, 0.97), resonator(1480, 0.96), resonator(3100, 0.93)
  local block = dcBlock()
  local base = soundData(seconds + fadeTime, function(t)
    local grit = noise(3)
    local chatter = 0.55 + 0.3 * math.abs(math.sin(t * math.pi * 2 * 22 / seconds))
      + 0.15 * math.sin(t * math.pi * 2 * 61 / seconds)
    return block((a(grit) + b(grit) * 0.9 + c(grit) * 0.5) * chatter * 0.5)
  end)
  return normalised(crossfade(base, seconds, fadeTime, 1), 0.7)
end

-- Engine speed through the startup: a stumble as it catches, then a hard snap
-- up the revs into the limiter, and a fall to idle.
local function startupRpm(t)
  if t < STARTUP_CATCH then return 500 end
  local peak = audio.STARTUP_PEAK
  if t < STARTUP_CATCH + 0.2 then
    return 500 + 900 * (t - STARTUP_CATCH) / 0.2
  end
  if t < peak then
    return 1400 + (STARTUP_REDLINE - 1400) * (1 - math.exp(-(t - STARTUP_CATCH - 0.2) * 7))
  end
  return 1000 + (STARTUP_REDLINE - 1000) * math.exp(-(t - peak) * 6)
end

-- What an engine sounds like, from its cylinder count. More cylinders are rougher:
-- their firing gets less even, the gas noisier, the saturation harder, and the
-- bass heavier as the pipes get bigger. A V8 is the middle of the range, and
-- comes out as it always has. A race engine ignores all that: dead even firing
-- through short pipes, so a V6 at 12,000 rpm is a smooth, high wail.
function audio.voice(cylinders, race, rotary, take)
  if rotary then return audio.rotaryVoice(cylinders, take) end
  local rough = race and 0.02 or math.min(1, (cylinders - 3) / 13)
  local firing, levels = V8_FIRING, V8_LEVEL
  if race or cylinders ~= 8 then
    local rng = love.math.newRandomGenerator(cylinders)
    firing, levels = {}, {}
    for i = 1, cylinders do
      firing[i] = (i - 0.9 + (rng:random() - 0.5) * rough * 0.7) / cylinders
      -- Lumps twice in a cycle, once a turn, or the ear just hears an average.
      local lump = 0.5 + 0.5 * math.sin((i - 1) / cylinders * math.pi * 4)
      levels[i] = 1 - (lump * 0.7 + rng:random() * 0.3) * rough * LUMP
    end
  end
  return {
    key = cylinders .. (race and "race" or ""),
    cylinders = cylinders,
    rpms = race and RACE_RPMS or ENGINE_RPMS,
    idleAt = race and RACE_IDLE_RPM or IDLE_RPM,
    firing = firing,
    levels = levels,
    pipes = race and RACE_PIPES or { 0.35 + rough * 0.65, 0.9, 0.7, 0.35 },
    pipeScale = race and 2 or (8 / cylinders) ^ 0.3,
    noise = 0.25 + rough * 0.65,
    -- Each burst of gas has to end before the next, or the firing averages out.
    burst = race and 0.001 or 0.0028 * math.min(1, 8 / cylinders),
    charge = math.min(1, 8 / cylinders) ^ 0.75,  -- many cylinders are small ones
    drive = race and 0.6 or 0.6 + math.sqrt(rough) * 0.65,
    gain = race and 1.85 or 1,  -- with no bass in it, a race engine rings far less
    rasp = race and 0.25 or 0.3 + rough * 0.5,
    presence = race and 0.25 or 1,
    level = race and 0.66 or 1,  -- all of a race engine reaches a phone, so it needs less
  }
end

-- A rotary has no valves: each rotor fires once every turn of the shaft, through a
-- port that stays open for about three quarters of it. So the pulses come twice as
-- often per rotor as a piston's, dead even, and each one is a long burst with a
-- hard edge: a buzz more than a beat. A street engine's tone with a bridge port's
-- brap: at idle, on a lift, and low down on the gas, gone by mid revs.
-- brap: how weak a misfire is (0 silent, 1 none), how long a run of good firings and
-- a gap of misfires last in seconds, and on the gas, the rpm where it's gone. jitter
-- is how much a run or a gap varies (0 a steady rhythm), drop the share of pulses
-- that don't fire at all on a lift.
-- The brap "sounds like rocks in a pot", so it's in takes until one is picked. The
-- first round of takes was too close to hear apart, so these differ in tone too:
--   old  as it was: misfires near silent, in random runs, a hard knock in each pulse
--   a    smooth: no brap at all, short pipes (pipeShift scales them), a clean high buzz all the way up
--   b    bridge port: a hard, regular brap-brap through 7,500 rpm on the gas, big cracks
--   c    deep: long pipes and a heavy bass, a slow lope at tick-over only
local ROTARY_TAKES = {
  old = { brap = { idle = 0.06, overrun = 0.1, gas = 0.1, gasTo = 6000, run = 0.1, gap = 0.055 }, pops = 0.08 },
  a = { pipes = { 0.25, 0.55, 0.95, 0.75 }, pipeShift = 1.35, rasp = 0.25, burst = 0.008, noise = 0.15, pops = 0.02 },
  b = { pipes = { 0.7, 0.95, 0.6, 0.35 }, rasp = 0.75, burst = 0.0045, noise = 0.38, pops = 0.06,
    brap = { idle = 0.08, overrun = 0.12, gas = 0.15, gasTo = 7500, run = 0.09, gap = 0.07, crack = 1.45, jitter = 0.1,
      drop = 0.3 } },
  c = { pipes = { 0.95, 0.8, 0.3, 0.15 }, pipeShift = 0.65, rasp = 0.3, burst = 0.007, noise = 0.2, pops = 0.03,
    brap = { idle = 0.25, run = 0.2, gap = 0.09, crack = 1.1, jitter = 0.1, drop = 0.08 } },
}
audio.ROTARY_TAKES = { "old", "a", "b", "c" }
audio.rotaryTake = (os.getenv("SPPPD_BRAP") or "b"):lower()
if not ROTARY_TAKES[audio.rotaryTake] then audio.rotaryTake = "b" end

function audio.rotaryVoice(rotors, take)
  take = take or audio.rotaryTake
  local t = ROTARY_TAKES[take]
  local firing, levels = {}, {}
  -- Two turns of the shaft, as a piston engine's cycle is, so the loops fit the same.
  for i = 1, rotors * 2 do
    firing[i] = (i - 0.9) / (rotors * 2)
    levels[i] = 1 - ((i - 1) % rotors) * 0.06  -- the rotors aren't quite a matched pair
  end
  return {
    key = rotors .. "rotary",
    cylinders = rotors,
    rotary = true,
    rpms = { 1500, 4000, 7000 },
    idleAt = 1050,
    firing = firing,
    levels = levels,
    pipes = t.pipes or { 0.3, 0.9, 0.8, 0.42 },
    pipeScale = 1.2,
    pipeShift = t.pipeShift,
    noise = t.noise or 0.35,
    burst = t.burst or 0.0042,
    charge = 0.85,
    drive = 0.95,
    gain = 1,
    rasp = t.rasp or 0.6,
    presence = 1,
    level = 1,
    brap = t.brap,
    pops = t.pops,
    smoothLift = true,
    blips = true,
    take = take,
  }
end

-- The firing order, run at any rpm. Each call asks strength(level, cylinder) for
-- what a cylinder that fires this sample delivers, and returns the strongest.
local function newFiring(voice)
  local firing, levels = voice.firing, voice.levels
  local phase, cylinder, cycle = 0, 1, 0
  return function(rpm, strength)
    phase = phase + rpm / 120 / RATE  -- a four-stroke cycle is two turns
    local fired = 0
    while phase >= cycle + firing[cylinder] do
      fired = math.max(fired, strength(levels[cylinder], cylinder))
      cylinder = cylinder + 1
      if cylinder > #firing then cylinder, cycle = 1, cycle + 1 end
    end
    return fired
  end
end

-- Firing pulses leaving through the exhaust. Each call takes the strongest pulse
-- fired this sample. Hot gas leaving a valve is a rough burst, not a clean click.
local function newExhaust(pipeLevels, voice, rasp)
  local scale, noise, charge = voice.pipeScale, voice.noise, voice.charge
  rasp = rasp or 0
  local pipes = {
    resonator(92 * scale, 0.994), resonator(265 * scale, 0.99), resonator(710 * scale, 0.98), resonator(1900 * scale, 0.96),
  }
  local pressureDecay = math.exp(-1 / (voice.burst * RATE))
  local pressure, body = 0, 0
  local edge, edgeBody = 0, 0
  return function(fired, white, grain)
    pressure = math.max(pressure, fired * charge) * pressureDecay
    local gas = pressure * (0.65 + white * noise)
    body = body + (gas - body) * 0.015
    local pulse = gas - body  -- only the swing: steady pressure would pin the saturation
    local exhaust = pulse * 0.5
    for i, pipe in ipairs(pipes) do exhaust = exhaust + pipe(pulse) * pipeLevels[i] * 2.2 end
    -- The rasp: each burst's noise without its body, about 400 Hz to 2.5 kHz. It's
    -- the edge on the note, and most of what a phone's speaker gets to play.
    edge = edge + (pressure * (grain or white) - edge) * 0.3
    edgeBody = edgeBody + (edge - edgeBody) * 0.06
    return exhaust + (edge - edgeBody) * rasp
  end
end

-- Turbo pressure escaping: noise through a band that sweeps down as the pressure
-- goes, chopped by the compressor surging. since is seconds after the valve opens.
local function newVent()
  local low, band, phase = 0, 0, 0
  return function(since, white)
    local cutoff = 0.08 + 0.3 * math.exp(-since * 5)
    low = low + cutoff * band
    band = band + cutoff * (white - low - band * 0.5)
    phase = phase + (34 - since * 30) / RATE
    local flutter = 1 - 0.65 * math.max(0, math.sin(phase * math.pi * 2)) * math.exp(-since * 1.5)
    return band * math.min(1, since / 0.012) * math.exp(-since * 3.6) * flutter * 0.55
  end
end

-- Dead metal doesn't ring: a soft low knock, damped within a few cycles. This is
-- what a gear going in, or a throttle slamming shut, sounds like from the seat.
local function newKnock()
  local thump, knock = resonator(120, 0.998), resonator(420, 0.9965)
  return function(since, white)
    local hit = white * math.min(1, since / 0.003) * math.exp(-since * 200)
    return thump(hit) * 1.3 + knock(hit) * 2.4
  end
end

-- A heavy start button bottoming out: a low thud that sags in pitch, with a
-- muted knock on top and only a trace of contact noise.
local function buttonThud(t, white)
  if t < 0 or t > 0.2 then return 0 end
  return math.sin((130 * t - 300 * t * t) * math.pi * 2) * math.exp(-t * 28) * 2.2
    + math.sin(t * math.pi * 2 * 320) * math.exp(-t * 90) * 0.9
    + white * math.exp(-t * 400) * 0.08
end

-- The launch sound: the start button, a rough catch, the revs snapped to the
-- limiter, then the throttle shutting with a bang and a fluttering blow-off.
-- The engine is a model, not a tone: uneven V8 firing pulses hit the resonances
-- of the exhaust and the result is driven hard into saturation. One sample, so
-- the parts can't drift apart whatever the frame rate does.
function audio.startupData()
  local rng = love.math.newRandomGenerator(31)
  local voice = audio.voice(8)
  local firing, exhaust, vent, knock = newFiring(voice), newExhaust(ENGINE_PIPES, voice), newVent(), newKnock()

  return soundData(audio.STARTUP_LENGTH, function(t)
    local rpm = startupRpm(t)
    local peak = audio.STARTUP_PEAK
    local running, lifted = t >= STARTUP_CATCH, t >= peak
    local white = rng:random() * 2 - 1
    local fired = firing(rpm, function(level, cylinder)
      if not running then return 0 end
      if t < STARTUP_CATCH + 0.2 then
        if rng:random() < 0.3 then return 0 end         -- it stumbles as it catches
      elseif lifted then
        level = level * 0.28                            -- off the throttle
        if rng:random() < 0.3 then return 0 end
      elseif rpm > STARTUP_REDLINE * 0.97 and cylinder % 2 == 0 then
        return 0                                        -- the limiter cutting sparks
      end
      return level
    end)

    local drive = (not running or lifted) and 0.7 or 0.7 + rpm / 2600
    local engine = math.atan(exhaust(fired, white) * drive) * (lifted and 0.3 or 0.5)

    local button = buttonThud(t - STARTUP_PRESS, white)

    local bang, venting = 0, 0
    local since = t - peak
    if since > 0 then
      bang = knock(since, white)
      venting = vent(since, white)
    end

    local mixed = button + engine + bang
    mixed = mixed / (1 + math.abs(mixed) * 0.5)  -- a soft ceiling for the firing peaks
    return (mixed + venting) * 0.85 * math.min(1, (audio.STARTUP_LENGTH - t) / 0.12)
  end)
end

-- A rev blip, the throttle stabbed and let go on a downshift: modelled on a
-- rotary's, measured off a recording. The revs leap up in 50 ms and the note comes
-- in over 40, holds loud for about 110, steps down to half for 70, and falls to a
-- low, even buzz that fades. One clean bwap, not loop pieces crossfading. Rendered at the voice's
-- middle revs: played pitched to where the downshift lands (audio.blip).
audio.BLIP = { seconds = 0.34, up = 0.05, rise = 0.04, hold = 0.15, fall = 0.07, leap = 1.75, lands = 1.2 }
function audio.blipData(voice)
  local b = audio.BLIP
  local rng = love.math.newRandomGenerator(41)
  local base = voice.rpms[2]
  local firing, exhaust = newFiring(voice), newExhaust(voice.pipes, voice, voice.rasp * 1.2)
  local data = soundData(b.seconds, function(t)
    -- The revs: up fast, a little more while the throttle's held, then falling
    -- towards where the gear lands.
    local k
    if t < b.up then k = 1 + (b.leap - 1) * math.sin(t / b.up * math.pi / 2)
    elseif t < b.hold then k = b.leap + 0.05 * (t - b.up) / (b.hold - b.up)
    else k = b.lands + (b.leap + 0.05 - b.lands) * math.exp(-(t - b.hold) / 0.06) end
    local lifted = t >= b.hold + b.fall
    local white = rng:random() * 2 - 1
    local fired = firing(base * k, function(level) return lifted and level * 0.3 or level end)
    local engine = math.atan(exhaust(fired, white) * (lifted and 0.8 or 1.6)) * 0.5
    local gain
    if t < b.rise then gain = math.sin(t / b.rise * math.pi / 2)
    elseif t < b.hold then gain = 1
    elseif t < b.hold + b.fall then gain = 1 - 0.45 * (t - b.hold) / b.fall
    else gain = 0.55 * math.exp(-(t - b.hold - b.fall) / 0.06) end
    return engine * gain * math.min(1, (b.seconds - t) / 0.025)
  end)
  local n, peak = data:getSampleCount(), 0
  for i = 0, n - 1 do peak = math.max(peak, math.abs(data:getSample(i))) end
  if peak > 0 then
    for i = 0, n - 1 do data:setSample(i, data:getSample(i) * 0.9 / peak) end
  end
  return data
end

-- One steady speed of an engine, as a loop. Whole engine cycles, so the firing
-- lines up across the join. mode "overrun" is the throttle shut: weak, uneven
-- pulses, the burble as the revs fall. Mode "idle" is ticking over: small pulses
-- that vary from one firing to the next, unstrained and low. Mode "limiter" is the
-- sparks cutting at the top of the revs, and the only one driven hard: of every two
-- engine cycles, the first one fires. Any more and the exhaust ringing on fills the
-- gaps. The rest are driven far less than the startup: that much saturation is
-- thrilling for a second, and square and fuzzy for a whole race.
function audio.engineData(voice, rpm, mode)
  -- Past a second cam's switch the engine is another one: see audio.engineVoice.
  if voice.high and rpm >= voice.switchAt then voice = voice.high end
  local overrun, limiter, idle = mode == "overrun", mode == "limiter", mode == "idle"
  local cycle = 120 / rpm
  local lope = voice.lope or 0
  -- A brap or a lumpy idle is a rhythm, and a short loop of it is heard going round.
  local length = idle and ((voice.brap or lope > 0) and BRAP_IDLE_LOOP or IDLE_LOOP) or ENGINE_LOOP
  local seconds = math.ceil(length / cycle) * cycle
  local fadeTime = math.ceil(ENGINE_FADE / cycle) * cycle
  local rng = love.math.newRandomGenerator(rpm + (overrun and 1 or limiter and 2 or idle and 3 or 0))
  -- Up the revs the note moves into the short pipes. The bass stays: the splash's
  -- flare is the balance to aim for, and it keeps its chest.
  local height = idle and 0.3 or rpm / voice.rpms[#voice.rpms]
  local pipes = voice.pipes
  local tilted = { pipes[1], pipes[2], pipes[3] * (1 + 0.8 * height), pipes[4] * (1 + height) }
  -- A second collector resonance gives the paired beats some body between
  -- the two lowest pipe modes. Let the short pipes take over at high rpm.
  local collector = voice.collectorHz and resonator(voice.collectorHz * voice.pipeScale, 0.991)
  local collectorGain = 0.017 * (1 - 0.65 * height)
  local firing, exhaust = newFiring(voice), newExhaust(tilted, voice, voice.rasp * (0.4 + height))
  local drive = (overrun and 0.35) or (limiter and 1) or (idle and 0.3) or (0.3 + rpm / 20000) * voice.drive
  local gain = (overrun and 0.5 or idle and 0.62 or 0.72) * voice.gain
  local shot, pulses = 0, #voice.firing
  -- A bridge port's brap: a run of good firings, then a few that barely catch, timed
  -- in seconds so it chops a handful of times a second at any revs. The first good
  -- one after a gap lights what the misfires left, so it cracks.
  local brap = voice.brap
  local weak = brap and (idle and brap.idle or overrun and (brap.overrun or 1)
    or brap.gas and 1 - (1 - brap.gas) * math.max(0, 1 - rpm / brap.gasTo)) or 1
  local runJitter, gapJitter = brap and brap.jitter or 0.4, brap and brap.jitter or 0.5
  local drop = brap and brap.drop or 0.3
  local perSecond = rpm / 120 * pulses
  local run, gap, after = 0, 0, false
  local function chop(level)
    if gap > 0 then
      gap = gap - 1
      after = gap == 0
      return level * weak
    end
    if run <= 0 then run = math.max(2, math.floor(perSecond * brap.run * (1 + (rng:random() * 2 - 1) * runJitter) + 0.5)) end
    run = run - 1
    if run == 0 then gap = math.max(1, math.floor(perSecond * brap.gap * (1 + (rng:random() * 2 - 1) * gapJitter) + 0.5)) end
    local crack = after and (brap.crack or 1.15) or 1
    after = false
    return level * crack * (idle and 0.8 + rng:random() * 0.2 or 1)
  end
  -- A big cam's lope: now and then a cylinder barely lights, and the next one,
  -- with what it left, hits hard. At tick-over, and a little low down on the gas.
  local stumble = lope > 0 and (idle and lope or not overrun and not limiter and rpm <= voice.rpms[1] and lope * 0.5) or 0
  local stumbled = false
  local function strength(level)
    shot = shot + 1
    if limiter then
      -- The first cylinder after the cut clears the unburnt charge.
      local beat = (shot - 1) % (pulses * 2)
      if beat >= pulses then return 0 end
      return level * (beat == 0 and 1.22 or 0.94)
    end
    -- A rotary off the gas, a downshift above all: an even, low buzz. A rotor's long
    -- bursts, some lost and some popping at random, rattled like rocks in a pot.
    if overrun and voice.smoothLift then return level * (0.3 + rng:random() * 0.04) end
    if stumble > 0 then
      if stumbled then
        stumbled, level = false, level * LOPE.hit
      elseif rng:random() < stumble * LOPE.chance then
        stumbled, level = true, level * LOPE.miss
      end
    end
    if weak < 1 then
      level = chop(level)
      if not overrun then return level end
    elseif idle then return level * (voice.steady and 0.62 + rng:random() * 0.1 or 0.5 + rng:random() * 0.35)
    elseif not overrun then return level end
    -- Fuel left over lights in the pipe: a pop now and then.
    if voice.pops and rng:random() < voice.pops then return level * 0.7 end
    return rng:random() < drop and 0 or level * 0.28
  end
  -- A shelf from about 300 Hz, after the saturation so it brightens without adding
  -- any fuzz. A phone's speaker starts about there, and without this a phone plays
  -- the bass of a V8 as nothing at all.
  local presence = voice.presence * (idle and 2.4 or 0.6 + height)
  -- The same grain of noise every cycle, so the rasp has the note's pitch. High up the
  -- bursts run together, and fresh noise there is a steady hiss on top of the engine.
  -- Low down a little of it is what makes the firing rough, so that stays.
  local fresh = (1 - 0.75 * height) * (voice.fresh or 1)
  local grainRng, grains = love.math.newRandomGenerator(rpm + 7), {}
  local grainCount = math.floor(cycle * RATE)
  for i = 1, grainCount do grains[i] = grainRng:random() * 2 - 1 end
  -- A howl: the firing's own harmonics ringing on near each of voice.rings' pitches,
  -- after the saturation, so it's a note with an edge and not more fuzz.
  local rings = {}
  for i, ring in ipairs(voice.rings or {}) do
    local f0 = rpm / 120 * pulses
    rings[i] = { resonator(math.max(1, math.floor(ring[1] / f0 + 0.5)) * f0, 0.993), ring[2] }
  end
  local block = dcBlock()
  local bass, top, peak = 0, 0, 0
  local base = soundData(seconds + fadeTime, function(t)
    local fired = firing(rpm, strength)
    local grain = grains[math.floor((t / cycle) % 1 * grainCount) + 1]
    local white = rng:random() * 2 - 1
    local engine = math.atan(exhaust(fired, grain + (white - grain) * fresh, grain) * drive) * gain
    if collector then engine = engine + collector(engine) * collectorGain end
    bass = bass + (engine - bass) * 0.042
    local upper = engine - bass
    top = top + upper * upper
    engine = engine + upper * presence
    for _, ring in ipairs(rings) do engine = engine + ring[1](upper) * ring[2] end
    local v = block(engine / (1 + math.abs(engine) * 0.5) * 0.85)
    if v > peak then peak = v elseif -v > peak then peak = -v end
    return v
  end)
  local upper = math.sqrt(top / ((seconds + fadeTime) * RATE)) * (1 + presence)
  local wanted = LOOP_LEVEL[mode or "speed"] * voice.level / upper
  return crossfade(base, seconds, fadeTime, 0, math.min(wanted, LOOP_PEAK / peak))
end

-- An upshift is the power cutting out: the gear goes in with a knock while the
-- exhaust sputters on the cut sparks. Most of it sits in the midrange, because a
-- phone speaker can't play anything below about 200 Hz.
function MODELLED.shift()
  local rng = love.math.newRandomGenerator(43)
  local exhaust, knock = newExhaust(SHIFT_PIPES, audio.voice(8)), newKnock()
  local block = dcBlock()
  local nextPulse, slow, slower = 1, 0, 0
  local mesh = resonator(1140, 0.987)
  return soundData(SHIFT_LENGTH, function(t)
    local white = rng:random() * 2 - 1
    local fired = 0
    local pulse = SHIFT_PULSES[nextPulse]
    if pulse and t >= pulse[1] then
      fired, nextPulse = pulse[2], nextPulse + 1
    end
    -- Each pulse is a push of air as well as a sound: lose the push, or it's a thud.
    local sound = exhaust(fired, white)
    slow = slow + (sound - slow) * 0.03
    slower = slower + (sound - slow - slower) * 0.03
    local mixed = knock(t, white) * 0.8 + math.atan((sound - slow - slower) * 2.4) * 0.75
    -- A short dog engagement after the torque cut.
    local since = t - 0.063
    local clack = mesh(since > 0 and white * math.exp(-since * 130) or 0)
    return block(mixed + clack * 0.52) * math.min(1, (SHIFT_LENGTH - t) / 0.03) * 0.6
  end)
end

-- A square-wave climb up a major chord, built from the same voice as the start
-- lights, with the top note left to ring.
local FINISH_NOTES = { 523, 659, 784, 1047 }
local FINISH_STEP = 0.1

function MODELLED.finish()
  return soundData(0.95, function(t)
    local v = 0
    for i, hz in ipairs(FINISH_NOTES) do
      local since = t - (i - 1) * FINISH_STEP
      if since > 0 then
        local wave = (since * hz) % 1 < 0.5 and 1 or -1
        local ring = i == #FINISH_NOTES and 5 or 16
        v = v + wave * math.exp(-since * ring) * math.min(1, since * 500)
      end
    end
    return v * 0.3
  end)
end

function MODELLED.blowoff()
  local rng = love.math.newRandomGenerator(59)
  local vent = newVent()
  local soft = 0
  return soundData(BLOWOFF_LENGTH, function(t)
    soft = soft + (vent(t, rng:random() * 2 - 1) - soft) * 0.35  -- a breath, not a hiss
    return soft * (1.36 + 0.55 * math.exp(-t * 26)) * math.min(1, (BLOWOFF_LENGTH - t) / 0.1)
  end)
end

-- APEX's own lift-off: no valve at all, so the compressor stalls and chops the
-- air, stu-tu-tu-tu, over the last of a hiss. Picked by ear over a valve's psssh
-- and over both together.
local VENT_SECONDS, VENT_HISS, VENT_HISS_DECAY = 0.6, 0.18, 6
local VENT_RMS = 0.078  -- -22 dBFS, the turbo blow-off's own level, so takes match it

local function seqVent()
  local rng = love.math.newRandomGenerator(67)
  local hissLow, hissBand, puffLow, puffBand, soft = 0, 0, 0, 0, 0
  local phase, last = 0, 0
  local data = soundData(VENT_SECONDS, function(at)
    local white = rng:random() * 2 - 1
    -- The hiss: a band that starts bright and sweeps down as it empties, softened
    -- after, because a hard top on it is the "strident" the gas once was.
    local cutoff = 0.08 + 0.2 * math.exp(-at * 4)
    hissLow = hissLow + cutoff * hissBand
    hissBand = hissBand + cutoff * (white - hissLow - hissBand * 0.6)
    soft = soft + (hissBand - soft) * 0.45
    local hiss = soft * math.min(1, at / 0.006) * math.exp(-at * VENT_HISS_DECAY) * VENT_HISS
    -- The flutter: puffs of low air, quick at first and slowing as the pressure goes.
    local rate = 25 * math.exp(-at * 2.9) + 6
    phase = phase + rate / RATE
    local cycle = phase % 1
    if cycle < last then cycle = 0 end
    last = cycle
    local gate = (1 - math.exp(-cycle * 70)) * math.exp(-cycle * 7)
    local puffCut = 0.038 + 0.03 * math.exp(-at * 4)
    puffLow = puffLow + puffCut * puffBand
    puffBand = puffBand + puffCut * (white - puffLow - puffBand * 0.9)
    local flutter = puffBand * gate * math.exp(-at * 3.4) * 2.6
    return (hiss + flutter) * 0.5 * math.min(1, at / 0.004, (VENT_SECONDS - at) / 0.1)
  end)
  local n, sum, peak = data:getSampleCount(), 0, 0
  for i = 0, n - 1 do
    local v = data:getSample(i)
    sum, peak = sum + v * v, math.max(peak, math.abs(v))
  end
  local gain = math.min(VENT_RMS / math.sqrt(sum / n), 0.85 / peak)
  for i = 0, n - 1 do data:setSample(i, math.max(-1, math.min(1, data:getSample(i) * gain))) end
  return data
end
MODELLED.vent = seqVent

-- Fuel lighting in a hot pipe off the throttle, every car its own. One pulse of
-- gas is a crack through the exhaust's resonances, saturated, over a dull knock;
-- a car's pop is a ripple of them spaced as its cylinders fire, through its own
-- pipes, with its own rasp. A turbo in the way dulls the crack, and anti-lag's
-- rings off the hot manifold. A bang is anti-lag's, a hard upshift's or the top
-- gear fire's: the ripple hit harder through bigger pipes, then a second one
-- behind it, and with anti-lag a third.
-- seconds: how long each lasts; level: as audio.play's; variants: takes of each, so
-- a run of crackle doesn't repeat; pool: sources per take, so pops overlap.
-- ripple: pulses in a pop by how the engine is built; spread: the 60% of the
-- redline the ripple is spaced at. dull: the cutoff a turbo leaves, by how many;
-- whump: a big engine's. als: anti-lag's cutoff, ring (Hz, level, decay) and drive.
local BACKFIRE = {
  pop = { seconds = 0.16, level = 0.8, burst = 0.0035, pipes = 1, drive = 4 },
  bang = { seconds = 0.28, level = 0.95, burst = 0.0045, pipes = 0.85, drive = 5 },
  variants = 2, pool = 2, spread = 0.6,
  dull = { [0] = 7000, 4200, 3600, [4] = 3000 },
  whump = 2600,
  -- Anti-lag's pops: dull as a big turbo's, with a short low ring off the manifold.
  -- (A bright crack and a loud ring at 2.9 kHz sounded like glass breaking.)
  als = { cutoff = 2200, ring = 650, ringLevel = 5, r = 0.996, drive = 0.7 },
}
audio.BACKFIRE = BACKFIRE

-- How a car's pops are built, from its engine, or nil for a car without one.
function audio.backfireOf(spec)
  local voice = audio.voiceOf(spec)
  if not voice then return nil end
  local build = audio.buildOf(spec)
  local kind, cylinders = build.kind, build.cylinders
  local count = (kind == "rotary" and 4) or (build.headers == "unequal" and 2) or (cylinders <= 4 and 1)
    or (cylinders <= 6 and 3) or (cylinders <= 8 and 2) or 4
  local firing, levels = voice.firing, voice.levels
  local cycle = 120 / (build.redline * BACKFIRE.spread)
  local ripple = {}
  for i = 1, count do
    local at = ((firing[i] or firing[1]) - firing[1]) % 1 * cycle
    ripple[i] = { at, (levels[i] or 1) * 0.8 ^ (i - 1) }
  end
  local turbos = TURBOS[spec.turbos] and spec.turbos or 0
  local antilag = spec.antilag and true or false
  local params = {
    voice = voice, ripple = ripple, antilag = antilag,
    -- A big engine's pops are a deep whump more than a crack.
    cutoff = math.min(antilag and BACKFIRE.als.cutoff or BACKFIRE.dull[turbos],
      kind ~= "rotary" and cylinders >= 8 and not build.race and BACKFIRE.whump or math.huge),
    -- A big engine's pipes take longer to clear before the second bang.
    gap = 0.012 + 0.03 / voice.pipeScale,
    knock = kind == "v" and cylinders >= 8 and 0.45 or 0.25,
  }
  params.key = string.format("%s_t%d%s", voice.key, turbos, antilag and "_als" or "")
  return params
end

-- One take of a car's pop or bang (kind), variant picking its noise and lilt.
function audio.backfireData(params, kind, variant)
  local shape = BACKFIRE[kind]
  local rng = love.math.newRandomGenerator(89 + variant * 31 + (kind == "bang" and 7 or 0))
  local voice = params.voice
  local pipe = { pipeScale = voice.pipeScale * shape.pipes, noise = voice.noise, charge = 1, burst = shape.burst }
  local exhaust, knock, block = newExhaust(voice.pipes, pipe, voice.rasp + 0.4), newKnock(), dcBlock()
  local tone, tune = lowpass(1.2)
  tune(params.cutoff)
  local als = params.antilag and BACKFIRE.als
  local ring = als and resonator(als.ring * voice.pipeScale, als.r)
  -- Every pulse, the ripple once for a pop, and again behind it for a bang.
  local pulses = {}
  local groups = kind == "pop" and 1 or params.antilag and 3 or 2
  local hit = kind == "pop" and 1.25 or 1.8
  for g = 1, groups do
    local from = (g - 1) * params.gap * (0.85 + 0.3 * rng:random())
    for _, p in ipairs(params.ripple) do
      local at = from + p[1] * (0.9 + 0.2 * rng:random())
      pulses[#pulses + 1] = { at, hit * p[2] * (0.85 + 0.3 * rng:random()) * (als and 0.58 or 0.71) ^ (g - 1) }
    end
  end
  table.sort(pulses, function(a, b) return a[1] < b[1] end)
  local nextPulse, seconds = 1, shape.seconds
  local data = soundData(seconds, function(t)
    local white = rng:random() * 2 - 1
    local fired = 0
    local pulse = pulses[nextPulse]
    while pulse and t >= pulse[1] do
      fired, nextPulse = math.max(fired, pulse[2]), nextPulse + 1
      pulse = pulses[nextPulse]
    end
    local gas = exhaust(fired, white)
    local crack = math.atan(tone(gas) * shape.drive * voice.drive * (als and als.drive or 1))
    local metal = ring and ring(gas) * als.ringLevel or 0
    return block(crack * 0.8 + metal + knock(t, white) * params.knock) * math.min(1, (seconds - t) / 0.03)
  end)
  return normalised(data, 0.85)
end

-- What the burst code (src/render/car_view.lua) puts under a car's own bangs. kick:
-- Hz it starts and settles at, how fast it falls and dies; noise: cutoff it starts
-- and settles at, how fast it closes and dies; rumble: a long tail's level; crack:
-- the snap at the front; level: as audio.play's.
audio.BLASTS = {
  boom = { seconds = 1.7, kick = { 135, 34, 14, 3.6 }, noise = { 5200, 160, 9, 4.2 }, rumble = 0.5, crack = 1, drive = 3.2, level = 1 },
  shot = { seconds = 0.2, kick = { 190, 62, 38, 20 }, noise = { 3800, 400, 40, 38 }, rumble = 0, crack = 0.5, drive = 1.8, level = 0.5 },
}
function audio.blastData(kind)
  local b = audio.BLASTS[kind]
  local rng = love.math.newRandomGenerator(kind == "boom" and 61 or 67)
  local tone, tune = lowpass(1.4)
  local low, tuneLow = lowpass(1.4)
  tuneLow(110)
  local phase, k, n, block = 0, b.kick, b.noise, dcBlock()
  local data = soundData(b.seconds, function(t, i)
    phase = phase + (k[2] + (k[1] - k[2]) * math.exp(-k[3] * t)) / RATE
    if i % 32 == 0 then tune(n[2] + (n[1] - n[2]) * math.exp(-n[3] * t)) end
    local white = rng:random() * 2 - 1
    -- The rumble rolls rather than hisses, and swells in behind the hit.
    local rumble = low(white) * 6 * b.rumble * math.min(1, t / 0.08) * math.exp(-2.2 * t)
    local v = math.sin(phase * math.pi * 2) * math.exp(-k[4] * t) + tone(white) * 1.6 * math.exp(-n[4] * t)
      + white * b.crack * math.exp(-t / 0.004) + rumble
    -- Driven hard, so the deep end still has something a phone can play.
    return block(math.atan(v * b.drive) * 0.6) * math.min(1, t / 0.0005) * math.min(1, (b.seconds - t) / 0.05)
  end)
  return normalised(data, 0.95)
end

-- The shots every game loads.
local SHOT_NAMES = { "beep", "go", "click", "select", "shift", "lap", "blowoff", "vent", "finish", "whoosh" }

-- What a car's turbo does on a lift: valve, flutter or none, from engine.blowoff.
local function blowoffOf(spec)
  return spec.blowoff or (spec.raceExhaust and "none") or (spec.sequential and "flutter" or "valve")
end

-- Which blow-off this car plays, or nil for none.
function audio.blowoffName(spec)
  local kind = blowoffOf(spec)
  return kind == "flutter" and "vent" or kind == "valve" and "blowoff" or nil
end

-- How loud a car's turbo is against a stock one, from engine.whistle: 0.5 is
-- stock, each 0.5 either way 6 dB.
function audio.whistleGain(spec)
  return 2 ^ (((spec.whistle or 0.5) - 0.5) * 2)
end

-- A crash, at one of the sizes in CRASHES. A crack of bare noise at the instant of
-- contact, a thump that sags, and sfxr-style stepped noise that coarsens as it dies,
-- exciting a little dead metal. The big ones shed a few bits after the hit.
function audio.crashData(size)
  local crash = CRASHES[size]
  local rng = love.math.newRandomGenerator(crash.seed)
  local noise = steppedNoise(rng)
  local rings = {}
  for i, hz in ipairs(METAL_HZ) do rings[i] = resonator(hz, crash.ring) end
  local bits = {}
  for i = 1, crash.debris do
    bits[i] = { at = 0.07 + rng:random() * rng:random() * crash.seconds * 0.7, level = 0.2 + rng:random() * 0.3 }
  end
  local low, lower = 0, 0
  local bit = resonator(2300, 0.96)
  -- A heavier hit folds a panel a moment after the initial impact.
  local panel = resonator(475 - size * 48, 0.986)
  local block = dcBlock()
  local data = soundData(crash.seconds, function(t)
    local white = rng:random() * 2 - 1
    low = low + (noise(crash.holdFrom + math.floor(crash.holdBy * t)) - low) * crash.tone
    lower = lower + (low - lower) * 0.04
    local snap = crash.snap
    local crunch = (low - lower) * (math.exp(-t * 55) * snap + math.exp(-t * crash.crunchDecay) * (1 - snap))
    local metal = 0
    for i, ring in ipairs(rings) do metal = metal + ring(crunch) * METAL_LEVEL[i] end
    local rattle = 0
    for _, piece in ipairs(bits) do
      local since = t - piece.at
      if since > 0 and since < 0.03 then rattle = rattle + white * piece.level * math.exp(-since * 260) end
    end
    local thump = math.sin((crash.thumpHz * t - crash.thumpFall * t * t) * math.pi * 2) * math.exp(-t * crash.thumpDecay)
    local since = t - 0.025 - size * 0.008
    local fold = panel(since > 0 and white * math.exp(-since * 43) or 0)
    local mixed = fold * size * 0.11 + thump * crash.thump + white * math.exp(-t * crash.crackDecay) * crash.crack
      + crunch * crash.crunch + metal * crash.metal * 0.45 + bit(rattle) * 3
    -- atan tops out at 1.57, and soundData clamps at 1.
    return block(math.atan(mixed * crash.drive)) * 0.62 * math.min(1, t / 0.0006) * math.min(1, (crash.seconds - t) / 0.03)
  end)
  return normalised(data, crash.peak)
end

for size = 1, #CRASHES do
  MODELLED["impact" .. size] = function() return audio.crashData(size) end
end

-- Gives the screen a turn when the game is loading on the side, but only when
-- it's due one: sounds read from the cache go by in a few milliseconds.
local lastBreath = 0
local BREATH = 1 / 30

local function breathe()
  if not coroutine.running() then return end
  local now = love.timer.getTime()
  if now - lastBreath < BREATH then return end
  coroutine.yield()
  lastBreath = love.timer.getTime()
end

local function looping(data)
  local source = love.audio.newSource(data, "static")
  source:setLooping(true)
  source:setVolume(0)
  breathe()
  return source
end

-- Every sound the cache keeps, by name: { name, render, args }. Engine loops come
-- first, as they take longest, so threads sharing the list finish together.
function audio.jobs()
  local list = {}
  local function add(name, render, ...)
    list[#list + 1] = { name = name, render = render, args = { ... } }
  end
  local voices, turbos = {}, {}
  local function addVoice(voice)
    if voices[voice.key] then return end
    voices[voice.key] = true
    local name = "engine" .. voice.key
    for i, rpm in ipairs(voice.rpms) do add(name .. "_" .. i, audio.engineData, voice, rpm) end
    add(name .. "_overrun", audio.engineData, voice, voice.rpms[2], "overrun")
    add(name .. "_idle", audio.engineData, voice, voice.idleAt, "idle")
    add(name .. "_limiter", audio.engineData, voice, voice.rpms[#voice.rpms], "limiter")
    if voice.blips then add(name .. "_blip", audio.blipData, voice) end
  end
  local function addTurbo(count)
    if turbos[count] then return end
    turbos[count] = true
    add("turbo" .. count, audio.turboData, count)
    add("turboboost" .. count, audio.turboBoostData, count)
  end
  audio.eachVoice(addVoice)
  for _, spec in ipairs(garage) do
    if TURBOS[spec.turbos] then addTurbo(spec.turbos) end
    if spec.sequential then addTurbo(1) end  -- the small one, alone low down
    local loud = audio.loudTurbo(spec)
    if loud and not turbos[loud] then
      turbos[loud] = true
      add(loud, audio.turboData, spec.turbos, CHARACTER.loudWhistle)
    end
  end
  add("scrub", audio.scrubData)
  add("squeal", audio.squealData)
  add("burnout", audio.squealData)  -- only heard without its recording
  add("chirp", audio.chirpData)
  add("grind", audio.grindData)
  add("road", audio.roadData)
  add("loose", audio.looseData)
  add("kerb", audio.kerbData)
  add("wind", audio.windData)
  add("boostgas", audio.boostGasData)
  add("horn", audio.hornData)
  add("flame", audio.flameData)
  add("blower", audio.blowerData)
  add("motor", audio.motorData)
  for _, name in ipairs(SHOT_NAMES) do add(name, audio.shotData, name) end
  audio.eachBackfire(function(params)
    for v = 1, BACKFIRE.variants do
      for _, kind in ipairs({ "pop", "bang" }) do
        add(kind .. params.key .. "_" .. v, audio.backfireData, params, kind, v)
      end
    end
  end)
  for kind in pairs(audio.BLASTS) do add("blast" .. kind, audio.blastData, kind) end
  add("startup", audio.startupData)
  for size = 0, #IMPACT_TIERS do
    local name = size == 0 and "scrape" or "impact" .. size
    add(name, audio.shotData, name)
  end
  return list
end

local jobs

-- Every version of the sound called name: somebody's files, or the game's own one, from
-- the cache or rendered now.
function audio.takes(name)
  local job = jobs[name]
  local function own() return cache.get(name, job.render, unpack(job.args)) end
  return audio.files.get(name, own) or { own() }
end

local function get(name) return audio.takes(name)[1] end

local function loop(name)
  return looping(get(name))
end

local function shot(name)
  local source = love.audio.newSource(get(name), "static")
  breathe()
  return source
end

-- The loops of one voice. Only the car's own engine plays, so a voice costs memory
-- but nothing per frame.
local function engineLoops(voice)
  local name = "engine" .. voice.key
  local engine = { voice = voice, speeds = {} }
  for i in ipairs(voice.rpms) do engine.speeds[i] = loop(name .. "_" .. i) end
  engine.overrun = loop(name .. "_overrun")
  engine.idle = loop(name .. "_idle")
  engine.limiter = loop(name .. "_limiter")
  engine.rivals = { engine.speeds[2]:clone(), engine.speeds[2]:clone() }
  return engine
end

-- pcall that lets f yield to whoever resumed the caller. LuaJIT yields across a
-- pcall; the browser build's Lua 5.1 can't, so there f runs in a coroutine of its
-- own and each of its yields is passed on.
local function pcallYielding(f)
  if jit or not coroutine.running() then return pcall(f) end
  local co = coroutine.create(f)
  while true do
    local ok, err = coroutine.resume(co)
    if not ok then return false, err end
    if coroutine.status(co) == "dead" then return true end
    coroutine.yield()
  end
end

-- How many threads share a first launch: the cores but one, which the splash keeps.
local MAX_WORKERS = 6

-- Renders every sound into the cache folder on threads of their own, so a phone's
-- cores share the first launch instead of one doing it all. Waits until they're
-- done, letting the splash draw meanwhile. A thread that fails just leaves its
-- sounds out, and get renders those here as before.
function audio.prerender(workers)
  -- The browser build runs in compatibility mode, without threads.
  if love.system and love.system.getOS() == "Web" then return 0 end
  if not (cache.folder and love.thread and love.system) then return 0 end
  workers = workers or math.max(1, math.min(MAX_WORKERS, love.system.getProcessorCount() - 1))
  local queue, done = love.thread.newChannel(), love.thread.newChannel()
  for _, job in ipairs(audio.jobs()) do queue:push(job.name) end
  local threads = {}
  for i = 1, workers do
    threads[i] = love.thread.newThread("src/sound_worker.lua")
    threads[i]:start(cache.folder, queue, done)
  end
  local finished = 0
  while finished < workers do
    if done:pop() then finished = finished + 1 end
    for i, thread in ipairs(threads) do
      if thread and not thread:isRunning() and thread:getError() then
        print("sound thread failed: " .. thread:getError())
        threads[i] = false
        finished = finished + 1
      end
    end
    if finished < workers then
      if coroutine.running() then coroutine.yield() else love.timer.sleep(0.005) end
    end
  end
  return workers
end

function audio.load()
  if audio.ready or not love.audio then return end
  local ok, err = pcallYielding(function()
    jobs = {}
    for _, job in ipairs(audio.jobs()) do jobs[job.name] = job end
    audio.files.refresh()
    cache.open({ "src/audio.lua", "src/lib/sfxr.lua" })
    if not cache.complete then audio.prerender() end
    audio.scrub = loop("scrub")
    audio.squeal, audio.burnout = loop("squeal"), loop("burnout")
    audio.grind = loop("grind")
    audio.road = loop("road")
    audio.loose = loop("loose")
    audio.kerb = loop("kerb")
    audio.wind = loop("wind")
    audio.boostGas = loop("boostgas")
    audio.horn = loop("horn")
    audio.rivalHorn = audio.horn:clone()
    audio.flame = loop("flame")
    audio.engines, audio.turbos, audio.turboBoosts = {}, {}, {}
    audio.blips = audio.blips or {}
    audio.eachVoice(function(voice)
      if not audio.engines[voice.key] then audio.engines[voice.key] = engineLoops(voice) end
      if voice.blips and not audio.blips[voice.key] then audio.blips[voice.key] = shot("engine" .. voice.key .. "_blip") end
    end)
    for _, spec in ipairs(garage) do
      for _, count in ipairs({ spec.turbos, spec.sequential and 1 or nil }) do
        if TURBOS[count] and not audio.turbos[count] then
          audio.turbos[count] = loop("turbo" .. count)
          audio.turboBoosts[count] = loop("turboboost" .. count)
        end
      end
      local loud = "turbo" .. spec.turbos .. "loud"
      if jobs[loud] and not audio.turbos[loud] then audio.turbos[loud] = loop(loud) end
    end
    audio.blower = loop("blower")
    local motor = get("motor")
    audio.motor = looping(motor)
    audio.rivalMotors = { looping(motor), looping(motor) }
    audio.rivalSqueals = { audio.squeal:clone(), audio.squeal:clone() }
    audio.rivalBurnouts = { audio.burnout:clone(), audio.burnout:clone() }
    -- Each one-shot's versions: most have one.
    audio.shots = {}
    local function addShot(name)
      audio.shots[name] = {}
      for i, data in ipairs(audio.takes(name)) do audio.shots[name][i] = love.audio.newSource(data, "static") end
      breathe()
    end
    for _, name in ipairs(SHOT_NAMES) do addShot(name) end
    addShot("startup")
    addShot("chirp")
    -- Each car's pops and bangs: every take, BACKFIRE.pool times over, taken in turn.
    audio.backfires = {}
    audio.eachBackfire(function(params)
      local set = { turn = { pop = 0, bang = 0 } }
      for _, kind in ipairs({ "pop", "bang" }) do
        local list = {}
        for v = 1, BACKFIRE.variants do
          local first = shot(kind .. params.key .. "_" .. v)
          for p = 1, BACKFIRE.pool do list[(p - 1) * BACKFIRE.variants + v] = p == 1 and first or first:clone() end
        end
        set[kind] = list
      end
      audio.backfires[params.key] = set
    end)
    -- The burst code's, enough of each that a round overlaps itself.
    audio.blasts = {}
    for kind in pairs(audio.BLASTS) do
      local first = shot("blast" .. kind)
      audio.blasts[kind] = { first, first:clone(), first:clone(), first:clone() }
    end
    -- impacts[0] is the graze, then the sizes of crash. Each size can overlap itself.
    audio.impacts = {}
    for size = 0, #IMPACT_TIERS do
      local pool = {}
      for _, data in ipairs(audio.takes(size == 0 and "scrape" or "impact" .. size)) do
        for _ = 1, 2 do pool[#pool + 1] = love.audio.newSource(data, "static") end
      end
      audio.impacts[size] = pool
    end
    cache.finish()
    audio.lastImpact, audio.lastSize = 0, 0
    audio.ready = true
  end)
  if not ok then print("audio disabled: " .. tostring(err)) end
end

-- Renders every sound into the cache folder and marks it complete, playing
-- nothing. `love . --bake` runs it for the builds, which ship the folder: the
-- browser has no threads, so a first visit would otherwise spend most of a minute
-- on a phone rendering them, and a phone's first launch several seconds. Returns
-- the folder, or nil.
function audio.buildCache()
  cache.open({ "src/audio.lua", "src/lib/sfxr.lua" })
  for _, job in ipairs(audio.jobs()) do cache.get(job.name, job.render, unpack(job.args)) end
  cache.finish()
  return cache.complete and cache.folder or nil
end

function audio.setVolume(v)
  if love.audio then love.audio.setVolume(v) end
end

-- Every car's backfire, once each.
function audio.eachBackfire(fn)
  local seen = {}
  for _, spec in ipairs(garage) do
    local params = audio.backfireOf(spec)
    if params and not seen[params.key] then
      seen[params.key] = true
      fn(params)
    end
  end
end

-- The key of a car's backfire, worked out once a spec.
audio.backfireKeys = setmetatable({}, { __mode = "k" })
function audio.backfireKey(spec)
  local key = audio.backfireKeys[spec]
  if key == nil then
    local params = audio.backfireOf(spec)
    key = params and params.key or false
    audio.backfireKeys[spec] = key
  end
  return key or nil
end

-- Only a mono source can be placed: the rest stay in the middle.
local function place(source, x)
  if source:getChannelCount() ~= 1 then return end
  source:setRelative(true)
  if x == 0 then
    source:setPosition(0, 0, 0)
  else
    source:setPosition(x, 0, -math.sqrt(1 - x * x))
  end
end

-- A car's own pop or bang (kind). The next source in turn, so a run of them
-- overlaps instead of cutting itself off.
function audio.backfire(spec, kind, volume, pitch, pan)
  if not audio.ready then return end
  local set = audio.backfires[audio.backfireKey(spec)]
  if not set then return end
  local list = set[kind]
  local turn = set.turn[kind] % #list + 1
  set.turn[kind] = turn
  local s = list[turn]
  s:stop()
  place(s, pan or 0)
  s:setVolume(math.min(1, (volume or 1) * BACKFIRE[kind].level))
  s:setPitch(pitch or 1)
  s:play()
end

-- One of the burst code's (kind is BLASTS'): the car's own bang over a blast.
function audio.blast(spec, kind, volume, pitch, pan)
  if not audio.ready then return end
  audio.backfire(spec, "bang", volume, kind == "boom" and 0.7 or pitch, pan)
  local s = audio.pick(audio.blasts[kind])
  s:stop()
  place(s, pan or 0)
  s:setVolume(math.min(1, volume * audio.BLASTS[kind].level))
  s:setPitch(kind == "boom" and 1 or pitch)
  s:play()
end

-- One of a sound's sources at random, and one that isn't playing if there is any.
function audio.pick(pool)
  local first = #pool > 1 and love.math.random(#pool) or 1
  for i = 0, #pool - 1 do
    local s = pool[(first + i - 1) % #pool + 1]
    if not s:isPlaying() then return s end
  end
  return pool[first]
end

function audio.play(name, volume, pitch)
  if not audio.ready then return end
  local s = audio.shots[name] and audio.pick(audio.shots[name])
  if not s then return end
  s:stop()
  s:setVolume(volume or 1)
  s:setPitch(pitch or 1)
  s:play()
end

-- Which size of crash a strength is, 0 being a graze, and how loud to play it.
function audio.impactLevel(strength)
  for size = #IMPACT_TIERS, 1, -1 do
    local tier = IMPACT_TIERS[size]
    if strength >= tier.from then
      local place = math.log(strength / tier.from) / math.log(tier.to / tier.from)
      return size, tier.quiet + (tier.loud - tier.quiet) * math.min(1, place)
    end
  end
  return 0, GRAZE_LEVEL
end

-- A heavy car's crash sits lower than a light one's.
function audio.impactPitch(spec)
  return math.max(0.85, math.min(1.15, (IMPACT_MASS / spec.mass) ^ 0.3))
end

-- A cone bowled over: the graze, pitched up into a hollow plastic knock.
-- impulse is in N s, about 150 for a cone taken flat out.
function audio.knock(impulse)
  if not audio.ready then return end
  -- One cone touches a car over several steps.
  local now = love.timer.getTime()
  if now - (audio.lastKnock or 0) < KNOCK_GAP then return end
  audio.lastKnock = now
  local pool = audio.impacts[0]
  local free = audio.pick(pool)
  free:stop()
  free:setVolume(KNOCK_LEVEL * math.min(1, 0.3 + impulse / 150))
  free:setPitch(KNOCK_PITCH * audio.variedPitch(0.1))
  free:play()
end

-- strength is the crash's impulse / 9000. spec is the car it happened to, and
-- who the seat of the driver in it, whose engine ducks under the crash.
function audio.impact(strength, spec, who)
  if not audio.ready then return end
  local ch = audio.channel(who)
  local size, volume = audio.impactLevel(strength)
  -- Pressed along a wall, the grind already is the sound of it.
  if size == 0 and ch.grind:getVolume() > 0.02 then return end
  local now = love.timer.getTime()
  if now - audio.lastImpact < IMPACT_GAP and size <= audio.lastSize then return end
  audio.lastImpact, audio.lastSize = now, size
  local pool = audio.impacts[size]
  local free = audio.pick(pool)
  free:stop()
  free:setVolume(volume * (0.92 + love.math.random() * 0.08))
  free:setPitch(audio.variedPitch(0.06) * (spec and audio.impactPitch(spec) or 1))
  free:play()
  if size > 0 then ch.duck = math.max(ch.duck, IMPACT_TIERS[size].duck) end
end

-- Braking in a line stays quiet. A slide is heard with the brakes on too, and so is
-- a burnout, which is held on them.
function audio.brakingQuietly(model)
  return model.brake > 0.05 and (model.burnout or 0) == 0 and (model.slideAngle or 0) < audio.BRAKE_SLIDE
end

-- Sliding is worth hearing. Braking shouldn't nag every time it's used.
function audio.scrubLevel(slide, braking)
  if braking then return 0 end
  return math.max(0, math.min(SCRUB_MAX, (slide - 0.25) * SCRUB_RISE))
end

-- The squeal comes in on top once a tyre is well past its limit.
function audio.squealLevel(slide, braking)
  if braking then return 0 end
  return math.max(0, math.min(SQUEAL_MAX, (slide - SQUEAL_FROM) * SQUEAL_RISE))
end

-- What's left of the engine under a squeal at this volume.
function audio.squealRoom(level)
  return 1 - audio.SQUEAL_DUCK * math.min(1, level / SQUEAL_MAX)
end

-- The furthest gone of a car's tyres on the road, sliding or spinning.
function audio.tyreSlide(model)
  local slide = 0
  for _, w in ipairs(model.wheels) do
    if w.surface == "asphalt" then slide = math.max(slide, w.slide, math.max(0, w.spin) / 14) end
  end
  return slide
end

-- A tyre worked harder squeals louder and lower, so the pitch sinks into a slide.
function audio.squealPitch(slide, speed)
  return 1.04 + math.min(0.06, speed / 800) - math.min(1, slide) * 0.1
end

-- The share of the tyres' sound that's a burnout: held on the brake, and the launch
-- out of one while they still spin.
function audio.burnoutShare(model)
  if (model.burnout or 0) > 0 or (model.burnLaunch or 0) > 0 then return 1 end
  return 0
end

-- Whether tyres sliding this much, dt on from last time, have just let go all at once.
-- state carries what it needs from one call to the next.
function audio.chirpStep(state, slide, dt)
  state.since = (state.since or math.huge) + dt
  if slide < audio.CHIRP_GRIP then
    state.grip, state.lost = (state.grip or 0) + dt, 0
    return false
  end
  state.lost = (state.lost or math.huge) + dt
  if slide < audio.CHIRP_AT then return false end
  local rested = (state.grip or 0) >= audio.CHIRP_REST
  state.grip = 0
  if not rested or state.lost > audio.CHIRP_RISE or state.since < audio.CHIRP_GAP then return false end
  state.since = 0
  return true
end

-- Tyres lit up spin up to their note as the sound comes in.
function audio.burnoutPitch(volume)
  return 0.9 + 0.1 * math.min(1, volume / SQUEAL_MAX)
end

-- A rival's squeal, dying away over the same distance as its engine.
function audio.rivalSqueal(model, distance)
  return audio.RIVAL_SQUEAL * math.max(0, 1 - distance / 500)
    * audio.squealLevel(audio.tyreSlide(model), audio.brakingQuietly(model))
end

-- scraping is how much of the car is on a wall, 0..1. Stopped against one is silent.
function audio.grindLevel(scraping, speed)
  return scraping * GRIND_MAX * math.min(1, speed / 22)
end

-- offRoad is the share of the car on loose ground, 0..1.
function audio.looseLevel(offRoad, speed)
  return offRoad * LOOSE_MAX * math.min(1, speed / 25)
end

local FADE_OUT = 0.5

local function fadeTo(source, target, dt, rate)
  local now = source:getVolume()
  -- Silent and staying so. A loop this quiet is already paused: only this
  -- function plays loops, and it pauses them at this level.
  if now <= 0.001 and target <= 0.001 then return end
  local step = (rate or 8) * dt
  local v = now + math.max(-step, math.min(step, target - now))
  source:setVolume(v)
  if v > 0.001 and not source:isPlaying() then source:play() end
  if v <= 0.001 and source:isPlaying() then source:pause() end
end

-- Turbo pressure lags the throttle, and has to go somewhere when it closes.
-- Returns true on the moment it vents.
-- spoolUp is how fast it fills, per second.
function audio.spoolStep(spool, onPower, revs, dt, spoolUp)
  local target = onPower and math.min(1, revs * 1.4) or 0
  local rate = target > spool and spoolUp or SPOOL_DOWN
  local step = rate * dt
  local nextSpool = spool + math.max(-step, math.min(step, target - spool))
  return nextSpool, spool >= BLOWOFF_SPOOL and not onPower
end

-- A truck's horn sits lower than a hatchback's.
function audio.hornPitch(spec)
  return math.max(0.7, math.min(1.25, math.sqrt(HORN_MASS / spec.mass)))
end

-- The note lifts as pressure builds, but only by half an octave or so. A wider sweep
-- sounds like something screaming.
function audio.turboPitch(spool)
  return 0.72 + spool * (0.26 + 0.12 * spool)
end

-- The small turbo of a sequential pair, dipping as the second one opens.
function audio.sequentialPitch(spool, handover)
  return audio.turboPitch(spool) * (1 - HANDOVER_DIP * (handover or 0))
end

-- Geared to the crank, so it climbs with the revs. That climb is half of the sound,
-- but past about 1.4 kHz the note turns shrill.
function audio.blowerPitch(revs)
  return 0.35 + revs
end

-- The more pressure there is to dump, the louder it goes.
function audio.blowoffVolume(spool)
  return 0.3 + spool * 0.4
end

-- The gas sags as the bottle empties. tank is the share left, 0..1.
function audio.boostGasPitch(tank)
  return 0.9 + math.max(0, math.min(1, tank)) * 0.2
end

function audio.boostGasLevel(tank)
  return BOOST_GAS_LEVEL * (1 - BOOST_SAG * (1 - math.max(0, math.min(1, tank))))
end

-- What boost drives in this car.
function audio.boostKind(spec)
  if TURBOS[spec.turbos] then return "turbo" end
  if spec.supercharged then return "blower" end
  if spec.cylinders == 0 then return "motor" end
  return "gas"
end

-- How hard boost is being felt, 0..1. It eases like the gas, and sags with the tank.
function audio.boostStep(boost, active, tank, dt)
  local target = active and 1 - BOOST_SAG * (1 - math.max(0, math.min(1, tank))) or 0
  local step = (target > boost and BOOST_IN or BOOST_OUT) * dt
  return boost + math.max(-step, math.min(step, target - boost))
end

-- What boost does to the pitch of a car's turbo, whine or motor.
function audio.boostPitch(spec, boost)
  local climb = BOOST_CLIMB[audio.boostKind(spec)]
  return climb and 1 + (climb - 1) * boost or 1
end

-- The same sample twice running sounds like a machine gun.
function audio.variedPitch(spread)
  spread = spread or 0.07
  return 1 - spread + love.math.random() * spread * 2
end

-- The engine note drops out while a gear changes, because the power does.
function audio.engineLoad(throttle, shifting)
  return 0.45 + (shifting and 0 or math.min(1, throttle) * 0.55)
end

-- The voice of a car's engine, from how it's built (src/sim/engine.lua), or nil
-- for an electric car. It starts from audio.voice's character for the cylinder
-- count, then the build decides the rest:
--   when each pulse leaves the pipes, from the crank and the headers;
--   the pipes' size, from the litres: a bigger engine rings lower;
--   the speeds its loops are rendered at, across its own revs, so a screamer isn't
--   a lazy engine pitched up, and its tick-over.
local VOICE_RPMS = { 0.2, 0.45, 0.8 }   -- shares of the redline
local PIPE_LITRES, PIPE_POWER = 5, 0.3  -- a V8 of this size has pipes of the written size
-- A boxer four's headers aren't all one length: one bank's pulses reach the pipe
-- late by this share of a cycle, and weaker. That's the rumble.
local BOXER_LAG, BOXER_LEVEL = 0.04, 0.85
-- A flat-plane V8 fires its banks in turn, evenly, so neither bank lopes: the
-- other bank's pulses are only a little weaker on the way round.
local FLAT_PLANE_LEVEL = 0.92
-- A boxer six fires evenly too, a bank at a time, the other bank's pulses a bit
-- weaker: that alternation, at half the firing rate, is its rasp. An inline six is
-- the smooth one, every pulse nearly alike.
local FLAT_SIX_LEVEL, INLINE_SIX_LEVEL = 0.88, 0.97


local function nearest(x, step) return math.floor(x / step + 0.5) * step end

-- When each cylinder's pulse leaves the pipes, as shares of a two-turn cycle, and
-- how strong, for an engine whose build sets them; nil keeps the voice's own.
function audio.firingOf(kind, cylinders, crank, headers)
  local firing, levels = {}, {}
  if headers == "unequal" then
    -- The pipes from one side are longer, so its pulses reach the merge late and
    -- spent. The rhythm that leaves is the rumble.
    local lag = CHARACTER.unequal.lag * 4 / cylinders
    for i = 1, cylinders do
      local early = i % 2 == 0
      firing[i] = (i - 0.9) / cylinders - (early and lag or 0)
      levels[i] = early and CHARACTER.unequal.level or 1
    end
    return firing, levels
  elseif headers == "equal" then
    for i = 1, cylinders do firing[i], levels[i] = (i - 0.9) / cylinders, 1 end
    return firing, levels
  elseif kind ~= "v" and cylinders == 6 then
    local level = kind == "flat" and FLAT_SIX_LEVEL or INLINE_SIX_LEVEL
    for i = 1, 6 do
      firing[i] = (i - 0.9) / 6
      levels[i] = i % 2 == 1 and 1 or level
    end
    return firing, levels
  elseif kind == "v" and cylinders == 8 and crank == "flat" then
    for i = 1, 8 do
      firing[i] = (i - 0.9) / 8
      levels[i] = i % 2 == 1 and 1 or FLAT_PLANE_LEVEL
    end
    return firing, levels
  elseif kind == "flat" and cylinders == 4 then
    -- Firing 1-3-2-4: a bank fires twice running, then the other, the late one.
    for i = 1, 4 do
      local late = i > 2
      firing[i] = (i - 0.9) / 4 + (late and BOXER_LAG or 0)
      levels[i] = late and BOXER_LEVEL or 1
    end
    return firing, levels
  end
end

-- A note other than plain, on a voice: muffled is a quiet, dark engine, the top
-- taken off before the saturation, so it's softer and not just quieter; howl a
-- strident one, its short pipes ringing and its harmonics singing over the edge.
local function applyNote(voice, note)
  local p = voice.pipes
  if note == "muffled" then
    voice.pipes = { p[1], p[2], p[3] * 0.55, p[4] * 0.35 }
    voice.rasp, voice.presence, voice.level, voice.fresh = voice.rasp * 0.5, voice.presence * 0.6, voice.level * 0.82, 0.8
  elseif note == "howl" then
    local howl = CHARACTER.howl
    voice.pipes = { p[1], p[2], p[3] * howl.pipes[1], p[4] * howl.pipes[2] }
    voice.rasp, voice.fresh, voice.rings = voice.rasp * howl.rasp, howl.fresh, howl.rings
    voice.pipeScale = voice.pipeScale * howl.shorter
  end
end

-- Where a cam engine's loops are rendered, as shares of its redline: the middle
-- two either side of the switch, so the note changes where the pull does, and
-- the handover between them narrow, so it changes at once.
local CAM_RPMS, CAM_BLEND = { 0.2, 0.55, 0.88 }, 1.025
local CAM_LEVEL = 1.12  -- the wild cam is louder too

function audio.engineVoice(build)
  local kind, cylinders, crank = build.kind, build.cylinders, build.crank
  local rotary, race = kind == "rotary", build.race
  local voice = audio.voice(cylinders, race, rotary, build.take)
  local firing, levels = audio.firingOf(kind, cylinders, crank, build.headers)
  if firing then voice.firing, voice.levels = firing, levels end
  if not race then
    local litres = build.litres * (rotary and 2 or 1)
    voice.pipeScale = (PIPE_LITRES / litres) ^ PIPE_POWER * (voice.pipeShift or 1)
  end
  if kind == "flat" and cylinders == 4 and build.headers == "unequal" then
    voice.collectorHz = 174
  elseif kind == "v" and cylinders == 8 and crank == "cross" then
    voice.collectorHz = 138
  end
  voice.blips = true
  local cam = build.cam == "switch"
  local rpms = {}
  for i, share in ipairs(cam and CAM_RPMS or VOICE_RPMS) do rpms[i] = nearest(build.redline * share, 50) end
  voice.rpms, voice.idleAt = rpms, math.max(600, nearest(build.idle, 50))
  local key = string.format("%s%d%s%s_%d_%d", kind, cylinders, firing and crank or "",
    race and "race" or "", rpms[3], nearest(voice.pipeScale * 100, 1))
  -- The character a build adds. Left out, the key is what it always was.
  local note, lope = build.note or "plain", build.lope or 0
  if note ~= "plain" then applyNote(voice, note) end
  if lope > 0 then voice.lope = lope end
  if cam then
    local high = {}
    for k, v in pairs(voice) do high[k] = v end
    applyNote(high, "howl")
    high.level = high.level * CAM_LEVEL
    voice.high, voice.switchAt, voice.blendWidth = high, build.redline * engine.CAM_SWITCH, CAM_BLEND
  end
  -- Paired pulses are a rhythm, and a ragged tick-over would hide it.
  if build.headers == "unequal" then voice.steady = true end
  if build.headers then key = key .. "_" .. build.headers end
  if note ~= "plain" then key = key .. "_" .. note end
  if lope > 0 then key = key .. string.format("_lope%d", nearest(lope * 100, 1)) end
  if cam then key = key .. "_cam" end
  if rotary then key = key .. "_" .. voice.take end
  voice.key = key
  return voice
end

-- The engine an electric car with speakers plays, and drives as (see
-- src/sim/engine.lua): a two-litre four, to the car's own redline.
local SPEAKER_BUILD = { kind = "inline", cylinders = 4, litres = 2 }
-- How much of the motor's own whine still comes through under it.
local SPEAKER_WHINE = 0.4

-- What a car's spec says of how its engine is built, for engineVoice.
function audio.buildOf(spec)
  if spec.speaker then
    local b = SPEAKER_BUILD
    return { kind = b.kind, cylinders = b.cylinders, crank = "cross", race = false, litres = b.litres,
      redline = spec.redline, idle = spec.idleRpm }
  end
  local cylinders = spec.cylinders
  return {
    kind = spec.engineType or (spec.rotary and "rotary" or cylinders == 8 and "v" or "inline"),
    cylinders = cylinders, crank = spec.crank or "cross", race = spec.raceExhaust or false,
    litres = spec.displacement or 5, redline = spec.redline or 7000, idle = spec.idleRpm or 900,
    headers = spec.headers, note = spec.note, lope = spec.lope, cam = spec.cam,
    take = spec.rotary and audio.rotaryTake or nil,
  }
end

local voiceBySpec = setmetatable({}, { __mode = "k" })

-- Every voice the game plays, once each.
function audio.eachVoice(fn)
  local seen = {}
  local function each(voice)
    if voice and not seen[voice.key] then
      seen[voice.key] = true
      fn(voice)
    end
  end
  for _, spec in ipairs(garage) do
    each(audio.voiceOf(spec))
    -- Until a brap take is picked, every take is there to switch between.
    if spec.rotary then
      for _, take in ipairs(audio.ROTARY_TAKES) do
        local build = audio.buildOf(spec)
        build.take = take
        each(audio.engineVoice(build))
      end
    end
  end
end

-- Switches the rotary's brap take, on the listen bench.
function audio.setRotaryTake(take)
  audio.rotaryTake = take
  for spec in pairs(voiceBySpec) do
    if spec.rotary then voiceBySpec[spec] = nil end
  end
end

-- The name of a loud turbo's own spool sample, or nil for a stock one.
function audio.loudTurbo(spec)
  if TURBOS[spec.turbos] and (spec.whistle or 0.5) > 0.5 then
    return "turbo" .. spec.turbos .. "loud"
  end
end

-- The voice a car's engine uses, or nil for an electric car without speakers:
-- no cylinders.
function audio.voiceOf(spec)
  if spec.cylinders == 0 and not spec.speaker then return nil end
  local known = voiceBySpec[spec]
  if known then return known end
  local voice = audio.engineVoice(audio.buildOf(spec))
  voices[voice.key] = voices[voice.key] or voice
  voiceBySpec[spec] = voices[voice.key]
  return voices[voice.key]
end

-- A bigger turbo spins slower and whistles lower.
function audio.turboSizePitch(spec)
  return 1.1 - 0.2 * (spec.turboSize or 0.5)
end

-- How loud each part of a car's engine should be.
-- spool2 is a sequential car's second turbo, which the pair's loop follows.
function audio.engineMix(spec, revs, load, spool, boost, spool2)
  boost = boost or 0
  local motor = spec.cylinders == 0
  local electric = motor and not spec.speaker
  local turbo = TURBOS[spec.turbos]
  local primary = 0
  if spec.sequential then
    spool2 = spool2 or 0
    -- The small turbo is heard alone until the second takes over, and under boost.
    primary = spool ^ 2 * 0.3 * TURBOS[1].level * math.sqrt(1 - spool2 * spool2) * (1 - boost)
    spool = spool2
  end
  local forced = turbo and spool ^ 1.65 * 0.3 * turbo.level or 0
  local push = (turbo or spec.supercharged) and 1 + ENGINE_BOOST_LIFT * boost or 1
  local loud = audio.whistleGain(spec)
  return {
    turboPrimary = primary * loud,
    exhaust = electric and 0 or (0.34 + revs * 0.34) * push,
    idle = electric and 0 or IDLE_LEVEL,
    limiter = electric and 0 or (0.39 + revs * 0.39) * push,
    turbo = turbo and math.min(1, (forced + (turbo.boost - forced) * boost) * loud) or 0,
    turboBoost = turbo and math.min(1, turbo.hiss * boost * loud) or 0,
    -- A supercharger is geared to the crank, so it whines the instant the revs rise.
    blower = spec.supercharged and (0.08 + revs * 0.43) * load + BOOST_BLOWER * boost or 0,
    -- An electric car has no pistons to hear: the motor stands in for them,
    -- and still whines a little under its speakers' engine.
    motor = motor and math.min(1, revs * 3) * (0.1 + load * 0.2) * (electric and 1 or SPEAKER_WHINE)
      + BOOST_MOTOR * boost or 0,
  }
end

-- How much of each rendered speed to play at this rpm, handing over between the
-- two nearest so the exhaust note moves with the revs instead of being pitched up.
-- Their shares add by power, because the loops don't line up: a straight fade dips
-- by 3 dB at every handover.
function audio.engineBlend(rpm, rpms, width)
  width = width or BLEND_WIDTH
  local blend = {}
  for i = 1, #rpms do blend[i] = 0 end
  local last = #rpms
  for i = 1, last - 1 do
    local middle = math.sqrt(rpms[i] * rpms[i + 1])
    local from, to = middle / width, middle * width
    if rpm < to or i == last - 1 then
      -- Centre on the geometric mean and ease into both ends of the fade.
      local place = math.max(0, math.min(1, math.log(math.max(rpm, from) / from) / math.log(to / from)))
      place = place * place * (3 - 2 * place)
      blend[i], blend[i + 1] = math.cos(place * math.pi / 2), math.sin(place * math.pi / 2)
      return blend
    end
  end
  return blend
end

-- How much of the engine is simply ticking over, 0..1, gone by twice idle.
function audio.idleShare(rpm, idleRpm)
  return 1 - math.max(0, math.min(1, (rpm - idleRpm * 1.15) / (idleRpm * 0.85)))
end

-- A narrower sweep than the speed alone would give: the full range is a swoop.
function audio.motorPitch(revs)
  return 0.5 + revs * 1.2
end

local function enginePitch(rpm, at)
  return math.min(3.2, math.max(0.35, rpm / at))
end

-- A driver's own set of loops and the state behind them. The first is this
-- module itself, so one driver alone sounds exactly as ever. A second, for two at
-- a screen, is a clone of every loop: clones share their samples, so it costs
-- sources and no memory to speak of.
local channels = { audio }

function audio.shift(spec, rpm)
  local revs = math.min(1, rpm / spec.redline)
  local pitch = 0.92 + 0.18 * revs + (spec.raceExhaust and 0.08 or 0)
  audio.play("shift", audio.SHIFT_LEVEL * (0.68 + 0.32 * revs), pitch * audio.variedPitch(0.035))
end

-- A downshift off the gas: the rev blip,
-- pitched to the revs the gear lands at, with the engine's loops ducked under it.
audio.BLIP_LEVEL = 0.6
function audio.blip(spec, rpm, who)
  if not audio.ready or not audio.blips or spec.cylinders == 0 then return end
  local voice = audio.voiceOf(spec)
  local source = voice and audio.blips[voice.key]
  local ch = channels[who or 1]
  if not source or not ch then return end
  source:stop()
  local strength = spec.rotary and 1 or 0.42 + 0.3 * math.min(1, rpm / spec.redline)
  source:setVolume(audio.BLIP_LEVEL * strength * (ch.gain or 1))
  source:setPitch(math.max(0.6, math.min(1.5, rpm / (voice.rpms[2] * audio.BLIP.lands))))
  source:play()
  ch.duck = math.max(ch.duck, 0.8 * strength)
end
audio.gain = 1

local function fadeCh(ch, source, target, dt, rate)
  fadeTo(source, target * ch.gain, dt, rate)
end

-- The loops a driver's channel has one of each of. The rival's are the first's alone.
local LOOP_KEYS = { "scrub", "squeal", "burnout", "grind", "road", "loose", "kerb", "wind", "boostGas", "blower", "motor", "horn", "flame" }
-- Two at a screen each hear their own car a little to their own side, and a
-- little quieter, so two engines together aren't louder than one alone was.
local SPLIT_PAN = 0.5    -- sideways share of a unit distance: about 30 degrees
local SPLIT_GAIN = 0.8

-- Every source in a channel. The first's rival loops aren't in it.
local function eachChannelLoop(ch, fn)
  for _, key in ipairs(LOOP_KEYS) do fn(ch[key]) end
  for _, source in pairs(ch.turbos) do fn(source) end
  for _, source in pairs(ch.turboBoosts) do fn(source) end
  for _, engine in pairs(ch.engines) do
    for _, source in ipairs(engine.speeds) do fn(source) end
    fn(engine.overrun)
    fn(engine.idle)
    fn(engine.limiter)
  end
end

local function cloneChannel()
  local ch = { gain = 1, spool = 0, duck = 0, boost = 0, boosting = false, engines = {}, turbos = {}, turboBoosts = {} }
  local function copy(source)
    local c = source:clone()
    c:stop()
    c:setVolume(0)
    return c
  end
  for _, key in ipairs(LOOP_KEYS) do ch[key] = copy(audio[key]) end
  for k, source in pairs(audio.turbos) do ch.turbos[k] = copy(source) end
  for k, source in pairs(audio.turboBoosts) do ch.turboBoosts[k] = copy(source) end
  for key, engine in pairs(audio.engines) do
    local e = { voice = engine.voice, speeds = {} }
    for i, source in ipairs(engine.speeds) do e.speeds[i] = copy(source) end
    e.overrun, e.idle, e.limiter = copy(engine.overrun), copy(engine.idle), copy(engine.limiter)
    ch.engines[key] = e
  end
  return ch
end

-- A seat's channel, or the first's for anything else.
function audio.channel(who)
  return channels[who or 1] or audio
end

-- A board going past, louder and higher the faster, heard from
-- its side: pan -1 to 1.
function audio.whoosh(volume, pitch, pan)
  if not audio.ready or not audio.shots.whoosh then return end
  local s = audio.pick(audio.shots.whoosh)
  s:stop()
  s:setVolume(volume)
  s:setPitch(pitch)
  place(s, math.max(-0.8, math.min(0.8, pan)))
  s:play()
end

-- Two drivers at a screen, or one. Two make the second channel the first time,
-- and both go to their own side; one puts everything back where it was.
function audio.split(on)
  if not audio.ready then return end
  if on and not channels[2] then channels[2] = cloneChannel() end
  local count = on and 2 or 1
  for i = 1, #channels do
    local ch = channels[i]
    ch.gain = on and SPLIT_GAIN or 1
    local x = on and (i == 1 and -SPLIT_PAN or SPLIT_PAN) or 0
    eachChannelLoop(ch, function(source)
      place(source, x)
      if i > count then
        source:stop()
        source:setVolume(0)
      end
    end)
  end
  audio.seats = count
end

local function updateExhaust(ch, dt, engine, mix, model, load, spec, dead)
  local rpm, limiting = model.rpm, model.limiting
  local voice = engine.voice
  if dead then
    -- Wrecked: the engine drops to tick-over, with none of the burble of a lift.
    for _, source in ipairs(engine.speeds) do fadeCh(ch, source, 0, dt, 12) end
    fadeCh(ch, engine.overrun, 0, dt, 12)
    fadeCh(ch, engine.limiter, 0, dt, 30)
    engine.idle:setPitch(1)
    fadeCh(ch, engine.idle, mix.idle, dt, 8)
    return
  end
  local rpms = voice.rpms
  local power = (load - audio.engineLoad(0, true)) / (audio.engineLoad(1, false) - audio.engineLoad(0, true))
  local blend = audio.engineBlend(rpm, rpms, voice.blendWidth)
  local resting = audio.idleShare(rpm, spec.idleRpm) * (1 - power)
  local pulling = 1 - resting
  for i, source in ipairs(engine.speeds) do
    source:setPitch(enginePitch(rpm, rpms[i]))
    fadeCh(ch, source, limiting and 0 or mix.exhaust * blend[i] * (0.3 + power * 0.7) * pulling, dt, limiting and 30 or 8)
  end
  engine.idle:setPitch(enginePitch(rpm, voice.idleAt))
  fadeCh(ch, engine.idle, mix.idle * resting, dt, 8)
  engine.overrun:setPitch(enginePitch(rpm, rpms[2]))
  fadeCh(ch, engine.overrun, mix.exhaust * (1 - power) * 1.1 * pulling, dt, 8)
  engine.limiter:setPitch(math.max(0.35, rpm / rpms[#rpms]))
  fadeCh(ch, engine.limiter, limiting and mix.limiter or 0, dt, 30)
end

-- A louder turbo dumps louder too, by half as much.
local function ventGain(spec)
  return math.sqrt(audio.whistleGain(spec))
end

-- Pressure builds with a lag and has to go somewhere when the throttle shuts. A
-- race engine's wastegate just opens, with none of a road car's blow-off.
local function updateTurbo(ch, dt, model, spec, revs, dead)
  local turbo = TURBOS[spec.turbos]
  if not turbo or dead then
    -- A wreck lets the pressure go without a sound: no blow-off, no whistle.
    ch.spool, ch.spool2, ch.dumped = 0, 0, turbo and true or nil
    return
  end
  local onPower = model.throttle > 0.4 and model.shiftTimer == 0
  -- The pressure the engine pulls with. A lift or a shift dumps what's built,
  -- heard once, and the whistle stays down until the gas is back.
  local built = ch.spool
  -- Anti-lag keeps the turbo lit: nothing to dump, it bangs instead (car_view).
  local vented = not onPower and not ch.dumped and built >= BLOWOFF_SPOOL and not spec.antilag
  if onPower then ch.dumped = false elseif vented then ch.dumped = true end
  ch.spool = ch.dumped and 0 or engine.pressure(model)
  ch.handover = math.max(0, (ch.handover or 0) - HANDOVER_FADE * dt)
  if spec.sequential then
    local before = ch.spool2 or 0
    ch.spool2 = audio.spoolStep(before, onPower and revs >= SEQUENTIAL_FROM, (revs - SEQUENTIAL_FROM) * 3, dt, turbo.spoolUp)
    if before < 0.05 and ch.spool2 >= 0.05 and ch.spool > 0.5 then ch.handover = 1 end
  end
  if vented then
    local name = audio.blowoffName(spec)
    if name then
      audio.play(name, audio.blowoffVolume(built) * turbo.ventLevel * ventGain(spec), audio.variedPitch() * turbo.ventPitch)
    end
    ch.spool2 = 0
  end
end

local function updateEngineLayers(ch, dt, model, spec, revs, load, dead)
  updateTurbo(ch, dt, model, spec, revs, dead)
  local boosting = model.boostState == "active"
  ch.boost = audio.boostStep(ch.boost, boosting, model.boostTank / spec.boostTime, dt)
  -- The bottle shutting off dumps the pressure, like lifting off does.
  local turbo = TURBOS[spec.turbos]
  local vent = audio.blowoffName(spec)
  if turbo and vent and ch.boosting and not boosting and not spec.antilag and not dead and ch.spool >= BLOWOFF_SPOOL then
    audio.play(vent, audio.blowoffVolume(1) * turbo.ventLevel * ventGain(spec), audio.variedPitch() * turbo.ventPitch)
  end
  ch.boosting = boosting
  local mix = audio.engineMix(spec, revs, load, ch.spool, ch.boost, ch.spool2)
  ch.duck = math.max(0, ch.duck - DUCK_RECOVERY * dt)
  mix.exhaust = mix.exhaust * (1 - ch.duck)
  -- The engine shares the squeal's band and would bury it, so it all gives way.
  local room = audio.squealRoom((ch.squeal:getVolume() + ch.burnout:getVolume()) / ch.gain)
  for _, part in ipairs({ "exhaust", "turbo", "turboPrimary", "turboBoost", "blower", "motor" }) do
    if mix[part] then mix[part] = mix[part] * room end
  end
  local voice = audio.voiceOf(spec)
  if voice then updateExhaust(ch, dt, ch.engines[voice.key], mix, model, load, spec, dead) end
  local loud = audio.loudTurbo(spec)
  local whistle = loud and ch.turbos[loud] or ch.turbos[spec.turbos]
  for key, source in pairs(ch.turbos) do
    if source ~= whistle and not (spec.sequential and key == 1) then fadeCh(ch, source, 0, dt, 10) end
  end
  local lift = audio.boostPitch(spec, ch.boost)
  if whistle then
    -- Boost is full pressure, whatever the turbo has built by itself.
    local pressure = spec.sequential and (ch.spool2 or 0) or ch.spool
    whistle:setPitch(audio.turboPitch(math.max(pressure, ch.boost)) * lift * audio.turboSizePitch(spec))
    fadeCh(ch, whistle, mix.turbo, dt, 10)
  end
  local small = spec.sequential and ch.turbos[1]
  if small then
    small:setPitch(audio.sequentialPitch(ch.spool, ch.handover) * lift * audio.turboSizePitch(spec))
    fadeCh(ch, small, mix.turboPrimary, dt, 10)
  end
  local tank = model.boostTank / spec.boostTime
  for turbos, source in pairs(ch.turboBoosts) do
    source:setPitch(audio.boostGasPitch(tank))
    fadeCh(ch, source, turbos == spec.turbos and mix.turboBoost or 0, dt, 10)
  end
  ch.blower:setPitch(audio.blowerPitch(revs) * lift)
  fadeCh(ch, ch.blower, mix.blower, dt, 6)
  ch.motor:setPitch(audio.motorPitch(revs) * lift)
  fadeCh(ch, ch.motor, mix.motor, dt, 6)
end

-- Distances passed to audio.update are in twelfths of a metre. Filter
-- network jitter and discard the previous range when the nearest car changes.
local passing = { {}, {} }

local function rivalPan(car, rival)
  if not rival or not rival.curX or not car.curA then return 0 end
  local dx, dy = rival.curX - car.curX, rival.curY - car.curY
  local right = dy * math.cos(car.curA) - dx * math.sin(car.curA)
  return 0.78 * right / math.sqrt(dx * dx + dy * dy + 144)
end

-- One frame of exhaust events, even for cars outside the two engine slots.
function audio.rivalEffects(car, rival, distance)
  local fx = rival.fx
  if not fx or not (fx.bang or fx.justPopped) or distance >= 360 then return end
  local kind = (fx.bang or fx.bigPop) and "bang" or "pop"
  local pitch = fx.bang and 0.85 or audio.variedPitch(0.06)
  local volume, pan = 0.78 * (1 - distance / 360), rivalPan(car, rival)
  if fx.shotKind and fx.justPopped and fx.shotPop == fx.pops then
    audio.blast(rival.spec, fx.shotKind, volume, pitch, pan)
  else
    audio.backfire(rival.spec, kind, volume, pitch, pan)
  end
end

function audio.rivalMotion(state, dt, car, rival, distance)
  local closing = 0
  if rival and state.car == rival and dt > 0 then
    closing = math.max(-42, math.min(42, (state.distance - distance) / (12 * dt)))
  else
    state.speed = 0
  end
  state.car, state.distance = rival, distance
  state.speed = state.speed + (closing - state.speed) * (1 - math.exp(-dt * 12))
  return rivalPan(car, rival), 343 / (343 - state.speed)
end

function audio.rivalLevel(distance, load, revs)
  return math.max(0, 1 - distance / 500) * (0.36 + 0.22 * math.min(1, revs)) * load
end

local function updateRival(slot, dt, car, rival, distance, nearest)
  local pan, doppler = audio.rivalMotion(passing[slot], dt, car, rival, distance)
  local voice = rival and audio.voiceOf(rival.spec)
  local motor = audio.rivalMotors[slot]
  local level = 0
  if rival then
    local model = rival.model
    local revs = math.min(1.1, model.rpm / rival.spec.redline)
    level = audio.rivalLevel(distance, audio.engineLoad(model.throttle, model.shiftTimer > 0), revs)
    if not voice then
      place(motor, pan)
      motor:setPitch(doppler * audio.motorPitch(revs))
    end
  end
  fadeTo(motor, not voice and level or 0, dt, 5)
  for key, engine in pairs(audio.engines) do
    local source = engine.rivals[slot]
    local active = voice and voice.key == key
    if active then
      place(source, pan)
      source:setPitch(doppler * enginePitch(rival.model.rpm, voice.rpms[2]))
    end
    fadeTo(source, active and level or 0, dt, 5)
  end
  local squeal, burnout = audio.rivalSqueals[slot], audio.rivalBurnouts[slot]
  if rival then
    place(squeal, pan)
    place(burnout, pan)
    burnout:setPitch(doppler * audio.burnoutPitch(burnout:getVolume() / audio.RIVAL_SQUEAL))
    squeal:setPitch(doppler * audio.squealPitch(audio.tyreSlide(rival.model), rival:getSpeed()))
  end
  local tyres = rival and audio.rivalSqueal(rival.model, distance) or 0
  local lit = rival and audio.burnoutShare(rival.model) or 0
  fadeTo(squeal, tyres * (1 - lit), dt, 4)
  fadeTo(burnout, tyres * lit, dt, 4)
  if not nearest then return end
  local near = rival and math.max(0, 1 - distance / 500) or 0
  local rivalHorn = false
  if rival then
    place(audio.rivalHorn, pan)
    audio.rivalHorn:setPitch(doppler * audio.hornPitch(rival.spec) * (rival.hornRatio or 1))
    rivalHorn = rival.hornSounding
    if rivalHorn == nil then rivalHorn = rival.horn end
  end
  fadeTo(audio.rivalHorn, rivalHorn and near * HORN_LEVEL or 0, dt, HORN_FADE)
end

-- Keep a passing car on its source when the two swap distance order.
local function updateRivals(dt, car, rival, distance, second, nextDistance)
  local first = (rival and passing[2].car == rival or second and passing[1].car == second) and 2 or 1
  updateRival(first, dt, car, rival, distance, true)
  updateRival(3 - first, dt, car, second, nextDistance or 0, false)
end

function audio.update(dt, car, rival, rivalDistance, who, second, nextDistance)
  if not audio.ready or not car then return end
  local ch = channels[who or 1]
  if not ch then return end
  local model = car.model
  local spec = car.spec
  local revs = math.max(0, math.min(1.1, model.rpm / spec.redline))
  local load = audio.engineLoad(model.throttle, model.shiftTimer > 0)
  -- Wrecked, here or on a rival's own screen: the engine is dead until it's back.
  local dead = car.wreck ~= nil or car.remoteWreck == true
  updateEngineLayers(ch, dt, model, spec, revs, load, dead)

  local speed = car:getSpeed()
  local slide, offRoad, kerb, scrub = audio.tyreSlide(model), 0, 0, 0
  for _, w in ipairs(model.wheels) do
    if w.surface == "asphalt" then
      scrub = math.max(scrub, speedCues.brakeScrub(speed, model.brake, w.spin))
    end
    if w.surface == "grass" or w.surface == "gravel" then offRoad = offRoad + 0.25 end
    if w.surface == "kerb" or w.surface == "gutter" then kerb = kerb + 0.25 end
  end

  local braking = audio.brakingQuietly(model)
  ch.scrub:setPitch(0.9 + math.min(0.2, speed / 200))
  fadeCh(ch, ch.scrub, math.max(scrub * 0.2, audio.scrubLevel(slide, braking)), dt, 4)
  ch.squeal:setPitch(audio.squealPitch(slide, speed))
  local tyres, lit = audio.squealLevel(slide, braking), audio.burnoutShare(model)
  fadeCh(ch, ch.squeal, tyres * (1 - lit), dt, 4)
  ch.chirpState = ch.chirpState or {}
  if audio.chirpStep(ch.chirpState, slide, dt) and tyres > 0 and lit == 0 then
    audio.play("chirp", audio.CHIRP_LEVEL * (0.6 + 0.4 * math.min(1, speed / 30)) * ch.gain, 0.95 * audio.variedPitch(0.06))
    ch.duck = math.max(ch.duck, audio.CHIRP_DUCK)
  end
  ch.burnout:setPitch(audio.burnoutPitch(ch.burnout:getVolume() / ch.gain))
  fadeCh(ch, ch.burnout, tyres * lit, dt, 4)
  ch.grind:setPitch(0.75 + math.min(0.55, speed / 90))
  local grinding = audio.grindLevel(car.scraping or 0, speed)
  fadeCh(ch, ch.grind, grinding, dt, grinding * ch.gain > ch.grind:getVolume() and GRIND_IN or GRIND_OUT)
  ch.road:setPitch(0.7 + math.min(0.7, speed / 100))
  fadeCh(ch, ch.road, speedCues.road(speed), dt, 3)
  ch.loose:setPitch(0.75 + math.min(0.35, speed / 70))
  local looseLevel = audio.looseLevel(offRoad, speed)
  fadeCh(ch, ch.loose, looseLevel, dt, looseLevel * ch.gain > ch.loose:getVolume() and LOOSE_IN or LOOSE_OUT)
  ch.kerb:setPitch(0.48 + math.min(1.4, speed / 40))
  fadeCh(ch, ch.kerb, 0.34 * math.sqrt(kerb) * math.min(1, speed / 23), dt, 4)
  ch.wind:setPitch(0.85 + math.min(0.35, speed / 200) + model.slipstream * 0.1)
  -- Leave room for induction and the gas jet when boost comes in.
  local air = speedCues.wind(speed) + model.slipstream * 0.25
  fadeCh(ch, ch.wind, air * (1 - 0.18 * ch.boost), dt, 2)
  local boosting = model.boostState == "active"
  local tank = model.boostTank / spec.boostTime
  ch.boostGas:setPitch(audio.boostGasPitch(tank))
  local gas = boosting and audio.boostKind(spec) == "gas" and audio.boostGasLevel(tank) or 0
  fadeCh(ch, ch.boostGas, gas, dt, gas > 0 and BOOST_GAS_IN or BOOST_GAS_OUT)
  ch.horn:setPitch(audio.hornPitch(spec) * (car.hornRatio or 1))
  local hornOn = car.hornSounding
  if hornOn == nil then hornOn = car.horn end
  fadeCh(ch, ch.horn, hornOn and HORN_LEVEL or 0, dt, HORN_FADE)
  -- The flame cheat, or the burst into top gear (src/render/car_view.lua).
  local fire = car.fx and not dead and math.max(car.fx.flameTime or 0, (car.fx.roar or 0) * FLAME_FADE) or 0
  local flame = FLAME_LEVEL * math.min(1, fire / FLAME_FADE)
  ch.flame:setPitch(0.9 + 0.2 * math.min(1, fire / FLAME_FADE))
  fadeCh(ch, ch.flame, flame, dt, flame * ch.gain > ch.flame:getVolume() and FLAME_IN or FLAME_OUT)

  -- Pops and bangs out of the pipes, as src/render/car_view.lua lights them.
  local pops = car.fx and car.fx.pops
  if pops and pops ~= ch.pops then
    -- Fewer than before is another car, not a pop.
    if ch.pops and pops > ch.pops and not dead and car.fx.shotPop == pops then
      audio.blast(car.spec, car.fx.shotKind, ch.gain, audio.variedPitch(0.06))
    elseif ch.pops and pops > ch.pops and not dead then
      audio.backfire(car.spec, car.fx.bigPop and "bang" or "pop", ch.gain, audio.variedPitch(0.06))
    end
    ch.pops = pops
  end

  if ch == audio then updateRivals(dt, car, rival, rivalDistance, second, nextDistance) end
end

local function eachLoop(fn)
  for _, motor in ipairs(audio.rivalMotors) do fn(motor) end
  for _, squeal in ipairs(audio.rivalSqueals) do fn(squeal) end
  for _, burnout in ipairs(audio.rivalBurnouts) do fn(burnout) end
  fn(audio.rivalHorn)
  for _, engine in pairs(audio.engines) do
    for _, source in ipairs(engine.rivals) do fn(source) end
  end
  for _, ch in ipairs(channels) do eachChannelLoop(ch, fn) end
end

function audio.silence()
  passing[1].car, passing[2].car = nil, nil
  if not audio.ready then return end
  eachLoop(function(source)
    source:stop()
    source:setVolume(0)
  end)
  for _, ch in ipairs(channels) do
    ch.spool, ch.duck, ch.boost, ch.boosting = 0, 0, 0, false
    ch.spool2, ch.handover = 0, 0
  end
end

-- The race noise dies away behind the results rather than cutting out.
function audio.fadeOut(dt)
  if not audio.ready then return end
  eachLoop(function(source)
    if source:isPlaying() then
      fadeTo(source, 0, dt, FADE_OUT)
      if source:getVolume() <= 0.001 then source:stop() end
    end
  end)
end

return audio
