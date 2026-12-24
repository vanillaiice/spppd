-- Sounds and songs made by people, in assets/sounds and assets/music: a file there is
-- used in place of what src/audio.lua makes, and one that's missing or can't be used
-- leaves the game's own. Like the art (src/assets.lua), a file under the same path in
-- the save folder works in any build. SOUND.md says what each has to be.
--
-- The mix sets volumes for the sounds the game makes, so a file has to come in as loud
-- as the one it replaces. Files in the game are brought to that beforehand, by
-- `make sound-level`, and cost nothing here. One in the save folder is done as it loads.
local assets = require("src.assets")

local files = {}

local SOUNDS, MUSIC = "assets/sounds", "assets/music"
local PEAK = 0.944          -- -0.5 dBFS: SOUND.md's file rules
local WINDOW = 0.1          -- seconds: a one-shot is as loud as its loudest stretch this long
local SHORTEST, LONGEST = 0.01, 10  -- seconds. Sounds sit in memory whole
files.PEAK = PEAK

local function loop(from, to) return { loop = true, from = from, to = to } end
local function shot(length) return { to = length } end
local function chip(length) return { to = length, chip = true } end

-- What can be replaced, and the seconds SOUND.md asks for. rises: it needn't start at
-- once. chip: a square wave will do, flat top, sudden end and all.
files.SOUNDS = {
  squeal = loop(1.5, 3), burnout = loop(1.5, 3), scrub = loop(1.5, 3), road = loop(1.5, 3), loose = loop(1.2, 3),
  kerb = loop(1, 1), wind = loop(3, 5), grind = loop(1.2, 3),
  chirp = shot(0.25), scrape = shot(0.06), impact1 = shot(0.2), impact2 = shot(0.4), impact3 = shot(0.85),
  turbo1 = loop(1.7, 3), turbo2 = loop(1.7, 3), turbo4 = loop(1.7, 3),
  turboboost1 = loop(1.7, 3), turboboost2 = loop(1.7, 3), turboboost4 = loop(1.7, 3),
  blower = loop(1.7, 3), motor = loop(1.5, 3), boostgas = loop(1.7, 3), flame = loop(1.5, 3),
  blowoff = shot(0.55), vent = shot(0.6),
  horn = loop(0.5, 1), shift = shot(0.14), whoosh = { to = 0.55, rises = true }, startup = { to = 1.7, rises = true },
  beep = chip(0.23), go = chip(0.64), lap = chip(0.4), finish = chip(0.95), click = chip(0.02), select = chip(0.07),
}

-- Whether a file comes from the save folder, not the game.
function files.isPreview(path)
  return love.filesystem.getRealDirectory(path) == love.filesystem.getSaveDirectory()
end

-- Loudness -----------------------------------------------------------------------

-- K-weighting, what LUFS are measured through: a lift above 2 kHz, then a cut under
-- 40 Hz. Returns b0, b1, b2, a1, a2 for each.
local function weighting(rate)
  local k, q = math.tan(math.pi * 1681.974450955533 / rate), 0.7071752369554196
  local high = 10 ^ (3.999843853973347 / 20)
  local mid = high ^ 0.4996667741545416
  local a0 = 1 + k / q + k * k
  local shelf = { (high + mid * k / q + k * k) / a0, 2 * (k * k - high) / a0, (high - mid * k / q + k * k) / a0,
    2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0 }
  k, q = math.tan(math.pi * 38.13547087602444 / rate), 0.5003270373238773
  a0 = 1 + k / q + k * k
  return shelf, { 1, -2, 1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0 }
end

-- One sample of a SoundData, its channels mixed to one.
local function mono(data, i)
  if data:getChannelCount() == 1 then return data:getSample(i) end
  return (data:getSample(i, 1) + data:getSample(i, 2)) / 2
end

