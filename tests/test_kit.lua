local h = require("tests.harness")
local fake = require("tests.fake_graphics")
local ui = require("src.ui")
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")

local function fresh(mobile)
  ui.press, ui.down, ui.clicked, ui.nav = nil, false, false, {}
  ui.focus, ui.focusId, ui.blocked = {}, nil, 0
  ui.usingMouse, ui.usingTouch = false, false
  ui.mobile = mobile or false
  ui.newScreen()
  ui.endFrame()
  kit.scrollTop("list")
end

-- One frame of fn, as love.draw runs one, then the frame ends.
local function frame(fn)
  love.graphics.push()
  love.graphics.origin()
  fn()
  love.graphics.pop()
  ui.endFrame()
  ui.played = nil
end

local function key(nav)
  ui.nav[nav] = true
  ui.usingMouse = false
end

local function press(x, y)
  ui.mousemoved(x, y, 0, 0, true)
  ui.mousepressed(x, y, 1, true)
end

local function move(x, y)
  ui.mousemoved(x, y, 0, 0, true)
end

local function lift(x, y)
  ui.mousemoved(x, y, 0, 0, true)
  ui.mousereleased(x, y, 1)
end

-- Four buttons, two by two, 100 square with 20 between: A B over C D.
local function grid(log)
  for i, name in ipairs({ "A", "B", "C", "D" }) do
    local x = ((i - 1) % 2) * 120
    local y = math.floor((i - 1) / 2) * 120
    if kit.button(name, name, x, y, 100, 100, 1, { default = name == "A" }) then log[#log + 1] = name end
  end
end

h.describe("design kit", function()
  h.it("with keys, the focus starts where the screen says", function()
    fake.around(function()
      fresh()
      local log = {}
      frame(function() grid(log) end)
      h.assertEq(ui.focusId, "A")
    end)
  end)

  h.it("after a finger, the first key shows the focus where it starts, and moves nothing", function()
    fake.around(function()
      fresh()
      ui.usingMouse, ui.usingTouch = true, true
      local log = {}
      frame(function() grid(log) end)
      h.assertEq(ui.focusId, nil, "nothing focused under a finger")
      key("down")
      frame(function() grid(log) end)
      h.assertEq(ui.focusId, "A")
    end)
  end)

  h.it("keys move the focus to the nearest thing that way", function()
    fake.around(function()
      fresh()
      local log = {}
      frame(function() grid(log) end)
      ui.setFocus("A")
      key("down")
      frame(function() grid(log) end)
      h.assertEq(ui.focusId, "C")
      key("right")
      frame(function() grid(log) end)
      h.assertEq(ui.focusId, "D")
      key("up")
      frame(function() grid(log) end)
      h.assertEq(ui.focusId, "B")
      key("ok")
      frame(function() grid(log) end)
      h.assertEq(table.concat(log, ","), "B")
    end)
  end)

  h.it("a key with nothing that way leaves the focus where it is", function()
    fake.around(function()
      fresh()
      local log = {}
      frame(function() grid(log) end)
      ui.setFocus("A")
      key("left")
      frame(function() grid(log) end)
      h.assertEq(ui.focusId, "A")
    end)
  end)

  h.it("a row with choices keeps left and right to change its value", function()
    fake.around(function()
      fresh()
      local index = 1
      local function draw()
        kit.option("pick", 0, 0, 400, 30, 1, { kind = "choice", label = "PICK", choices = { "ONE", "TWO", "THREE" },
          index = function() return index end, set = function(i) index = i end })
        kit.button("below", "BELOW", 0, 40, 400, 30, 1)
        kit.button("beside", "BESIDE", 420, 0, 100, 30, 1)
      end
      frame(draw)
      ui.setFocus("pick")
      key("right")
      frame(draw)
      h.assertEq(index, 2)
      h.assertEq(ui.focusId, "pick")
      key("left")
      frame(draw)
      h.assertEq(index, 1)
      key("down")
      frame(draw)
      h.assertEq(ui.focusId, "below")
    end)
  end)

  h.it("a tap on a choice picks it, and a tap beside the choices steps on", function()
    fake.around(function()
      fresh()
      local index = 1
      local function draw()
        kit.option("pick", 0, 0, 600, 30, 1, { kind = "choice", label = "PICK", choices = { "A", "B", "C" },
          index = function() return index end, set = function(i) index = i end })
      end
      frame(draw)
      -- The control fills the right part; its third choice is at the far right.
      press(590, 15)
      frame(draw)
      lift(590, 15)
      frame(draw)
      h.assertEq(index, 3)
      press(20, 15)
      frame(draw)
      lift(20, 15)
      frame(draw)
      h.assertEq(index, 1, "the row's label steps on, wrapping round")
    end)
  end)

  h.it("a drag in a scrolling list scrolls it and fires nothing", function()
    fake.around(function()
      fresh(true)
      local log = {}
      local function draw()
        kit.scroll("list", 0, 0, 300, 100, 1, function(x, y, w)
          for i = 1, 10 do
            if kit.listRow("row" .. i, "ROW " .. i, nil, x, y + (i - 1) * 44, w, 44, 1) then log[#log + 1] = i end
          end
          return 440
        end)
      end
      frame(draw)
      press(100, 20)
      frame(draw)
      move(100, 0)
      frame(draw)
      move(100, -60)
      frame(draw)
      lift(100, -60)
      frame(draw)
      h.assertEq(#log, 0, "the drag fired a row")
      -- Now scrolled 80 down: a tap at 20 lands on row 3 (80 + 20 = 100, rows 44 tall).
      press(100, 20)
      frame(draw)
      lift(100, 20)
      frame(draw)
      h.assertEq(table.concat(log, ","), "3")
    end)
  end)

  h.it("a small wobble in a scrolling list still taps", function()
    fake.around(function()
      fresh(true)
      local log = {}
      local function draw()
        kit.scroll("list", 0, 0, 300, 100, 1, function(x, y, w)
          for i = 1, 10 do
            if kit.listRow("row" .. i, "ROW " .. i, nil, x, y + (i - 1) * 44, w, 44, 1) then log[#log + 1] = i end
          end
          return 440
        end)
      end
      frame(draw)
      press(100, 20)
      frame(draw)
      move(104, 24)
      frame(draw)
      lift(104, 24)
      frame(draw)
      h.assertEq(table.concat(log, ","), "1")
    end)
  end)

  h.it("rows scrolled out of a list's window can't be pressed", function()
    fake.around(function()
      fresh(true)
      local log = {}
      local function draw()
        kit.scroll("list", 0, 0, 300, 100, 1, function(x, y, w)
          for i = 1, 10 do
            if kit.listRow("row" .. i, "ROW " .. i, nil, x, y + (i - 1) * 44, w, 44, 1) then log[#log + 1] = i end
          end
          return 440
        end)
      end
      frame(draw)
      -- Row 3 is drawn at 88 to 132, half under the window's foot at 100.
      press(100, 120)
      frame(draw)
      lift(100, 120)
      frame(draw)
      h.assertEq(#log, 0)
    end)
  end)

  h.it("the keys scroll a list to the row they focus", function()
    fake.around(function()
      fresh()
      local scrolledTo = 0
      local function draw()
        scrolledTo = kit.scroll("list", 0, 0, 300, 100, 1, function(x, y, w)
          for i = 1, 10 do kit.listRow("row" .. i, "ROW " .. i, nil, x, y + (i - 1) * 44, w, 44, 1) end
          return 440
        end)
      end
      frame(draw)
      ui.setFocus("row1")
      for _ = 1, 5 do
        key("down")
        frame(draw)
      end
      frame(draw)
      h.assertEq(ui.focusId, "row6")
      -- Row 6 runs 220 to 264: the window's foot is at least there.
      h.assertTrue(scrolledTo + 100 >= 264, "row 6 still out of view, scrolled to " .. scrolledTo)
    end)
  end)

  h.it("a sheet's widgets take the press, and what's under it doesn't", function()
    fake.around(function()
      fresh()
      local log = {}
      local function draw()
        ui.block()
        if kit.button("under", "UNDER", 0, 0, 200, 200, 1) then log[#log + 1] = "under" end
        ui.unblock()
        if kit.button("sheet", "SHEET", 50, 50, 50, 50, 1) then log[#log + 1] = "sheet" end
      end
      frame(draw)
      press(10, 10)
      frame(draw)
      lift(10, 10)
      frame(draw)
      h.assertEq(#log, 0, "the button under the sheet fired")
      press(60, 60)
      frame(draw)
      lift(60, 60)
      frame(draw)
      h.assertEq(table.concat(log, ","), "sheet")
      key("down")
      frame(draw)
      h.assertEq(ui.focusId, "sheet", "the keys only reach the sheet")
    end)
  end)

  h.it("a swipe or an arrow turns a carousel", function()
    fake.around(function()
      fresh(true)
      local index = 1
      local function draw()
        local got = kit.carousel("cars", 5, index, 0, 0, 400, 200, 1, function() end)
        if got then index = got end
      end
      frame(draw)
      press(250, 100)
      frame(draw)
      move(200, 100)
      frame(draw)
      move(120, 100)
      frame(draw)
      lift(120, 100)
      frame(draw)
      h.assertEq(index, 2, "a swipe left brings the next one")
      press(10, 100)
      frame(draw)
      lift(10, 100)
      frame(draw)
      h.assertEq(index, 1, "< brings the one before")
      press(10, 100)
      frame(draw)
      lift(10, 100)
      frame(draw)
      h.assertEq(index, 5, "and wraps round")
    end)
  end)

  h.it("the shoulder buttons change tab from anywhere", function()
    fake.around(function()
      fresh()
      local tab = 1
      local function draw()
        local _, out = kit.header("head", 0, 0, 800, 1, { title = "SETTINGS", tabs = { "ONE", "TWO", "THREE" }, tab = tab })
        if out.tab then tab = out.tab end
        kit.button("x", "X", 0, 100, 100, 30, 1)
      end
      frame(draw)
      ui.setFocus("x")
      key("nextTab")
      frame(draw)
      h.assertEq(tab, 2)
      key("prevTab")
      frame(draw)
      key("prevTab")
      frame(draw)
      h.assertEq(tab, 3)
    end)
  end)

  h.it("on a phone, what a finger presses is at least the platforms' minimum", function()
    fake.around(function()
      for _, size in ipairs({ { 853, 384 }, { 852, 393 }, { 667, 375 }, { 1024, 768 } }) do
        fresh(true)
        local s = ui.scale(size[1], size[2])
        for name, height in pairs({ row = theme.rowH(s), button = theme.buttonH(s), tab = theme.tabH(s),
          header = theme.headerH(s) - 2 * s }) do
          h.assertTrue(height >= theme.TOUCH, name .. " is " .. height .. " at " .. size[1] .. "x" .. size[2])
        end
        for role in pairs(theme.type) do
          h.assertTrue(theme.textSize(role, s) >= theme.type[role].min, role .. " too small")
        end
      end
    end)
  end)

  h.it("a slider follows a finger along it", function()
    fake.around(function()
      fresh(true)
      local v = 0
      local function draw()
        kit.option("vol", 0, 0, 600, 44, 1, { kind = "slider", label = "VOLUME", min = 0, max = 10,
          get = function() return v end, set = function(n) v = n end })
      end
      frame(draw)
      -- The track runs from the control's left edge to 40 + 8 short of the right.
      press(600 - 8 - 210 + 2, 22)
      frame(draw)
      h.assertEq(v, 0)
      move(600 - 8 - 40 - 8, 22)
      frame(draw)
      move(600 - 8 - 40 - 8 - 1, 22)
      frame(draw)
      lift(600 - 8 - 40 - 8 - 1, 22)
      frame(draw)
      h.assertEq(v, 10)
    end)
  end)
end)

-- Every menu screen, drawn at phone sizes into the stand-in, with the pictures
-- (cars, outlines, the race behind) left out: what a finger can press.
h.describe("menu screens", function()
  local menu = require("src.menu")
  local settings = require("src.settings")
  local common = require("src.menus.common")
  local minimap = require("src.minimap")
  local rm = require("src.race_manager")
  local network = require("src.network_manager")

  local function withStubs(fn)
    local touchDraw = require("src.touch").drawLayout
    require("src.touch").drawLayout = function() end
    local art, arts = require("src.menus.art"), {}
    for k, f in pairs(art) do arts[k], art[k] = f, function() end end
    local car, outline, city, scene, card = common.car, minimap.drawOutline, minimap.drawCity, rm.drawScene,
      common.carStats
    common.car, minimap.drawOutline, minimap.drawCity, rm.drawScene = function() end, function() end,
      function() end, function() end
    common.carStats = function() return 0 end
    local saved = { mode = settings.mode, seen = settings.seenOnlineNotes, screen = menu.screen }
    settings.seenOnlineNotes = true
    local ok, err = pcall(fn)
    common.car, minimap.drawOutline, minimap.drawCity, rm.drawScene, common.carStats = car, outline, city, scene, card
    require("src.touch").drawLayout = touchDraw
    for k, f in pairs(arts) do art[k] = f end
    settings.mode, settings.seenOnlineNotes = saved.mode, saved.seen
    menu.screen = saved.screen
    fresh()
    if not ok then error(err, 0) end
  end

  local SCREENS = { "main", "play", "setup", "settings", "keys", "pad", "buttons", "online", "host", "profile", "tracks",
    "mytracks", "board", "rankings", "changelog", "credits", "touchlayout" }

  h.it("on a phone, everything a finger presses is at least the platforms' minimum, on the screen", function()
    for _, size in ipairs({ { 853, 384 }, { 852, 393 }, { 667, 375 } }) do
      local sw, sh = size[1], size[2]
      fake.around(function()
        withStubs(function()
          for _, screen in ipairs(SCREENS) do
            for _, mode in ipairs(screen == "setup" and require("src.modes").ORDER or { "race" }) do
              fresh(true)
              settings.mode = mode
              menu.screen = screen
              ui.newScreen()
              for _ = 1, 2 do
                menu.draw(sw, sh)
                ui.endFrame()
              end
              local where = string.format("%s %s %dx%d", screen, mode, sw, sh)
              local count = 0
              for _, f in ipairs(ui.focusables()) do
                count = count + 1
                h.assertTrue(f.h >= theme.TOUCH - 0.5, where .. ": " .. f.id .. " is " .. f.h .. " tall")
                h.assertTrue(f.w >= theme.TOUCH - 0.5, where .. ": " .. f.id .. " is " .. f.w .. " wide")
                if not f.scroll then
                  h.assertTrue(f.x >= -0.5 and f.x + f.w <= sw + 0.5 and f.y >= -0.5 and f.y + f.h <= sh + 0.5,
                    where .. ": " .. f.id .. " is off the screen")
                end
              end
              if screen ~= "buttons" and screen ~= "changelog" and screen ~= "credits" and screen ~= "rankings"
                and screen ~= "mytracks" then
                h.assertTrue(count > 0, where .. ": nothing to press")
              end
            end
          end
        end)
      end, sw, sh)
    end
  end)

  h.it("race setup keeps START on the screen, whatever the mode", function()
    fake.around(function()
      withStubs(function()
        for _, mode in ipairs({ "race", "trial", "freestyle" }) do
          fresh(true)
          settings.mode = mode
          menu.screen = "setup"
          menu.draw(853, 384)
          ui.endFrame()
          local start
          for _, f in ipairs(ui.focusables()) do
            if f.id == "setup/go" then start = f end
          end
          h.assertTrue(start ~= nil, mode .. ": no START")
          h.assertTrue(start.y + start.h <= 384, mode .. ": START is off the screen")
        end
      end)
    end, 853, 384)
  end)

  h.it("race setup on a computer keeps its layout, whatever the screen and with a pad or without", function()
    local input = require("src.input")
    local gamepads, players = input.gamepads, settings.players
    local pad = { isConnected = function() return true end, getID = function() return 99 end,
      getName = function() return "Xbox Wireless Controller" end }
    local ok, err = pcall(function()
      for _, size in ipairs({ { 1920, 1200 }, { 1920, 1080 }, { 1920, 1040 }, { 1366, 768 }, { 1280, 720 }, { 640, 480 } }) do
        local sw, sh = size[1], size[2]
        fake.around(function()
          withStubs(function()
            for _, mode in ipairs(require("src.modes").ORDER) do
              for _, pads in ipairs({ {}, { pad } }) do
                for count = 1, 2 do
                  fresh(false)
                  input.gamepads = function() return pads end
                  settings.mode, settings.players, menu.screen = mode, count, "setup"
                  for _ = 1, 2 do
                    menu.draw(sw, sh)
                    ui.endFrame()
                  end
                  local at = {}
                  for _, f in ipairs(ui.focusables()) do at[f.id] = f end
                  local where = string.format("%s %dx%d, %d pads, %d players", mode, sw, sh, #pads, count)
                  local car, track, go = at["setup/car"], at["setup/track"], at["setup/go"]
                  h.assertTrue(car and track and go, where .. ": a part is missing")
                  h.assertTrue(track.x > car.x, where .. ": the track is beside the car")
                  h.assertTrue(car.h >= 120 * ui.scale(sw, sh), where .. ": the car's card is " .. car.h .. " tall")
                  h.assertTrue(go.y + go.h <= sh, where .. ": START is off the screen")
                end
              end
            end
          end)
        end, sw, sh)
      end
    end)
    input.gamepads, settings.players = gamepads, players
    if not ok then error(err, 0) end
  end)

  h.it("race setup: L1 and R1 jump between the rows, the car, the track and START", function()
    for _, size in ipairs({ { 853, 384 }, { 1280, 800 } }) do
      local sw, sh = size[1], size[2]
      fake.around(function()
        withStubs(function()
          fresh(true)
          settings.mode = "race"
          menu.screen = "setup"
          ui.newScreen()
          menu.draw(sw, sh)
          ui.endFrame()
          local function where(id)
            if id == "setup/car" or id == "setup/track" or id == "setup/go" then return id end
            return id and id:find("^setup/") and "rows" or tostring(id)
          end
          local seen, order = {}, {}
          for _ = 1, 4 do
            ui.nav.nextTab = true
            menu.draw(sw, sh)
            ui.endFrame()
            menu.draw(sw, sh)
            ui.endFrame()
            local at = where(ui.focusId)
            seen[at] = true
            order[#order + 1] = at
          end
          local tag = sw .. "x" .. sh .. " " .. table.concat(order, ", ")
          for _, part in ipairs({ "rows", "setup/car", "setup/track", "setup/go" }) do
            h.assertTrue(seen[part], tag .. ": never reached " .. part)
          end
          -- Round again to the first, and back with L1.
          ui.nav.nextTab = true
          menu.draw(sw, sh)
          ui.endFrame()
          h.assertEq(where(ui.focusId), order[1], tag .. ": wraps round")
          ui.nav.prevTab = true
          menu.draw(sw, sh)
          ui.endFrame()
          h.assertEq(where(ui.focusId), order[4], tag .. ": L1 goes back")
        end)
      end, sw, sh)
    end
  end)

  h.it("BACK on a screen goes where it went before", function()
    fake.around(function()
      withStubs(function()
        for screen, up in pairs({ setup = "play", play = "main", host = "online", keys = "settings", pad = "settings",
          rankings = "online", changelog = "main" }) do
          fresh(true)
          menu.screen = screen
          ui.nav.back = true
          menu.draw(853, 384)
          ui.endFrame()
          h.assertEq(menu.screen, up, screen)
        end
        network.disconnect()
      end)
    end, 853, 384)
  end)

  -- TOUCH LAYOUT at the A04's size, from SETTINGS.
  local W, H = 853, 384
  local touch = require("src.touch")
  local editor = require("src.menus.touch_layout")

  local function draw()
    menu.draw(W, H)
    ui.endFrame()
  end

  local function tapOn(id)
    for _, f in ipairs(ui.focusables()) do
      if f.id == id then
        press(f.x + f.w / 2, f.y + f.h / 2)
        draw()
        lift(f.x + f.w / 2, f.y + f.h / 2)
        draw()
        return
      end
    end
    error("nothing drawn as " .. id)
  end

  local function dragBoost(dx, dy)
    local b
    for _, c in ipairs(touch.layout(W, H, editor.draft).buttons) do
      if c.action == "boost" then b = c end
    end
    press(b.x, b.y)
    draw()
    for i = 1, 4 do
      move(b.x + dx * i / 4, b.y + dy * i / 4)
      draw()
    end
    lift(b.x + dx, b.y + dy)
    draw()
    return b
  end

  local function opened(fn)
    fake.around(function()
      withStubs(function()
        fresh(true)
        local saved = { layout = settings.touchLayout, touch = settings.touch, size = settings.touchSize,
          steer = settings.touchSteer }
        -- The stick: on BUTTONS the drags below would land on BRAKE.
        settings.touchLayout, settings.touch, settings.touchSize, settings.touchSteer = {}, "on", "medium", "stick"
        local save = settings.save
        settings.save = function() end
        local ok, err = pcall(function()
          menu.screen = "settings"
          menu.openTouchLayout()
          draw()
          fn()
        end)
        settings.save = save
        settings.touchLayout, settings.touch, settings.touchSize = saved.layout, saved.touch, saved.size
        settings.touchSteer = saved.steer
        if not ok then error(err, 0) end
      end)
    end, W, H)
  end

  h.it("TOUCH LAYOUT: a dragged control is saved where it was put, from its corner", function()
    opened(function()
      local b = dragBoost(-200, -120)
      h.assertEq(editor.selected, "boost", "dragging it picks it")
      tapOn("touchlayout/save")
      h.assertTrue(settings.touchLayout.boost ~= nil, "saved")
      local moved
      for _, c in ipairs(touch.layout(W, H).buttons) do
        if c.action == "boost" then moved = c end
      end
      h.assertTrue(math.abs(moved.x - (b.x - 200)) < 0.01 and math.abs(moved.y - (b.y - 120)) < 0.01,
        "a race puts it where the finger left it")
      h.assertEq(menu.screen, "settings", "SAVE goes back to SETTINGS")
      h.assertEq(menu.settingsTab, menu.CONTROLS_TAB, "on CONTROLS")
    end)
  end)

  h.it("TOUCH LAYOUT: CANCEL keeps the layout and the size as they were", function()
    opened(function()
      dragBoost(-60, -40)
      settings.touchSize = "large"
      tapOn("touchlayout/cancel")
      h.assertTrue(next(settings.touchLayout) == nil, "nothing moved")
      h.assertEq(settings.touchSize, "medium")
      h.assertEq(menu.screen, "settings")
    end)
  end)

  h.it("TOUCH LAYOUT: a control dragged onto another can't be saved until it's moved off", function()
    opened(function()
      local drift
      for _, c in ipairs(touch.layout(W, H, editor.draft).buttons) do
        if c.action == "handbrake" then drift = c end
      end
      local b = dragBoost(0, 0)
      dragBoost(drift.x - b.x, drift.y - b.y)
      h.assertTrue(editor.clashes(touch.layout(W, H, editor.draft), W, H).boost, "BOOST is marked")
      tapOn("touchlayout/save")
      h.assertEq(menu.screen, "touchlayout", "SAVE does nothing")
      h.assertEq(editor.selected, "boost", "and a tap on it lands on nothing under it")
      tapOn("touchlayout/reset")
      h.assertTrue(next(editor.clashes(touch.layout(W, H, editor.draft), W, H)) == nil, "RESET clears it")
      tapOn("touchlayout/save")
      h.assertEq(menu.screen, "settings")
    end)
  end)

  h.it("back on the main menu asks before quitting, and an iPhone never quits", function()
    local main = require("src.menus.main")
    local getOS = love.system.getOS
    fake.around(function()
      withStubs(function()
        fresh(true)
        menu.screen = "main"
        main.quitting = false
        ui.nav.back = true
        draw()
        h.assertTrue(main.quitting, "Android's back asks QUIT SPPPD?")
        ui.nav.back = true
        draw()
        h.assertTrue(not main.quitting, "and back again stays")
        love.system.getOS = function() return "iOS" end
        ui.nav.back = true
        draw()
        h.assertTrue(not main.quitting, "an iPhone has nothing to quit")
        local actions = 0
        for _, f in ipairs(ui.focusables()) do
          if f.id == "main/quit" then actions = actions + 1 end
        end
        h.assertEq(actions, 0, "and no QUIT button")
      end)
    end, W, H)
    love.system.getOS = getOS
  end)
end)


-- Eased looks: a value follows its target, and only the picture moves.
h.describe("motion", function()
  local motion = require("src.ui.motion")
  local function withDelta(dt, fn)
    local get = love.timer.getDelta
    love.timer.getDelta = function() return dt end
    local ok, err = pcall(fn)
    love.timer.getDelta = get
    if not ok then error(err, 0) end
  end

  h.it("starts at its target, then eases towards a new one", function()
    withDelta(1 / 60, function()
      h.assertEq(motion.to("t:a", 1, 20), 1, "new: at its target")
      local v = motion.to("t:a", 0, 20)
      h.assertTrue(v > 0 and v < 1, "part way: " .. v)
      for _ = 1, 60 do v = motion.to("t:a", 0, 20) end
      h.assertEq(v, 0, "there in the end")
    end)
  end)

  h.it("with no time passing it's simply there", function()
    withDelta(0, function()
      motion.to("t:b", 0, 20)
      h.assertEq(motion.to("t:b", 1, 20), 1)
    end)
  end)

  h.it("forgets what wasn't drawn in a frame", function()
    withDelta(1 / 60, function()
      motion.to("t:c", 0, 20)
      motion.endFrame()
      motion.endFrame()
      h.assertEq(motion.to("t:c", 1, 20), 1, "comes back at its target")
    end)
  end)

  h.it("a pressed button still fires where it is", function()
    fake.around(function()
      withDelta(1 / 60, function()
        fresh()
        local fired
        for _ = 1, 3 do
          frame(function() fired = kit.button("t/b", "GO", 10, 10, 100, 30, 1) or fired end)
          if not ui.down then ui.mousepressed(60, 25, 1, false) end
        end
        ui.mousereleased(60, 25, 1)
        frame(function() fired = kit.button("t/b", "GO", 10, 10, 100, 30, 1) or fired end)
        h.assertTrue(fired, "fired on the lift")
      end)
    end)
  end)
end)
