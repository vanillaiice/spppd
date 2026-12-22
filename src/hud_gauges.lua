-- The dash's gauges beyond speed, gear and revs: boost from a turbo or a blower,
-- and the pedals. The BAR dash gets a column of sticks beside it, the ROUND dash
-- a boost dial (sticks for an engine with no boost). Pedal sticks wait for a
-- pedal caught partway: keys and AUTO GAS never show one. The revs stay in the dash.
local ui = require("src.ui")
local t = require("src.text")
local colors = require("src.colors")
local engine = require("src.sim.engine")

local gauges = {}

local VACUUM = -0.6           -- bar, a shut throttle on a forced engine
local SEQUENTIAL_FROM = 0.55  -- share of redline the second of a sequential pair joins (as audio.lua)

-- The most boost the gauge reads, in bar: the car file's boostBar, or without
-- one a guess by what the engine breathes through.
local function peakBar(spec)
  local a = spec.aspiration
  if a == "na" then return nil end
  if spec.boostBar then return spec.boostBar end
  if a == "turbo" then return spec.race and 2.5 or 0.7 + 0.8 * (spec.turboSize or 0.5) end
  if a == "supercharged" then return 0.6 end
  if a == "twincharged" then return 1.4 end
end

-- Boost in bar for this frame, eased so the needle swings rather than jumps; nil
-- for an engine with none. However many turbos, they feed one manifold: one gauge.
local function boost(car)
  local spec, model = car.spec, car.model
  local peak = peakBar(spec)
  if not peak or spec.motor then return nil end
  local throttle = car.input and car.input.throttle or 0
  local share
  if spec.aspiration == "supercharged" then
    share = math.min(1, model.rpm / spec.redline * 1.3) * throttle
  elseif spec.aspiration == "twincharged" then
    share = math.max(engine.pressure(model), 0.7 * math.min(1, model.rpm / spec.redline * 1.6) * throttle)
  else
    share = engine.pressure(model)
  end
  local want = share > 0.03 and share * peak or VACUUM * (1 - throttle)
  local dt = love.timer.getDelta()
  car.hudBoost = (car.hudBoost or VACUUM) + (want - (car.hudBoost or VACUUM)) * math.min(1, dt * 12)
  return car.hudBoost, peak
end

-- A sequential pair's second turbo, in: the small one works alone low down.
local function secondIn(car, b)
  return car.spec.sequential and b > 0.1 and car.model.rpm / car.spec.redline >= SEQUENTIAL_FROM
end

local function pedals(car)
  local i = car.input or {}
  return i.throttle or 0, i.brake or 0
end

-- Whether the pedal sticks have anything to say: keys and AUTO GAS only ever
-- read empty or full, so they stay hidden until a pedal is caught partway.
local function pedalsShown(car)
  if not car.hudPedals then
    local t, br = pedals(car)
    car.hudPedals = (t > 0.02 and t < 0.98) or (br > 0.02 and br < 0.98) or nil
  end
  return car.hudPedals
end

-- How much wider the dash is for them, in units.
function gauges.grow(round)
  return round and 44 or 28
end

local function vbar(x, y, w, h, fill, c)
  love.graphics.setColor(1, 1, 1, 0.12)
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setColor(c)
  local f = h * math.max(0, math.min(1, fill))
  love.graphics.rectangle("fill", x, y + h - f, w, f)
end

function gauges.rpmText(car)
  return string.format("%d", math.floor(car.model.rpm / 10 + 0.5) * 10)
end

-- ROUND: a dial ---------------------------------------------------------------

local FROM, SWEEP = math.pi * 0.75, math.pi * 1.5

local function dialFace(cx, cy, r, s)
  local p = colors.asphaltDeep
  love.graphics.setColor(p[1] * 0.7, p[2] * 0.7, p[3] * 0.7, 0.9)
  love.graphics.circle("fill", cx, cy, r)
  love.graphics.setColor(1, 1, 1, 0.18)
  love.graphics.setLineWidth(s)
  love.graphics.circle("line", cx, cy, r)
end

local function needle(cx, cy, r, t, s)
  local a = FROM + SWEEP * math.max(-0.02, math.min(1.03, t))
  love.graphics.setColor(colors.kerb)
  love.graphics.setLineWidth(1.5 * s)
  love.graphics.line(cx - math.cos(a) * r * 0.15, cy - math.sin(a) * r * 0.15,
    cx + math.cos(a) * (r - 3 * s), cy + math.sin(a) * (r - 3 * s))
  love.graphics.setColor(colors.paint)
  love.graphics.circle("fill", cx, cy, 2 * s)
end

