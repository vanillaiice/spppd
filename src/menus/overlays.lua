-- Over a race: the pause menu and the results. Both sit in the safe area, as
-- sheets over the race, with buttons a finger can't miss.
local ui = require("src.ui")
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local rm = require("src.race_manager")
local hud = require("src.hud")
local network = require("src.network_manager")
local minimap = require("src.minimap")
local motion = require("src.ui.motion")

local M = {}

-- Rows as buttons, columns across, with any row that has choices as a full-width
-- option. Returns how tall they came out, or with measure, only that.
local function stack(listId, rows, x, y, w, s, columns, measure)
  local gap = theme.gap("md", s)
  local bh = theme.buttonH(s)
  local cy, col = y, 0
  local xs, cw = kit.columns(x, w, columns, gap)
  local first = true
  for _, row in ipairs(rows) do
    local spec = common.spec(row)
    local id = common.rowId(listId, row)
    if spec.kind ~= "action" then
      if col > 0 then cy, col = cy + bh + gap, 0 end
      if not measure then kit.option(id, x, cy, w, theme.rowH(s), s, spec) end
      cy = cy + theme.rowH(s) + gap
    else
      if not measure then
        local style = row.primary and "primary" or "secondary"
        if kit.button(id, row.label, xs[col + 1], cy, cw, bh, s, { style = style, disabled = row.disabled,
          default = first }) then
          row.activate()
        end
      end
      first = false
      col = col + 1
      if col >= columns then cy, col = cy + bh + gap, 0 end
    end
  end
  if col > 0 then cy = cy + bh + gap end
  return cy - y - gap
end

