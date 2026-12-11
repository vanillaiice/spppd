-- A bench for looking at the car effects without having to earn them: `make fx`,
-- or `love . --visual fx`. Freestyle on the lot (SPPPD_TRACK for a track, SPPPD_CAR
-- for the car, SPPPD_AGE to open with the fire held), driven as usual, with a panel over it that sets the effects off and
-- tunes the top-gear fire while it burns. F6 writes the tuned numbers out, to be
-- copied into car_view's BLAZE table.
local state = require("src.state")
local rm = require("src.race_manager")
local catalog = require("src.tracks.catalog")
local garage = require("src.entities.garage")
local car_view = require("src.render.car_view")
local vfx = require("src.vfx_manager")

local bench = {}

local B = car_view.BLAZE
local PANEL_W, ROW, PAD = 330, 19, 10
local INK = { 0.92, 0.94, 0.97 }
local DIM = { 0.62, 0.66, 0.72 }
local LIT = { 1, 0.62, 0.2 }
local BAR = { 0.22, 0.25, 0.3 }
local TIMES = { "day", "dusk", "night", "midnight" }
local SPEEDS = { 1, 0.25, 0.1, 0 }

local carIndex, timeIndex, speedIndex = 1, 1, 1
local hold = false
local holdAge = 1
local page = 1
local shown = true
local dragging
local font
local saved = ""
local rows = {}  -- the rows on screen this frame, for the mouse: { x, y, w, h, row }

-- The numbers as they started, for F5.
local function copy(t)
  local out = {}
  for k, v in pairs(t) do out[k] = type(v) == "table" and copy(v) or v end
  return out
end
local original = copy(B)

local function player()
  local race = rm.race()
  return race and race.player
end

local function start()
  local id = os.getenv("SPPPD_TRACK")
  rm.start({
    mode = "freestyle", entry = id and catalog.find(id) or nil, spec = garage[carIndex],
    laps = 1, opponents = 0, time = TIMES[timeIndex], startDelay = 0.2, seed = 3,
  })
  state.screen = "race"
end

-- Keeps the stages in order, or the fire's shape has gaps.
local function order()
  B.small = math.max(B.small, B.bang + 0.01)
  B.full = math.max(B.full, B.small + 0.01)
  B.out = math.max(B.out, B.full + 0.05)
  holdAge = math.min(holdAge, B.out - 0.01)
end

local function number(t, key, label, min, max)
  return {
    label = label, min = min, max = max,
    get = function() return t[key] end,
    set = function(v) t[key] = v order() end,
  }
end

local SHAPE = {
  {
    label = "Age (holds it)", min = 0, max = 6,
    get = function() return holdAge end,
    set = function(v) holdAge, hold = math.min(v, B.out - 0.01), true end,
  },
  number(B, "bang", "Bang ends", 0.02, 1),
  number(B, "small", "Short flame ends", 0.1, 2),
  number(B, "full", "Long flame ends", 0.5, 5),
  number(B, "out", "All out", 0.6, 6),
  number(B, "grow", "Long flame grows", 0.02, 1),
  number(B, "smallLen", "Short length m", 0.2, 4),
  number(B, "smallWidth", "Short width m", 0.1, 2),
  number(B, "longLen", "Long length m", 1, 12),
  number(B, "longWidth", "Long width m", 0.2, 3),
  number(B, "fireball", "Fireball m", 0, 6),
}