local function boostDial(car, cx, cy, r, s)
  local b, peak = boost(car)
  dialFace(cx, cy, r, s)
  local lo, hi = -1, math.ceil(peak * 2) / 2
  local function at(v) return (v - lo) / (hi - lo) end
  love.graphics.setLineStyle("smooth")
  love.graphics.setLineWidth(3 * s)
  love.graphics.setColor(colors.marshal)
  love.graphics.arc("line", "open", cx, cy, r - 3 * s, FROM + SWEEP * at(0), FROM + SWEEP, 12)
  love.graphics.setLineWidth(s)
  for v = lo, hi + 0.001, 0.5 do
    local a = FROM + SWEEP * at(v)
    local c, sn = math.cos(a), math.sin(a)
    love.graphics.setColor(colors.paint)
    local inner = math.abs(v) < 0.01 and 8 or 6
    love.graphics.line(cx + c * (r - inner * s), cy + sn * (r - inner * s), cx + c * (r - 2 * s), cy + sn * (r - 2 * s))
  end
  ui.text(t("hud.boost"), cx - r, cy - r * 0.45, 4 * s, colors.muted, "center", 2 * r)
  ui.text(string.format("%+.1f", b), cx - r, cy + r * 0.42, 4 * s, b > 0 and colors.marshal or colors.paint, "center", 2 * r)
  if car.spec.sequential then
    -- The second turbo's lamp, under the needle's hub.
    local c, on = colors.sectorPurple, secondIn(car, b)
    love.graphics.setColor(c[1], c[2], c[3], on and 1 or 0.2)
    love.graphics.circle("fill", cx, cy + r * 0.2, 2 * s)
  end
  needle(cx, cy, r, at(b), s)
end

local function pedalPair(car, x, y, w, h, s)
  local t, br = pedals(car)
  local bw = 8 * s
  vbar(x + w / 2 - bw - 2 * s, y + 4 * s, bw, h - 14 * s, t, colors.sectorGreen)
  vbar(x + w / 2 + 2 * s, y + 4 * s, bw, h - 14 * s, br, colors.kerb)
  ui.text("T", x + w / 2 - bw - 2 * s, y + h - 9 * s, 4 * s, colors.muted, "center", bw)
  ui.text("B", x + w / 2 + 2 * s, y + h - 9 * s, 4 * s, colors.muted, "center", bw)
end

local function drawDial(car, x, y, w, h, s, alpha)
  local forced = boost(car) ~= nil
  -- Level with the middle of the dial.
  if forced then
    local d = h / 2 - 2 * s
    boostDial(car, x + w / 2, y + h / 2, d / 2, s)
  elseif pedalsShown(car) then
    ui.panel(x, y + h / 4, w, h / 2, alpha)
    pedalPair(car, x, y + h / 4, w, h / 2, s)
  end
end

-- BAR: sticks ------------------------------------------------------------------

local function drawColumn(car, x, y, w, h, s, alpha)
  local spec = car.spec
  local t, br = pedals(car)
  local b, peak = boost(car)
  local shown = pedalsShown(car)
  local n = (shown and 2 or 0) + (b and 1 or 0)
  if n == 0 then return end
  local bw, gap = 6 * s, 3 * s
  -- The boost stick alone gets a narrow panel against the dash.
  if n == 1 then x, w = x + w - bw - 2 * gap, bw + 2 * gap end
  ui.panel(x, y, w, h, alpha)
  local top = y + 5 * s
  local bh = y + h - 9 * s - top
  local x0 = x + (w - (n * bw + (n - 1) * gap)) / 2
  local col = 0
  local function nextX() col = col + 1 return x0 + (col - 1) * (bw + gap) end
  local function label(text, sx) ui.text(text, sx, y + h - 7 * s, 4 * s, colors.muted, "center", bw) end
  if shown then
    local tx = nextX()
    vbar(tx, top, bw, bh, t, colors.sectorGreen)
    label("T", tx)
    local brx = nextX()
    vbar(brx, top, bw, bh, br, colors.kerb)
    label("B", brx)
  end
  if b then
    local bx = nextX()
    -- Zero partway up: vacuum below it, boost above.
    local zeroAt = -VACUUM / (peak - VACUUM)
    love.graphics.setColor(1, 1, 1, 0.12)
    love.graphics.rectangle("fill", bx, top, bw, bh)
    local zy = top + bh * (1 - zeroAt)
    if b >= 0 then
      love.graphics.setColor(colors.marshal)
      local len = (zy - top) * b / peak
      love.graphics.rectangle("fill", bx, zy - len, bw, len)
    else
      love.graphics.setColor(colors.muted)
      love.graphics.rectangle("fill", bx, zy, bw, (top + bh - zy) * b / VACUUM)
    end
    love.graphics.setColor(colors.paint)
    love.graphics.rectangle("fill", bx - s, zy - 0.5 * s, bw + 2 * s, s)
    label("+", bx)
    if spec.sequential then
      -- The second turbo's lamp, over the stick.
      local c = colors.sectorPurple
      love.graphics.setColor(c[1], c[2], c[3], secondIn(car, b) and 1 or 0.2)
      love.graphics.rectangle("fill", bx, top - 3 * s, bw, 2 * s)
    end
  end
end

-- Draws the gauges into the left of the dash box, x, y, w, h, and returns the
-- box left for the dash itself.
function gauges.draw(car, x, y, w, h, s, round, alpha)
  local gw = gauges.grow(round)
  local pw = (gw - 4) * s
  if round then
    drawDial(car, x, y, pw, h, s, alpha)
  else
    drawColumn(car, x, y, pw, h, s, alpha)
  end
  return x + gw * s, y, w - gw * s, h
end

return gauges
