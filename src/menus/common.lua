-- What every menu screen is made of: the frame (header, body, help bar), lists of
-- rows drawn with the kit, and the pictures of cars and tracks the screens share.
local ui = require("src.ui")
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local sprites = require("src.render.car_sprites")
local carStats = require("src.sim.car_stats")
local dynamics = require("src.sim.dynamics")
local schema = require("src.entities.vehicles.schema")
local minimap = require("src.minimap")
local config = require("src.config")

local t = require("src.text")

local common = {}

local function resolve(v)
  if type(v) == "function" then return v() end
  return v
end
common.resolve = resolve

-- Frame ----------------------------------------------------------------------------

-- Dims the race behind a menu enough to read over, and no more.
function common.backdrop(alpha)
  love.graphics.push()
  love.graphics.origin()
  theme.set("bg", alpha or 0.55)
  love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
  love.graphics.pop()
end

-- A screen's header across the top, and the space under it. opts are the
-- header's (title, back, tabs, tab, actions, notice), plus help: room at the foot for
-- the focused thing's hint (true, or the text to show). Returns the body as x,
-- y, w, h and what the header said: { back, action, tab, notice }.
function common.frame(id, w, h, s, opts)
  opts = opts or {}
  common.backdrop(opts.dim)
  local hh, out = kit.header(id, 0, 0, w, s, opts)
  if out.back then ui.nav.back = true end
  local pad = theme.gap("lg", s)
  local helpH = 0
  if opts.help then
    helpH = theme.textSize("caption", s) * 2 + theme.gap("sm", s)
    local text = opts.help ~= true and opts.help or nil
    kit.helpBar(pad, h - helpH, w - 2 * pad, s, text)
  end
  return pad, hh + pad, w - 2 * pad, h - hh - 2 * pad - helpH, out
end

-- Rows ---------------------------------------------------------------------------------

-- What the kit needs to draw a menu row (see the row builders in src/menu.lua).
function common.spec(row)
  local hint = resolve(row.hint)
  local base = { label = t.label(row), hint = hint, disabled = row.disabled }
  if row.slider then
    base.kind, base.get, base.set = "slider", row.slider.get, row.slider.set
    base.min, base.max, base.format = row.slider.min, row.slider.max, row.slider.format
  elseif row.choices then
    base.kind, base.choices, base.index, base.set = "choice", row.choices, row.index, row.pick
  elseif row.toggle then
    base.kind, base.get = "toggle", row.toggle
    base.set = function(v) if v ~= row.toggle() then row.activate() end end
  elseif row.number then
    base.kind, base.get, base.set = "number", row.number.get, row.number.set
    base.min, base.max = row.number.min, row.number.max
  elseif row.left or row.right then
    base.kind, base.text = "cycle", row.value
    base.step = function(d)
      if d < 0 then (row.left or row.right)() else (row.right or row.left)() end
    end
    base.run = row.activate ~= row.right and row.activate or nil
  elseif row.disabled and not row.activate then
    base.kind, base.value = "info", row.value
  else
    base.kind, base.value, base.run = "action", row.value, row.activate
  end
  return base
end

function common.rowId(listId, row)
  return listId .. "/" .. (row.id or row.label)
end

-- The rows of a list in a window that scrolls, each a kit option. Returns the
-- row with the focus, or the first that can take it, for a preview beside it.
function common.rows(listId, rows, x, y, w, h, s, opts)
  opts = opts or {}
  local rowH = opts.rowH or theme.rowH(s)
  local focused, first
  -- A card behind them, so they read over the race whatever is passing.
  if not opts.bare and #rows > 0 then kit.panel(x, y, w, math.min(h, #rows * rowH), s) end
  kit.scroll(listId, x, y, w, h, s, function(cx, cy, cw)
    local ry = cy
    for _, row in ipairs(rows) do
      local spec = common.spec(row)
      local id = common.rowId(listId, row)
      if spec.kind ~= "info" and not row.disabled then
        if not first then
          first = row
          spec.default = true
        end
      end
      kit.option(id, cx, ry, cw, rowH, s, spec)
      if ui.focusId == id then focused = row end
      ry = ry + rowH
    end
    return ry - cy
  end)
  return focused or first, focused
end

-- How tall rows are in all.
function common.rowsHeight(rows, s)
  return #rows * theme.rowH(s)
end

-- Splits the body into a column of rows on the left and a panel on the right, on
-- a screen wide enough; on a narrow one, the rows take it all.
function common.split(x, w, s, share)
  local gap = theme.gap("lg", s)
  if w < 360 * s * 0.85 and not ui.mobile then return x, w, nil, nil end
  local left = math.floor(w * (share or 0.52))
  return x, left, x + left + gap, w - left - gap
