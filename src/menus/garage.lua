-- GARAGE: the car on a turntable, from the front and a little above, turning slowly or
-- under a finger, with CAR and PAINT below. A car with no model yet lies there as its
-- picture from above.
local ui = require("src.ui")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local carModel = require("src.render.car_model")

local t = require("src.text")

local M = {}

local WALL, BAND, FLOOR = { .150, .158, .225 }, { .190, .200, .280 }, { .255, .265, .350 }
local PLATE, RIM, LINE = { .325, .335, .430 }, { .200, .208, .285 }, { .345, .355, .450 }
local BACK_WALL = 5.2          -- metres behind the car
local TURN, REST = 0.22, 2.5   -- radians a second, and the seconds it waits after a finger

M.start = -0.62                -- three quarters on, nose to the right

local angle, heldAt, seenAt = M.start, -10, -10

local function plate(view, radius, color)
  local points = {}
  for i = 0, 63 do
    local a = i / 64 * 2 * math.pi
    points[#points + 1], points[#points + 2] = carModel.floor(view, radius * math.cos(a), radius * math.sin(a))
  end
  love.graphics.setColor(color)
  love.graphics.polygon("fill", points)
end

local function room(view, w, h)
  local _, foot = carModel.floor(view, 0, BACK_WALL)
  love.graphics.setColor(WALL)
  love.graphics.rectangle("fill", 0, 0, w, foot)
  love.graphics.setColor(BAND)
  love.graphics.rectangle("fill", 0, foot - 1.5 * view.scale * 0.6, w, 1.5 * view.scale * 0.6)
  theme.set("accent")
  love.graphics.rectangle("fill", 0, foot - 1.62 * view.scale * 0.6, w, 0.12 * view.scale * 0.6)
  love.graphics.setColor(FLOOR)
  love.graphics.rectangle("fill", 0, foot, w, h - foot)
  -- The bay's lines, running back to the wall.
  love.graphics.setColor(LINE)
  for side = -1, 1, 2 do
    local ax, ay = carModel.floor(view, side * 4.2, -3.4)
    local bx, by = carModel.floor(view, side * 4.35, -3.4)
    local cx, cy = carModel.floor(view, side * 4.35, BACK_WALL - .5)
    local dx, dy = carModel.floor(view, side * 4.2, BACK_WALL - .5)
    love.graphics.polygon("fill", ax, ay, bx, by, cx, cy, dx, dy)
  end
  plate(view, 3.25, RIM)
  plate(view, 3.12, PLATE)
end

function M.draw(menu, w, h, s)
  local now = love.timer.getTime()
  -- Opening it starts from the same side every time.
  if now - seenAt > 0.5 then angle = M.start end
  local dt = math.min(now - seenAt, 0.1)
  seenAt = now
  local held, dx = ui.drag("garage/turn")
  if held then
    angle, heldAt = angle + dx / (170 * s), now
  elseif now - heldAt > REST then
    angle = angle + TURN * dt
  end

  local rows = menu.rows("garage")
  local rowsH = #rows * theme.rowH(s)
  local top, bottom = theme.headerH(s), rowsH + 2 * theme.gap("lg", s)
  local fullW, fullH = love.graphics.getDimensions()
  local px = love.graphics.transformPoint(w / 2, 0)
  local _, y0 = love.graphics.transformPoint(0, top)
  local _, y1 = love.graphics.transformPoint(0, h - bottom)
  local view = { x = px, y = y0 + (y1 - y0) * 0.56, angle = angle, height = 0.33, look = 0.55, away = 9.5,
    scale = math.min(fullW / 7.6, (y1 - y0) / 3.3) }

  local spec, color = menu.driverCar(menu.splitting() and menu.driver or 1)
  love.graphics.push()
  love.graphics.origin()
  room(view, fullW, fullH)
  if not carModel.draw(spec, color, view, fullW, fullH) then
    common.car(spec, color, view.x, view.y, view.scale * (spec.length + 0.4) * 0.75, 0)
  end
  love.graphics.pop()

  ui.dragArea("garage/turn", "x", 0, top, w, h - top - bottom)
  local bx, by, bw, bh = common.frame("garage", w, h, s, { title = t("row.garage"), dim = 0 })
  local rw = math.min(bw, 460 * s)
  common.rows("garage", rows, bx + (bw - rw) / 2, by + bh - rowsH, rw, rowsH, s)
end

return M
