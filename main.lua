-- `love . --test [filter]` runs the headless test suite instead of the game.
-- `love . --perf` measures a race instead.
-- `love . --sounds <old|new> <folder>` writes every sound out as a WAV.

-- LÖVE 11 ran Android with LuaJIT's compiler off, and 12 turns it on. On the
-- Galaxy A04 it costs frames there (high effects 54-57 fps on, 57-59 off), so it
-- stays off as before.
if jit and love._os == "Android" then jit.off() end

for i, a in ipairs(arg or {}) do
  if a == "--sounds" then
    local which, folder = arg[i + 1], arg[i + 2]
    function love.load()
      require("tests.sound.dump")(which, folder)
      love.event.quit(0)
    end
    return
  end
  -- `love . --bake` makes everything the game would otherwise make on its first
  -- launch (sounds, songs, textures, car sprites, the built-in tracks built) in
  -- a save folder of its own,
  -- and prints where, for bin/bake to put in the builds.
  if a == "--bake" then
    function love.load()
      -- From nothing, so only what this code makes goes in.
      assert(love.filesystem.getIdentity() == "spppd-bake")
      local soundCache = require("src.sound_cache")
      for _, root in ipairs({ "soundcache", "musiccache", "imagecache", "trackcache" }) do soundCache.clear(root) end
      local ok = require("src.audio").buildCache() ~= nil
      local music = require("src.music")
      for _, id in ipairs(music.ORDER) do music.data(id) end
      require("src.render.textures").load()
      local sprites = require("src.render.car_sprites")
      for _, spec in ipairs(require("src.entities.garage")) do sprites.get(spec) end
      local trackStore = require("src.sim.track_store")
      for _, entry in ipairs(require("src.tracks.catalog").builtin()) do trackStore.entry(entry) end
      print(love.filesystem.getSaveDirectory())
      love.event.quit(ok and 0 or 1)
    end
    return
  end
  -- `love . --lap-data <file>` writes what the relay's lap boards need to know
  -- of this version (server/lapdata.json): make lap-data.
  if a == "--lap-data" then
    local path = arg[i + 1]
    function love.errorhandler(msg)
      print(debug.traceback(tostring(msg), 2))
    end
    function love.load()
      local out = assert(io.open(path, "w"))
      out:write(require("src.laps").serverDataText())
      out:close()
      love.event.quit(0)
    end
    return
  end
  -- `love . --board-maps <dir> <json>` draws each track's numbered sponsor boards,
  -- for spppd.xyz/support: make board-maps.
  if a == "--board-maps" then
    local dir, out = arg[i + 1], arg[i + 2]
    function love.errorhandler(msg)
      print(debug.traceback(tostring(msg), 2))
    end
    function love.load()
      require("tests.board_maps")(dir, out)
      love.event.quit(0)
    end
    return
  end
  -- `love . --icon <take> <out.png> [size] [zoom] [layer]` draws the app icon,
  -- for bin/icons.
  if a == "--icon" then
    -- Fail out loud: LÖVE's error screen would wait for a key that never comes.
    function love.errorhandler(msg)
      print(debug.traceback(tostring(msg), 2))
    end
    function love.load(args)
      require("tests.icon")(args)
      love.event.quit(0)
    end
    return
  end
  -- `love . --racelog <command> [log] [out]` reads the race logs (tests/racelog.lua):
  -- make racelog, drift-report, racelog-csv, racelog-art.
  if a == "--racelog" then
    local command, one, two = arg[i + 1], arg[i + 2], arg[i + 3]
    function love.errorhandler(msg)
      print(debug.traceback(tostring(msg), 2))
    end
    function love.load()
      require("tests.racelog")(command, one, two)
      love.event.quit(0)
    end
    return
  end
  -- `love . --ai <command> ...` races AI drivers with no window, to measure and
  -- tune them (tests/ai_arena.lua, docs/ai-training.md): make ai ARGS=...
  if a == "--ai" then
    local rest = {}
    for j = i + 1, #arg do rest[#rest + 1] = arg[j] end
    function love.errorhandler(msg)
      print(debug.traceback(tostring(msg), 2))
    end
    function love.load()
      local ok = require("tests.ai_arena")(rest)
      love.event.quit(ok == false and 1 or 0)
    end
    return
  end
  -- `love . --art-check` lists what's wrong with the art in assets/, here and in the
  -- save folder: make art-check.
  if a == "--art-check" then
    function love.load()
      local ok = require("tests.art_check").run()
      require("src.assets").reset()
      love.event.quit(ok and 0 or 1)
    end
    return
  end
  -- `love . --sound-check` does the same for the sounds and songs, and `--sound-level`
  -- brings the ones in the source to the level they have to play at.
  if a == "--sound-check" or a == "--sound-level" then
    function love.load()
      local check = require("tests.sound_check")
      local ok
      if a == "--sound-level" then ok = check.level() else ok = check.run() end
      require("src.assets").reset()
      love.event.quit(ok and 0 or 1)
    end
    return
  end
  if a == "--test" then
    function love.load(args)
      local filter
      for i, v in ipairs(args) do
        if v == "--test" then filter = args[i + 1] end
      end
      local ok = require("tests.run")(filter)
      love.event.quit(ok and 0 or 1)
    end
    return
  end