end

-- Pictures -----------------------------------------------------------------------------

-- A car from above, nose to the right, as long as size.
function common.car(spec, color, cx, cy, size, spin)
  local sprite = sprites.get(spec)
  local scale = size / math.max(sprite.paint:getWidth(), sprite.paint:getHeight())
  local s = size / 60
  love.graphics.setColor(0, 0, 0, 0.45)
  love.graphics.draw(sprite.shadow, cx + 3 * s, cy + 4 * s, spin or 0, scale, scale, sprite.ox, sprite.oy)
  love.graphics.setColor(color)
  love.graphics.draw(sprite.paint, cx, cy, spin or 0, scale, scale, sprite.ox, sprite.oy)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(sprite.detail, cx, cy, spin or 0, scale, scale, sprite.ox, sprite.oy)
end

-- A stat's figure, or for CONTROL its word.
local function statText(key, stat)
  return key == "control" and t("control." .. stat.text) or stat.text
end

-- SPEED, ACCEL, BRAKE, HANDLING and TIRES side by side: a ten-step bar each, with
-- the measured number under it. Returns how tall it was.
-- How many stats go across in w: all of them, or when their words don't fit,
-- half as many, on two rows.
local function statsColumns(spec, w, s, mode)
  local measured = carStats.of(spec, mode)
  local count = #carStats.ORDER
  local widest = 0
  for _, key in ipairs(carStats.ORDER) do
    widest = math.max(widest, kit.width("caption", s, t("stat." .. key)), kit.width("caption", s, statText(key, measured[key])))
  end
  local gap = 6 * s
  if (w - gap * (count - 1)) / count >= widest + 2 * s then return count, 1 end
  return math.ceil(count / 2), 2
end

-- How tall the stats are in w.
function common.statsHeight(spec, w, s, mode)
  local _, rows = statsColumns(spec, w, s, mode)
  local rowH = theme.textSize("caption", s) * 2 + 12 * s
  return rows * rowH + (rows - 1) * 6 * s
end

-- CONTROL is the one for `mode`: the driver's arcade, sport or sim.
function common.carStats(spec, x, y, w, s, mode)
  local measured = carStats.of(spec, mode)
  local columns = statsColumns(spec, w, s, mode)
  local gap = 6 * s
  local cell = (w - gap * (columns - 1)) / columns
  local segments, segGap = 10, 1 * s
  local segW = (cell - segGap * (segments - 1)) / segments
  local capH = theme.textSize("caption", s)
  local rowH = capH * 2 + 12 * s
  for i, key in ipairs(carStats.ORDER) do
    local cx = x + ((i - 1) % columns) * (cell + gap)
    local cy = y + math.floor((i - 1) / columns) * (rowH + gap)
    local stat = measured[key]
    kit.text("caption", s, t("stat." .. key), cx, cy, "dim")
    local lit = math.max(1, math.floor(stat.score * segments + 0.5))
    for j = 1, segments do
      theme.set(j <= lit and "accent" or "line")
      love.graphics.rectangle("fill", cx + (j - 1) * (segW + segGap), cy + capH + 3 * s, segW, 4 * s)
    end
    kit.text("caption", s, statText(key, stat), cx, cy + capH + 10 * s, "text")
  end
  return common.statsHeight(spec, w, s)
end

