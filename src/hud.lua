-- Race HUD, laid out like a broadcast timing screen: the tower top left,
-- the dash bottom right, and everything else out of the way of the road.
local ui = require("src.ui")
local t = require("src.text")
local colors = require("src.colors")
local settings = require("src.settings")
local minimap = require("src.minimap")
local touch = require("src.touch")
local dynamics = require("src.sim.dynamics")
local gauges = require("src.hud_gauges")

local hud = {}

local DASH_W, DASH_H = 112, 44
local ROUND_D = 80  -- the ROUND dash, across: room inside the ticks for three digits
-- With touch controls up the car sits low in the middle, where a dash would hide
-- it, so the dash is see-through there and goes to the top unless asked not to.
local DASH_ALPHA, TOUCH_DASH_ALPHA = 0.8, 0.5

-- How long the finish banner holds the screen before the results open.
hud.FINISH_HOLD = 3
local BANNER_IN, BANNER_OUT = 0.35, 0.25

-- In the middle of the screen the dash stays where it was without the gauges,
-- clear of the top buttons on the right, and they hang off its left side.
local function centredX(sw, w, s)
  return (sw - w - gauges.grow(settings.dashStyle == "round") * s) / 2
end

local function dashSize(s)
  local round = settings.dashStyle == "round"
  local gw = gauges.grow(round)
  if round then return (ROUND_D + gw) * s, ROUND_D * s end
  return (DASH_W + gw) * s, DASH_H * s
end

-- The dash moves out from under the right thumb when touch controls are up, to
-- the top middle, or the bottom middle with DASH PLACE on BOTTOM. With two at a
-- screen, each dash sits at the outside edge of its own half, away from the map
-- on the seam. Returns x, y, w, h.
function hud.dashBox(sw, sh, s, left)
  local w, h = dashSize(s)
  if left then return 8 * s, sh - h - 8 * s, w, h end
  if touch.shown() then
    if settings.dashPlace == "bottom" then return centredX(sw, w, s), sh - h - 8 * s, w, h end
    return centredX(sw, w, s), 8 * s, w, h
  end
  return sw - w - 8 * s, sh - h - 8 * s, w, h
end

local function dashOnTop()
  return touch.shown() and settings.dashPlace ~= "bottom"
end

-- Where the things in the top middle (pace notes, the drift score) start: under
-- the dash when it's up there.
function hud.topClear(sw, sh, s)
  if not dashOnTop() then return 8 * s end
  local _, y, _, h = hud.dashBox(sw, sh, s)
  return y + h + 6 * s
end

function hud.formatTime(t)
  if not t then return "--:--.---" end
  local minutes = math.floor(t / 60)
  local seconds = t - minutes * 60
  return string.format("%d:%06.3f", minutes, seconds)
end

local function speedText(car)
  local v = car:getSpeed()
  if settings.units == "mph" then return math.floor(v * 2.237 + 0.5), t("units.mph") end
  return math.floor(v * 3.6 + 0.5), t("units.kmh")
end

hud.TOWER_W = 118

-- The lap and its time are the focus car's: the player's, or with two at a
-- screen, whoever of them is ahead.
-- With touch controls on a phone the tower shows only the cars either side of
-- the player's, so the corner stays clear for the thumbs.
local function compactTower()
  return touch.shown()
end

