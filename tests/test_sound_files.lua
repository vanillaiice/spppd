local h = require("tests.harness")
local assets = require("src.assets")
local files = require("src.sound_files")
local music = require("src.music")
local cache = require("src.sound_cache")
local check = require("tests.sound_check")

-- A tone, whole cycles of it, or one that dies away.
local function tone(seconds, level, options)
  options = options or {}
  local rate = options.rate or 44100
  local n = math.floor(seconds * rate)
  local channels = options.channels or 1
  local data = love.sound.newSoundData(n, rate, 16, channels)
  local cycles = math.floor(500 * seconds)
  for i = 0, n - 1 do
    local v = math.sin(i / n * cycles * 2 * math.pi) * level
    if options.dies then v = v * (1 - i / n) ^ 2 end
    for ch = 1, channels do data:setSample(i, ch, v) end
  end
  return data
end

-- Runs fn with these files in the save folder, then takes them away again.
local function with(made, fn)
  local fs = love.filesystem
  for path, data in pairs(made) do
    fs.createDirectory(path:match("^(.*)/"))
    assert(fs.write(path, type(data) == "string" and data or cache.wav(data)))
  end
  files.refresh()
  local print_ = print
  print = function() end
  local ok, err = pcall(fn)
  print = print_
  for path in pairs(made) do fs.remove(path) end
  for _, dir in ipairs({ "assets/sounds", "assets/music", "assets" }) do fs.remove(dir) end
  files.refresh()
  assets.reset()
  if not ok then error(err, 0) end
end

local function dB(a, b) return math.abs(20 * math.log(a / b) / math.log(10)) end