-- A car's card, in rows: its name, power, drive and mass, and its blurb; the
-- car, as big as the room left allows; and its stats if there's room for them.
function common.carCard(spec, color, x, y, w, h, s, opts)
  opts = opts or {}
  local pad = theme.gap("md", s)
  local innerW = w - 2 * pad
  local statsH = common.statsHeight(spec, innerW, s, opts.mode)
  local headH = theme.textSize("heading", s) + theme.textSize("caption", s) + 8 * s
  -- The car needs at least this much height, or the stats and then the blurb give way.
  local minCar = math.max(28 * s, h * 0.28)
  local withStats = opts.stats ~= false and h >= headH + minCar + statsH + 4 * pad
  -- The blurb gets the same room on every car, so the car doesn't jump about as
  -- the carousel turns: two lines where they fit, else one. A blurb longer than
  -- that is cut short, never dropped.
  local font = kit.font("caption", s)
  local lineH = font:getHeight() * font:getLineHeight()
  local blurbLines = {}
  local room = 0
  if spec.blurb then
    local below = minCar + (withStats and statsH + pad or 0) + 3 * pad
    for n = 2, 1, -1 do
      if headH + n * lineH + 4 * s + below <= h then room = n break end
    end
    if room > 0 then
      local _, lines = font:getWrap(t.blurb(spec), innerW)
      for i = 1, math.min(room, #lines) do blurbLines[i] = lines[i] end
      if #lines > room then
        local last = blurbLines[room]
        while #last > 0 and font:getWidth(last .. "...") > innerW do last = last:gsub("[^\128-\191][\128-\191]*$", "") end
        blurbLines[room] = last:gsub("[%s%p]+$", "") .. "..."
      end
      headH = headH + room * lineH + 4 * s
    end
  end

  local top = y + pad
  kit.text("heading", s, spec.name, x + pad, top, "text")
  local ly = top + theme.textSize("heading", s) + 4 * s
  local facts = string.format("%.0f KW  .  %s  .  %.0f KG", dynamics.peakPower(spec) / 1000, t("drive." .. spec.drive), spec.mass)
  kit.text("caption", s, facts, x + pad, ly, "accent")
  -- Its class on the right, when there's room beside the numbers.
  local class = t.has("carClass." .. spec.class) and t("carClass." .. spec.class)
  if class and font:getWidth(facts) + font:getWidth(class) + 2 * pad <= innerW then
    kit.text("caption", s, class, x, ly, "dim", "right", w - pad)
  end
  ly = ly + theme.textSize("caption", s) + 4 * s
  for i, line in ipairs(blurbLines) do
    kit.text("caption", s, line, x + pad, ly + (i - 1) * lineH, "dim")
  end
  if opts.tag then kit.text("title", s, opts.tag, x, top, "accent", "right", w - pad) end

  -- The car fills the row between, kept clear of the carousel's arrows at the sides.
  local carTop = top + headH + pad
  local carBottom = y + h - pad - (withStats and statsH + pad or 0)
  local rowH = carBottom - carTop
  -- common.car sizes the whole sprite, which has a margin round the body: fit
  -- the body itself, by the car's length and width.
  local perMetre = math.min(w * 0.42 / spec.length, rowH * 0.6 / spec.width)
  local size = perMetre * sprites.spanOf(spec)
  if size > 0 then common.car(spec, color, x + w / 2, carTop + rowH / 2, size, 0) end

  if withStats then common.carStats(spec, x + pad, y + h - pad - statsH, innerW, s, opts.mode) end
end

-- A track's outline, fitted in a square size across, centred at cx, cy.
function common.trackOutline(track, line, cx, cy, size, color)
  minimap.drawOutline(track, line, cx - size / 2, cy - size / 2, size, 3, color or theme.color.text)
end

-- An outline the server sent: points fitted in 100 x 100.
function common.outlinePoints(outline, cx, cy, size, s)
  if #outline < 2 then return end
  local points = {}
  for _, p in ipairs(outline) do
    points[#points + 1] = cx - size / 2 + p[1] / 100 * size
    points[#points + 1] = cy - size / 2 + p[2] / 100 * size
  end
  points[#points + 1], points[#points + 2] = points[1], points[2]
  love.graphics.setLineWidth(3 * s)
  love.graphics.setLineJoin("bevel")
  theme.set("text")
  love.graphics.line(points)
  love.graphics.setLineWidth(1)
end

-- A track's card: its outline over its name, length and whatever else is said
-- (lines: { { left, right, color } }).
function common.trackCard(x, y, w, h, s, title, drawShape, lines)
  local pad = theme.gap("md", s)
  local textH = theme.textSize("title", s) + 4 * s + #(lines or {}) * (theme.textSize("caption", s) + 3 * s)
  local size = math.min(w - 2 * pad, h - 3 * pad - textH)
  local ty = y + h - pad - textH
  if size > 20 * s then
    drawShape(x + w / 2, y + pad + size / 2, size)
  else
    -- No room for the map over the words, as on a phone: the words in the middle.
    ty = y + math.floor((h - textH) / 2)
  end
  kit.text("title", s, title, x + pad, ty, "accent")
  ty = ty + theme.textSize("title", s) + 4 * s
  for _, l in ipairs(lines or {}) do
    if l[1] then kit.text("caption", s, l[1], x + pad, ty, l[3] or "dim") end
    if l[2] then kit.text("caption", s, l[2], x, ty, l[4] or "dim", "right", w - pad) end
    ty = ty + theme.textSize("caption", s) + 3 * s
  end
end

-- The version, small, in a corner.
function common.version(x, y, s)
  kit.text("caption", s, "v" .. config.versionName(), x, y, "faint")
end

return common
