-- A bench for how the cars take the light: `make shading`, or `love . --visual
-- shading`. Cars parked on the lot in different paints, close up or as a race
-- shows them, or you drive; the sliders change src/render/car_look.lua's numbers as
-- you watch, and F6 writes them into it. SPPPD_CAR picks the car. SPPPD_TIME the
-- time of day. SPPPD_BENCH_SMOKE=name saves name-<time>.png of each and quits.
local state = require("src.state")
local settings = require("src.settings")
local rm = require("src.race_manager")
local garage = require("src.entities.garage")
local look = require("src.render.car_look")
local sprites = require("src.render.car_sprites")
local car_view = require("src.render.car_view")
local car_light = require("src.render.car_light")
local carfile = require("tests.physics_file")
local M = require("src.config").METER

local bench = {}

local PANEL_W, ROW, PAD = 330, 20, 10
local INK, DIM, LIT, BAR = { 0.92, 0.94, 0.97 }, { 0.62, 0.66, 0.72 }, { 1, 0.62, 0.2 }, { 0.22, 0.25, 0.3 }
local TIMES = { "day", "dusk", "night", "midnight" }
local VIEWS = { "close up", "as in a race", "you drive" }
local PAINTS = {
  { 0.95, 0.95, 0.95 }, { 0.09, 0.1, 0.12 }, { 0.9, 0.1, 0.08 },
  { 1, 0.7, 0.05 }, { 0.06, 0.36, 0.95 }, { 0.1, 0.55, 0.25 },
}

-- `baked` numbers are drawn into the sprites, which are drawn again as they change.
bench.ROWS = {
  { heading = "Outline" },
  { key = "edgeDark", label = "Line brightness", min = 0.4, max = 1, baked = true },
  { key = "edgeWidth", label = "Line width", min = 0, max = 2, baked = true },
  { key = "edgeSoft", label = "Fade brightness", min = 0.6, max = 1, baked = true },
  { key = "edgeFade", label = "Fade width", min = 0, max = 4, baked = true },
  { heading = "Paint" },
  { key = "lit", label = "Lit side", min = 0, max = 0.6 },
  { key = "shade", label = "Far side", min = 0, max = 0.8 },
  { key = "gloss", label = "Highlight", min = 0, max = 0.6 },
  { key = "glossSize", label = "Highlight size", min = 0.02, max = 0.4 },
  { key = "glass", label = "Window streaks", min = 0, max = 1, baked = true },
  { key = "patches", label = "Roof reflections", min = 0, max = 1, baked = true },
  { heading = "Shadow" },
  { key = "contact", label = "Dark round the car", min = 0, max = 0.5 },
  { key = "contactSize", label = "How far round", min = 0, max = 0.4 },
  { key = "shadow", label = "Shadow", min = 0, max = 2 },
}

local tuned, stored = {}, {}
for k, v in pairs(look) do tuned[k], stored[k] = v, v end

local carIndex, timeIndex, viewIndex = 1, 1, 1
local zoom, turning, showStored, shown = 1, true, false, true
local parked, home = {}, nil
local rows, dragging, font = {}, nil, nil
local message = ""

local function player()
  local race = rm.race()
  return race and race.player
end

local function apply()
  local from, redraw = showStored and stored or tuned, false
  for _, row in ipairs(bench.ROWS) do
    if row.key and look[row.key] ~= from[row.key] then
      look[row.key] = from[row.key]
      redraw = redraw or row.baked
    end
  end
  if redraw then sprites.cache = {} end
end

