-- Picking a race: the track and the car as cards you swipe through, the rest of
-- the setup as rows beside them, and START always in the same corner. RACE,
-- TIME TRIAL and FREESTYLE use it, and so do HOST A ROOM and a room's CHANGE CAR
-- and CHANGE TRACK.
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local settings = require("src.settings")
local catalog = require("src.tracks.catalog")
local mapCatalog = require("src.maps.catalog")
local garage = require("src.entities.garage")
local minimap = require("src.minimap")
local hud = require("src.hud")
local config = require("src.config")
local ui = require("src.ui")

local t = require("src.text")

local M = {}

local function find(rows, id)
  for i, row in ipairs(rows) do
    if row.id == id then return row, i end
  end
end

-- One choice of a TRACK row, drawn in a card: a circuit's outline, a city's
-- streets, or the lot.
local function drawTrack(menu, value, x, y, w, h, s)
  local pad = theme.gap("md", s)
  if value == "lot" then
    common.trackCard(x, y, w, h, s, t("setup.lot"), function(cx, cy, size)
      theme.set("line")
      love.graphics.setLineWidth(2 * s)
      love.graphics.rectangle("line", cx - size * 0.45, cy - size * 0.3, size * 0.9, size * 0.6)
      for i = 1, 5 do
        local lx = cx - size * 0.45 + i * size * 0.15
        love.graphics.line(lx, cy - size * 0.3, lx, cy - size * 0.1)
      end
    end, { { t("setup.lotNote"), nil } })
    return
  end
  local mapName = type(value) == "string" and value:match("^map:(.+)$")
  if mapName then
    local entry = mapCatalog.find(mapName)
    if not entry then return end
    common.trackCard(x, y, w, h, s, entry.title, function(cx, cy, size)
      minimap.drawCity(mapCatalog.build(entry), cx - size / 2, cy - size / 2, size)
    end, { { t("setup.cityMap"), nil } })
    return
  end
  local entry = catalog.find(value)
  if not entry then return end
  local ok, data = pcall(menu.cachedTrack, entry)
  if not ok then
    kit.label("label", s, t("setup.wontBuild", { track = entry.title }), x + pad, y, w, h, "danger")
    return
  end
  local lines = { { string.format("%.2f KM", data.track.length / config.METER / 1000),
    entry.author and t("setup.by", { author = entry.author }) or nil } }
  local kind = require("src.modes").get(settings.mode)
  if kind.clock and menu.screen == "setup" then
    local best = settings.driftBest(entry.name, menu.driverCar(1).id, settings.driftClock)
    lines[2] = { t("setup.best", { best = best or "-" }), nil, best and "record" or "dim" }
  elseif not kind.lot and menu.screen == "setup" then
    local spec = menu.driverCar(1)
    local best = settings.bestLap(entry.name, spec.id, settings.trialRules)
    lines[2] = { t("setup.best", { best = hud.formatTime(best) }), nil, best and "record" or "dim" }
  end
  common.trackCard(x, y, w, h, s, entry.title, function(cx, cy, size)
    common.trackOutline(data.track, data.line, cx, cy, size)
  end, lines)
end

-- One choice of a CAR row, as its card.
local function drawCar(menu, row, value, x, y, w, h, s, driver)
  local spec = garage.byId(value)
  local _, color = menu.driverCar(driver or 1)
  -- The paint shows on the car being looked at; the others wear their own.
  if value ~= row.values[row.index()] then color = spec.color end
  common.carCard(spec, color, x, y, w, h, s, { tag = menu.splitTag and menu.splitTag() or nil,
    mode = menu.driverMode and menu.driverMode(driver or 1) })
end

