local h = require("tests.harness")
local touch = require("src.touch")
local input = require("src.input")
local settings = require("src.settings")
local ui = require("src.ui")
local tilt = require("src.tilt")

local SW, SH = 1280, 720
-- The middle of the stick's box, set by fresh().
local CX, CY

local function fresh(mode)
  input.clear()
  touch.reset()
  settings.touch = mode or "on"
  settings.autoGas = true
  settings.touchPedals = false
  settings.touchSteer = "stick"
  settings.gearbox = "auto"
  settings.touchSize = "medium"
  settings.touchFeel = "medium"
  local rest = touch.layout(SW, SH).rest
  CX, CY = rest.x, rest.y
  return { steer = 0, throttle = 0, brake = 0 }
end

local function apply()
  local t = { steer = 0, throttle = 0, brake = 0 }
  input.applyTo(t)
  touch.applyTo(t)
  return t
end

local function mediumStick()
  local before = settings.touchSize
  settings.touchSize = "medium"
  local r = touch.layout(SW, SH).radius
  settings.touchSize = before
  return r
end

local function button(action)
  for _, b in ipairs(touch.layout(SW, SH).buttons) do
    if b.action == action then return b end
  end
end

h.describe("touch", function()
  h.it("a phone starts on high effects, and a saved choice stands", function()
    ui.mobile = true
    love.filesystem.remove("settings.lua")
    settings.quality = "high"
    settings.load()
    h.assertEq(settings.quality, "high")
    settings.quality = "low"
    settings.save()
    settings.quality = "high"
    settings.load()
    h.assertEq(settings.quality, "low")
    settings.quality = "high"
    ui.mobile = false
    love.filesystem.remove("settings.lua")
  end)

  h.it("menus go up a size on a phone", function()
    h.assertEq(ui.scale(800, 360), 1)
    ui.mobile = true
    h.assertEq(ui.scale(800, 360), 1.5)
    ui.mobile = false
  end)

  h.it("the stick stays in its corner and the knob follows the thumb", function()
    fresh()
    local r = touch.layout(SW, SH).radius
    touch.pressed(1, CX, CY, SW, SH)
    h.assertEq(touch.stick.baseX, CX)
    h.assertEq(touch.stick.baseY, CY)
    h.assertEq(apply().steer, 0, "touching the middle doesn't steer")
    touch.moved(1, CX + r * 0.8, CY)
    h.assertTrue(apply().steer > 0.4, "right is right")
    touch.moved(1, CX - r * 0.8, CY)
    h.assertTrue(apply().steer < -0.4, "left is left")
    h.assertEq(touch.stick.baseX, CX, "the box didn't move")
    touch.released(1)
    h.assertEq(touch.stick, nil, "gone with the thumb")
  end)

  h.it("a thumb landing off centre in the box steers at once", function()
    fresh()
    local r = touch.layout(SW, SH).radius
    touch.pressed(1, CX + r, CY, SW, SH)
    h.assertEq(apply().steer, 1)
  end)

  h.it("a thumb away from the box doesn't take the stick", function()
    fresh()
    touch.pressed(1, 400, 300, SW, SH)
    h.assertEq(touch.stick, nil)
    h.assertEq(apply().steer, 0)
  end)

  h.it("steers gently around the centre and fully at the edge", function()
    fresh()
    local r = touch.layout(SW, SH).radius
    touch.pressed(1, CX, CY, SW, SH)
    touch.moved(1, CX + r * 0.25, CY)
    h.assertBetween(apply().steer, 0.01, 0.2, "a quarter of the way")
    touch.moved(1, CX + r, CY)
    h.assertEq(apply().steer, 1, "full lock")
  end)

  h.it("steering feel bends the stick's response, and full lock stays full lock", function()
    local r = touch.layout(SW, SH).radius
    local quarter, edge = {}, {}
    for _, feel in ipairs({ "low", "medium", "high" }) do
      fresh()
      settings.touchFeel = feel
      touch.pressed(1, CX, CY, SW, SH)
      touch.moved(1, CX + r * 0.25, CY)
      quarter[feel] = apply().steer
      touch.moved(1, CX + r, CY)
      edge[feel] = apply().steer
    end
    h.assertTrue(quarter.low < quarter.medium and quarter.medium < quarter.high,
      string.format("a quarter push: %.2f %.2f %.2f", quarter.low, quarter.medium, quarter.high))
    for feel, v in pairs(edge) do h.assertEq(v, 1, feel .. " full lock") end
    fresh()
  end)

  h.it("steering feel winds the arrows on slower or faster, and leaves keys alone", function()
    local dynamics = require("src.sim.dynamics")
    local garage = require("src.entities.garage")
    local function windOn(feel)
      fresh()
      settings.touchSteer = "buttons"
      settings.touchFeel = feel
      touch.pressed(1, 20, 300, SW, SH)
      local t = apply()
      local c = dynamics.new(garage[1], "arcade")
      for _ = 1, 6 do dynamics.step(c, t, 30, 0, 0, 1 / 60) end
      touch.released(1)
      return math.abs(c.steerInput), t.steerRate
    end
    local low, lowRate = windOn("low")
    local medium, mediumRate = windOn("medium")
    local high = windOn("high")
    h.assertTrue(low < medium and medium < high, string.format("after 0.1 s: %.3f %.3f %.3f", low, medium, high))
    h.assertEq(mediumRate, 1, "medium is as it was")
    h.assertTrue(lowRate < 1, "low winds on slower")
    fresh()
    h.assertEq(apply().steerRate, nil, "the stick and the keyboard don't use it")
  end)

  h.it("the box stays put when the thumb goes past the edge", function()
    fresh()
    local r = touch.layout(SW, SH).radius
    touch.pressed(1, CX, CY, SW, SH)
    touch.moved(1, CX + r * 3, CY - r * 3)
    h.assertEq(touch.stick.x, 1, "full lock, no further")
    h.assertEq(touch.stick.y, 1, "full gas, no further")
    h.assertEq(touch.stick.baseX, CX)
    h.assertEq(touch.stick.baseY, CY)
    touch.moved(1, CX, CY)
    h.assertEq(touch.stick.x, 0, "back in the middle is straight ahead")
  end)

  h.it("auto gas drives until the stick pulls down", function()
    fresh()
    local r = touch.layout(SW, SH).radius
    local t = apply()
    h.assertEq(t.throttle, 1, "no thumb on the stick yet")
    touch.pressed(1, CX, CY, SW, SH)
    touch.moved(1, CX, CY + r)
    t = apply()
    h.assertEq(t.brake, 1)
    h.assertEq(t.throttle, 0, "the brake lifts the gas, so the car can reverse")
  end)

  h.it("steering doesn't brake by accident", function()
    fresh()
    local r = touch.layout(SW, SH).radius
    touch.pressed(1, CX, CY, SW, SH)
    touch.moved(1, CX + r, CY + r * 0.2)
    local t = apply()
    h.assertEq(t.steer, 1)
    h.assertEq(t.brake, 0)
    h.assertEq(t.throttle, 1)
  end)

  h.it("full lock and full brake work together", function()
    fresh()
    local r = touch.layout(SW, SH).radius
    touch.pressed(1, CX, CY, SW, SH)
    touch.moved(1, CX - r, CY + r)
    local t = apply()
    h.assertEq(t.steer, -1)
    h.assertEq(t.brake, 1)
  end)

  h.it("with auto gas off the stick is the throttle too", function()
    fresh()
    settings.autoGas = false
    local r = touch.layout(SW, SH).radius
    h.assertEq(apply().throttle, 0, "no gas by itself")
    touch.pressed(1, CX, CY, SW, SH)
    touch.moved(1, CX, CY - r)
    h.assertEq(apply().throttle, 1)
    settings.autoGas = true
  end)

  h.it("a second finger on the left doesn't steal the stick", function()
    fresh()
    touch.pressed(1, CX, CY, SW, SH)
    touch.pressed(2, 400, 300, SW, SH)
    h.assertEq(touch.stick.id, 1)
    touch.released(2)
    h.assertTrue(touch.stick ~= nil, "still held")
  end)

  h.it("drift holds, and works alongside the stick", function()
    fresh()
    local r = touch.layout(SW, SH).radius
    local b = button("handbrake")
    touch.pressed(1, CX, CY, SW, SH)
    touch.moved(1, CX + r, CY)
    touch.pressed(2, b.x, b.y, SW, SH)
    local t = apply()
    h.assertTrue(t.handbrake, "drift held")
    h.assertEq(t.throttle, 1, "still on the gas, so the drift keeps going")
    h.assertEq(t.steer, 1, "and still steering")
    touch.released(2)
    h.assertTrue(not apply().handbrake, "released")
  end)

  h.it("only a real push on the stick revs at the lights, not auto gas", function()
    fresh()
    h.assertEq(touch.revs(), 0, "no thumb, no revs")
    touch.pressed(1, CX, CY, SW, SH)
    h.assertEq(touch.revs(), 0, "resting thumb")
    touch.moved(1, CX, CY - touch.stick.radius)
    h.assertEq(touch.revs(), 1, "full push")
    touch.reset()
  end)

  h.it("a tap shorter than one frame still fires boost", function()
    fresh()
    local b = button("boost")
    touch.pressed(1, b.x, b.y, SW, SH)
    touch.released(1)
    h.assertTrue(apply().boost, "tap fires")
    h.assertTrue(not apply().boost, "and only once")
  end)

  h.it("pause presses once, as it's touched", function()
    fresh()
    local b = button("pause")
    touch.pressed(1, b.x, b.y, SW, SH)
    h.assertTrue(input.consume("pause"), "pause")
    touch.released(1)
    h.assertTrue(not input.consume("pause"), "pause once")
  end)

  h.it("reset waits for the thumb to lift, and presses once", function()
    fresh()
    local b = button("respawn")
    touch.pressed(1, b.x, b.y, SW, SH)
    h.assertTrue(not input.consume("respawn"), "not while held")
    touch.released(1)
    h.assertTrue(input.consume("respawn"), "on the lift")
    h.assertTrue(not input.consume("respawn"), "once")
  end)

  h.it("sliding off reset lets it off, and sliding back on puts it back", function()
    fresh()
    local b = button("respawn")
    touch.pressed(1, b.x, b.y, SW, SH)
    touch.moved(1, b.x - b.r * 3, b.y + b.r * 3)
    touch.released(1)
    h.assertTrue(not input.consume("respawn"), "slid off")
    touch.pressed(1, b.x, b.y, SW, SH)
    touch.moved(1, b.x - b.r * 3, b.y + b.r * 3)
    touch.moved(1, b.x + 1, b.y)
    touch.released(1)
    h.assertTrue(input.consume("respawn"), "slid back on")
  end)

  h.it("a thumb near a button still hits it, and the nearest one wins", function()
    fresh()
    local b = button("boost")
    touch.pressed(1, b.x - b.r * 1.15, b.y, SW, SH)
    h.assertEq(touch.fingers[1], "boost")
    touch.released(1)
    local small = button("pause")
    touch.pressed(1, small.x + 2, small.y, SW, SH)
    h.assertEq(touch.fingers[1], "pause")
    touch.released(1)
  end)

  -- Every layout on desktop sizes and phones, 16:9 and 20:9, in LÖVE's units.
  -- With every steering, gas, gearbox and TOUCH SIZE choice.
  local function eachLayout(fn)
    local sizes = { { 640, 480 }, { 800, 360 }, { 1280, 720 }, { 2400, 1080 }, { 640, 360, true }, { 853, 384, true } }
    -- TILT as on a phone that has the sensor.
    tilt.fake = true
    for _, steer in ipairs({ "stick", "buttons", "tilt" }) do
      for _, gas in ipairs({ "auto", "buttons", "pedals" }) do
        for _, box in ipairs({ "auto", "manual" }) do
          for _, grow in ipairs({ "small", "medium", "large" }) do
            for _, size in ipairs(sizes) do
              settings.touchSteer, settings.autoGas, ui.mobile = steer, gas == "auto", size[3] or false
              settings.touchPedals = gas == "pedals"
              settings.gearbox, settings.touchSize = box, grow
              fn(touch.layout(size[1], size[2]), size[1], size[2],
                string.format("%s %s %s %s %dx%d", steer, gas, box, grow, size[1], size[2]))
            end
          end
        end
      end
    end
    settings.touchSteer, settings.autoGas, ui.mobile = "stick", true, false
    settings.gearbox, settings.touchSize, settings.touchPedals = "auto", "medium", false
    tilt.fake = nil
  end

  local function clearOf(b, x, y, w, h)
    return touch.apart(b, { x = x + w / 2, y = y + h / 2, hw = w / 2, hh = h / 2 })
  end

  -- As drawn: each ring's line is 2 units wide, half of it outside the radius.
  h.it("buttons don't overlap as drawn, rings and all", function()
    eachLayout(function(layout, _, _, name)
      local list, s = layout.buttons, layout.s
      for i = 1, #list do
        for j = i + 1, #list do
          local a, b = list[i], list[j]
          h.assertTrue(touch.apart(a, b, 2 * s), a.action .. " overlaps " .. b.action .. " on " .. name)
        end
      end
    end)
  end)

  h.it("as they come, the controls clash with nothing TOUCH LAYOUT checks", function()
    local editor = require("src.menus.touch_layout")
    local minimap, shown = settings.minimap, settings.touch
    -- Up, so the HUD makes room for them as it would in a race.
    settings.minimap, settings.touch = true, "on"
    eachLayout(function(layout, sw, sh, name)
      local clashes = {}
      for n in pairs(editor.clashes(layout, sw, sh)) do clashes[#clashes + 1] = n end
      table.sort(clashes)
      h.assertEq(table.concat(clashes, ","), "", name)
    end)
    settings.minimap, settings.touch = minimap, shown
  end)

  h.it("buttons stay off the dash and on the screen", function()
    eachLayout(function(layout, sw, sh, name)
      local s = layout.s
      local dw, dh = 112 * s, 44 * s
      local dx, dy = (sw - dw) / 2, sh - dh - 8 * s
      for _, b in ipairs(layout.buttons) do
        local hw, hh = touch.halfSize(b)
        h.assertTrue(clearOf(b, dx, dy, dw, dh), b.action .. " covers the dash on " .. name)
        h.assertTrue(b.x - hw >= 0 and b.x + hw <= sw and b.y - hh >= 0 and b.y + hh <= sh,
          b.action .. " off the screen on " .. name)
      end
    end)
  end)

  h.it("HORN starts hidden but keeps its place in the list, and a hidden button takes no thumb", function()
    fresh()
    settings.touchLayout = {}
    local list = touch.layout(SW, SH).buttons
    h.assertEq(list[5].action, "horn")
    h.assertTrue(list[5].hidden, "hidden as it comes")
    touch.pressed(1, list[5].x, list[5].y, SW, SH)
    h.assertTrue(touch.fingers[1] ~= "horn", "a thumb on it doesn't sound it")
    touch.released(1)
    settings.touchLayout = { horn = { hidden = false } }
    touch.pressed(1, list[5].x, list[5].y, SW, SH)
    h.assertEq(touch.fingers[1], "horn", "shown, it works")
    touch.released(1)
    settings.touchLayout = {}
  end)

  h.it("a moved control keeps its distance from its corner on another screen", function()
    fresh()
    local s = ui.scale(SW, SH)
    settings.touchLayout = { boost = { corner = "br", x = 100, y = 80 }, stick = { corner = "bl", x = 90, y = 70 } }
    local b = button("boost")
    h.assertEq(b.x, SW - 100 * s)
    h.assertEq(b.y, SH - 80 * s)
    local wide = touch.layout(2400, 1080)
    local s2 = ui.scale(2400, 1080)
    for _, w in ipairs(wide.buttons) do
      if w.action == "boost" then
        h.assertEq(w.x, 2400 - 100 * s2)
        h.assertEq(w.y, 1080 - 80 * s2)
      end
    end
    h.assertEq(touch.layout(SW, SH).rest.x, 90 * s, "the stick moves too")
    settings.touchLayout = {}
  end)

  h.it("a control's own size scales it, and it's kept on the screen", function()
    fresh()
    local before = button("handbrake").r
    settings.touchLayout = { handbrake = { k = 1.4 }, boost = { corner = "br", x = -50, y = -50 } }
    h.assertTrue(math.abs(button("handbrake").r - before * 1.4) < 1e-6, "DRIFT grows")
    local b = button("boost")
    h.assertTrue(b.x + b.r <= SW and b.y + b.r <= SH, "dragged past the corner, it stops at the edge")
    settings.touchLayout = {}
  end)

  h.it("with the arrows moved, a thumb on the left still steers to its side", function()
    fresh()
    settings.touchSteer = "buttons"
    local s = ui.scale(SW, SH)
    settings.touchLayout = { steerRight = { corner = "bl", x = 200, y = 46 } }
    local layout = touch.layout(SW, SH)
    h.assertTrue(math.abs(layout.divide - (42 * s + 200 * s) / 2) < 1e-6, "the line moves to between them")
    settings.touchLayout = {}
    settings.touchSteer = "stick"
  end)

  h.it("touch size makes the buttons bigger or smaller where they stand", function()
    fresh()
    local medium = button("boost")
    settings.touchSize = "large"
    local large = button("boost")
    settings.touchSize = "small"
    local small = button("boost")
    h.assertTrue(large.r > medium.r and small.r < medium.r, "radius follows the size")
    h.assertEq(large.x, medium.x)
    h.assertEq(large.y, medium.y)
    h.assertTrue(touch.layout(SW, SH).radius < mediumStick(), "the stick shrinks too")
    settings.touchSize = "medium"
  end)

  h.it("with buttons, a thumb anywhere on the left steers to its side", function()
    fresh()
    settings.touchSteer = "buttons"
    local layout = touch.layout(SW, SH)
    touch.pressed(1, 20, 300, SW, SH)
    h.assertEq(touch.stick, nil, "no stick")
    local t = { steer = 0, throttle = 0, brake = 0 }
    input.applyTo(t)
    touch.applyTo(t)
    h.assertEq(t.steer, -1)
    h.assertTrue(t.keyboard, "winds on like the arrow keys")
    h.assertEq(t.throttle, 1, "auto gas")
    touch.released(1)
    touch.pressed(1, layout.divide + 40, SH - 20, SW, SH)
    h.assertEq(apply().steer, 1)
    touch.released(1)
    h.assertEq(apply().steer, 0, "let go, straight")
  end)

  h.it("a steering thumb rocks across without lifting", function()
    fresh()
    settings.touchSteer = "buttons"
    local layout = touch.layout(SW, SH)
    touch.pressed(1, layout.divide - 30, SH - 40, SW, SH)
    h.assertEq(apply().steer, -1)
    touch.moved(1, layout.divide + 30, SH - 40)
    h.assertEq(apply().steer, 1)
    h.assertTrue(not input.isDown("steerLeft"), "left let go")
    touch.moved(1, layout.divide - 30, SH - 40)
    h.assertEq(apply().steer, -1)
    touch.released(1)
    h.assertEq(apply().steer, 0)
  end)

  h.it("two thumbs on one arrow: lifting one keeps it held", function()
    fresh()
    settings.touchSteer = "buttons"
    touch.pressed(1, 20, SH - 40, SW, SH)
    touch.pressed(2, 30, SH - 100, SW, SH)
    touch.released(1)
    h.assertEq(apply().steer, -1)
    touch.released(2)
    h.assertEq(apply().steer, 0)
  end)

  h.it("brake lifts auto gas and steering keeps working", function()
    fresh()
    settings.touchSteer = "buttons"
    local b = button("brake")
    touch.pressed(1, 20, SH - 40, SW, SH)
    touch.pressed(2, b.x, b.y, SW, SH)
    local t = apply()
    h.assertEq(t.brake, 1)
    h.assertEq(t.throttle, 0)
    h.assertEq(t.steer, -1)
    touch.released(2)
    h.assertEq(apply().throttle, 1)
    touch.reset()
    h.assertTrue(not input.isDown("steerLeft"), "reset lets go of steering")
  end)

  h.it("without auto gas, gas and brake share the bottom row like pedals", function()
    fresh()
    settings.touchSteer, settings.autoGas = "buttons", false
    local gas, brake, drift = button("throttle"), button("brake"), button("handbrake")
    h.assertTrue(math.abs(gas.y - brake.y) < gas.r, "side by side")
    h.assertTrue(drift.y < brake.y - brake.r, "drift goes up out of the way")
    touch.pressed(1, gas.x, gas.y, SW, SH)
    h.assertEq(apply().throttle, 1)
    touch.moved(1, brake.x + 3, brake.y - 4)
    local t = apply()
    h.assertEq(t.brake, 1, "a thumb slides across to the brake")
    h.assertEq(t.throttle, 0, "and lets go of the gas")
    touch.moved(1, gas.x, gas.y)
    t = apply()
    h.assertEq(t.throttle, 1, "and back")
    h.assertEq(t.brake, 0)
    touch.released(1)
    h.assertEq(apply().throttle, 0)
    touch.reset()
    settings.autoGas = true
  end)

  h.it("without auto gas the buttons get a gas pedal", function()
    fresh()
    settings.touchSteer, settings.autoGas = "buttons", false
    h.assertEq(apply().throttle, 0)
    local b = button("throttle")
    touch.pressed(1, b.x, b.y, SW, SH)
    h.assertEq(apply().throttle, 1)
    h.assertEq(touch.revs(), 0, "the gas button revs through the keyboard's own throttle")
    h.assertEq(input.throttle(), 1)
    touch.released(1)
    h.assertEq(apply().throttle, 0)
    settings.autoGas = true
  end)

  h.it("PEDALS: a tall gas on the edge, the brake beside it, whatever steers", function()
    for _, steer in ipairs({ "stick", "buttons", "tilt" }) do
      fresh()
      tilt.fake = true
      settings.touchSteer, settings.touchPedals = steer, true
      local gas, brake = button("throttle"), button("brake")
      h.assertTrue(gas and brake and gas.hw and brake.hw, "both pedals on " .. steer)
      h.assertTrue(gas.x > brake.x, "gas on the right on " .. steer)
      h.assertTrue(gas.hh > brake.hh, "gas is the tall one on " .. steer)
      h.assertTrue(brake.x > SW / 2, "brake on the right too on " .. steer)
      local count = 0
      for _, b in ipairs(touch.layout(SW, SH).buttons) do
        if b.action == "brake" or b.action == "throttle" then count = count + 1 end
      end
      h.assertEq(count, 2, "one of each on " .. steer)
      tilt.fake = nil
    end
    settings.touchPedals = false
  end)

  h.it("PEDALS: gas and brake alone, both at once across the gap, and a thumb slides", function()
    fresh()
    settings.touchSteer, settings.touchPedals = "buttons", true
    local gas, brake = button("throttle"), button("brake")
    h.assertEq(apply().throttle, 0, "no auto gas")
    touch.pressed(1, gas.x, gas.y - gas.hh * 0.8, SW, SH)
    local t = apply()
    h.assertEq(t.throttle, 1)
    h.assertEq(t.brake, 0)
    touch.released(1)
    touch.pressed(1, brake.x, brake.y, SW, SH)
    t = apply()
    h.assertEq(t.brake, 1)
    h.assertEq(t.throttle, 0)
    -- Across the gap, level with the brake.
    local gap = (brake.x + brake.hw + gas.x - gas.hw) / 2
    touch.moved(1, gap, brake.y)
    t = apply()
    h.assertEq(t.brake, 1, "both: brake")
    h.assertEq(t.throttle, 1, "both: gas")
    touch.moved(1, gas.x, brake.y)
    t = apply()
    h.assertEq(t.throttle, 1, "slid onto the gas")
    h.assertEq(t.brake, 0, "and off the brake")
    touch.moved(1, gas.x + 200, gas.y)
    h.assertEq(apply().throttle, 1, "sliding off the edge keeps the nearer pedal")
    touch.released(1)
    t = apply()
    h.assertEq(t.throttle, 0)
    h.assertEq(t.brake, 0)
    -- A thumb pressing down on the gap at once.
    touch.pressed(1, gap, brake.y, SW, SH)
    t = apply()
    h.assertTrue(t.throttle == 1 and t.brake == 1, "landing on the gap presses both")
    -- A second thumb on the gas, then the first lifts: the gas stays.
    touch.pressed(2, gas.x, gas.y, SW, SH)
    touch.released(1)
    t = apply()
    h.assertEq(t.throttle, 1, "the other thumb still holds the gas")
    h.assertEq(t.brake, 0)
    touch.released(2)
    h.assertEq(apply().throttle, 0)
    touch.reset()
    settings.touchPedals = false
  end)

  h.it("PEDALS: the arrows still steer, alongside the pedals", function()
    fresh()
    settings.touchSteer, settings.touchPedals = "buttons", true
    local gas, left = button("throttle"), button("steerLeft")
    touch.pressed(1, gas.x, gas.y, SW, SH)
    touch.pressed(2, left.x, left.y, SW, SH)
    h.assertTrue(input.isDown("steerLeft"), "steering left")
    h.assertEq(apply().throttle, 1, "on the gas")
    touch.reset()
    settings.touchPedals = false
  end)

  h.it("the lights are in the top row, and each tap switches them", function()
    fresh()
    for _, action in ipairs({ "lowBeam", "highBeam" }) do
      local b = button(action)
      h.assertTrue(b and not b.hidden, action .. " shows as it comes")
      h.assertTrue(b.y < SH / 4, action .. " up top")
      touch.pressed(1, b.x, b.y, SW, SH)
      h.assertTrue(input.consume(action), action .. " pressed")
      touch.released(1)
      h.assertTrue(touch.OPTIONAL[action], action .. " can be hidden")
    end
  end)

  h.it("the stick layout has no steering or pedal buttons", function()
    fresh()
    h.assertEq(button("steerLeft"), nil)
    h.assertEq(button("brake"), nil)
    h.assertEq(touch.layout(SW, SH).divide, nil)
  end)

  h.it("reset lets go of everything", function()
    fresh()
    local b = button("handbrake")
    touch.pressed(1, CX, CY, SW, SH)
    touch.pressed(2, b.x, b.y, SW, SH)
    touch.reset()
    h.assertEq(touch.stick, nil)
    h.assertTrue(not input.isDown("handbrake"), "not stuck on after a pause")
  end)

  h.it("stays out of the way until it's wanted", function()
    fresh("auto")
    touch.active = false
    h.assertTrue(not touch.shown(), "hidden on a desktop")
    local t = apply()
    h.assertEq(t.throttle, 0, "no auto gas for a keyboard player")
    touch.active = true
    h.assertTrue(touch.shown(), "appears after a touch")
    settings.touch = "off"
    h.assertTrue(not touch.shown(), "off means off")
    touch.active = false
    settings.touch = "auto"
  end)

  h.it("the automatic box has no shift buttons, and stays automatic", function()
    fresh()
    h.assertEq(button("shiftUp"), nil)
    h.assertEq(button("shiftDown"), nil)
    local t = { steer = 0, throttle = 0, brake = 0 }
    input.applyTo(t, false)
    touch.applyTo(t)
    h.assertTrue(not t.manual)
  end)

  h.it("the manual box gets DOWN on the left and UP on the right, a gear a tap", function()
    for _, steer in ipairs({ "stick", "buttons" }) do
      fresh()
      settings.touchSteer, settings.gearbox = steer, "manual"
      local up, down = button("shiftUp"), button("shiftDown")
      h.assertTrue(down.x < SW / 2 and up.x > SW / 2, "paddles on " .. steer)
      touch.pressed(1, down.x, down.y, SW, SH)
      h.assertEq(touch.stick, nil, "DOWN isn't the stick on " .. steer)
      touch.released(1)
      local t = { steer = 0, throttle = 0, brake = 0 }
      input.applyTo(t, true)
      touch.applyTo(t)
      h.assertTrue(t.manual, "the manual box stands on " .. steer)
      h.assertTrue(t.shiftDown and not t.shiftUp, "one tap, one gear down on " .. steer)
      h.assertEq(t.steer, 0, "and no steering")
      touch.pressed(1, up.x, up.y, SW, SH)
      touch.released(1)
      input.applyTo(t, true)
      touch.applyTo(t)
      h.assertTrue(t.shiftUp and not t.shiftDown, "one tap, one gear up on " .. steer)
      input.applyTo(t, true)
      h.assertTrue(not t.shiftUp, "and only once")
    end
    settings.gearbox = "auto"
  end)

  -- A pad that only does stick and triggers, the way an Android one reads.
  local function fakePad()
    return {
      isConnected = function() return true end,
      isGamepad = function() return true end,
      isVibrationSupported = function() return false end,
      getGamepadAxis = function() return 0 end,
    }
  end

  h.it("a pad's stick or trigger alone hands over from touch, and a touch takes back", function()
    fresh("auto")
    touch.active = true
    local pad = fakePad()
    touch.padAxis(pad, 0.1)
    h.assertTrue(touch.shown(), "a resting stick's drift doesn't count")
    touch.padAxis(pad, 0.8)
    h.assertTrue(not touch.shown(), "a trigger hands over")
    h.assertEq(input.gamepad, pad)
    h.assertTrue(input.padConnected())
    touch.active = true  -- what love.touchpressed does
    h.assertTrue(touch.shown(), "a touch brings them back")
    input.gamepad = nil
    touch.active = false
    settings.touch = "on"
  end)

  h.it("plugging a pad in hides touch, and pulling it out brings touch back on a phone", function()
    fresh("auto")
    local before = ui.mobile
    ui.mobile = true
    touch.active = true
    local pad = fakePad()
    touch.padAdded(pad)
    h.assertTrue(not touch.shown(), "hidden for the pad")
    h.assertTrue(touch.padRemoved(pad), "it was driving")
    h.assertEq(input.gamepad, nil)
    h.assertTrue(touch.shown(), "back without a touch")
    ui.mobile = before
    touch.active = false
    settings.touch = "on"
  end)

  h.it("touch size, opacity and steering feel are saved", function()
    fresh()
    settings.touchSize, settings.touchOpacity, settings.touchFeel = "large", 0.5, "high"
    settings.save()
    settings.touchSize, settings.touchOpacity, settings.touchFeel = "medium", 1, "medium"
    settings.load()
    h.assertEq(settings.touchSize, "large")
    h.assertEq(settings.touchOpacity, 0.5)
    h.assertEq(settings.touchFeel, "high")
    -- The visual tests read this file too, so it goes back to the defaults.
    settings.touch, settings.touchSize, settings.touchOpacity, settings.touchFeel = "auto", "medium", 1, "medium"
    settings.save()
  end)
end)

-- With touch controls up the car sits low in the middle, so the dash goes to the
-- top unless asked for the bottom, and what lives in the top middle moves under it.
h.describe("the dash with touch controls", function()
  local hud = require("src.hud")
  local function with(t, fn)
    local saved = {}
    for k, v in pairs(t) do saved[k], settings[k] = settings[k], v end
    local ok, err = pcall(fn)
    for k, v in pairs(saved) do settings[k] = v end
    if not ok then error(err, 0) end
  end

  h.it("phones steer with BUTTONS unless told otherwise", function()
    package.loaded["src.settings"] = nil
    local fresh = require("src.settings")
    package.loaded["src.settings"] = settings
    h.assertEq(fresh.touchSteer, "buttons")
  end)

  h.it("goes to the top middle, and the top middle moves down under it", function()
    with({ touch = "on", dashPlace = "top", dashStyle = "bar" }, function()
      local s = ui.scale(SW, SH)
      local x, y, w, dh = hud.dashBox(SW, SH, s)
      h.assertNear(x + w / 2, SW / 2, 1, "in the middle")
      h.assertTrue(y < SH * 0.2, "at the top")
      h.assertTrue(hud.topClear(SW, SH, s) >= y + dh, "pace notes start under it")
      local zone
      for _, z in ipairs(hud.keepOut(SW, SH)) do if z.name == "dash" then zone = z end end
      h.assertEq(zone.y, y, "the touch layout keeps clear of it there")
    end)
  end)

  h.it("BOTTOM puts it back, and without touch it's bottom right", function()
    local s = ui.scale(SW, SH)
    with({ touch = "on", dashPlace = "bottom" }, function()
      local _, y, _, dh = hud.dashBox(SW, SH, s)
      h.assertTrue(y + dh > SH * 0.8, "at the bottom")
      h.assertEq(hud.topClear(SW, SH, s), 8 * s)
    end)
    with({ touch = "off" }, function()
      local x, y = hud.dashBox(SW, SH, s)
      h.assertTrue(x > SW / 2 and y > SH / 2, "bottom right")
    end)
  end)

  h.it("ROUND is a dial as wide as it's tall", function()
    with({ touch = "on", dashStyle = "round" }, function()
      local _, _, w, dh = hud.dashBox(SW, SH, ui.scale(SW, SH))
      h.assertEq(w, dh)
    end)
  end)
end)
