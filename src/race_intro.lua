-- A look over the field before the lights: one unbroken move that glides up the
-- road to the back of the grid and on along it to the front, then a zoom out
-- from the driver into the chase camera, and the lights begin. Only an offline
-- start with rivals on the grid gets one; RESTART and RACE AGAIN go straight to
-- the lights. Any key, button or tap skips it. The race holds its lights
-- (Race.held) while this runs; the cars sit on the grid and can be revved.
local ui = require("src.ui")
local t = require("src.text")
local colors = require("src.colors")
local config = require("src.config")

local M = config.METER

local intro = {}
intro.__index = intro

local OVERVIEW, GRID, DRIVER = 1, 2, 3
local SHOTS = { 3, 2.6, 1.9 }
local RUN_IN = 100 * M  -- how far before the grid the glide starts
local SMOOTH = 15 * M   -- the heading looks this far either way, so bends don't jerk
local WIDE = 0.5        -- the glide's zoom at its start, times the chase zoom

local function ease(t) return t * t * (3 - 2 * t) end
local function lerp(a, b, t) return a + (b - a) * t end
local function wrap(a) return (a + math.pi) % (2 * math.pi) - math.pi end

local function centerAt(track, distance)
  local a, b, u = track:atDistance(distance)
  return lerp(a.x, b.x, u), lerp(a.y, b.y, u)
end

-- The road's heading at a distance, averaged over a stretch.
local function headingAt(track, distance)
  local x0, y0 = centerAt(track, distance - SMOOTH)
  local x1, y1 = centerAt(track, distance + SMOOTH)
  return math.atan2(y1 - y0, x1 - x0)
end

-- Whether a start gets a look over the field.
function intro.wanted(race, opts)
  return opts.intro and not opts.online and not opts.demo and race.track ~= nil
    and #race.cars > #race.players
end

function intro.new(race, scene, opts)
  local start = scene.start or { x = race.player.curX, y = race.player.curY, angle = race.player.curA }
  local self = setmetatable({ t = 0, shot = OVERVIEW, race = race, start = start }, intro)
  -- How far behind the start line the back and the front of the grid are. The
  -- pan runs straight along the line between, down the middle of the road: the
  -- cars are staggered side to side, and following them would weave.
  local ca, sa = math.cos(start.angle), math.sin(start.angle)
  self.back, self.front = math.huge, -math.huge
  for _, car in ipairs(race.cars) do
    local d = (car.curX - start.x) * ca + (car.curY - start.y) * sa
    self.back, self.front = math.min(self.back, d), math.max(self.front, d)
  end
  -- The glide runs up the road to the back of the grid. It arrives at the
  -- speed the grid pan sets off with, so the two read as one move.
  self.runIn = math.min(RUN_IN, race.track.length / 3)
  self.arrive = math.min(2 * self.runIn, 2 * (self.front - self.back) * SHOTS[OVERVIEW] / SHOTS[GRID])
  local gx, gy = centerAt(race.track, self.back)
  self.seamX = start.x + ca * self.back - gx
  self.seamY = start.y + sa * self.back - gy
  local entry = opts.entry
  self.title = entry and entry.name and entry.name:upper() or t("intro.grid")
  local laps = race.kind.laps and race.laps < 999 and t("laps", { n = race.laps })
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

-- Steps the clock. Returns true as the camera starts its swing to the driver,
-- the one moment with a sound cue.
function intro:update(dt)
  self.t = self.t + dt
  local shot = self:where()
  local cut = shot ~= self.shot
  self.shot = shot
  return cut and shot == DRIVER and not self:done()
end