-- What the race is at, as the pause screen shows it: { label, value, colour }.
function M.pauseFacts(race)
  local car, kind = race.player, race.kind
  local list = {}
  if kind.standings and #race.order > 1 then
    list[#list + 1] = { "POSITION", car.place .. "/" .. #race.order, "accent" }
  end
  if kind.laps then list[#list + 1] = { "LAP", race:currentLap(car) .. "/" .. race.laps } end
  if car.drift then list[#list + 1] = { "SCORE", tostring(math.floor(car.drift.total)), "accent" } end
  if race.clock then
    list[#list + 1] = { "TIME LEFT", hud.formatTime(math.max(0, race.clock - math.max(0, race.time))) }
  else
    list[#list + 1] = { "TIME", hud.formatTime(math.max(0, race.time)) }
  end
  if car.bestLap then list[#list + 1] = { "BEST LAP", hud.formatTime(car.bestLap), "record" } end
  return list
end

-- Where the race is: the track and mode, the car, the map with everyone on it,
-- and the figures across the foot. Slides in from the left as the pause opens.
local function raceCard(heading, x, y, w, h, s, roomy)
  local race = rm.race()
  local car = race.player
  local pad = theme.gap("lg", s)
  kit.panel(x, y, w, h, s, theme.alpha.bar, theme.CUT * 2 * s)
  kit.kerb(x, y, w, 3 * s, s)
  -- The heading: big while it's PAUSED, smaller when it says more.
  local role = kit.width("display", s, heading) <= w - 2 * pad and "display" or "title"
  local ty = y + 3 * s + pad
  kit.text(role, s, heading, x + pad, ty, "accent")
  ty = ty + theme.textSize(role, s) + theme.gap("md", s)
  local opts = rm.opts()
  local entry, map = opts.entry, not race.track and opts.map
  local where = (entry and (entry.title or entry.name) or map and map.title or (race.track and "TRACK" or "THE LOT")):upper()
  kit.text("label", s, where, x + pad, ty, "text")
  local whereW = kit.width("label", s, where)
  kit.label("caption", s, race.kind.name, x + pad + whereW + theme.gap("md", s), ty, w, theme.textSize("label", s),
    "dim")
  ty = ty + theme.textSize("label", s) + theme.gap("md", s)

  -- The figures along the foot, a column each.
  local facts = M.pauseFacts(race)
  local fw = (w - 2 * pad) / #facts
  -- In the timing screen's pixel figures, or where they won't fit, in plain ones.
  local valueRole = "number"
  for _, f in ipairs(facts) do
    if kit.width("number", s, f[2]) > fw - theme.gap("md", s) then valueRole = "heading" end
  end
  local capH, numH = theme.textSize("caption", s), theme.textSize(valueRole, s)
  local factsH = capH + theme.gap("xs", s) + numH
  local fy = y + h - pad - factsH
  for i, f in ipairs(facts) do
    local fx = x + pad + (i - 1) * fw
    kit.text("caption", s, f[1], fx, fy, "dim")
    kit.text(valueRole, s, f[2], fx, fy + capH + theme.gap("xs", s), f[3] or "text")
  end
  theme.set("line")
  love.graphics.setLineWidth(math.max(1, s))
  love.graphics.line(x + pad, fy - theme.gap("md", s), x + w - pad, fy - theme.gap("md", s))

  -- Between them, with room: the map on the left and the car on the right.
  local my = ty + theme.gap("xs", s)
  local mh = fy - theme.gap("lg", s) - my
  if not roomy or mh < 48 * s then return end
  -- The lot has no map to show: the car takes the room.
  local size = (race.track or map) and math.min(mh, (w - 2 * pad) * 0.55) or 0
  if size > 0 then
    local before = ui.clip(x + pad, my, w - 2 * pad, mh)
    minimap.draw(x + pad, my + (mh - size) / 2, size, race.cars, car)
    ui.unclip(before)
  end
  local cx0 = x + pad + (size > 0 and size + theme.gap("lg", s) or 0)
  local cw = x + w - pad - cx0
  if cw < 40 * s then return end
  local nameH = theme.textSize("label", s)
  local carSize = math.min(cw * 0.9, (mh - nameH - theme.gap("md", s)) * 1.9, 110 * s)
  local cy = my + (mh - nameH - theme.gap("sm", s)) / 2
  common.car(car.spec, car.color, cx0 + cw / 2, cy, carSize, 0)
  kit.text("label", s, car.spec.name, cx0, cy + carSize * 0.32 + theme.gap("sm", s), "text", "center", cw)
end

function M.pause(menu, fullW, fullH)
  ui.inSafeArea(fullW, fullH, function(w, h)
    local s = ui.scale(w, h)
    if menu.touchEditing then
      local layout = require("src.menus.touch_layout")
      layout.draw(menu, w, h, s, rm.race().player)
      if menu.touchEditing and ui.consumeBack() then layout.cancel() end
      return
    end
    local rows, heading, list = menu.pauseRows()
    local pad = theme.gap("lg", s)
    local gap = theme.gap("lg", s)
    kit.scrim()
    -- The race card on the left and the buttons beside it, or on a tall screen the
    -- card above them.
    local tall = h > w
    local total = math.min(w - 2 * pad, 540 * s)
    local bw = tall and total or math.max(150 * s, math.min(240 * s, total * 0.38))
    local columns = 1
    local buttons = stack(list, rows, 0, 0, bw, s, columns, true)
    if not tall and buttons > h - 2 * pad then
      columns, bw = 2, total * 0.5
      buttons = stack(list, rows, 0, 0, bw, s, columns, true)
    end
    local cardW = tall and total or total - bw - gap
    local cardH = tall and math.min(h - 2 * pad - buttons - gap, 220 * s)
      or math.min(h - 2 * pad, math.max(buttons, 200 * s))
    local ox = (w - total) / 2
    local oy = tall and (h - cardH - gap - buttons) / 2 or (h - cardH) / 2
    -- In as it opens: the card from the left, quickly.
    motion.to("pause:in", 0, 0)
    local come = motion.to("pause:in", 1, 14)
    love.graphics.push()
    love.graphics.translate(-(1 - come) * 24 * s, 0)
    raceCard(heading, ox, oy, cardW, cardH, s, not tall or cardH >= 160 * s)
    love.graphics.pop()
    if tall then
      stack(list, rows, ox, oy + cardH + gap, bw, s, columns)
    else
      stack(list, rows, ox + cardW + gap, oy + math.max(0, (cardH - buttons) / 2), bw, s, columns)
    end
    if ui.consumeBack() then
      if menu.voting then menu.voting = false else rm.setPaused(false) end
    end
  end)
end

function M.results(menu, fullW, fullH)
  ui.inSafeArea(fullW, fullH, function(w, h)
    local s = ui.scale(w, h)
    local race = rm.race()
    local slide = math.min(1, rm.resultsAge() / menu.RESULTS_SLIDE)
    local ease = 1 - (1 - slide) ^ 3
    love.graphics.push()
    love.graphics.origin()
    theme.set({ 0, 0, 0 }, 0.5 * ease)
    love.graphics.rectangle("fill", 0, 0, fullW, fullH)
    love.graphics.pop()

    local rows, panel = menu.resultsRows()
    local pad = theme.gap("lg", s)
    local sw = math.min(w - 2 * pad, 340 * s)
    if panel then
      -- CHANGE CAR or CHANGE TRACK between online races: their rows in a sheet.
      local sh = math.min(h - 2 * pad, #rows * theme.rowH(s) + 60 * s)
      local ix, iy, iw, ih = kit.sheet((w - sw) / 2, (h - sh) / 2, sw, sh, s,
        panel == "car" and "CHANGE CAR" or "CHANGE TRACK")
      common.rows("results/" .. panel, rows, ix, iy, iw, ih, s)
      return
    end

    local ranked = rm.isOnline() and network.isRanked()
    -- One line a car, or with a drift score, a line a figure of it.
    local lines = {}
    local heading, headingColor
    local drift = race.player.drift
    if drift and race.clock then
      local was = race.player.driftBefore
      lines = {
        { "SCORE", hud.points(drift.total), true },
        { "BEST COMBO", hud.points(drift.best) },
        { "TOP MULTIPLIER", "X" .. drift.top },
        { "BEST BEFORE", was and hud.points(was) or "NONE" },
      }
      heading, headingColor = "TIME UP", theme.color.accent
      if race.player.driftRecord then heading, headingColor = "NEW BEST", theme.color.record end
    else
      for _, car in ipairs(race.order) do
        local name = car.setupText and (car.name .. "  " .. car.spec.name .. "  " .. car.setupText) or car.name
        -- The panel opens with the others still out there: they fill in as they finish.
        local t = car.finished and hud.formatTime(car.finishTime)
          or (car.outAt and hud.outText(car))
          or (car.retired and "LEFT THE RACE")
          or (race.phase == "finished" and "DID NOT FINISH" or "RACING")
        local seat = ranked and network.rated and network.rated.seats[car == race.player and network.slot or car.slot]
        if seat then t = menu.ratedText(seat, t) end
        lines[#lines + 1] = { #lines + 1 .. "   " .. name, t, car.isPlayer }
      end
      heading, headingColor = hud.finishHeading(race.player.place, race.player.timedOut, race.player.outAt)
      if #race.players > 1 then heading, headingColor = hud.splitHeading(race.players) end
    end
    local columns = 2
    local buttons = stack("results", rows, 0, 0, sw - 2 * pad, s, columns, true)
    local headH = theme.textSize("number", s) + theme.gap("lg", s) + 3 * s + pad
    local ratingH = ranked and (theme.textSize("caption", s) + theme.gap("md", s)) or 0
    local room = h - 2 * pad - headH - ratingH - buttons - 2 * pad
    local rowH = math.min(theme.textSize("label", s) + 8 * s, room / #lines)
    local sh = headH + rowH * #lines + ratingH + buttons + 2 * pad
    local x = (w - sw) / 2
    local y = h + ((h - sh) / 2 - h) * ease
    kit.panel(x, y, sw, sh, s, theme.alpha.bar, theme.CUT * 2 * s)
    kit.kerb(x, y, sw, 3 * s, s)

    kit.text("number", s, heading, x, y + 3 * s + pad, headingColor, "center", sw)

    local role = rowH >= theme.textSize("label", s) + 6 * s and "label" or "caption"
    local listY = y + headH
    for i, line in ipairs(lines) do
      local ry = listY + (i - 1) * rowH
      if line[3] then
        theme.set("accent", 0.18)
        love.graphics.rectangle("fill", x + pad * 0.5, ry, sw - pad, rowH)
      end
      kit.label(role, s, line[1], x + pad, ry, sw - 2 * pad, rowH, line[3] and "accent" or "text")
      kit.label(role, s, line[2], x, ry, sw - pad, rowH, "dim", "right")
    end
    if ranked then
      local line, color = menu.ratingLine()
      kit.text("caption", s, line, x + pad, listY + rowH * #lines + 4 * s, color, "center", sw - 2 * pad)
    end
    -- No buttons until it lands, so a press meant for the car can't hit one.
    if slide < 1 then return end
    stack("results", rows, x + pad, y + sh - pad - buttons, sw - 2 * pad, s, columns)
  end)
end

return M