end

local state = require("src.state")
local settings = require("src.settings")
local input = require("src.input")
local touch = require("src.touch")
local wheel = require("src.wheel")
local ui = require("src.ui")
local splash = require("src.splash")
local menu = require("src.menu")
local rm = require("src.race_manager")
local editor = require("src.editor")
local audio = require("src.audio")
local radio = require("src.radio")
local music = require("src.music")
local post = require("src.render.post")
local textures = require("src.render.textures")
local catalog = require("src.tracks.catalog")
local network = require("src.network_manager")
local cheats = require("src.cheats")
local web = require("src.web")
local net = require("src.net_http")
local logShare = require("src.log_share")

-- Slow phones take seconds over this, so it runs a step at a time between
-- frames, with the splash on screen.
local loading

local function loadGame()
  post.load()
  post.quality = settings.quality
  coroutine.yield()
  textures.load()
  coroutine.yield()
  audio.load()
  audio.setVolume(settings.volume)
end

local function stepLoading()
  local ok, err = coroutine.resume(loading)
  if not ok then error(debug.traceback(loading, err), 0) end
  if coroutine.status(loading) == "dead" then loading = nil end
end

function love.load(args)
  love.graphics.setDefaultFilter("linear", "linear")
  love.keyboard.setKeyRepeat(false)
  -- Typed text, on all the time where there's a real keyboard: names, codes, the
  -- server, and cheat codes typed blind. LÖVE 11 starts with it on, 12 (SDL3) with
  -- it off. A phone turns it on only while editing (ui.startEditing), as it brings
  -- up the on-screen keyboard.
  if not love.keyboard.hasScreenKeyboard() then love.keyboard.setTextInput(true) end
  settings.load()
  require("src.assets").reset()
  require("src.account").load()
  if not input.setBindings(settings.keys, settings.padButtons) then
    settings.keys, settings.padButtons = input.keyChanges(), input.buttonChanges()
  end
  music.addFiles()
  music.setTake(settings.musicTake)
  -- A fixed SPPPD_SIZE window (make run-phone, recording) stays that size.
  if settings.fullscreen and not os.getenv("SPPPD_SIZE") then love.window.setFullscreen(true, "desktop") end
  loading = coroutine.create(loadGame)

  for _, a in ipairs(args) do
    if a == "--perf" then
      while loading do stepLoading() end
      rm.keepRunningUnfocused = true
      require("tests.perf").start()
      return
    end
    if a == "--visual" then
      while loading do stepLoading() end
      rm.keepRunningUnfocused = true
      for _, b in ipairs(args) do
        if b == "flow" then
          require("tests.flow").start()
          return
        end
        if b == "online" then
          require("tests.flow_online").start()
          return
        end
        if b == "garage" then
          require("tests.garage_bench").start()
          return
        end
        if b == "listen" then
          require("tests.sound.listen").start()
          return
        end
        if b == "fx" then
          require("tests.fx_bench").start()
          return
        end
        if b == "shading" then
          require("tests.shading_bench").start()
          return
        end
        if b == "text" then
          require("tests.text_bench").start()
          return
        end
        if b == "textcheck" then
          require("tests.text_check").start(args)
          return
        end
        if b == "physics" then
          require("tests.physics_bench").start()
          return
        end
        if b == "replay" then
          require("tests.replay").start()
          return
        end
      end
      require("tests.visual").start(args)
      return
    end
  end
  -- Not in the tests and measurements above, which keep to what's in the game, in
  -- English.
  require("src.language").start()
  require("src.live").start()
end

-- Says goodbye, so nobody waits for the relay to notice.
function love.quit()
  require("src.race_log").shutdown("quit")
  network.disconnect()
end