-- The camera this view sees now. chase is the view's own camera, kept up to date
-- behind its car all along, so the last shot zooms out into it. base is the
-- zoom the chase camera starts from.
function intro:camera(chase, car, base)
  local shot, p = self:where()
  local cam = { shakeX = 0, shakeY = 0, lookX = 0, lookY = 0 }
  local k = ease(p)
  local st = self.start
  if shot == OVERVIEW then
    -- Up the road along its middle, side on, closing in as it reaches the grid.
    -- A cubic that starts at rest and ends at the pan's speed.
    local d = self.back - self.runIn + self.runIn * (3 * p * p - 2 * p * p * p) + self.arrive * (p * p * p - p * p)
    local x, y = centerAt(self.race.track, d)
    -- Settle onto the grid's line and angle by the end, so the pan takes over
    -- from exactly here. The road is nearly straight by then anyway.
    local w = k * k
    cam.x, cam.y = x + self.seamX * w, y + self.seamY * w
    cam.rot = -(st.angle + wrap(headingAt(self.race.track, d) - st.angle) * (1 - w))
    cam.zoom = base * lerp(WIDE, 2.6, k)
    return cam
  end
  if shot == GRID then
    -- From the side, back of the grid to the front, in a straight line,
    -- carrying on at the glide's speed and slowing to a stop.
    local a = st.angle
    local d = lerp(self.back, self.front, 1 - (1 - p) * (1 - p))
    cam.x, cam.y = st.x + math.cos(a) * d, st.y + math.sin(a) * d
    cam.rot = -a
    cam.zoom = base * lerp(2.6, 2.3, k)
  else
    -- From where the pan stopped, swing round and settle into the chase
    -- camera behind the driver. No cut: it starts from the pan's last frame.
    local a = st.angle
    cam.x = lerp(st.x + math.cos(a) * self.front, chase.x, k)
    cam.y = lerp(st.y + math.sin(a) * self.front, chase.y, k)
    cam.rot = chase.rot - wrap(chase.rot + a) * (1 - k)
    cam.zoom = lerp(base * 2.3, chase.zoom, k)
  end
  return cam
end

local function caption(self)
  local race = self.race
  local shot = self:where()
  if shot ~= DRIVER then return self.title, self.sub .. "  ·  " .. t("intro.cars", { n = #race.cars }) end
  local car = race.player
  return "P" .. (car.place or #race.cars) .. "  " .. (car.spec.name or ""):upper(), t("intro.getReady")
end

-- Bars top and bottom, the shot's caption, the skip hint, and the fade up from
-- black. The bars and the fade cover the window; the words keep inside the safe area.
function intro:draw(fullW, fullH, touchShown)
  if self:done() then return end
  local shot, p, into = self:where()
  local bars = shot < #SHOTS and 1 or 1 - ease(p)
  local bar = math.floor(fullH * 0.085 * bars)
  love.graphics.setColor(0, 0, 0, 1)
  love.graphics.rectangle("fill", 0, 0, fullW, bar)
  love.graphics.rectangle("fill", 0, fullH - bar, fullW, bar)
  ui.inSafeArea(fullW, fullH, function(sw, sh) self:drawWords(sw, sh, bar, touchShown) end)

  -- Up from black at the start.
  local black = shot == OVERVIEW and 1 - math.min(1, into / 0.45) or 0
  if black > 0 then
    love.graphics.setColor(0, 0, 0, black)
    love.graphics.rectangle("fill", 0, 0, fullW, fullH)
  end
end

function intro:drawWords(sw, sh, bar, touchShown)
  local s = ui.scale(sw, sh)
  local shot, p, into = self:where()
  local bars = shot < #SHOTS and 1 or 1 - ease(p)

  -- The caption slides in from the left and fades before the next one. The glide
  -- and the grid pan are one move, so the track's caption spans both, coming
  -- in once the glide is under way.
  local title, sub = caption(self)
  local left = SHOTS[OVERVIEW] + SHOTS[GRID] - self.t
  if shot ~= DRIVER then into = self.t - 0.6 end
  local inK = ease(math.max(0, math.min(1, into / 0.35)))
  local outK = shot ~= DRIVER and math.min(1, left / 0.3) or 1 - ease(math.min(1, p / 0.6))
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

  local hint = touchShown and t("intro.tapToSkip") or t("intro.keyToSkip")
  local muted = colors.muted
  ui.text(hint, 0, sh - bar / 2 - 3 * s, 6 * s, { muted[1], muted[2], muted[3], 0.8 * bars }, "right", sw - 16 * s)
end

return intro
