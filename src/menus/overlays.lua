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

local t = require("src.text")

local M = {}

-- Rows as buttons, columns across, with any row that has choices as a full-width
-- option. Returns how tall they came out, or with measure, only that. between is
-- the space from one line to the next, when it isn't the usual.
local function stack(listId, rows, x, y, w, s, columns, measure, between)
  local gap = theme.gap("md", s)
  local across = gap
  gap = between or gap
  local bh = theme.buttonH(s)
  local cy, col = y, 0
  local xs, cw = kit.columns(x, w, columns, across)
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
        if kit.button(id, spec.label, xs[col + 1], cy, cw, bh, s, { style = style, disabled = row.disabled,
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
-- With two at a screen, where each of them is instead of one POSITION.
function M.pauseFacts(race)
  local car, kind = race.player, race.kind
  local list = {}
  if kind.standings and #race.order > 1 then
    if #race.players > 1 then
      for _, p in ipairs(race.players) do list[#list + 1] = { p.name, p.place .. "/" .. #race.order, "accent" } end
    else
      list[#list + 1] = { t("pause.position"), car.place .. "/" .. #race.order, "accent" }
    end
  end
  if kind.laps then list[#list + 1] = { t("pause.lap"), race:currentLap(car) .. "/" .. race.laps } end
  if car.drift then list[#list + 1] = { t("pause.score"), tostring(math.floor(car.drift.total)), "accent" } end
  if race.clock then
    list[#list + 1] = { t("pause.timeLeft"), hud.formatTime(math.max(0, race.clock - math.max(0, race.time))) }
  else
    list[#list + 1] = { t("pause.time"), hud.formatTime(math.max(0, race.time)) }
  end
  if car.bestLap then list[#list + 1] = { t("pause.bestLap"), hud.formatTime(car.bestLap), "record" } end
  return list
end

-- Where the race is, for the heading: the track, city map or THE LOT.
local function wherePaused(race)
  local opts = rm.opts()
  local entry, map = opts.entry, not race.track and opts.map
  return t.upper(entry and (entry.title or entry.name) or map and map.title or (race.track and t("pause.track") or t("setup.lot")))
end

-- The heading: PAUSED (or what the menu says instead) and under it the track and
-- mode. Returns how tall it is, or with measure, only that.
local function pauseHead(heading, x, y, w, s, measure)
  local role = kit.width("display", s, heading) <= w and "display" or "title"
  local h = theme.textSize(role, s) + theme.gap("sm", s) + theme.textSize("label", s)
  if measure then return h end
  local race = rm.race()
  kit.text(role, s, heading, x, y, "accent")
  local ty = y + theme.textSize(role, s) + theme.gap("sm", s)
  local where = wherePaused(race)
  kit.text("label", s, where, x, ty, "text")
  kit.label("caption", s, race.kind.name, x + kit.width("label", s, where) + theme.gap("md", s), ty, w,
    theme.textSize("label", s), "dim")
  return h
end

-- The figures, a column each, captions over values. Returns how tall they are.
local function factsHeight(s)
  return theme.textSize("caption", s) + theme.gap("xs", s) + theme.textSize("heading", s)
end

local function drawFacts(facts, x, y, w, s)
  local fw = w / #facts
  local capH = theme.textSize("caption", s)
  for i, f in ipairs(facts) do
    local fx = x + (i - 1) * fw
    kit.text("caption", s, f[1], fx, y, "dim")
    kit.text("heading", s, f[2], fx, y + capH + theme.gap("xs", s), f[3] or "text")
  end
end

-- A car with its name under it, centred in a box.
local function carTile(car, x, y, w, h, s, tag)
  local nameH = theme.textSize("label", s)
  local size = math.min(w * 0.9, (h - nameH - theme.gap("sm", s)) * 1.9, 110 * s)
  if size < 24 * s then return end
  local cy = y + (h - nameH - theme.gap("sm", s)) / 2
  common.car(car.spec, car.color, x + w / 2, cy, size, 0)
  local name = tag and (tag .. "  " .. car.spec.name) or car.spec.name
  if kit.width("label", s, name) > w then name = tag or car.spec.name end
  kit.label("label", s, name, x, cy + size * 0.32 + theme.gap("sm", s), w, nameH, "text", "center")
end

-- The race as it stands: the map with everyone on it, the car (both, two at a
-- screen), and the figures along the foot.
local function raceArt(x, y, w, h, s)
  local race = rm.race()
  local facts = M.pauseFacts(race)
  local fh = factsHeight(s)
  local fy = y + h - fh
  drawFacts(facts, x, fy, w, s)
  theme.set("line")
  love.graphics.setLineWidth(math.max(1, s))
  local ly = fy - theme.gap("md", s)
  love.graphics.line(x, ly, x + w, ly)

  local mh = ly - theme.gap("md", s) - y
  if mh < 48 * s then return end
  local hasMap = race.track or not race.track and rm.opts().map
  local size = hasMap and math.min(mh, w * 0.5) or 0
  if size > 0 then
    local before = ui.clip(x, y, w, mh)
    minimap.draw(x, y + (mh - size) / 2, size, race.cars, race.player)
    ui.unclip(before)
  end
  local cx0 = x + (size > 0 and size + theme.gap("lg", s) or 0)
  local cw = x + w - cx0
  if cw < 40 * s then return end
  local players = race.players
  if #players > 1 then
    local half = cw / #players
    for i, p in ipairs(players) do carTile(p, cx0 + (i - 1) * half, y, half, mh, s, p.name) end
  else
    carTile(race.player, cx0, y, cw, mh, s)
  end
end

-- How wide the art side wants to be: a map and a car, or on the lot only the car.
local function artWidth(s)
  local race = rm.race()
  local hasMap = race.track or rm.opts().map
  return (hasMap and 300 or 200) * s
end

-- One panel over a darkened race: the heading across the top, the race on the
-- left and the buttons on the right, or on a tall screen the buttons under it.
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
    local margin = theme.gap("lg", s)
    local pad = theme.gap("lg", s)
    local gap = theme.gap("lg", s)
    love.graphics.push()
    love.graphics.origin()
    theme.set({ 0, 0, 0 }, 0.78)
    love.graphics.rectangle("fill", 0, 0, fullW, fullH)
    love.graphics.pop()

    local tall = h > w
    local kerb = 3 * s
    local bw = tall and 0 or math.max(150 * s, math.min(210 * s, (w - 2 * margin) * 0.36))
    local pw = tall and (w - 2 * margin) or math.min(w - 2 * margin, artWidth(s) + bw + gap + 2 * pad)
    local inner = pw - 2 * pad
    if tall then bw = inner end
    local artW = tall and inner or inner - bw - gap
    local headH = pauseHead(heading, 0, 0, inner, s, true)
    local columns = 1
    local buttons = stack(list, rows, 0, 0, bw, s, columns, true)
    local room = h - 2 * margin - kerb - 2 * pad - headH - gap
    if not tall and buttons > room then
      -- Too many rows for one column: two across, with the panel as wide as it goes
      -- and most of it theirs.
      columns = 2
      pw = w - 2 * margin
      inner = pw - 2 * pad
      bw = math.floor(inner * 0.58)
      artW = inner - bw - gap
      buttons = stack(list, rows, 0, 0, bw, s, columns, true)
    end
    -- Still too many, on a small phone: they start beside the heading, not under it.
    local beside = not tall and buttons > room
    local between
    if beside then
      -- The lines close up before any runs off the foot; none gets smaller.
      local full = room + headH + gap
      if buttons > full then
        local bare = stack(list, rows, 0, 0, bw, s, columns, true, 0)
        between = math.max(0, theme.gap("md", s) * (full - bare) / (buttons - bare))
        buttons = stack(list, rows, 0, 0, bw, s, columns, true, between)
      end
    end
    local minArt = 150 * s
    local bodyH
    if beside then
      bodyH = math.min(room, math.max(buttons - headH - gap, minArt))
    elseif tall then
      bodyH = math.max(0, math.min(220 * s, room - buttons - gap))
    else
      bodyH = math.min(room, math.max(buttons, minArt))
    end
    local ph = kerb + 2 * pad + headH + gap + bodyH + (tall and (gap + buttons) or 0)
    local px, py = (w - pw) / 2, math.max(margin, (h - ph) / 2)
    kit.panel(px, py, pw, ph, s, 1, theme.CUT * 2 * s)
    kit.kerb(px, py, pw, kerb, s)
    local ix, iy = px + pad, py + kerb + pad
    pauseHead(heading, ix, iy, beside and artW or inner, s)
    local by = iy + headH + gap
    if bodyH >= 60 * s then raceArt(ix, by, artW, bodyH, s) end
    if tall then
      stack(list, rows, ix, by + bodyH + gap, bw, s, columns)
    else
      local bx = ix + artW + gap
      local top = beside and iy or by
      local rowsH = by + bodyH - top
      theme.set("line")
      love.graphics.setLineWidth(math.max(1, s))
      love.graphics.line(bx - gap / 2, top, bx - gap / 2, top + rowsH)
      stack(list, rows, bx, top + math.max(0, (rowsH - buttons) / 2), bw, s, columns, false, between)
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
        panel == "car" and t("row.changeCar") or t("row.changeTrack"))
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
        { t("results.score"), hud.points(drift.total), true },
        { t("results.bestCombo"), hud.points(drift.best) },
        { t("results.topMultiplier"), "X" .. drift.top },
        { t("results.bestBefore"), was and hud.points(was) or t("results.none") },
      }
      heading, headingColor = t("results.timeUp"), theme.color.accent
      if race.player.driftRecord then heading, headingColor = t("results.newBest"), theme.color.record end
    else
      for _, car in ipairs(race.order) do
        local name = car.setupText and (car.name .. "  " .. car.spec.name .. "  " .. car.setupText) or car.name
        -- The panel opens with the others still out there: they fill in as they finish.
        local said = car.finished and hud.formatTime(car.finishTime)
          or (car.outAt and hud.outText(car))
          or (car.retired and t("results.leftTheRace"))
          or (race.phase == "finished" and t("results.didNotFinish") or t("results.racing"))
        local seat = ranked and network.rated and network.rated.seats[car == race.player and network.slot or car.slot]
        if seat then said = menu.ratedText(seat, said) end
        lines[#lines + 1] = { #lines + 1 .. "   " .. name, said, car.isPlayer }
      end
      heading, headingColor = hud.finishHeading(race.player.place, race.player.timedOut, race.player.outAt,
        not race:placeSettled(race.player))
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