-- On a phone, the sounds that were playing when the game went to the background.
-- LÖVE 11 stopped everything there by itself; LÖVE 12 plays on.
local away
local PHONE = { Android = true, iOS = true }

function love.update(dt)
  -- In the background on a phone nothing runs, as on LÖVE 11, so the music can't
  -- start itself again.
  if away then return end
  web.update(dt)
  net.update()
  logShare.update()
  -- Menus only. It renders ahead anywhere but a race, where frames matter.
  if not loading then
    music.update(dt, state.screen == "menu" and settings.music, settings.music and state.screen ~= "race")
  end
  if loading then
    stepLoading()
  elseif state.screen == "splash" then
    if splash.update(dt) then menu.enter() end
  elseif state.screen == "menu" then
    menu.update(dt)
  elseif state.screen == "race" then
    if input.consume("pause") and not rm.isFinished() then
      -- In TOUCH LAYOUT from pause, the pause key goes back to the pause menu.
      if menu.touchEditing then
        require("src.menus.touch_layout").cancel()
      else
        rm.setPaused(not rm.isPaused())
      end
      -- Esc is also the menu's "back" key and Start its "ok", and the pause
      -- menu draws this same frame: this press has now been used.
      ui.nav.back, ui.nav.ok = nil, nil
    end
    rm.update(dt)
    menu.updateOnline(dt)
  elseif state.screen == "editor" then
    editor.update(dt)
  end
end

-- Seconds the picture takes to come up out of black after the game changes
-- between menus, race and editor.
local FADE_IN = 0.35
local shownScreen, shownAt = nil, 0

local tyreNote

function love.draw()
  local sw, sh = love.graphics.getDimensions()
  if state.screen == "splash" then
    splash.draw(sw, sh, loading ~= nil)
  elseif state.screen == "menu" then
    menu.draw(sw, sh)
  elseif state.screen == "race" then
    rm.draw(sw, sh)
    if rm.resultsAge() then
      menu.drawResults(sw, sh)
    elseif rm.isPaused() then
      menu.drawPause(sw, sh)
    end
  elseif state.screen == "editor" then
    editor.draw(sw, sh)
  end

  -- Into a race, back to the menus, or into the editor: up out of black.
  if state.screen ~= shownScreen then shownScreen, shownAt = state.screen, love.timer.getTime() end
  local dark = 1 - (love.timer.getTime() - shownAt) / FADE_IN
  if dark > 0 and shownScreen ~= "splash" then
    love.graphics.setColor(0, 0, 0, dark * dark)
    love.graphics.rectangle("fill", 0, 0, sw, sh)
  end

  -- Which tyre sounds F8 has just picked (audio.TYRE_TAKES).
  if tyreNote and love.timer.getTime() < tyreNote.till then
    require("src.ui.kit").toast("TYRES: " .. tyreNote.name, sw / 2, sh * 0.2, math.max(1, sh / 720))
  end

  if ui.played then
    audio.play(ui.played, 0.3, audio.variedPitch(0.03))
    ui.played = nil
  end
  ui.endFrame()
end