-- Which of the order the tower lists: all of it, or the player and either side.
local function towerRows(order, focus, compact)
  if not compact or #order <= 3 then
    local all = {}
    for i = 1, #order do all[i] = i end
    return all
  end
  local at = 1
  for i, car in ipairs(order) do
    if car == focus then at = i end
  end
  local first = math.max(1, math.min(at - 1, #order - 2))
  return { first, first + 1, first + 2 }
end

function hud.towerHeight(s, cars, compact)
  local rows = compact and math.min(cars, 3) or cars
  return 11 * s * (rows + 1)
end

-- A flash over the tower when something on it changes: a new lap, a place won
-- or lost. Marks are kept on the car, by race time, so a pause holds them.
local PULSE = 0.8
local function pulse(race, car, key, value)
  local marks = car.hudMarks or {}
  car.hudMarks = marks
  local m = marks[key]
  if not m then
    m = { value = value, at = -math.huge }
    marks[key] = m
  elseif m.value ~= value then
    m.up, m.value, m.at = value < m.value, value, race.time
  end
  local t = race.time - m.at
  if t < 0 or t >= PULSE then return 0, m end
  return (1 - t / PULSE) ^ 2, m
end

local function flash(c, amount, x, y, w, h)
  if amount <= 0 then return end
  love.graphics.setColor(c[1], c[2], c[3], 0.55 * amount)
  love.graphics.rectangle("fill", x, y, w, h)
end

local function drawTower(race, s, x, y, focus, compact)
  local order = race.order
  x, y = x or 8 * s, y or 8 * s
  focus = focus or race.player
  local rowH, size = 11 * s, 6 * s
  local w = hud.TOWER_W * s
  local shown = towerRows(order, focus, compact)
  ui.panel(x, y, w, rowH * (#shown + 1), 0.8)
  local lap = race:currentLap(focus)
  flash(colors.marshal, (pulse(race, focus, "lap", lap)), x, y, w, rowH)
  ui.text(t("hud.lap", { lap = lap, laps = race.laps }), x + 4 * s, y + 3 * s, size, colors.marshal)
  ui.text(hud.formatTime(race.time - focus.lapStart):sub(1, 7), x, y + 3 * s, size, colors.paint, "right", w - 4 * s)
  y = y + rowH

  local leader = order[1]
  -- Where last place goes out each lap, whoever's last still running is in danger.
  local danger = race.kind.knockout and race:lastRunning() or nil
  for row, i in ipairs(shown) do
    local car = order[i]
    local ry = y + (row - 1) * rowH
    if car.isPlayer then
      love.graphics.setColor(colors.marshal[1], colors.marshal[2], colors.marshal[3], 0.2)
      love.graphics.rectangle("fill", x, ry, w, rowH)
      -- Green for a place won, red for one lost.
      local amount, m = pulse(race, car, "place", i)
      flash(m.up and colors.sectorGreen or colors.kerb, amount, x, ry, w, rowH)
    end
    love.graphics.setColor(car.color)
    love.graphics.rectangle("fill", x + 2 * s, ry + 2 * s, 2 * s, rowH - 4 * s)
    local gap
    if car == leader then
      gap = t("hud.lead")
    elseif car.retired or car.outAt then
      gap = t("hud.out")
    elseif car.finished and car.finishTime and leader.finishTime then
      gap = string.format("+%.1f", car.finishTime - leader.finishTime)
    else
      -- Convert the distance gap into seconds at the follower's pace.
      local behind = leader.distance - car.distance
      local pace = math.max(12, car:getSpeed() * 12)
      gap = string.format("+%.1f", behind / pace)
    end
    local ink = car == danger and colors.kerb or (car.isPlayer and colors.marshal or colors.paint)
    ui.text(i .. " " .. car.name, x + 7 * s, ry + 3 * s, size, ink)
    ui.text(gap, x, ry + 3 * s, size, colors.muted, "right", w - 4 * s)
  end
end

local function drawTrialPanel(race, ctx, s)
  local x, y = 8 * s, 8 * s
  local rowH, size = 11 * s, 6 * s
  local car = race.player
  -- Each rule keeps its own best, so say whose this is: small, after the label.
  local rule = race.rules == "open" and t("rules.open") or t("rules.clean")
  local ruleX = 7 * s + ui.font(size):getWidth(t("hud.best"))
  -- Wide enough for the longest label and a time.
  local label = math.max(ruleX + ui.font(4 * s):getWidth(rule), 4 * s + ui.font(size):getWidth(t("hud.last")))
  local w = math.max(118 * s, label + 5 * s + ui.font(size):getWidth("0:00.000") + 4 * s)
  -- A lap off the board, being chased: whose, and the time to beat.
  local chase = ctx.boardGhost
  ui.panel(x, y, w, rowH * (chase and 4 or 3), 0.8)
  local current = race.phase == "racing" and race.time - car.lapStart or 0
  ui.text(t("hud.now"), x + 4 * s, y + 3 * s, size, colors.muted)
  ui.text(hud.formatTime(current), x, y + 3 * s, size, car.lapClean and colors.paint or colors.kerb, "right", w - 4 * s)
  ui.text(t("hud.last"), x + 4 * s, y + rowH + 3 * s, size, colors.muted)
  ui.text(hud.formatTime(car.lastLap), x, y + rowH + 3 * s, size, colors.paint, "right", w - 4 * s)
  ui.text(t("hud.best"), x + 4 * s, y + rowH * 2 + 3 * s, size, colors.muted)
  ui.text(rule, x + ruleX, y + rowH * 2 + 4 * s, 4 * s, colors.muted)
  ui.text(hud.formatTime(ctx.bestLap), x, y + rowH * 2 + 3 * s, size, colors.sectorPurple, "right", w - 4 * s)
  if chase then
    ui.text(chase.name, x + 4 * s, y + rowH * 3 + 3 * s, size, colors.marshal, "left", w - 8 * s)
    ui.text(hud.formatTime(chase.time), x, y + rowH * 3 + 3 * s, size, colors.marshal, "right", w - 4 * s)
  end
end

-- The drift score in the top left, where a race has its tower (drift modes have
-- none), clear of the pace notes in the middle: the clock against it, the score
-- banked, and the combo building with its multiplier.
-- With two at a screen it goes in each half's outer corner, under the player tag.
local function drawDrift(view, sw, sh, s, race, split)
  local drift = view.car.drift
  if not drift then return end
  local x, y, w = 8 * s, 8 * s, hud.TOWER_W * s
  if split then
    w = 80 * s
    x, y = view.index == 1 and 8 * s or sw - w - 8 * s, 26 * s
  end
  local clock = race and race.clock
  local building = drift.combo > 1
  local h = 28 * s + (clock and 11 * s or 0) + (building and 11 * s or 0)
  ui.panel(x, y, w, h, 0.8)
  if clock then
    local left = math.max(0, clock - (race.phase == "countdown" and 0 or race.time))
    local c = left < 10 and colors.kerb or colors.marshal
    ui.text(t("hud.time"), x + 4 * s, y + 3 * s, 6 * s, colors.muted)
    ui.text(string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)), x, y + 3 * s, 6 * s, c,
      "right", w - 4 * s)
    y = y + 11 * s
  end
  ui.text(string.format("%d", math.floor(drift.total)), x + 4 * s, y + 3 * s, 14 * s, colors.paint)
  ui.text(t("hud.driftScore"), x + 4 * s, y + 19 * s, 6 * s, colors.muted)
  if building then
    local c = drift.chain > 1 and colors.sectorPurple or colors.marshal
    ui.text(string.format("+%d", math.floor(drift.combo)), x + 4 * s, y + 30 * s, 6 * s, c)
    if drift.chain > 1 then
      ui.text(string.format("X%d", drift.chain), x, y + 30 * s, 6 * s, c, "right", w - 4 * s)
    end
  end
end

-- The nearest size the pixel font draws cleanly at: a whole multiple of 8.
local function crisp(size)
  return math.max(8, math.floor(size / 8 + 0.5) * 8)
end

-- The ROUND dash: a rev dial with the speed in the middle, the gear under it and
-- the boost tank round the rim.
local DIAL_FROM, DIAL_SWEEP = math.pi * 0.75, math.pi * 1.5
local function drawRound(car, x, y, d, s, alpha)
  local model, spec = car.model, car.spec
  local cx, cy, r = x + d / 2, y + d / 2, d / 2
  local panel = colors.asphaltDeep
  love.graphics.setColor(panel[1], panel[2], panel[3], alpha)
  love.graphics.circle("fill", cx, cy, r)
  love.graphics.setLineStyle("smooth")

  -- The revs as lit ticks round the dial.
  local ticks = 20
  local ratio = model.rpm / spec.redline
  local step = DIAL_SWEEP / ticks
  love.graphics.setLineWidth(4 * s)
  for i = 1, ticks do
    local t = i / ticks
    local c = t < 0.62 and colors.sectorGreen or (t < 0.86 and colors.marshal or colors.kerb)
    love.graphics.setColor(c[1], c[2], c[3], ratio >= t - 0.02 and 1 or 0.16)
    local a = DIAL_FROM + (i - 1) * step
    love.graphics.arc("line", "open", cx, cy, r - 7 * s, a + step * 0.12, a + step * 0.88, 3)
  end
  -- At the lights, where the revs should be for the launch.
  if model.rev then
    love.graphics.setColor(colors.paint)
    love.graphics.setLineWidth(1.5 * s)
    love.graphics.arc("line", "open", cx, cy, r - 11 * s, DIAL_FROM + DIAL_SWEEP * dynamics.LAUNCH_LOW,
      DIAL_FROM + DIAL_SWEEP * dynamics.LAUNCH_HIGH, 8)
  end
  -- The boost tank round the rim.
  local fill, c = model.boostTank / spec.boostTime, colors.sectorGreen
  if model.boostState == "active" then
    c = colors.sectorPurple
  elseif model.boostFilling then
    c = colors.marshal
  elseif model.boostState == "cooldown" then
    c = colors.muted
  end
  love.graphics.setLineWidth(2 * s)
  love.graphics.setColor(1, 1, 1, 0.12)
  love.graphics.arc("line", "open", cx, cy, r - 1.5 * s, DIAL_FROM, DIAL_FROM + DIAL_SWEEP, 32)
  if fill > 0.005 then
    love.graphics.setColor(c)
    love.graphics.arc("line", "open", cx, cy, r - 1.5 * s, DIAL_FROM, DIAL_FROM + DIAL_SWEEP * fill, 32)
  end
  -- The needle.
  local a = DIAL_FROM + DIAL_SWEEP * math.min(1.04, ratio)
  love.graphics.setColor(colors.kerb)
  love.graphics.setLineWidth(1.5 * s)
  love.graphics.line(cx + math.cos(a) * r * 0.5, cy + math.sin(a) * r * 0.5,
    cx + math.cos(a) * (r - 9 * s), cy + math.sin(a) * (r - 9 * s))

  -- The pixel font only holds together at whole multiples of its 8-pixel grid, so
  -- the dial's words are snapped to one, and the gear set in its box by the ink,
  -- since each glyph carries a blank column and row on its right and bottom.
  local speed, unit = speedText(car)
  local big, small = crisp(14 * s), crisp(4 * s)
  local speedY = math.floor(cy - big * 0.8)
  ui.text(tostring(speed), x, speedY, big, colors.paint, "center", d)
  ui.text(unit, x, speedY + big + 2 * s, small, colors.muted, "center", d)
  ui.text(t("hud.rpm", { rpm = gauges.rpmText(car) }), x, speedY + big + small + 4 * s, small, colors.paint, "center", d)
  local gear = model.reverse and "R" or tostring(model.gear)
  local size = crisp(9 * s)
  local box = size + 2 * math.floor(2 * s + 0.5)
  local bx, by = math.floor(cx - box / 2 + 0.5), math.floor(y + d - box - 3 * s + 0.5)
  love.graphics.setColor(colors.paint)
  love.graphics.rectangle("fill", bx, by, box, box)
  local ink = size * 7 / 8
  ui.text(gear, bx + (box - ink) / 2, by + (box - ink) / 2, size, colors.asphaltDeep)
end

local function drawDash(car, sw, sh, s, left)
  local model = car.model
  local spec = car.spec
  local x, y, w, h = hud.dashBox(sw, sh, s, left)
  local alpha = touch.shown() and not left and TOUCH_DASH_ALPHA or DASH_ALPHA
  x, y, w, h = gauges.draw(car, x, y, w, h, s, settings.dashStyle == "round", alpha)
  if settings.dashStyle == "round" then
    drawRound(car, x, y, w, s, alpha)
    return
  end
  ui.panel(x, y, w, h, alpha)

  -- Rev lights, the way a real wheel shows them, after the revs in numbers.
  do
    ui.text(gauges.rpmText(car), x + 4 * s, y + 3 * s, 5 * s, colors.paint)
    local lx = x + 28 * s
    local blocks = 12
    local bw = (x + w - 4 * s - lx) / blocks
    local ratio = model.rpm / spec.redline
    for i = 1, blocks do
      local t = i / blocks
      local c = t < 0.62 and colors.sectorGreen or (t < 0.86 and colors.marshal or colors.kerb)
      local lit = ratio >= t - 0.02
      love.graphics.setColor(c[1], c[2], c[3], lit and 1 or 0.14)
      love.graphics.rectangle("fill", lx + (i - 1) * bw, y + 4 * s, bw - s, 5 * s)
    end
    -- At the lights, a bar marks where the revs should be for the launch.
    if model.rev then
      local span = blocks * bw
      love.graphics.setColor(colors.paint)
      love.graphics.rectangle("fill", lx + span * dynamics.LAUNCH_LOW, y + 10 * s,
        span * (dynamics.LAUNCH_HIGH - dynamics.LAUNCH_LOW), 2 * s)
    end
  end

  local speed, unit = speedText(car)
  ui.text(tostring(speed), x, y + 14 * s, 16 * s, colors.paint, "right", w - 28 * s)
  ui.text(unit, x, y + 33 * s, 5 * s, colors.muted, "right", w - 28 * s)

  local gear = model.reverse and "R" or tostring(model.gear)
  local boxX = x + w - 24 * s
  love.graphics.setColor(colors.paint)
  love.graphics.rectangle("fill", boxX, y + 13 * s, 20 * s, 20 * s)
  ui.text(gear, boxX, y + 15 * s, 16 * s, colors.asphaltDeep, "center", 20 * s + 2)

  -- Boost gauge
  local fill, c = model.boostTank / spec.boostTime, colors.sectorGreen
  if model.boostState == "active" then
    c = colors.sectorPurple
  elseif model.boostFilling then
    c = colors.marshal
  elseif model.boostState == "cooldown" then
    c = colors.muted
  end
  local bx, by, bwidth = x + 4 * s, y + 36 * s, 56 * s
  love.graphics.setColor(1, 1, 1, 0.12)
  love.graphics.rectangle("fill", bx, by, bwidth, 4 * s)
  love.graphics.setColor(c)
  love.graphics.rectangle("fill", bx, by, bwidth * fill, 4 * s)

  -- Assist activity
  local tagY = y + 14 * s
  if model.tcActive > 0 then ui.text("TC", x + 4 * s, tagY, 5 * s, colors.marshal) end
  if model.absActive > 0 then ui.text("ABS", x + 4 * s, tagY + 7 * s, 5 * s, colors.marshal) end
  if model.escActive > 0.15 then ui.text("ESC", x + 4 * s, tagY + 14 * s, 5 * s, colors.marshal) end
end

-- Sits on top of the dash while the car is being towed.
local function drawSlipstream(car, sw, sh, s, left)
  local amount = car.model.slipstream
  if amount < 0.03 then return end
  local x, dy, w, dh = hud.dashBox(sw, sh, s, left)
  local h = 12 * s
  -- Over the dash, or under it when the dash is at the top.
  local y = dy - h - 2 * s
  if not left and dashOnTop() then y = dy + dh + 2 * s end
  local alpha = math.min(1, amount * 4)
  local panel = colors.asphaltDeep
  love.graphics.setColor(panel[1], panel[2], panel[3], 0.8 * alpha)
  love.graphics.rectangle("fill", x, y, w, h)
  local c = colors.marshal
  love.graphics.setColor(c[1], c[2], c[3], alpha)
  love.graphics.rectangle("fill", x + 4 * s, y + h - 3 * s, (w - 8 * s) * amount, 2 * s)
  ui.text(t("hud.slipstream"), x + 4 * s, y + 2 * s, 5 * s, { c[1], c[2], c[3], alpha })
end

-- Five pods of red lights, one on with each beep; lights out, and GO. The
-- state is the race's own (Race:startLights), the same the gantry shows.
local LIGHTS_GONE = 0.9   -- seconds after lights out before the panel is gone
local POP = 0.14          -- a light flares this long as it comes on

local function lamp(x, y, r, on, pop)
  if on then
    love.graphics.setBlendMode("add")
    love.graphics.setColor(1, 0.12, 0.06, 0.08 + 0.18 * pop)
    love.graphics.circle("fill", x, y, r * 1.75)
    love.graphics.setColor(1, 0.16, 0.08, 0.22)
    love.graphics.circle("fill", x, y, r * 1.25)
    love.graphics.setBlendMode("alpha")
    love.graphics.setColor(colors.kerb)
    love.graphics.circle("fill", x, y, r)
    love.graphics.setColor(1, 0.72, 0.62, 0.85)
    love.graphics.circle("fill", x - r * 0.28, y - r * 0.3, r * 0.32)
  else
    love.graphics.setColor(0.17, 0.04, 0.05)
    love.graphics.circle("fill", x, y, r)
    love.graphics.setColor(0.3, 0.08, 0.09)
    love.graphics.setLineWidth(math.max(1, r * 0.18))
    love.graphics.circle("line", x, y, r)
  end
end

local function drawStartLights(race, sw, sh, s, y)
  if race.held then return end
  local lit, out = race:startLights()
  if out and out > LIGHTS_GONE then return end
  local pod, gap, r = 20 * s, 7 * s, 6 * s
  local w = pod * 5 + gap * 4 + 10 * s
  local h = 40 * s
  local x = (sw - w) / 2
  y = y or math.max(sh * 0.18, hud.topClear(sw, sh, s) + 6 * s)
  -- In from above as the lights begin, away once they're out.
  local shown = out and 1 - math.max(0, out - 0.35) / (LIGHTS_GONE - 0.35)
    or math.min(1, (race.timer + (race.holding and 1 or 0)) / 0.2)
  local top = y - (1 - shown) * 18 * s
  ui.panel(x, top, w, h, 0.92 * shown)
  local step = race.startDelay / 6
  for i = 1, 5 do
    local cx = x + 5 * s + (pod + gap) * (i - 1)
    love.graphics.setColor(0.05, 0.05, 0.06, shown)
    love.graphics.rectangle("fill", cx, top + 4 * s, pod, h - 8 * s, 3 * s)
    local on = not out and i <= lit
    local pop = on and math.max(0, 1 - (race.timer - i * step) / POP) or 0
    for row = 0, 1 do lamp(cx + pod / 2, top + 12 * s + row * 16 * s, r, on, pop) end
  end
  if out then
    -- GO in the middle of the road, fading. A green badge: the font's G and O
    -- are thin rings this big.
    local k = math.min(1, out / LIGHTS_GONE)
    local c, fade = colors.sectorGreen, 1 - k * k
    love.graphics.push()
    love.graphics.translate(sw / 2, top + h + 22 * s)
    love.graphics.setColor(c[1], c[2], c[3], fade)
    love.graphics.rectangle("fill", -30 * s, -14 * s, 60 * s, 28 * s, 4 * s)
    ui.text(t("hud.go"), -sw / 2, -8 * s, 16 * s, { 0.04, 0.06, 0.05, fade }, "center", sw)
    love.graphics.pop()
  else
    ui.panel((sw - 200 * s) / 2, top + h + 3 * s, 200 * s, 12 * s, 0.8 * shown)
    ui.text(race.holding and t("hud.waitingForDrivers") or t("hud.holdRevs"),
      0, top + h + 6 * s, 6 * s, colors.paint, "center", sw)
  end
end

-- A number of degrees, with a small ring for the sign: the font has no °.
local function drawDegrees(degrees, x, y, size, color)
  local text = tostring(degrees)
  ui.text(text, x, y, size, color)
  local font = ui.font(size)
  love.graphics.setColor(color)
  love.graphics.setLineWidth(math.max(1, size * 0.14))
  love.graphics.circle("line", x + font:getWidth(text) + size * 0.32, y + size * 0.2, size * 0.2)
end

-- The corner coming: an arrow, its grade and BRAKE or LIFT, then how far it turns.
local function drawPaceNote(view, sw, sh, s)
  local pace = view.pace
  if not pace then return end
  local w, h = 58 * s, 26 * s
  local label = pace.degrees and (pace.degrees >= 150 and t("hud.hairpin") or t("hud.turn"))
  if label then
    local big, small = ui.font(8 * s), ui.font(5 * s)
    local degreesW = big:getWidth(tostring(pace.degrees)) + 8 * s * 0.55
    w = 61 * s + math.max(degreesW, small:getWidth(label)) + 6 * s
  end
  local x, y = (sw - w) / 2, hud.topClear(sw, sh, s)
  ui.panel(x, y, w, h, 0.8)

  -- An arrow bending the way the corner goes, tighter for a slower corner.
  local c = pace.brake and colors.kerb or colors.marshal
  local d = pace.direction
  local bend = ({ 1.0, 0.72, 0.46, 0.24 })[pace.grade]
  local cx, cy = x + 14 * s, y + 18 * s
  local tipX = cx + d * 9 * s * bend
  local tipY = cy - 11 * s * (1 - bend * 0.35)
  love.graphics.setColor(c)
  love.graphics.setLineWidth(2.5 * s)
  love.graphics.setLineJoin("miter")
  love.graphics.line(cx, cy, cx, cy - 6 * s, tipX, tipY)
  local ax, ay = tipX - cx, tipY - (cy - 6 * s)
  local len = math.sqrt(ax * ax + ay * ay)
  ax, ay = ax / len, ay / len
  love.graphics.polygon("fill",
    tipX + ax * 4 * s, tipY + ay * 4 * s,
    tipX - ay * 3.5 * s, tipY + ax * 3.5 * s,
    tipX + ay * 3.5 * s, tipY - ax * 3.5 * s)

  ui.text(tostring(pace.grade), x + 27 * s, y + 5 * s, 8 * s, colors.paint)
  ui.text(pace.brake and t("hud.brake") or t("hud.lift"), x + 27 * s, y + 16 * s, 5 * s, c)
  if label then
    love.graphics.setColor(colors.muted)
    love.graphics.rectangle("fill", x + 57 * s, y + 5 * s, 1 * s, 16 * s)
    drawDegrees(pace.degrees, x + 61 * s, y + 5 * s, 8 * s, colors.paint)
    ui.text(label, x + 61 * s, y + 16 * s, 5 * s, colors.muted)
  end
end

local function drawToast(view, sw, sh, s)
  local t = view.toast
  if not t or t.time <= 0 then return end
  local alpha = math.min(1, t.time * 3)
  local c = t.color or colors.paint
  local y = math.max(sh * 0.26, hud.topClear(sw, sh, s) + 34 * s)
  local size = t.size or 8 * s
  local width = ui.font(size):getWidth(t.text) + 16 * s
  local panel = colors.asphaltDeep
  love.graphics.setColor(panel[1], panel[2], panel[3], 0.8 * alpha)
  love.graphics.rectangle("fill", (sw - width) / 2, y - 5 * s, width, size + 10 * s)
  ui.text(t.text, 0, y, size, { c[1], c[2], c[3], alpha }, "center", sw)
end

-- "P2" is a seat online, so a place reads as a place. `unsettled` while a rival may
-- turn out to have been home first (Race:placeSettled): home, and no place yet.
function hud.finishHeading(place, timedOut, out, unsettled)
  if out then return t("results.outIn", { place = t.ordinal(place) }), colors.kerb end
  if timedOut then return t("results.didNotFinish"), colors.kerb end
  if unsettled then return t("results.justFinished"), colors.paint end
  if place == 1 then return t("results.youWin"), colors.marshal end
  return t("results.finished", { place = t.ordinal(place) }), colors.paint
end

-- A drift score with its thousands marked: "12,345 POINTS".
function hud.points(n)
  local text = tostring(math.floor(n))
  while true do
    local done
    text, done = text:gsub("^(%d+)(%d%d%d)", "%1,%2")
    if done == 0 then break end
  end
  return t("results.points", { points = text })
end

-- When a knocked-out car went: "OUT AFTER LAP 2".
function hud.outText(car)
  return t("results.outAfterLap", { lap = car.outLap or 0 })
end

-- The results' heading with two at a screen: whichever of them came home ahead.
function hud.splitHeading(players)
  local best
  for _, car in ipairs(players) do
    if not car.timedOut and (not best or car.place < best.place) then best = car end
  end
  if not best then return t("results.didNotFinish"), colors.kerb end
  if best.place == 1 then return t("results.wins", { name = best.name }), colors.marshal end
  return t("results.finishesAhead", { name = best.name }), colors.paint
end

-- Two rows of chequers across the width, drifting along like a waved flag.
local function drawChequers(x, y, width, size, drift)
  local c = colors.paint
  love.graphics.setColor(c[1], c[2], c[3], 1)
  local offset = drift % (size * 2)
  for row = 0, 1 do
    for column = -2, math.ceil(width / size) do
      if (column + row) % 2 == 0 then
        local left = math.max(x, x + column * size + offset)
        local right = math.min(x + width, x + (column + 1) * size + offset)
        if right > left then love.graphics.rectangle("fill", left, y + row * size, right - left, size) end
      end
    end
  end
end

-- A band of chequered flag sweeps in from both sides as the car crosses.
local function drawFinishBanner(race, car, clock, sw, sh, s)
  if clock >= hud.FINISH_HOLD then return end
  local enter = 1 - (1 - math.min(1, clock / BANNER_IN)) ^ 3
  local open = math.min((hud.FINISH_HOLD - clock) / BANNER_OUT, 1)
  local square = 5 * s
  local bandH = 44 * s
  local y = sh * 0.3 - bandH / 2
  local reach = sw * enter
  local bodyH = bandH * open
  local top = y + (bandH - bodyH) / 2

  -- A scissor is in screen space, and with two at a screen this half may sit to
  -- the right of the window's left edge inside a scissor of its own.
  local ox, oy = love.graphics.transformPoint(0, 0)
  local kx, ky, kw, kh = love.graphics.getScissor()
  love.graphics.intersectScissor(ox, oy + top - square * 2, sw, bodyH + square * 4)
  ui.panel(sw - reach, top - square * 2, reach, bodyH + square * 4, 0.9)
  drawChequers(0, top - square * 2, reach, square, clock * 40 * s)
  drawChequers(sw - reach, top + bodyH, reach, square, -clock * 40 * s)
  love.graphics.setScissor(kx, ky, kw, kh)

  local alpha = math.max(0, math.min(1, (clock - BANNER_IN * 0.5) / BANNER_IN)) * open
  local heading, c = hud.finishHeading(car.place, car.timedOut, car.outAt, not race:placeSettled(car))
  local under = car.outAt and hud.outText(car) or hud.formatTime(car.finishTime)
  if car.drift then
    heading, c = t("results.timeUp"), car.driftRecord and colors.sectorPurple or colors.marshal
    under = hud.points(car.drift.total)
    if car.driftRecord then under = t("results.pointsNewBest", { points = under }) end
  end
  ui.text(heading, 0, y + 6 * s, 20 * s, { c[1], c[2], c[3], alpha }, "center", sw)
  local m = colors.muted
  ui.text(under, 0, y + 30 * s, 8 * s, { m[1], m[2], m[3], alpha }, "center", sw)
end

local function drawWrongWay(car, sw, sh, s)
  if not car.wrongWay then return end
  local pulse = math.sin(love.timer.getTime() * 8) > 0
  if pulse then ui.text(t("hud.wrongWay"), 0, sh * 0.34, 12 * s, colors.kerb, "center", sw) end
end

local function drawDriving(sw, sh, race, ctx, view, s)
  local car = view.car

  local kind = race.kind
  if kind.standings then
    drawTower(race, s, nil, nil, nil, compactTower())
  elseif kind.records then
    drawTrialPanel(race, ctx, s)
  end
  if kind.drift then drawDrift(view, sw, sh, s, race) end

  if settings.minimap and (race.track or race.map) then
    local x, y, size = hud.minimapBox(sw, sh, s)
    ui.panel(x, y, size + 8 * s, size + 8 * s, 0.55)
    minimap.draw(x + 4 * s, y + 4 * s, size, race.cars, car)
  end

  drawDash(car, sw, sh, s)
  drawSlipstream(car, sw, sh, s)
  drawPaceNote(view, sw, sh, s)
  drawStartLights(race, sw, sh, s)
  drawToast(view, sw, sh, s)
  drawWrongWay(car, sw, sh, s)

  if not ctx.paused then touch.draw(sw, sh, car) end
end

-- Where the minimap goes: x, y and the map's size inside its panel. The left
-- thumb lives bottom left, so with touch it moves under the top buttons, and
-- comes down a size.
function hud.minimapBox(sw, sh, s)
  if touch.shown() then
    local size = 64 * s
    return sw - size - 16 * s, 46 * s, size
  end
  local size = 84 * s
  return 8 * s, sh - size - 16 * s, size
end

-- What the touch controls must keep clear of: the dash, the race tower (as many
-- cars as there can be) and the minimap. Each is { name, x, y, w, h }.
-- The dash as it sits with touch controls up.
local function dashZone(sw, sh, s)
  local w, h = dashSize(s)
  local y = settings.dashPlace == "bottom" and sh - h - 8 * s or 8 * s
  return { name = "dash", x = centredX(sw, w, s), y = y, w = w, h = h }
end

function hud.keepOut(sw, sh)
  local s = ui.scale(sw, sh)
  local config = require("src.config")
  local zones = {
    dashZone(sw, sh, s),
    { name = "tower", x = 8 * s, y = 8 * s, w = hud.TOWER_W * s,
      h = hud.towerHeight(s, config.OPPONENTS_MAX + 1, compactTower()) },
  }
  if settings.minimap then
    local x, y, size = hud.minimapBox(sw, sh, s)
    zones[#zones + 1] = { name = "minimap", x = x, y = y, w = size + 8 * s, h = size + 8 * s }
  end
  return zones
end

-- ctx is the session, view the player's own part of it.
function hud.draw(sw, sh, race, ctx, view)
  local s = ui.scale(sw, sh)
  -- Past the line there's nothing left to drive, so the road gets the screen.
  if view.finishClock then
    drawFinishBanner(race, view.car, view.finishClock, sw, sh, s)
  else
    drawDriving(sw, sh, race, ctx, view, s)
  end

  if settings.showFps then
    if touch.shown() then
      -- Beside the dash, out of the way of the buttons.
      local x, y, _, h = hud.dashBox(sw, sh, s)
      ui.text(t("hud.fps", { fps = love.timer.getFPS() }), x - 68 * s, y + h - 6 * s, 6 * s, colors.muted, "right", 64 * s)
    else
      ui.text(t("hud.fps", { fps = love.timer.getFPS() }), sw - 72 * s, 8 * s, 6 * s, colors.muted, "right", 64 * s)
    end
  end
end

-- Two at a screen ---------------------------------------------------------------

-- A half is half as wide, so the HUD comes down a size from the window's.
function hud.splitScale(sw, sh)
  return math.max(1, math.floor(ui.scale(sw, sh) * 0.75 * 2) / 2)
end

-- Whose half this is, top outside corner: name, place, lap.
local function drawPlayerTag(race, view, sw, s)
  local car = view.car
  local w, h = 64 * s, race.kind.standings and 30 * s or 14 * s
  local left = view.index == 1
  local x, y = left and 8 * s or sw - w - 8 * s, 8 * s
  ui.panel(x, y, w, h, 0.8)
  love.graphics.setColor(car.color)
  love.graphics.rectangle("fill", x + 2 * s, y + 2 * s, 2 * s, h - 4 * s)
  ui.text(car.name, x + 7 * s, y + 4 * s, 7 * s, colors.marshal)
  if race.kind.standings then
    ui.text(t.ordinal(car.place), x, y + 4 * s, 7 * s, colors.paint, "right", w - 4 * s)
    ui.text(t("hud.lap", { lap = race:currentLap(car), laps = race.laps }), x + 7 * s, y + 18 * s, 5 * s, colors.muted)
  end
end

-- After the banner a driver home first waits on the other, with their result up.
local function drawWaiting(race, view, sw, sh, s)
  local car = view.car
  local heading, c = hud.finishHeading(car.place, car.timedOut, car.outAt)
  if not race.kind.standings then heading, c = t("results.justFinished"), colors.paint end
  local y = sh * 0.3
  ui.panel(0, y - 8 * s, sw, 40 * s, 0.75)
  ui.text(heading, 0, y, 12 * s, c, "center", sw)
  ui.text(t("hud.waitingForDriver"), 0, y + 18 * s, 5 * s, colors.muted, "center", sw)
end

-- A small chip over each driver's car, so each can tell P1 from P2 at a glance,
-- in their own half and the other's. One driver alone at the screen gets theirs,
-- YOU, to find themselves in a field. Faint, and drawn under the rest of the HUD.
local MARK_ALPHA = 0.75

function hud.drawMarks(view, s)
  for _, mark in ipairs(view.marks or {}) do
    local car = mark.car
    local size = 5 * s
    local w, h = ui.font(size):getWidth(car.name) + 7 * s, size + 4 * s
    local x, y = mark.x - w / 2, mark.y - mark.reach - h - 3 * s
    local panel = colors.asphaltDeep
    love.graphics.setColor(panel[1], panel[2], panel[3], 0.6 * MARK_ALPHA)
    love.graphics.rectangle("fill", x, y, w, h)
    local paint = car.color
    love.graphics.setColor(paint[1], paint[2], paint[3], MARK_ALPHA)
    love.graphics.rectangle("fill", x + s, y + s, 2 * s, h - 2 * s)
    local c = colors.paint
    ui.text(car.name, x + 4.5 * s, y + 2 * s, size, { c[1], c[2], c[3], MARK_ALPHA })
  end
end

-- One driver's half, drawn at 0, 0 in its own space. fullW, fullH are the
-- window's, which set the scale.
function hud.drawView(sw, sh, race, ctx, view, fullW, fullH)
  local s = hud.splitScale(fullW, fullH)
  local car = view.car
  if view.finishClock then
    if view.finishClock < hud.FINISH_HOLD then
      drawFinishBanner(race, car, view.finishClock, sw, sh, s)
    elseif not ctx.finishClock then
      drawWaiting(race, view, sw, sh, s)
    end
    return
  end
  local left = view.index == 1
  hud.drawMarks(view, s)
  drawPlayerTag(race, view, sw, s)
  if race.kind.drift then drawDrift(view, sw, sh, s, race, true) end
  drawDash(car, sw, sh, s, left)
  drawSlipstream(car, sw, sh, s, left)
  drawPaceNote(view, sw, sh, s)
  drawToast(view, sw, sh, s)
  drawWrongWay(car, sw, sh, s)
end

-- What both drivers share, over the seam: the line between the halves, the
-- timing tower and the map.
function hud.drawShared(sw, sh, race, ctx)
  local s = hud.splitScale(sw, sh)
  local mid = math.floor(sw / 2)
  love.graphics.setColor(colors.asphaltDeep)
  love.graphics.rectangle("fill", mid - s, 0, 2 * s, sh)

  local results = ctx.finishClock and ctx.finishClock >= hud.FINISH_HOLD
  if race.kind.standings and not results then
    -- The lap counter follows whichever of the two is ahead.
    local focus = race.player
    for _, car in ipairs(race.players) do
      if car.place < focus.place then focus = car end
    end
    drawTower(race, s, mid - hud.TOWER_W * s / 2, 8 * s, focus)
  end

  if settings.minimap and (race.track or race.map) and not results then
    local size = 84 * s
    local x, y = mid - (size + 8 * s) / 2, sh - size - 16 * s
    ui.panel(x, y, size + 8 * s, size + 8 * s, 0.55)
    minimap.draw(x + 4 * s, y + 4 * s, size, race.cars, race.players)
  end

  -- One set of lights for both, over the seam, under the tower.
  drawStartLights(race, sw, sh, s, sh * 0.32)

  if settings.showFps then
    ui.text(t("hud.fps", { fps = love.timer.getFPS() }), mid - 32 * s, sh - 10 * s, 5 * s, colors.muted, "center", 64 * s)
  end
end

return hud
