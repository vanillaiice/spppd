-- Takes of the turbo and the supercharger for the listen bench, until one of each
-- is picked. Only the bench loads this: it swaps the samples, their pitch and their
-- level inside src/audio.lua's module, so what plays is still the real audio.update.
--
-- Why: the supercharger was "too strident" (a bright pulse up to 1650 Hz, with
-- strong harmonics at 3.3 and 5 kHz) and turbos "a ghost or hollow can or wind"
-- (air dulled under 1 kHz is the can and the wind, a sine at 520 Hz with a
-- wandering pitch is the ghost). So here no note wanders and no air sits low.
local garage = require("src.entities.garage")

local takes = {}

local RATE = 44100
local SECONDS, FADE = 1.7, 0.2
local N, FADE_N = math.floor(SECONDS * RATE), math.floor(FADE * RATE)
local TAU = math.pi * 2

local function biquad(kind, hz, q)
  local w = TAU * hz / RATE
  local alpha, c = math.sin(w) / (2 * q), math.cos(w)
  local b0, b1, b2
  if kind == "low" then b0, b1, b2 = (1 - c) / 2, 1 - c, (1 - c) / 2
  elseif kind == "high" then b0, b1, b2 = (1 + c) / 2, -(1 + c), (1 + c) / 2
  else b0, b1, b2 = alpha, 0, -alpha end
  local norm = 1 + alpha
  local a1, a2 = -2 * c / norm, (1 - alpha) / norm
  b0, b1, b2 = b0 / norm, b1 / norm, b2 / norm
  local x1, x2, y1, y2 = 0, 0, 0, 0
  return function(x)
    local y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
    x2, x1, y2, y1 = x1, x, y1, y
    return y
  end
end

-- Noise through filters, as a table that joins up with itself, at an RMS of 1.
local function noise(seed, ...)
  local rng, filters, raw = love.math.newRandomGenerator(seed), { ... }, {}
  for i = -4000, N + FADE_N - 1 do
    local v = rng:random() * 2 - 1
    for _, f in ipairs(filters) do v = f(v) end
    if i >= 0 then raw[i] = v end
  end
  local sum = 0
  for i = 0, FADE_N - 1 do
    local t = i / FADE_N
    raw[i] = raw[i] * math.sqrt(t) + raw[N + i] * math.sqrt(1 - t)
  end
  for i = 0, N - 1 do sum = sum + raw[i] ^ 2 end
  local gain = 1 / math.sqrt(sum / N)
  for i = 0, N - 1 do raw[i] = raw[i] * gain end
  return raw
end

local function whole(hz) return math.floor(hz * SECONDS + 0.5) end

-- fn(turn, i) into a sample at this RMS. turn is 0..2pi over the loop, so anything
-- a whole number of times faster joins up.
local function render(rms, fn)
  local out, sum, peak = {}, 0, 0
  for i = 0, N - 1 do
    local v = fn(TAU * i / N, i)
    out[i] = v
    sum, peak = sum + v * v, math.max(peak, math.abs(v))
  end
  local gain = math.min(rms / math.sqrt(sum / N), 0.92 / peak)
  local data = love.sound.newSoundData(N, RATE, 16, 1)
  for i = 0, N - 1 do data:setSample(i, out[i] * gain) end
  return data
end

-- Supercharger ---------------------------------------------------------------

