-- A look over the field before the lights: three shots, each a slow move, then
-- the camera settles behind the driver and the lights begin. Only an offline
-- start with rivals on the grid gets one; RESTART and RACE AGAIN go straight to
-- the lights. Any key, button or tap skips it. The race holds its lights
-- (Race.held) while this runs; the cars sit on the grid and can be revved.
local ui = require("src.ui")
local colors = require("src.colors")
local config = require("src.config")

local M = config.METER
local pi = math.pi

local intro = {}
intro.__index = intro

-- Seconds each shot lasts: the gantry, along the grid, then down to the driver.
local SHOTS = { 2.0, 2.3, 2.1 }
local CUT = 0.16  -- the dip to black at a cut

local function ease(t) return t * t * (3 - 2 * t) end
local function lerp(a, b, t) return a + (b - a) * t end
local function lerpAngle(a, b, t) return a + ((b - a + pi) % (pi * 2) - pi) * t end

-- Whether a start gets a look over the field.
function intro.wanted(race, opts)
  return opts.intro and not opts.online and not opts.demo and race.track ~= nil
    and #race.cars > #race.players
end

-- The cars back to front, as the grid has them.
local function gridOrder(race, start)
  local ca, sa = math.cos(start.angle), math.sin(start.angle)
  local list = {}
  for _, car in ipairs(race.cars) do
    list[#list + 1] = { car = car, d = (car.curX - start.x) * ca + (car.curY - start.y) * sa }
  end
  table.sort(list, function(a, b) return a.d < b.d end)
  for i, e in ipairs(list) do list[i] = e.car end
  return list
end

function intro.new(race, scene, opts)
  local start = scene.start or { x = race.player.curX, y = race.player.curY, angle = race.player.curA }
  local self = setmetatable({ t = 0, shot = 1, race = race, start = start }, intro)
  self.grid = gridOrder(race, start)
  local entry = opts.entry
  self.title = entry and entry.name and entry.name:upper() or "THE GRID"
  local laps = race.kind.laps and race.laps < 999 and (race.laps .. (race.laps == 1 and " LAP" or " LAPS"))
  self.sub = race.kind.name .. (laps and ("  ·  " .. laps) or "")
  self.length = 0
  for _, d in ipairs(SHOTS) do self.length = self.length + d end
  return self
end

-- Which shot, and how far into it (0 to 1), and seconds into it.
function intro:where()
  local t = self.t
  for i, d in ipairs(SHOTS) do
    if t < d or i == #SHOTS then return i, math.min(1, t / d), t end
    t = t - d
  end
end

function intro:done() return self.t >= self.length end
function intro:skip() self.t = self.length end

-- Steps the clock. Returns true on the frame a new shot cuts in.
function intro:update(dt)
  self.t = self.t + dt
  local shot = self:where()
  local cut = shot ~= self.shot
  self.shot = shot
  return cut and not self:done()
end

-- A point along the grid, u from 0 (the back) to 1 (the front), and the way the
-- cars there face.
local function alongGrid(grid, u)
  local f = 1 + u * (#grid - 1)
  local i = math.min(#grid - 1, math.max(1, math.floor(f)))
  if #grid == 1 then return grid[1].curX, grid[1].curY, grid[1].curA end
  local a, b, k = grid[i], grid[i + 1], f - i
  return lerp(a.curX, b.curX, k), lerp(a.curY, b.curY, k), lerpAngle(a.curA, b.curA, k)
end

-- The camera this view sees now. chase is the view's own camera, kept up to date
-- behind its car all along, so the last shot comes down into it. base is the
-- zoom the chase camera starts from.
function intro:camera(chase, car, base)
  local shot, p = self:where()
  local cam = { shakeX = 0, shakeY = 0, lookX = 0, lookY = 0 }
  local st = self.start
  if shot == 1 then
    -- Under the gantry, looking back down the grid at the cars' noses, then
    -- drifting back over the front rows.
    local k = ease(p)
    local x, y = alongGrid(self.grid, lerp(1, 0.55, k))
    local into = lerp(0.85, 0.1, k)
    cam.x, cam.y = lerp(x, st.x, into), lerp(y, st.y, into)
    cam.rot = -st.angle + pi / 2 + lerp(0.28, -0.06, k)
    cam.zoom = base * lerp(2.5, 2.05, k)
  elseif shot == 2 then
    -- From the side, back of the grid to the front.
    local k = ease(p)
    local x, y, a = alongGrid(self.grid, lerp(0, 1, k))
    local side = 5 * M
    cam.x, cam.y = x - math.sin(a) * side, y + math.cos(a) * side
    cam.rot = -a + lerp(0.12, -0.12, k)
    cam.zoom = base * lerp(2.6, 2.25, k)
  else
    -- Down onto the driver, swinging round behind into the chase camera.
    local k = ease(p)
    local from = chase.rot + 1.1
    cam.x = lerp(car.curX, chase.x, k)
    cam.y = lerp(car.curY, chase.y, k)
    cam.rot = lerpAngle(from, chase.rot, k)
    cam.zoom = lerp(base * 3.1, chase.zoom, k)
  end
  return cam
end

local function caption(self)
  local race = self.race
  local shot = self:where()
  if shot == 1 then return self.title, self.sub end
  if shot == 2 then return #race.cars .. " CARS ON THE GRID", "" end
  local car = race.player
  return "P" .. (car.place or #race.cars) .. "  " .. (car.spec.name or ""):upper(), "GET READY"
end

-- Bars top and bottom, the shot's caption, the skip hint, and the dips at cuts.
-- The bars and dips cover the window; the words keep inside the safe area.
function intro:draw(fullW, fullH, touchShown)
  if self:done() then return end
  local shot, p, into = self:where()
  local bars = shot < #SHOTS and 1 or 1 - ease(p)
  local bar = math.floor(fullH * 0.085 * bars)
  love.graphics.setColor(0, 0, 0, 1)
  love.graphics.rectangle("fill", 0, 0, fullW, bar)
  love.graphics.rectangle("fill", 0, fullH - bar, fullW, bar)
  ui.inSafeArea(fullW, fullH, function(sw, sh) self:drawWords(sw, sh, bar, touchShown) end)

  -- Up from black at the start, and a quick dip at each cut.
  local black = shot == 1 and 1 - math.min(1, into / 0.45) or 1 - math.min(1, into / CUT)
  if black > 0 then
    love.graphics.setColor(0, 0, 0, black)
    love.graphics.rectangle("fill", 0, 0, fullW, fullH)
  end
end

function intro:drawWords(sw, sh, bar, touchShown)
  local s = ui.scale(sw, sh)
  local shot, p, into = self:where()
  local bars = shot < #SHOTS and 1 or 1 - ease(p)

  -- The caption slides in from the left and fades before the cut.
  local title, sub = caption(self)
  local inK = ease(math.min(1, into / 0.35))
  local outK = shot < #SHOTS and math.min(1, (1 - p) * SHOTS[shot] / 0.3) or 1 - ease(math.min(1, p / 0.6))
  local alpha = inK * outK
  local x = 24 * s - (1 - inK) * 30 * s
  local y = sh - bar - 46 * s
  local c, m = colors.paint, colors.marshal
  local font = ui.font(18 * s)
  local w = math.max(font:getWidth(title), sub ~= "" and ui.font(7 * s):getWidth(sub) or 0)
  ui.panel(x - 16 * s, y - 6 * s, w + 30 * s, (sub ~= "" and 42 or 32) * s, 0.75 * alpha)
  love.graphics.setColor(m[1], m[2], m[3], alpha)
  love.graphics.rectangle("fill", x - 10 * s, y + 2 * s, 3 * s, 30 * s)
  ui.text(title, x, y, 18 * s, { c[1], c[2], c[3], alpha })
  if sub ~= "" then ui.text(sub, x, y + 22 * s, 7 * s, { m[1], m[2], m[3], alpha }) end

  local hint = touchShown and "TAP TO SKIP" or "PRESS ANY KEY TO SKIP"
  local muted = colors.muted
  ui.text(hint, 0, sh - bar / 2 - 3 * s, 6 * s, { muted[1], muted[2], muted[3], 0.8 * bars }, "right", sw - 16 * s)
end

return intro
