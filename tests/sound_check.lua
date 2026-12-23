-- What's wrong with the sounds and songs in assets/, beyond what the loader
-- (src/sound_files.lua) turns away: `love . --sound-check` lists it (make sound-check),
-- and the suite fails on any of it. SOUND.md is what it checks against.
-- `love . --sound-level` (make sound-level) writes the game's own files again as loud as
-- the sounds they replace, which is how they have to ship.
local assets = require("src.assets")
local files = require("src.sound_files")
local music = require("src.music")
local cache = require("src.sound_cache")
local unpack = unpack or table.unpack

local check = {}

local CLOSE = 0.5            -- dB: near enough to the right level
local SONG_FROM, SONG_TO = 30, 120

local function db(ratio) return 20 * math.log(ratio) / math.log(10) end

-- The game's own version of a sound, made afresh.
local made = {}
function check.own(name)
  if not made[name] then
    for _, job in ipairs(require("src.audio").jobs()) do
      if job.name == name then made[name] = job.render(unpack(job.args)) end
    end
  end
  return made[name]
end

-- What's wrong with a sound, as a list of lines, apart from how loud it is.
function check.sound(name, data)
  local faults = {}
  local function fault(...) faults[#faults + 1] = string.format(...) end
  local want = files.SOUNDS[name]
  local seconds, rate, n = data:getDuration(), data:getSampleRate(), data:getSampleCount()
  if rate ~= 44100 then fault("%d Hz, and has to be 44100", rate) end
  if data:getChannelCount() ~= 1 then fault("it has to be mono") end
  if seconds > want.to * 1.25 + 0.02 or seconds < (want.from or 0) * 0.8 then
    fault("%.2f seconds long, where SOUND.md asks for %s%.2f", seconds, want.from and want.from .. " to " or "", want.to)
  end
  local peak, sum, step = 0, 0, 0
  local before
  for i = 0, n - 1 do
    local x = data:getSample(i)
    peak, sum = math.max(peak, math.abs(x)), sum + x
    if before then step = math.max(step, math.abs(x - before)) end
    before = x
  end
  -- Cut off flat at the very top, again and again. A sound may touch it once.
  local flat, cuts = 0, 0
  for i = 0, n - 1 do
    flat = math.abs(data:getSample(i)) >= peak * 0.9995 and flat + 1 or 0
    if flat == 4 then cuts = cuts + 1 end
  end
  if cuts >= 3 and not want.chip then fault("it's clipped: its top is cut off flat in %d places", cuts) end
  if math.abs(sum / n) > 0.01 then fault("it sits off the middle by %.0f%% (DC)", math.abs(sum / n) * 100) end
  if want.loop then
    if math.abs(data:getSample(0) - data:getSample(n - 1)) > step * 1.5 then fault("the loop clicks where it joins") end
  else
    local starts, last = nil, 0
    for i = 0, n - 1 do
      local x = math.abs(data:getSample(i))
      if not starts and x > peak * 0.02 then starts = i / rate end
      if i >= n - rate * 0.002 then last = math.max(last, x) end
    end
    if (starts or 0) > 0.02 and not want.rises then fault("%.0f ms of silence in front", starts * 1000) end
    if last > peak * 0.1 and not want.chip then fault("it stops short, and has to fade to nothing") end
  end
  return faults
end

-- Everything wrong in assets/, as a list of lines, things only worth knowing, and how
-- many sounds and songs there are.
function check.all()
  local found, notes = {}, {}
  local function add(path, text) found[#found + 1] = path .. ": " .. text end
  local fs = love.filesystem
  assets.problems = {}

  local sounds = 0
  for _, file in ipairs(fs.getDirectoryItems("assets/sounds")) do
    local path = "assets/sounds/" .. file
    local name = files.nameOf(file)
    if file == "engines" then
      notes[#notes + 1] = path .. ": the game doesn't load engines yet"
    elseif not name then
      add(path, "the game doesn't use it: see SOUND.md for the names, and source files go in art/")
    else
      sounds = sounds + 1
      local data = files.read(path)
      if data then
        for _, text in ipairs(check.sound(name, data)) do add(path, text) end
        local gain, short = files.gain(data, check.own(name), files.SOUNDS[name].loop)
        -- One in the save folder is levelled as it loads.
        if not files.isPreview(path) and math.abs(db(gain)) > CLOSE then
          add(path, ("%.1f dB too %s: run make sound-level"):format(math.abs(db(gain)), gain > 1 and "quiet" or "loud"))
        end
        if short > 3 then
          notes[#notes + 1] = ("%s: its peaks keep it %.0f dB quieter than the sound it replaces"):format(path, short)
        end
      end
    end
  end

  local songs, used = files.songs(), {}
  for _, song in ipairs(songs) do
    used[song.path] = true
    local decoder
    local ok, level, peak = pcall(function()
      decoder = love.sound.newDecoder(song.path)
      return files.songLevel(song.path)
    end)
    if not ok then
      add(song.path, "can't be read as a song")
    elseif level < 0.001 then
      add(song.path, "there's nothing in it but silence")
    else
      local seconds = decoder:getDuration()
      if seconds > 0 and (seconds < SONG_FROM * 0.8 or seconds > SONG_TO * 1.25) then
        add(song.path, ("%.0f seconds long, where %d to %d will do"):format(seconds, SONG_FROM, SONG_TO))
      end
      if #song.name > 16 then add(song.path, "its name is over 16 letters, too long for the menu") end
      if not files.isPreview(song.path) then
        local gain = db(math.min(music.TARGET_RMS / level, music.PEAK / peak))
        if not song.path:find("%.ogg$") then
          add(song.path, "too big to ship like this: run make sound-level")
        elseif math.abs(gain) > CLOSE then
          add(song.path, ("%.1f dB too %s: run make sound-level"):format(math.abs(gain), gain > 0 and "quiet" or "loud"))
        end
      end
    end
  end
  for _, file in ipairs(fs.getDirectoryItems("assets/music")) do
    local path, id = "assets/music/" .. file, file:match("^(.*)%.")
    if not used[path] and not (id and used["assets/music/" .. id .. ".ogg"]) then
      add(path, "the game doesn't use it: a song is a .wav, .flac or .ogg, named in small letters, digits and _")
    end
  end

  for path, text in pairs(assets.problems) do add(path, text) end
  table.sort(found)
  table.sort(notes)
  return found, notes, sounds, #songs
end

-- Prints it all. False when there's anything wrong.
function check.run()
  local found, notes, sounds, songs = check.all()
  for _, line in ipairs(found) do print(line) end
  for _, line in ipairs(notes) do print("note: " .. line) end
  print(("%d sounds and %d songs in assets/, %s"):format(sounds, songs,
    #found == 0 and "nothing wrong" or #found .. " things to fix"))
  return #found == 0
end

-- Levels the files in the source's own assets/, in place: sounds as mono 16-bit WAV, songs
-- as Ogg Vorbis, by way of ffmpeg. One that's already right is left alone. False when
-- any couldn't be done.
function check.level()
  local root, fine, changed = love.filesystem.getSource(), true, 0
  for name, entry in pairs(files.list()) do
    for _, path in ipairs(entry) do
      local data = files.read(path)
      if data then
        local gain, short = files.gain(data, check.own(name), files.SOUNDS[name].loop)
        local out = path:gsub("%.%w+$", ".wav")
        if out ~= path or data:getChannelCount() ~= 1 or data:getBitDepth() ~= 16 or math.abs(db(gain)) > 0.1 then
          if out ~= path and love.filesystem.getInfo(out) then
            print(path .. ": left alone, as " .. out .. " is there too")
            fine = false
          else
            local file = assert(io.open(root .. "/" .. out, "wb"))
            assert(file:write(cache.wav(files.scaled(data, gain))))
            assert(file:close())
            if out ~= path then assert(os.remove(root .. "/" .. path)) end
            print(("%s: %+.1f dB%s"):format(out, db(gain), short > 0.1 and (", %.1f short of the game's own"):format(short) or ""))
            changed = changed + 1
          end
        end
      else
        fine = false
      end
    end
  end
  for _, song in ipairs(files.songs()) do
    local ok, level, peak = pcall(files.songLevel, song.path)
    if not ok or level < 0.001 then
      print(song.path .. ": can't be read as a song")
      fine = false
    else
      local gain = db(math.min(music.TARGET_RMS / level, music.PEAK / peak))
      if math.abs(gain) > CLOSE or not song.path:find("%.ogg$") then
        local from, out = root .. "/" .. song.path, root .. "/assets/music/" .. song.id .. ".ogg"
        local function quoted(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
        local temp = out .. ".new"
        local done = os.execute(("ffmpeg -v error -y -i %s -vn -map_metadata -1 -af volume=%.2fdB -c:a libvorbis -q:a 5 -f ogg %s")
          :format(quoted(from), gain, quoted(temp)))
        if done == true or done == 0 then
          assert(os.remove(from))
          assert(os.rename(temp, out))
          print(("assets/music/%s.ogg: %+.1f dB"):format(song.id, gain))
          changed = changed + 1
        else
          os.remove(temp)
          print(song.path .. ": ffmpeg couldn't write it")
          fine = false
        end
      end
    end
  end
  print(changed == 0 and "nothing to change" or changed .. " written")
  return fine
end

return check