-- data() is written at 1000 Hz, as the game's is, so pitch(revs) x 1000 is the note.
takes.blowers = {
  -- The same clean piiin, rounded: nearly a sine, and it stops climbing sooner.
  a = {
    label = "round piiin",
    level = 0.79,
    pitch = function(revs) return 0.35 + revs * 1.0 end,
    data = function()
      local n = whole(1000)
      return render(0.3, function(t)
        local p = t * n + 0.08 * math.sin(t * 85)
        return math.sin(p) + 0.26 * math.sin(p * 2) + 0.07 * math.sin(p * 3)
      end)
    end,
  },
  -- A twin screw: the lobes' note an octave down with the whine on top of it, both
  -- whirring once a turn of the rotor.
  b = {
    label = "twin screw whirr",
    level = 0.82,
    pitch = function(revs) return 0.35 + revs * 1.05 end,
    data = function()
      local rotor = whole(125)
      return render(0.3, function(t)
        local p = t * rotor
        local whirr = 1 + 0.3 * math.sin(p) + 0.14 * math.sin(p * 2 + 1)
        return whirr * (0.6 * math.sin(p * 4) + math.sin(p * 8 + 0.4) + 0.3 * math.sin(p * 12 + 1.1)
          + 0.16 * math.sin(p * 16 + 2))
      end)
    end,
  },
  -- Lower, with the intake gulping under it: two rotors a hair apart, and air let
  -- through by each lobe.
  c = {
    label = "low whine and intake",
    level = 1.03,
    pitch = function(revs) return 0.3 + revs * 0.85 end,
    data = function()
      local n, lobe = whole(1000), whole(250)
      local air = noise(311, biquad("low", 1300, 0.7), biquad("high", 350, 0.7))
      return render(0.28, function(t, i)
        local gulp = (0.5 + 0.5 * math.sin(t * lobe)) ^ 2
        return math.sin(t * n) + 0.55 * math.sin(t * (n + 7) + 1) + 0.2 * math.sin(t * n * 2)
          + 0.3 * math.sin(t * n / 2 + 0.5) + air[i] * gulp * 0.6
      end)
    end,
  },
}

-- Turbo ----------------------------------------------------------------------

local SIZE = { [1] = 1.1, [2] = 1, [4] = 0.85 }

-- Air up where it reads as pressure, held dead steady.
local function rush(seed, hz, width)
  return noise(seed, biquad("band", hz, width), biquad("high", hz * 0.5, 0.7), biquad("low", hz * 1.35, 0.7),
    biquad("low", hz * 1.6, 0.7))
end

-- data(turbos, loud, boost): loud is a car whose turbo is meant to be heard, boost
-- the layer that comes in with the boost button.
takes.turbos = {
  -- Only air, forced through something small. No note at all.
  a = {
    label = "pressure hiss",
    level = 0.62, boostLevel = 0.8,
    pitch = function(spool) return 0.7 + spool * 0.38 end,
    data = function(turbos, loud, boost)
      local hz = SIZE[turbos] * (boost and 1950 or loud and 1750 or 1600)
      local air = rush(401 + turbos, hz, loud and 1.5 or 1)
      return render(0.2, function(_, i) return air[i] end)
    end,
  },
  -- The spool: a thin high note that rises with the pressure, under the air. It
  -- fizzes instead of singing, because its phase shakes too fast to hear as pitch.
  b = {
    label = "high spool whistle",
    level = 0.6, boostLevel = 0.8,
    pitch = function(spool) return 0.55 + spool * 0.6 end,
    data = function(turbos, loud, boost)
      local size = SIZE[turbos]
      local air = rush(431 + turbos, size * (boost and 1900 or 1500), 1)
      local shake = noise(457, biquad("low", 90, 0.7))
      local share = (loud and 0.75 or 0.45) * (boost and 0.8 or 1)
      local n = {}
      for k = 1, turbos do n[k] = whole(size * 2300 * (1 + (k - 1) * 0.017)) end
      return render(0.2, function(t, i)
        local note = 0
        for k = 1, turbos do note = note + math.sin(t * n[k] + shake[i] * 0.55 + k * 2) end
        return air[i] + note * share * math.sqrt(2 / turbos)
      end)
    end,
  },
  -- Air chopped by the exhaust pulses that drive the wheel, each its own size: a
  -- rough mechanical breath that belongs to the engine.
  c = {
    label = "chopped by the engine",
    level = 0.65, boostLevel = 0.79,
    pitch = function(spool) return 0.62 + spool * 0.48 end,
    data = function(turbos, loud, boost)
      local size = SIZE[turbos]
      local air = rush(487 + turbos, size * (boost and 1850 or 1400), loud and 1.3 or 0.9)
      local pulses = whole(size * 120)
      local rng, sizes = love.math.newRandomGenerator(503), {}
      for k = 0, pulses - 1 do sizes[k] = 1 - rng:random() * 0.45 end
      local floor = loud and 0.12 or 0.25
      return render(0.2, function(_, i)
        local at = i / N * pulses
        local k = math.floor(at)
        local f = at - k
        local puff = math.min(1, f / 0.12) * math.exp(-f * 3.2) * math.min(1, (1 - f) / 0.1)
        return math.atan(air[i] * (floor + puff * sizes[k] * 1.6))  -- rounds the odd tall puff
      end)
    end,
  },
}