function love.keypressed(key, scancode, isRepeat)
  if state.screen == "editor" then
    editor.keypressed(key)
    return
  end
  -- A key being set on CONTROLS > KEYBOARD does nothing else.
  if state.screen == "menu" and menu.takeKey(key, isRepeat) then return end
  ui.keypressed(key)
  if not isRepeat then input.press(key) end
  -- Only in a race: a phone's on-screen keyboard presses keys in the menus.
  if state.screen == "race" then
    touch.active = false
    -- Marks for the race log (src/race_log.lua), when one is being kept.
    if (key == "f9" or key == "f10") and not isRepeat then rm.mark(key == "f9" and "good" or "bad") end
    if key == "f8" then
      local name = not isRepeat and audio.setTyreTake((audio.tyreTake or 0) % #audio.TYRE_TAKES + 1)
      if name then tyreNote = { name = name, till = love.timer.getTime() + 2 } end
      return
    end
    -- Any key but pause cuts the look over the field short.
    if key ~= input.keyFor("pause") and key ~= input.fixedKeyFor("pause") then rm.skipIntro() end
  end
end

function love.keyreleased(key)
  input.release(key)
end

function love.textinput(t)
  if menu.textTaken() then return end
  if state.screen == "editor" then
    editor.textinput(t)
  elseif ui.editing then
    ui.textinput(t)
  else
    -- Cheat codes typed blind. In the menus a flame code waits for the next race.
    local effect = cheats.type(t)
    if effect then
      local label = cheats.apply(effect)
      if state.screen == "race" then
        rm.cheat(effect, label)
      else
        audio.play("select", 0.5)
      end
    end
  end
end

local function drivingByTouch()
  return state.screen == "race" and not rm.isPaused() and not rm.isFinished() and touch.shown()
end

-- Taps also arrive below as mouse events marked istouch, which is what works
-- the menus. A real mouse drives the on-screen controls like a single finger.
-- The touch controls are laid out in the safe area, so touches are moved into it.
local function safeTouch(x, y)
  local ox, oy, w, h = ui.safeArea(love.graphics.getDimensions())
  return x - ox, y - oy, w, h
end

function love.touchpressed(id, x, y)
  touch.active = true
  if state.screen == "race" then rm.skipIntro() end
  if drivingByTouch() then touch.pressed(id, safeTouch(x, y)) end
end

function love.touchmoved(id, x, y)
  touch.moved(id, safeTouch(x, y))
end

function love.touchreleased(id)
  touch.released(id)
end

function love.mousepressed(x, y, button, istouch)
  ui.mousepressed(x, y, button, istouch)
  if state.screen == "editor" then editor.mousepressed(x, y, button) end
  if state.screen == "race" and not istouch then rm.skipIntro() end
  if button == 1 and not istouch and drivingByTouch() then
    touch.pressed("mouse", safeTouch(x, y))
  end
end

function love.mousereleased(x, y, button, istouch)
  ui.mousereleased(x, y, button)
  if state.screen == "editor" then editor.mousereleased(x, y, button) end
  if button == 1 and not istouch then touch.released("mouse") end
end

function love.mousemoved(x, y, dx, dy, istouch)
  ui.mousemoved(x, y, dx, dy, istouch)
  if state.screen == "editor" then editor.mousemoved(x, y, dx, dy) end
  if not istouch then touch.moved("mouse", safeTouch(x, y)) end
end

function love.wheelmoved(x, y)
  if state.screen == "editor" then editor.wheelmoved(x, y) end
  if state.screen == "menu" then ui.wheelmoved(x, y) end
end

function love.gamepadpressed(joystick, button)
  touch.padUsed(joystick)
  if state.screen == "menu" and menu.takeButton(button, joystick) then return end
  input.gamepadPress(joystick, button)
  ui.gamepadpressed(button)
  -- Marks for the race log: R3 good, D-pad left bad, on buttons nothing else uses.
  if state.screen == "race" and (button == "rightstick" or button == "dpleft") and not input.actionOf(button) then
    rm.mark(button == "rightstick" and "good" or "bad", rm.padSlot(joystick))
  end
  if state.screen == "race" and button ~= input.buttonFor("pause") then rm.skipIntro() end
end

function love.gamepadreleased(joystick, button)
  input.gamepadRelease(joystick, button)
end

function love.gamepadaxis(joystick, axis, value)
  touch.padAxis(joystick, value)
end

-- Every joystick's buttons, a pad's too: a wheel's are read by number.
function love.joystickpressed(joystick, button)
  if state.screen == "menu" and menu.takeWheelButton(joystick, button) then return end
  wheel.pressed(joystick, button)
end

function love.joystickreleased(joystick, button)
  wheel.released(joystick, button)
end

function love.joystickadded(joystick)
  touch.padAdded(joystick)
end

-- Losing the pad mid-race pauses, so the car isn't left driving itself. With two
-- at a screen, that's either driver's pad.
function love.joystickremoved(joystick)
  local driving = touch.padRemoved(joystick) or wheel.uses(joystick)
  if not driving and not rm.usesPad(joystick) then return end
  if state.screen == "race" and rm.isRunning() and not rm.isFinished() and not rm.isPaused() then
    rm.setPaused(true)
    input.clear()
  end
end

function love.filedropped(file)
  -- In the editor a dropped file is a track to import; elsewhere, a song.
  if state.screen == "editor" then editor.filedropped(file) else radio.addFile(file) end
end

function love.focus(focused)
  if PHONE[love.system.getOS()] then
    if not focused and not away then
      away = love.audio.pause()
    elseif focused and away then
      love.audio.play(away)
      away = nil
    end
  end
  -- Coming back from a file manager: there may be new songs or tracks.
  if focused then
    radio.scan()
    catalog.refresh()
  end
  if not focused and state.screen == "race" and not rm.isFinished() and not rm.keepRunningUnfocused then
    rm.setPaused(true)
    input.clear()
  end
end