local COLOUR = {}
for i, name in ipairs({ "Outer", "Body", "Core" }) do
  local layer = B.layers[i]
  COLOUR[#COLOUR + 1] = { heading = name }
  COLOUR[#COLOUR + 1] = number(layer, "from", "Starts back", 0, 0.5)
  COLOUR[#COLOUR + 1] = number(layer, "l", "Length share", 0.05, 1.5)
  COLOUR[#COLOUR + 1] = number(layer, "w", "Width share", 0.05, 2)
  COLOUR[#COLOUR + 1] = number(layer, "r", "Red", 0, 1)
  COLOUR[#COLOUR + 1] = number(layer, "g", "Green", 0, 1)
  COLOUR[#COLOUR + 1] = number(layer, "b", "Blue", 0, 1)
  COLOUR[#COLOUR + 1] = number(layer, "a", "Strength", 0, 1)
end

local PAGES = { { name = "FIRE SHAPE", rows = SHAPE }, { name = "FIRE COLOURS", rows = COLOUR } }

local function fire()
  local car = player()
  if not car then return end
  if not car.fx then return end
  car.fx.blaze, car.fx.bang = 0, true
  hold = false
end

-- An upshift's pop, out of every tailpipe.
local function pop()
  local car = player()
  local tips = car and car.fx and car.fx.tips
  if not (tips and tips[1]) then return end
  local back = car.body:getAngle() + math.pi
  for _, tip in ipairs(tips) do
    local x, y = car:toWorld(tip[1], tip[2])
    vfx.backfire(x, y, back, #tips > 1 and 3 or 4)
  end
end

local function hit()
  local car = player()
  if not car then return end
  local x, y = car:toWorld(car.length / 2, car.width / 2)
  car_view.hit(car, x, y, 1.5, true)
end

local KEYS = {
  { key = "1", label = "Top-gear fire, from the bang", run = fire },
  { key = "2", label = "Hold the fire at Age, or let go", run = function() hold = not hold end },
  { key = "3", label = "Speed", run = function() speedIndex = speedIndex % #SPEEDS + 1 end },
  { key = "4", label = "Upshift pop", run = pop },
  { key = "5", label = "Fill the boost (then boost as usual)", run = function()
    local car = player()
    if car then car.model.boostTank = car.spec.boostTime end
  end },
  { key = "6", label = "Exhaust flames, 3 s", run = function()
    local car = player()
    if car then car_view.flames(car, 3) end
  end },
  { key = "7", label = "Hit sparks", run = hit },
  { key = "8", label = "Time of day", run = function()
    timeIndex = timeIndex % #TIMES + 1
    start()
  end },
  { key = "[", label = "Car back", run = function()
    carIndex = (carIndex - 2) % #garage + 1
    start()
  end },
  { key = "]", label = "Car on", run = function()
    carIndex = carIndex % #garage + 1
    start()
  end },
  { key = "tab", label = "Page", run = function() page = page % #PAGES + 1 end },
  { key = "f1", label = "Hide this", run = function() shown = not shown end },
  { key = "f5", label = "Back to the numbers it started with", run = function() bench.reset() end },
  { key = "f6", label = "Save the numbers", run = function() bench.save() end },
}

-- Back to the numbers it started with, into the same tables, which the rows hold.
function bench.reset()
  for k, v in pairs(original) do
    if k ~= "layers" then B[k] = v end
  end
  for i, layer in ipairs(original.layers) do
    for k, v in pairs(layer) do B.layers[i][k] = v end
  end
  hold = false
end

local function g(v)
  return (string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", ""))
end

-- The numbers as Lua, ready for car_view's BLAZE table.
function bench.text()
  local lines = {
    string.format("  bang = %s, small = %s, full = %s, out = %s,", g(B.bang), g(B.small), g(B.full), g(B.out)),
    string.format("  grow = %s,", g(B.grow)),
    string.format("  smallLen = %s, smallWidth = %s,", g(B.smallLen), g(B.smallWidth)),
    string.format("  longLen = %s, longWidth = %s,", g(B.longLen), g(B.longWidth)),
    string.format("  fireball = %s,", g(B.fireball)),
    "  layers = {",
  }
  for _, l in ipairs(B.layers) do
    lines[#lines + 1] = string.format("    { w = %s, l = %s, from = %s, r = %s, g = %s, b = %s, a = %s },",
      g(l.w), g(l.l), g(l.from or 0), g(l.r), g(l.g), g(l.b), g(l.a))
  end
  lines[#lines + 1] = "  },"
  return table.concat(lines, "\n") .. "\n"
end

function bench.save()
  local text = bench.text()
  love.filesystem.write("fx_tuning.lua", text)
  saved = love.filesystem.getSaveDirectory() .. "/fx_tuning.lua"
  print("-- saved to " .. saved)
  io.write(text)
end

local function speedName()
  local s = SPEEDS[speedIndex]
  return s == 1 and "normal" or s == 0 and "stopped" or string.format("1/%d", math.floor(1 / s + 0.5))
end

local function text(s, x, y, colour)
  love.graphics.setColor(colour or INK)
  love.graphics.print(s, math.floor(x), math.floor(y))
end

local function stage(age)
  if not age then return "not burning" end
  if age < B.bang then return "bang" end
  if age < B.small then return "short flame" end
  if age < B.full then return "long flame" end
  return "dying away"
end

local function drawPanel()
  local _, sh = love.graphics.getDimensions()
  font = font or love.graphics.newFont(13)
  love.graphics.setFont(font)
  love.graphics.setColor(0.05, 0.06, 0.08, 0.82)
  love.graphics.rectangle("fill", 0, 0, PANEL_W, sh)
  local x, y = PAD, PAD
  local car = player()
  text("EFFECTS BENCH", x, y, LIT)
  text(string.format("%s, %s", car and car.spec.name or "?", TIMES[timeIndex]), x + 120, y)
  y = y + ROW
  local age = car and car.fx and car.fx.blaze
  text(string.format("Fire: %s%s   Speed: %s", stage(age), age and string.format(" %.2f s", age) or "",
    speedName()), x, y, hold and LIT or DIM)
  y = y + ROW + 4
  for _, k in ipairs(KEYS) do
    local name = k.key == "tab" and "Tab" or k.key:upper()
    local label = k.label
    if k.key == "2" and hold then label = label .. "  (holding)" end
    if k.key == "3" then label = label .. ": " .. speedName() end
    if k.key == "tab" then label = label .. ": " .. PAGES[page].name end
    text(name, x, y, DIM)
    text(label, x + 34, y)
    y = y + ROW - 3
  end
  text("Drive as usual: WASD or arrows, Space boosts", x, y + 2, DIM)
  y = y + ROW + 8

  rows = {}
  text(PAGES[page].name .. "  (drag, or wheel over a row)", x, y, LIT)
  y = y + ROW + 2
  local barX, barW = x + 128, PANEL_W - 128 - PAD * 2 - 44
  for _, row in ipairs(PAGES[page].rows) do
    if row.heading then
      text(row.heading, x, y + 2, LIT)
      y = y + ROW
    else
      local v = row.get()
      text(row.label, x, y, DIM)
      love.graphics.setColor(BAR)
      love.graphics.rectangle("fill", barX, y + 3, barW, ROW - 8)
      love.graphics.setColor(row == SHAPE[1] and hold and LIT or INK)
      local share = math.max(0, math.min(1, (v - row.min) / (row.max - row.min)))
      love.graphics.rectangle("fill", barX, y + 3, barW * share, ROW - 8)
      text(g(v), barX + barW + 6, y)
      rows[#rows + 1] = { x = barX, y = y, w = barW, h = ROW, row = row }
      y = y + ROW
    end
  end
  if saved ~= "" then text("Saved: " .. saved, x, sh - ROW - PAD, DIM) end
end

local function rowAt(mx, my)
  for _, r in ipairs(rows) do
    if my >= r.y and my < r.y + r.h and mx >= r.x - 120 and mx <= r.x + r.w + 40 then return r end
  end
end

local function dragTo(r, mx)
  local share = math.max(0, math.min(1, (mx - r.x) / r.w))
  r.row.set(r.row.min + share * (r.row.max - r.row.min))
end

function bench.start()
  local id = os.getenv("SPPPD_CAR") or "wedge"
  for i, spec in ipairs(garage) do
    if spec.id == id then carIndex = i end
  end
  start()
  -- SPPPD_AGE opens with the fire held at that age.
  if os.getenv("SPPPD_AGE") then holdAge, hold = tonumber(os.getenv("SPPPD_AGE")), true end

  local update, draw = love.update, love.draw
  local keypressed = love.keypressed
  local mousepressed, mousemoved, mousereleased = love.mousepressed, love.mousemoved, love.mousereleased
  local wheelmoved = love.wheelmoved

  love.update = function(dt)
    local s = SPEEDS[speedIndex]
    if s > 0 then update(dt * s) end
    local car = player()
    if hold and car and car.fx and car.fx.tips then car.fx.blaze = holdAge end
  end
  love.draw = function()
    draw()
    if shown and state.screen == "race" then drawPanel() end
  end
  love.keypressed = function(key, ...)
    for _, k in ipairs(KEYS) do
      if k.key == key then
        k.run()
        return
      end
    end
    if keypressed then keypressed(key, ...) end
  end
  love.mousepressed = function(mx, my, button, ...)
    if shown and mx < PANEL_W then
      local r = rowAt(mx, my)
      if r and button == 1 then
        dragging = r
        dragTo(r, mx)
      end
      return
    end
    if mousepressed then mousepressed(mx, my, button, ...) end
  end
  love.mousemoved = function(mx, my, ...)
    if dragging then
      dragTo(dragging, mx)
      return
    end
    if mousemoved then mousemoved(mx, my, ...) end
  end
  love.mousereleased = function(mx, my, ...)
    if dragging then
      dragging = nil
      return
    end
    if mousereleased then mousereleased(mx, my, ...) end
  end
  love.wheelmoved = function(wx, wy)
    local mx, my = love.mouse.getPosition()
    local r = shown and mx < PANEL_W and rowAt(mx, my)
    if r then
      local step = (r.row.max - r.row.min) / 100
      r.row.set(math.max(r.row.min, math.min(r.row.max, r.row.get() + wy * step)))
      return
    end
    if wheelmoved then wheelmoved(wx, wy) end
  end
end

return bench