takes.ORDER = { "a", "b", "c" }
takes.blower, takes.turbo = "now", "now"

-- Swapping -------------------------------------------------------------------

local audio, stock
local cache = {}

local function source(name, make)
  if not cache[name] then
    cache[name] = love.audio.newSource(make(), "static")
    cache[name]:setLooping(true)
  end
  cache[name]:setVolume(0)
  return cache[name]
end

function takes.install(module)
  audio = module
  stock = { blower = audio.blower, turbos = {}, turboBoosts = {}, mix = audio.engineMix,
    blowerPitch = audio.blowerPitch, turboPitch = audio.turboPitch }
  for k, v in pairs(audio.turbos) do stock.turbos[k] = v end
  for k, v in pairs(audio.turboBoosts) do stock.turboBoosts[k] = v end
  function audio.engineMix(...)
    local mix = stock.mix(...)
    local blower, turbo = takes.blowers[takes.blower], takes.turbos[takes.turbo]
    if blower then mix.blower = mix.blower * blower.level end
    if turbo then
      mix.turbo, mix.turboPrimary = mix.turbo * turbo.level, mix.turboPrimary * turbo.level
      mix.turboBoost = mix.turboBoost * turbo.boostLevel
    end
    return mix
  end
  takes.setBlower("a")
  takes.setTurbo("a")
end

function takes.setBlower(name)
  audio.blower:stop()
  takes.blower = name
  local take = takes.blowers[name]
  audio.blower = take and source("blower" .. name, take.data) or stock.blower
  audio.blowerPitch = take and take.pitch or stock.blowerPitch
end

function takes.setTurbo(name)
  for _, s in pairs(audio.turbos) do s:stop() end
  for _, s in pairs(audio.turboBoosts) do s:stop() end
  takes.turbo = name
  local take = takes.turbos[name]
  for key, was in pairs(stock.turbos) do
    local count = type(key) == "number" and key or tonumber(key:match("%d+"))
    audio.turbos[key] = take and source(name .. key, function() return take.data(count, key ~= count, false) end) or was
  end
  for count, was in pairs(stock.turboBoosts) do
    audio.turboBoosts[count] = take and source(name .. "boost" .. count, function()
      return take.data(count, false, true)
    end) or was
  end
  audio.turboPitch = take and take.pitch or stock.turboPitch
end

function takes.next(which)
  for i, name in ipairs(takes.ORDER) do
    if name == takes[which] then
      name = takes.ORDER[i % #takes.ORDER + 1]
      if which == "blower" then takes.setBlower(name) else takes.setTurbo(name) end
      return name
    end
  end
end

function takes.label(which)
  local take = takes[which .. "s"][takes[which]]
  return take and takes[which]:upper() .. ", " .. take.label or "as it is now"
end

-- The next car after index with a turbo or a supercharger.
function takes.nextCar(index)
  for k = 1, #garage do
    local i = (index + k - 1) % #garage + 1
    if garage[i].turbos > 0 or garage[i].supercharged then return i end
  end
  return index
end

return takes