h.describe("sound files", function()
  h.it("the sounds and songs that ship are all as SOUND.md asks", function()
    local found = check.all()
    assets.reset()
    h.assertEq(table.concat(found, "\n"), "")
  end)

  h.it("every sound that can be replaced is one the game makes", function()
    local made = {}
    for _, job in ipairs(require("src.audio").jobs()) do made[job.name] = true end
    for name in pairs(files.SOUNDS) do h.assertTrue(made[name], name) end
  end)

  h.it("a sound with no file is the game's own, and nothing is said", function()
    h.assertEq(files.get("squeal", error), nil)
    h.assertEq(next(assets.problems), nil)
  end)

  h.it("loudness goes by the level, and for a one-shot by its loudest part", function()
    local loud, peak = files.loudness(tone(1, 0.5), true)
    h.assertNear(peak, 0.5, 0.01)
    h.assertTrue(dB(loud, 0.5 / math.sqrt(2)) < 1, "a 500 Hz tone reads about its RMS")
    h.assertTrue(dB(files.loudness(tone(1, 0.25), true), loud / 2) < 0.05)
    local short = files.loudness(tone(0.2, 0.5), false)
    h.assertTrue(dB(short, loud) < 0.3, "however long it is")
  end)

  h.it("a file comes in as loud as the sound it replaces, whatever it was", function()
    local own = tone(1.5, 0.3)
    for _, level in ipairs({ 0.05, 0.9 }) do
      with({ ["assets/sounds/squeal.wav"] = tone(2, level, { channels = 2 }) }, function()
        local takes = files.get("squeal", function() return own end)
        h.assertEq(#takes, 1)
        h.assertEq(takes[1]:getChannelCount(), 1, "mono, so it can be placed")
        h.assertTrue(dB(files.loudness(takes[1], true), (files.loudness(own, true))) < 0.1)
      end)
    end
  end)

  h.it("matching a louder sound never clips", function()
    with({ ["assets/sounds/scrape.wav"] = tone(0.06, 0.2, { dies = true }) }, function()
      local take = files.get("scrape", function() return tone(1, 1) end)[1]
      local _, peak = files.loudness(take, false)
      h.assertBetween(peak, 0.93, files.PEAK + 0.001)
    end)
  end)

  h.it("versions of a sound come together, and a loud turbo takes the plain one's", function()
    local hit = tone(0.4, 0.5, { dies = true })
    with({ ["assets/sounds/impact2_1.wav"] = hit, ["assets/sounds/impact2_2.wav"] = hit,
      ["assets/sounds/turbo1.wav"] = tone(2, 0.4) }, function()
      h.assertEq(#files.get("impact2", function() return hit end), 2)
      h.assertEq(files.get("impact1", error), nil)
      h.assertEq(#files.get("turbo1loud", function() return tone(2, 0.4) end), 1)
    end)
  end)

  h.it("a file that can't be used leaves the game's own, and says why", function()
    local cases = {
      { "not a sound", "can't be read" },
      { tone(12, 0.5), "seconds long" },
      { tone(2, 0), "silence" },
    }
    for _, case in ipairs(cases) do
      with({ ["assets/sounds/road.wav"] = case[1] }, function()
        h.assertEq(files.get("road", function() return tone(1, 0.5) end), nil)
        h.assertTrue((assets.problems["assets/sounds/road.wav"] or ""):find(case[2], 1, true), case[2])
      end)
    end
  end)

  h.it("the check finds what the loader lets by", function()
    local function faults(name, data) return table.concat(check.sound(name, data), "\n") end
    h.assertEq(faults("squeal", tone(2, 0.5)), "")
    h.assertEq(faults("impact2", tone(0.4, 0.5, { dies = true })), "")
    h.assertTrue(faults("squeal", tone(2, 0.5, { rate = 22050 })):find("44100", 1, true))
    h.assertTrue(faults("squeal", tone(5, 0.5)):find("seconds long", 1, true))
    h.assertTrue(faults("impact2", tone(0.4, 0.5)):find("stops short", 1, true))
    -- A quarter of a cycle short, so it ends at the top of one.
    local whole = tone(2, 0.5)
    local cut = love.sound.newSoundData(whole:getSampleCount() - 66, 44100, 16, 1)
    for i = 0, cut:getSampleCount() - 1 do cut:setSample(i, whole:getSample(i)) end
    h.assertTrue(faults("squeal", cut):find("clicks", 1, true))
    local clipped = tone(2, 1)
    for i = 0, clipped:getSampleCount() - 1 do
      clipped:setSample(i, math.max(-0.5, math.min(0.5, clipped:getSample(i))))
    end
    h.assertTrue(faults("squeal", clipped):find("clipped", 1, true))
    local late = tone(0.4, 0.5, { dies = true })
    for i = 0, 2000 do late:setSample(i, 0) end
    h.assertTrue(faults("impact2", late):find("silence in front", 1, true))
  end)

  h.it("the game's own sounds pass the check, so it asks for nothing they aren't", function()
    -- These two do clip as they're made, at soundData's clamp, and were judged by ear so.
    local CLIPS = { grind = true, turboboost2 = true }
    local faults = {}
    for name in pairs(files.SOUNDS) do
      for _, text in ipairs(check.sound(name, check.own(name))) do
        if not (CLIPS[name] and text:find("clipped", 1, true)) then faults[#faults + 1] = name .. ": " .. text end
      end
    end
    table.sort(faults)
    h.assertEq(table.concat(faults, "\n"), "")
  end)

  h.it("the check names files the game won't use", function()
    with({ ["assets/sounds/quack.wav"] = tone(1, 0.5), ["assets/music/My Song.wav"] = tone(1, 0.5) }, function()
      local text = table.concat((check.all()), "\n")
      h.assertTrue(text:find("quack.wav", 1, true))
      h.assertTrue(text:find("My Song.wav", 1, true))
    end)
  end)

  h.it("a song gets a name and a level, and a broken one is passed over", function()
    with({ ["assets/music/night_shift.wav"] = tone(3, 0.6), ["assets/music/broken.ogg"] = "not a song" }, function()
      local songs = files.songs()
      h.assertEq(#songs, 2)
      h.assertEq(songs[2].name, "NIGHT SHIFT")
      local before = #music.ORDER
      music.addFiles()
      music.addFiles()
      h.assertEq(#music.ORDER, before + 2, "each once")
      local ready = music.ready("night_shift")
      h.assertEq(ready.kind, "stream")
      h.assertTrue(dB(ready.gain * 0.6 / math.sqrt(2), music.TARGET_RMS) < 0.1)
      h.assertEq(music.ready("broken"), nil)
      h.assertTrue(assets.problems["assets/music/broken.ogg"])
      for _, id in ipairs({ "broken", "night_shift" }) do music.TAKES[id] = nil end
      while #music.ORDER > before do table.remove(music.ORDER) end
    end)
  end)
end)