local function park()
  parked = {}
  for i, paint in ipairs(PAINTS) do
    -- The first row is the car picked, the second the ones after it.
    local spec = garage[i <= 3 and carIndex or (carIndex + i - 5) % #garage + 1]
    local car = car_view.standIn(spec)
    car.color = paint
    car.drawX = home.x + ((i - 1) % 3 - 1) * 5.5 * M
    car.drawY = home.y + (i <= 3 and -3.4 or 3.4) * M
    car.drawA = -math.pi / 2
    parked[i] = car
  end
end

local function start()
  rm.start({
    mode = "freestyle", spec = garage[carIndex], laps = 1, opponents = 0, time = TIMES[timeIndex],
    startDelay = 0.2, seed = 3,
  })
  state.screen = "race"
  local x, y, a = player():interpolated(1)
  home = { x = x + math.cos(a) * 16 * M, y = y + math.sin(a) * 16 * M }
  park()
end

local function drawParked()
  local env = require("src.render.environment").time(TIMES[timeIndex])
  car_light.update(parked, rm.scene())
  for _, car in ipairs(parked) do car_view.drawShadow(car, car.drawX, car.drawY, car.drawA, env) end
  for _, car in ipairs(parked) do car_view.draw(car, car.drawX, car.drawY, car.drawA, nil, env) end
end

-- The file's text with each number put in its place.
function bench.patch(text, numbers)
  for _, row in ipairs(bench.ROWS) do
    if row.key then
      local count
      text, count = text:gsub("(\n  " .. row.key .. " = )[%d%.]+,", function(before)
        return before .. carfile.number(math.floor(numbers[row.key] * 1000 + 0.5) / 1000) .. ","
      end)
      if count ~= 1 then return nil, "no " .. row.key .. " in the file" end
    end
  end
  return text
end

function bench.save()
  local path = love.filesystem.getSource() .. "/src/render/car_look.lua"
  local f = io.open(path, "r")
  local text = f and f:read("*a")
  if f then f:close() end
  local out, why = nil, "can't read " .. path
  if text then out, why = bench.patch(text, tuned) end
  local w = out and io.open(path, "w")
  if not w then
    message = "Not saved: " .. (why or "can't write " .. path)
    return
  end
  w:write(out)
  w:close()
  for k, v in pairs(tuned) do stored[k] = v end
  message = "Saved to src/render/car_look.lua"
  print("-- wrote " .. path)
end

local function pick(step)
  carIndex = (carIndex + step - 1) % #garage + 1
  start()
end

local KEYS = {
  { key = "tab", label = "View", value = function() return VIEWS[viewIndex] end,
    run = function() viewIndex, zoom = viewIndex % #VIEWS + 1, 1 end },
  { key = "f3", label = "Compare", value = function() return showStored and "AS SAVED" or "as tuned" end,
    run = function() showStored = not showStored apply() end },
  { key = "l", label = "Light", value = function() return TIMES[timeIndex] end,
    run = function() timeIndex = timeIndex % #TIMES + 1 start() end },
  { key = "[", label = "Car back", run = function() pick(-1) end },
  { key = "]", label = "Car on", run = function() pick(1) end },
  { key = "t", label = "Turn the cars", value = function() return turning and "on" or "off" end,
    run = function() turning = not turning end },
  { key = "f1", label = "Hide this panel", run = function() shown = not shown end },
  { key = "f5", label = "Back to the saved numbers", run = function()
    for k, v in pairs(stored) do tuned[k] = v end
    message, showStored = "", false
    apply()
  end },
  { key = "f6", label = "Save the numbers", run = function() bench.save() end },
}

local function text(s, x, y, colour)
  love.graphics.setColor(colour or INK)
  love.graphics.print(s, math.floor(x), math.floor(y))
end

local function drawPanel()
  local _, sh = love.graphics.getDimensions()
  font = font or love.graphics.newFont(13)
  love.graphics.setFont(font)
  love.graphics.setColor(0.05, 0.06, 0.08, 0.85)
  love.graphics.rectangle("fill", 0, 0, PANEL_W, sh)
  local x, y = PAD, PAD
  text("SHADING BENCH", x, y, LIT)
  text(garage[carIndex].name, x + 124, y)
  y = y + ROW + 4
  for _, k in ipairs(KEYS) do
    text(k.key == "tab" and "Tab" or k.key:upper(), x, y, DIM)
    text(k.label .. (k.value and ": " .. k.value() or ""), x + 34, y, k.key == "f3" and showStored and LIT or INK)
    y = y + ROW - 3
  end
  text("Mouse wheel over the cars zooms", x, y + 2, DIM)
  y = y + ROW + 6
  text("Drag, or wheel over a row", x, y, DIM)
  y = y + ROW
  rows = {}
  local barX, barW = x + 134, PANEL_W - 134 - PAD * 2 - 44
  for _, row in ipairs(bench.ROWS) do
    if row.heading then
      y = y + 4
      text(row.heading, x, y, LIT)
    else
      local v = look[row.key]
      text(row.label, x, y, DIM)
      love.graphics.setColor(BAR)
      love.graphics.rectangle("fill", barX, y + 3, barW, ROW - 8)
      love.graphics.setColor(tuned[row.key] ~= stored[row.key] and LIT or INK)
      love.graphics.rectangle("fill", barX, y + 3, barW * math.max(0, math.min(1, (v - row.min) / (row.max - row.min))), ROW - 8)
      text(string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", ""), barX + barW + 6, y)
      rows[#rows + 1] = { x = barX, y = y, w = barW, row = row }
    end
    y = y + ROW
  end
  if settings.quality == "low" then text("Effects are on LOW: paint and shadow don't show", x, y + 4, LIT) end
  love.graphics.setColor(LIT)
  love.graphics.printf(message, x, sh - ROW * 2 - PAD, PANEL_W - PAD * 2)
end

local function rowAt(mx, my)
  for _, r in ipairs(rows) do
    if my >= r.y and my < r.y + ROW and mx >= r.x - 130 and mx <= r.x + r.w + 44 then return r end
  end
end

local function set(row, v)
  tuned[row.key] = math.max(row.min, math.min(row.max, v))
  showStored, message = false, ""
  apply()
end

local function dragTo(r, mx)
  set(r.row, r.row.min + (mx - r.x) / r.w * (r.row.max - r.row.min))
end

-- The scene through a camera over the parked cars, with no HUD.
local function drawLineUp()
  local w, h = love.graphics.getDimensions()
  local cam = rm.views()[1].cam
  local kept = {}
  for k, v in pairs(cam) do kept[k] = v end
  local left = shown and PANEL_W or 0
  local close = math.min((w - left) / (17 * M), h / (14.5 * M))
  cam.zoom = (viewIndex == 1 and close or kept.zoom) * zoom
  cam.rot, cam.shakeX, cam.shakeY = 0, 0, 0
  cam.x, cam.y = home.x - left / 2 / cam.zoom, home.y
  rm.drawScene(w, h)
  for k, v in pairs(kept) do cam[k] = v end
end

function bench.start()
  sprites.fresh = true
  sprites.cache = {}
  local id = os.getenv("SPPPD_CAR") or "wedge"
  for i, spec in ipairs(garage) do if spec.id == id then carIndex = i end end
  for i, name in ipairs(TIMES) do if name == os.getenv("SPPPD_TIME") then timeIndex = i end end
  start()
  rm.drawOnRoad = drawParked

  local update, draw = love.update, love.draw
  local keypressed, wheelmoved = love.keypressed, love.wheelmoved
  local mousepressed, mousemoved, mousereleased = love.mousepressed, love.mousemoved, love.mousereleased
  local smoke, frame = os.getenv("SPPPD_BENCH_SMOKE"), 0

  love.update = function(dt)
    update(dt)
    if turning and not smoke then
      for _, car in ipairs(parked) do car.drawA = car.drawA + dt * 0.5 end
    end
    if not smoke then return end
    -- 20 frames of each light, the odd cars turned a little.
    frame = frame + 1
    for i, car in ipairs(parked) do car.drawA = -math.pi / 2 + (i % 3 - 1) * 0.7 end
    if frame % 20 == 15 then
      love.graphics.captureScreenshot(smoke .. "-" .. TIMES[timeIndex] .. ".png")
    elseif frame % 20 == 0 then
      if timeIndex == #TIMES then love.event.quit() return end
      timeIndex = timeIndex + 1
      start()
    end
  end
  love.draw = function()
    if state.screen ~= "race" or not rm.race() or viewIndex == 3 then draw() else drawLineUp() end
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
      local r = button == 1 and rowAt(mx, my)
      if r then
        dragging = r
        dragTo(r, mx)
      end
      return
    end
    if mousepressed then mousepressed(mx, my, button, ...) end
  end
  love.mousemoved = function(mx, ...)
    if dragging then return dragTo(dragging, mx) end
    if mousemoved then mousemoved(mx, ...) end
  end
  love.mousereleased = function(...)
    if dragging then
      dragging = nil
      return
    end
    if mousereleased then mousereleased(...) end
  end
  love.wheelmoved = function(wx, wy)
    local mx, my = love.mouse.getPosition()
    local r = shown and mx < PANEL_W and rowAt(mx, my)
    if r then
      set(r.row, tuned[r.row.key] + wy * (r.row.max - r.row.min) / 100)
    elseif viewIndex < 3 then
      zoom = math.max(0.3, math.min(5, zoom * 1.12 ^ wy))
    elseif wheelmoved then
      wheelmoved(wx, wy)
    end
  end
end

return bench