-- A card that swipes through a row's choices. Returns nothing: the row's own
-- pick() makes the change.
local function carousel(id, row, x, y, w, h, s, draw)
  kit.panel(x, y, w, h, s)
  local got = kit.carousel(id, #row.values, row.index(), x, y, w, h, s, function(i, cx, cy, cw, ch)
    draw(row.values[i], cx, cy, cw, ch)
  end, { hint = row.hint and common.resolve(row.hint) or nil, dots = #row.values <= 16 })
  if got then row.pick(got) end
end

-- The last row a list had the focus on, so jumping back to the rows lands there.
local lastRow = {}

-- L1 and R1 (Q and E, page up and down) jump the focus from one part of the
-- picker to the next, in the order they read: on a pad the cards and the rows
-- keep left and right for their choices, so the arrows alone can't cross over.
-- islands: focus ids in reading order, rows being { rows = ids }.
function M.jumpIslands(id, islands)
  local current
  for i, island in ipairs(islands) do
    if island.rows then
      for _, rowId in ipairs(island.rows) do
        if ui.focusId == rowId then current = i lastRow[id .. "#" .. i] = rowId end
      end
    elseif ui.focusId == island then
      current = i
    end
  end
  local step = ui.nav.nextTab and 1 or ui.nav.prevTab and -1
  if not step or #islands == 0 then return end
  ui.nav.nextTab, ui.nav.prevTab = nil, nil
  local i = current and ((current - 1 + step) % #islands) + 1 or (step > 0 and 1 or #islands)
  local target = islands[i]
  if target.rows then
    local keep
    for _, rowId in ipairs(target.rows) do if rowId == lastRow[id .. "#" .. i] then keep = rowId end end
    target = keep or target.rows[1]
  end
  ui.setFocus(target)
  ui.played = "click"
end

-- On a computer the car's card keeps this much height, in s, which is what its
-- stats need, and the rows close up to this at the least before they scroll.
local CAR_CARD, ROW_LEAST = 126, 15

-- What the help bar says, with the panel keys added while a pad or the keys drive.
function M.helpText(menu, given)
  if given ~= nil and given ~= true then return given end
  if ui.usingMouse then return given end
  local family = menu.padFamily and menu.padFamily()
  local switch = t("hint.nextPanel", { keys = family and (menu.buttonName("leftshoulder", family) .. " "
    .. menu.buttonName("rightshoulder", family)) or "Q E" })
  return ui.hint and ui.hint ~= "" and (ui.hint .. "   " .. switch) or switch
end

-- The picker. opts: id, title, rows (as the menu builds them), track (false for no
-- TRACK card), car (false for no CAR card), go (the id of the row that starts:
-- start, startRoom, done), driver (whose car), help.
function M.drawPicker(menu, w, h, s, opts)
  local rows = opts.rows
  local bx, by, bw, bh = common.frame(opts.id, w, h, s, { title = opts.title,
    help = M.helpText(menu, opts.help or true), back = opts.back })
  local trackRow = opts.track ~= false and find(rows, "track")
  local carRow = opts.car ~= false and find(rows, "car")
  local goRow = find(rows, opts.go or "start")

  -- Everything else goes in the rows beside the cards.
  local rest = {}
  for _, row in ipairs(rows) do
    if row ~= trackRow and row ~= carRow and row ~= goRow and row.id ~= "back" then rest[#rest + 1] = row end
  end

  local gap = theme.gap("md", s)
  local goH = theme.buttonH(s)
  local cards = (trackRow and 1 or 0) + (carRow and 1 or 0)
  local leftW = cards > 0 and math.floor(bw * 0.5) or 0
  local rx = bx + (cards > 0 and leftW + gap or 0)
  local rw = bw - (cards > 0 and leftW + gap or 0)
  local function trackCard(x, y, cw, ch)
    carousel(opts.id .. "/track", trackRow, x, y, cw, ch, s, function(value, tx, ty, tw, th)
      drawTrack(menu, value, tx, ty, tw, th, s)
    end)
  end
  local function carCard(x, y, cw, ch)
    carousel(opts.id .. "/car", carRow, x, y, cw, ch, s, function(value, tx, ty, tw, th)
      drawCar(menu, carRow, value, tx, ty, tw, th, s, opts.driver)
    end)
  end
  local function go(x, y, gw)
    if not goRow then return end
    local style = goRow.disabled and "secondary" or "primary"
    if kit.button(opts.id .. "/go", t.label(goRow), x, y, gw, goH, s,
      { style = style, disabled = goRow.disabled, default = cards == 0 and #rest == 0 }) then
      goRow.activate()
    end
  end

  -- The rows sit above the car, and the track gets the other side to itself, over
  -- START. A computer's screen is always laid out so, its rows closing up when
  -- there are many: PLAYERS comes and goes with a gamepad, and the screen mustn't
  -- turn into another one for a row more. A phone without the height stacks the
  -- two cards on the left and scrolls the rows on the right instead.
  local rowH = theme.rowH(s)
  local restH = #rest * rowH
  local stacked = ui.mobile and restH + gap + math.max(130 * s, bh * 0.4) > bh
  if not ui.mobile and #rest > 0 then
    local room = bh - gap - CAR_CARD * s
    rowH = math.max(ROW_LEAST * s, math.min(rowH, math.floor(room / #rest)))
    restH = math.min(#rest * rowH, room)
  end
  local rowIds = {}
  for _, row in ipairs(rest) do
    if not row.disabled then rowIds[#rowIds + 1] = common.rowId(opts.id, row) end
  end
  local rowsIsland = #rowIds > 0 and { rows = rowIds } or nil
  local trackId = trackRow and opts.id .. "/track"
  local carId = carRow and opts.id .. "/car"
  local goId = goRow and not goRow.disabled and opts.id .. "/go"
  local function islands(...)
    local out = {}
    for _, island in ipairs({ ... }) do if island then out[#out + 1] = island end end
    return out
  end
  if trackRow and carRow and not stacked then
    if #rest > 0 then common.rows(opts.id, rest, bx, by, leftW, restH, s, { rowH = rowH }) end
    local carY = by + (#rest > 0 and restH + gap or 0)
    carCard(bx, carY, leftW, by + bh - carY)
    trackCard(rx, by, rw, bh - goH - gap)
    go(rx, by + bh - goH, rw)
    M.jumpIslands(opts.id, islands(rowsIsland or false, carId or false, trackId or false, goId or false))
    return
  end

  -- The cards, one above the other: the car gets the more room, for its stats.
  if cards > 0 then
    local trackH = cards == 2 and math.floor((bh - gap) * 0.45) or bh
    local cy = by
    if trackRow then
      trackCard(bx, cy, leftW, trackH)
      cy = cy + trackH + gap
    end
    if carRow then carCard(bx, cy, leftW, by + bh - cy) end
  end

  -- The rows, and START under them where a thumb finds it.
  common.rows(opts.id, rest, rx, by, rw, bh - goH - gap, s)
  go(rx, by + bh - goH, rw)
  M.jumpIslands(opts.id, islands(trackId or false, carId or false, rowsIsland or false, goId or false))
end

function M.draw(menu, w, h, s)
  M.drawPicker(menu, w, h, s, { id = "setup", title = require("src.modes").get(settings.mode).name, rows = menu.rows("setup"),
    driver = menu.splitting() and menu.driver or 1 })
end

function M.drawHost(menu, w, h, s)
  M.drawPicker(menu, w, h, s, { id = "host", title = t("row.hostARoom"), rows = menu.rows("host"), car = false,
    go = "startRoom" })
end

return M
