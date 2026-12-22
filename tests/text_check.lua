-- One scene of `make text-check` (bin/text-check runs them all, a few at a time):
-- draws a scene from tests/visual.lua in every language and in stretched English,
-- with the focus on every row in turn so each hint shows, and prints what doesn't
-- fit, a line each, as "TEXT|words|scene|size|problem".
local state = require("src.state")
local ui = require("src.ui")
local text = require("src.text")
local watch = require("tests.text_watch")

local check = {}

-- What a race can say that a scene never gets to, with the longest things in it.
local BLANKS = { name = "SPEED_DEMON1", time = "1:23.456", lap = 20, place = 12, of = 128, votes = 1, n = 25,
  track = "HIGHLANDS", song = "PIT LANE", host = "relay.spppd.xyz", why = "connection refused", code = "K7MN2",
  online = 128, percent = 100, version = "10.10.10" }

local function keysOf(prefix)
  local keys = {}
  for key in pairs(text.lines("en")) do
    if key:sub(1, #prefix) == prefix then keys[#keys + 1] = key end
  end
  table.sort(keys)
  return keys
end

-- Messages shown one after the other in a scene, by scene: how each goes up.
local function toasts()
  local rm = require("src.race_manager")
  return "race.", function(line) rm.setToast(line, nil, 5) end
end
local function online()
  local network = require("src.network_manager")
  return "net.", function(line) network.status, network.message = "error", line end
end
local function account()
  return "account.", function(line) require("src.account").message = line end
end
local function editor()
  -- Only what it says that way: its other lines have places of their own.
  local said = {}
  for _, path in ipairs({ "src/editor.lua", "src/editor_map.lua" }) do
    for line in love.filesystem.lines(path) do
      if line:find("say(", 1, true) then
        for key in line:gmatch('t%("(editor%.%w+)"') do said[key] = true end
      end
    end
  end
  return "editor.", function(line) require("src.editor").say(line) end, said
end
-- What can end a race's connection, over the road.
local function lost()
  local rm = require("src.race_manager")
  return "", function(line) rm.setToast(text.upper(line), nil, 5) end,
    { ["net.lost"] = true, ["net.roomClosed"] = true, ["server.votedOut"] = true, ["server.removed"] = true,
      ["server.banned"] = true, ["server.placeGone"] = true }
end
local MESSAGES = { start = lost, editor = editor, trial = toasts, touch = toasts, onlinemenu = online, phoneonline = online, profile = account,
  phoneprofile = account }

function check.start(args)
  local scene
  for i, a in ipairs(args) do
    if a == "textcheck" then scene = args[i + 1] end
  end
  -- Nothing here asks a server for anything.
  local net = require("src.net_http")
  net.request, net.lookup = function() end, function() end

  -- The race behind the menus has no words in it, and takes most of the time.
  local rm = require("src.race_manager")
  local drawScene = rm.drawScene
  function rm.drawScene(w, h)
    if state.screen == "menu" then return love.graphics.clear(0.05, 0.05, 0.06) end
    drawScene(w, h)
  end

  watch.install()
  local visual = require("tests.visual")
  love.math.setRandomSeed(7)
  local ready = false
  visual.done = function() ready = true end
  -- A language with English left in it: a drawn line that has its own words there.
  local english, names = {}, {}
  for _, spec in ipairs(require("src.entities.garage")) do names[spec.name] = true end
  for key, line in pairs(text.lines("en")) do
    if type(line) == "string" and line:find("%a%a%a") then english[line] = english[line] or key end
  end
  visual.start({ "--visual", scene, "", os.getenv("SPPPD_FRAMES") or "12" })

  local w, h = love.graphics.getDimensions()
  local reported, found, drawn = {}, {}, {}
  local stillEnglish
  local function report(words)
    if words ~= "en" and words ~= "longer" then stillEnglish(words, drawn) end
    for _, item in ipairs(found) do
      local line = table.concat({ "TEXT", words, scene, w .. "x" .. h, watch.describe(item) }, "|")
      if not reported[line] then
        reported[line] = true
        print(line)
      end
    end
  end
  function stillEnglish(language, texts)
    local lines = text.lines(language)
    for _, item in ipairs(texts) do
      local key = not names[item.str] and english[item.str]
      if key and lines[key] and lines[key] ~= item.str and not watch.isLine(item.str) then
        found[#found + 1] = { problem = "english", str = item.str, key = key }
      end
    end
  end
  local function frames(n) for _ = 1, n do coroutine.yield() end end

  -- Each row in turn: its hint, and in a long list, the row itself.
  local function everyRow(words)
    local ids, before = {}, ui.focusId
    for _, f in ipairs(ui.focusables()) do ids[#ids + 1] = f.id end
    for _, id in ipairs(ids) do
      ui.usingMouse, ui.focusId, ui.focusMoved = false, id, true
      frames(2)
      report(words)
    end
    ui.focusId = before
  end

  local run = coroutine.wrap(function()
    local variants = {}
    for _, language in ipairs(text.LANGUAGES) do variants[#variants + 1] = { words = language, language = language } end
    variants[#variants + 1] = { words = "longer", language = "en", alter = watch.stretch }
    for _, v in ipairs(variants) do
      text.use(v.language)
      text.alter = v.alter
      -- Named as the race began, in the language before.
      local race = rm.race()
      if race and race.player and race.player.name ~= "P1" then race.player.name = text("hud.you") end
      frames(3)
      report(v.words)
      if state.screen == "menu" then
        local menu = require("src.menu")
        -- SETTINGS a tab at a time, any other screen once.
        for tab = 1, menu.screen == "settings" and #menu.settingsTabs() or 1 do
          if menu.screen == "settings" then menu.settingsTab = tab end
          frames(2)
          report(v.words)
          everyRow(v.words)
        end
      end
      if MESSAGES[scene] then
        local prefix, show, only = MESSAGES[scene]()
        for _, key in ipairs(keysOf(prefix)) do
          if not only or only[key] then
            show(text(key, BLANKS))
            frames(2)
            report(v.words)
          end
        end
        show("")
      end
    end
    local keys = {}
    for key in pairs(watch.seenKeys) do keys[#keys + 1] = key end
    print("SHOWN|" .. table.concat(keys, " "))
    print("DONE|" .. scene)
    io.stdout:flush()
    love.event.quit()
    while true do coroutine.yield() end
  end)

  local draw = love.draw
  love.draw = function()
    watch.begin()
    draw()
    found, drawn = watch.finish()
    if ready then run() end
  end
end

return check