-- How loud a sound is, as a level, and its peak. A loop goes by the whole of it.
function files.loudness(data, isLoop)
  local rate, n = data:getSampleRate(), data:getSampleCount()
  local s, c = weighting(rate)
  local x1, x2, y1, y2, z1, z2 = 0, 0, 0, 0, 0, 0
  local block = math.floor(rate * WINDOW / 4)  -- the window moves a quarter at a time
  local blocks, sum, total, peak = {}, 0, 0, 0
  for i = 0, n - 1 do
    local x = mono(data, i)
    peak = math.max(peak, math.abs(x))
    local y = s[1] * x + s[2] * x1 + s[3] * x2 - s[4] * y1 - s[5] * y2
    local z = c[1] * y + c[2] * y1 + c[3] * y2 - c[4] * z1 - c[5] * z2
    x1, x2, y1, y2, z1, z2 = x, x1, y, y1, z, z1
    sum = sum + z * z
    if (i + 1) % block == 0 or i == n - 1 then
      blocks[#blocks + 1], total, sum = sum, total + sum, 0
    end
  end
  if isLoop then return math.sqrt(total / math.max(1, n)), peak end
  local most = 0
  for i = 1, #blocks do
    most = math.max(most, blocks[i] + (blocks[i + 1] or 0) + (blocks[i + 2] or 0) + (blocks[i + 3] or 0))
  end
  return math.sqrt(most / (block * 4)), peak
end

-- The gain that makes data as loud as reference, as far as its peaks allow, and how
-- many dB short that leaves it.
function files.gain(data, reference, isLoop)
  local level, peak = files.loudness(data, isLoop)
  local want = files.loudness(reference, isLoop) / level
  local gain = math.min(want, PEAK / peak)
  return gain, 20 * math.log(want / gain) / math.log(10)
end

-- data in mono at 16 bits, gain times as loud.
function files.scaled(data, gain)
  local n = data:getSampleCount()
  local out = love.sound.newSoundData(n, data:getSampleRate(), 16, 1)
  for i = 0, n - 1 do out:setSample(i, math.max(-1, math.min(1, mono(data, i) * gain))) end
  return out
end

-- Sounds -------------------------------------------------------------------------

-- "impact1_2.flac" is impact1's second version. Returns the sound's name, or nil for
-- a file the game has no use for.
function files.nameOf(file)
  local stem = file:match("^(.*)%.wav$") or file:match("^(.*)%.flac$")
  if not stem then return nil end
  local name = stem:match("^(.*)_%d+$") or stem
  return files.SOUNDS[name] and name or nil
end

-- The paths of each sound's versions, by name. Any in the save folder stand in for
-- all of the game's, so trying one out never plays it in turn with another.
function files.list()
  local found = {}
  for _, file in ipairs(love.filesystem.getDirectoryItems(SOUNDS)) do
    local name, path = files.nameOf(file), SOUNDS .. "/" .. file
    if name then
      local preview = files.isPreview(path)
      local entry = found[name]
      if not entry or (preview and not entry.preview) then
        entry = { preview = preview }
        found[name] = entry
      end
      if preview == entry.preview then entry[#entry + 1] = path end
    end
  end
  for _, entry in pairs(found) do table.sort(entry) end
  return found
end

-- A sound file as it is, or nil once what's wrong with it has been said.
function files.read(path)
  local ok, data = pcall(love.sound.newSoundData, path)
  if not ok then return assets.problem(path, "can't be read as a sound") end
  local seconds = data:getDuration()
  if seconds < SHORTEST or seconds > LONGEST then
    return assets.problem(path, ("%.2f seconds long, where %.2f to %d will do"):format(seconds, SHORTEST, LONGEST))
  end
  if data:getChannelCount() > 2 then return assets.problem(path, "more than two channels: it has to be mono") end
  local loudest = 0
  for i = 0, data:getSampleCount() - 1, 7 do loudest = math.max(loudest, math.abs(mono(data, i))) end
  if loudest < 0.001 then return assets.problem(path, "there's nothing in it but silence") end
  return data
end

local index

-- Looks at the folders again: audio.load does, once.
function files.refresh() index = files.list() end

-- Somebody's versions of the sound called name, as SoundData, or nil. own() gives the
-- game's own, to match its loudness.
function files.get(name, own)
  if not index then files.refresh() end
  -- A loud turbo's spool is the plain one with more whistle in it, not a sound of its own.
  local plain = name:match("^(turbo%d)loud$") or name
  local entry = index[plain]
  if not entry then return nil end
  local takes = {}
  for _, path in ipairs(entry) do
    local data = files.read(path)
    if data and (entry.preview or data:getChannelCount() > 1) then
      data = files.scaled(data, (files.gain(data, own(), files.SOUNDS[plain].loop)))
    end
    takes[#takes + 1] = data
  end
  return #takes > 0 and takes or nil
end

-- Songs --------------------------------------------------------------------------

-- Every song there, as { id, name, path }: night_shift.ogg is NIGHT SHIFT.
function files.songs()
  local songs, seen = {}, {}
  for _, file in ipairs(love.filesystem.getDirectoryItems(MUSIC)) do
    local id, kind = file:match("^([a-z0-9_]+)%.(%a+)$")
    if id and #id > 1 and (kind == "ogg" or kind == "flac" or kind == "wav") then
      local path = MUSIC .. "/" .. file
      local song = { id = id, name = id:gsub("_", " "):upper(), path = path }
      if not seen[id] then
        songs[#songs + 1] = song
        seen[id] = #songs
      elseif files.isPreview(path) then
        songs[seen[id]] = song
      end
    end
  end
  return songs
end

-- A song's level and peak, decoded a piece at a time with wait() between them. It
-- looks at one sample in five, which is plenty over half a minute.
function files.songLevel(path, wait)
  local decoder = love.sound.newDecoder(path)
  local sum, count, peak = 0, 0, 0
  while true do
    local data = decoder:decode()
    if not data or data:getSampleCount() == 0 then break end
    local channels = data:getChannelCount()
    for i = 0, data:getSampleCount() - 1, 5 do
      for ch = 1, channels do
        local v = data:getSample(i, ch)
        sum, count, peak = sum + v * v, count + 1, math.max(peak, math.abs(v))
      end
    end
    if wait then wait() end
  end
  return math.sqrt(sum / math.max(1, count)), peak
end

return files
