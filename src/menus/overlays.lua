-- Over a race: the pause menu and the results. Both sit in the safe area, as
-- sheets over the race, with buttons a finger can't miss.
local ui = require("src.ui")
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local rm = require("src.race_manager")
local hud = require("src.hud")
local network = require("src.network_manager")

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
    local sw = math.min(w - 2 * pad, 300 * s)
    -- Two columns on a phone when one would run off the screen.
    local columns = 1
    local titleH = theme.textSize("title", s) + theme.gap("lg", s) + 3 * s + pad
    if titleH + stack(list, rows, 0, 0, sw - 2 * pad, s, 1, true) + 2 * pad > h - 2 * pad then
      columns, sw = 2, math.min(w - 2 * pad, 460 * s)
    end
    local inner = stack(list, rows, 0, 0, sw - 2 * pad, s, columns, true)
    local sh = titleH + inner + pad
    local ix, iy, iw = kit.sheet((w - sw) / 2, math.max(pad, (h - sh) / 2), sw, sh, s, heading)
    stack(list, rows, ix, iy, iw, s, columns)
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
