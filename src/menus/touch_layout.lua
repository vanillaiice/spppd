-- TOUCH LAYOUT: the touch controls where they'd be in a race, to drag where a
-- thumb wants them. A tap picks one to size. The dash, the race tower and the
-- minimap are shown too, and anything overlapping them or another control is
-- outlined in red, with SAVE off until it's moved clear. A panel in the middle,
-- where no thumb rests, holds the sizes, what to show, and CANCEL, RESET and SAVE.
-- Opened from SETTINGS > CONTROLS, or over the race from pause.
local ui = require("src.ui")
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local settings = require("src.settings")
local touch = require("src.touch")
local hud = require("src.hud")

local M = { draft = nil, selected = nil }

local NAMES = {
  boost = "BOOST", handbrake = "DRIFT", pause = "PAUSE", respawn = "RESET", horn = "HORN", brake = "BRAKE",
  throttle = "GAS", steerLeft = "LEFT", steerRight = "RIGHT", shiftDown = "SHIFT DOWN", shiftUp = "SHIFT UP",
  stick = "STICK",
}
M.NAMES = NAMES

local function copy(t)
  local out = {}
  for k, v in pairs(t or {}) do out[k] = type(v) == "table" and copy(v) or v end
  return out
end

-- Starts editing: a copy of the saved layout, and what to put back on CANCEL.
-- onClose runs when it's left either way.
function M.open(onClose)
  M.draft = copy(settings.touchLayout)
  M.saved = { size = settings.touchSize, opacity = settings.touchOpacity }
  M.selected = nil
  M.onClose = onClose
  ui.newScreen()
end

local function close()
  local done = M.onClose
  M.draft, M.selected, M.onClose = nil, nil, nil
  ui.newScreen()
  if done then done() end
end

function M.cancel()
  if M.saved then
    settings.touchSize, settings.touchOpacity = M.saved.size, M.saved.opacity
    settings.save()
  end
  close()
end

function M.save()
  settings.touchLayout = M.draft
  settings.save()
  close()
end

function M.reset()
  M.draft, M.selected = {}, nil
  settings.touchSize, settings.touchOpacity = "medium", 1
end

local function entry(name)
  M.draft[name] = M.draft[name] or {}
  return M.draft[name]
end

-- Every control showing, as { name, x, y, r, square }.
local function controls(layout)
  local list = {}
  if not layout.divide then
    list[1] = { name = "stick", x = layout.rest.x, y = layout.rest.y, r = layout.radius, square = true }
  end
  for _, b in ipairs(layout.buttons) do
    if not b.hidden then list[#list + 1] = { name = touch.nameOf(b), x = b.x, y = b.y, r = b.r } end
  end
  return list
end

-- How far a control's edge reaches from its middle towards px, py: a stick's box
-- is square.
local function overlapsRect(c, x, y, w, h)
  if c.square then
    return c.x + c.r > x and c.x - c.r < x + w and c.y + c.r > y and c.y - c.r < y + h
  end
  local nx, ny = math.max(x, math.min(c.x, x + w)), math.max(y, math.min(c.y, y + h))
  return (c.x - nx) ^ 2 + (c.y - ny) ^ 2 < c.r ^ 2
end

local function overlaps(a, b)
  if a.square then return overlapsRect(b, a.x - a.r, a.y - a.r, 2 * a.r, 2 * a.r) end
  if b.square then return overlapsRect(a, b.x - b.r, b.y - b.r, 2 * b.r, 2 * b.r) end
  return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 < (a.r + b.r) ^ 2
end

-- Which controls overlap another or something of the HUD's: a set of names.
function M.clashes(layout, sw, sh)
  local list, marked = controls(layout), {}
  for i, a in ipairs(list) do
    for j = i + 1, #list do
      if overlaps(a, list[j]) then marked[a.name], marked[list[j].name] = true, true end
    end
    for _, zone in ipairs(hud.keepOut(sw, sh)) do
      if overlapsRect(a, zone.x, zone.y, zone.w, zone.h) then marked[a.name] = true end
    end
  end
  return marked
end

local function drawZones(sw, sh, s)
  for _, zone in ipairs(hud.keepOut(sw, sh)) do
    theme.set("surface", 0.7)
    love.graphics.rectangle("fill", zone.x, zone.y, zone.w, zone.h)
    theme.set("line", 0.9)
    love.graphics.setLineWidth(math.max(1, s))
    love.graphics.rectangle("line", zone.x, zone.y, zone.w, zone.h)
    kit.label("caption", s, zone.name:upper(), zone.x, zone.y, zone.w, zone.h, "faint", "center")
  end
end

-- The panel's rows: the picked control's size and whether it shows, or with
-- nothing picked, the sizes of them all and the controls that can be hidden.
local function rows(menu, layout)
  local list = {}
  local name = M.selected
  if name then
    list[#list + 1] = { id = "size", label = NAMES[name] .. " SIZE", slider = {
      min = touch.K_MIN, max = touch.K_MAX,
      get = function() return entry(name).k or 1 end,
      set = function(v) entry(name).k = math.floor(v * 20 + 0.5) / 20 end,
      format = function(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end } }
    if touch.OPTIONAL[name] then
      list[#list + 1] = { id = "show", label = "SHOW " .. NAMES[name], toggle = function()
        return not touch.isHidden(name, M.draft) end, activate = function()
          entry(name).hidden = not touch.isHidden(name, M.draft)
          M.selected = nil
        end }
    end
    return list
  end
  for _, row in ipairs(menu.touchLookRows()) do list[#list + 1] = row end
  for _, b in ipairs(layout.buttons) do
    local n = touch.nameOf(b)
    if touch.OPTIONAL[n] then
      list[#list + 1] = { id = "show/" .. n, label = "SHOW " .. NAMES[n], toggle = function()
        return not touch.isHidden(n, M.draft) end, activate = function()
          entry(n).hidden = not touch.isHidden(n, M.draft)
        end }
    end
  end
  return list
end

-- Drags and taps on the controls. Called after the panel, so its buttons take a
-- press on them first.
local function handle(list, sw, sh, s)
  for _, c in ipairs(list) do
    local id = "touchlayout/control/" .. c.name
    local reach = c.r * 1.15
    ui.dragArea(id, "xy", c.x - reach, c.y - reach, reach * 2, reach * 2)
    local active, dx, dy = ui.drag(id)
    if active then
      M.selected = c.name
      local at = touch.anchor(c.x + dx, c.y + dy, sw, sh, s)
      local e = entry(c.name)
      e.corner, e.x, e.y = at.corner, at.x, at.y
    elseif select(2, ui.hit(id, "control", c.x - reach, c.y - reach, reach * 2, reach * 2)) then
      M.selected = M.selected ~= c.name and c.name or nil
    end
  end
  -- A tap anywhere else lets go of the picked one.
  if select(2, ui.hit("touchlayout/clear", "screen", 0, 0, sw, sh)) then M.selected = nil end
end

-- Draws it over whatever is behind, in w x h (the safe area). car colours BOOST.
function M.draw(menu, w, h, s, car)
  if not M.draft then M.open() end
  common.backdrop(0.35)
  local layout = touch.layout(w, h, M.draft)
  local list = controls(layout)
  local marked = M.clashes(layout, w, h)
  local clash = next(marked) ~= nil
  drawZones(w, h, s)
  touch.drawLayout(layout, marked, M.selected, car)

  -- The panel, in the middle where no thumb rests.
  local pad = theme.gap("lg", s)
  local pw = math.min(w * 0.46, 300 * s)
  local bh = theme.buttonH(s)
  local panelRows = rows(menu, layout)
  local note = clash and "Red overlaps something. Move it clear to save."
    or (M.selected and "Drag it anywhere. Tap it again to let go." or "Drag a control to move it. Tap one to size it.")
  local inner = pw - 2 * pad
  local noteH = kit.wrapHeight("caption", s, note, inner) + theme.gap("md", s)
  local titleH = 3 * s + pad + theme.textSize("title", s) + theme.gap("md", s)
  -- As tall with a control picked as without, so its buttons stay put.
  local most = #menu.touchLookRows()
  for _, b in ipairs(layout.buttons) do
    if touch.OPTIONAL[touch.nameOf(b)] then most = most + 1 end
  end
  most = math.max(most, #panelRows, 2)
  local ph = math.min(h - 2 * pad, titleH + noteH + most * theme.rowH(s) + theme.gap("md", s) + bh + pad)
  local px, py = (w - pw) / 2, pad
  kit.panel(px, py, pw, ph, s, theme.alpha.bar, theme.CUT * 2 * s)
  kit.kerb(px, py, pw, 3 * s, s)
  kit.text("title", s, "TOUCH LAYOUT", px, py + 3 * s + pad, "accent", "center", pw)
  local y = py + titleH
  kit.text("caption", s, note, px + pad, y, clash and "danger" or "dim", "left", inner)
  y = y + noteH
  local listH = py + ph - pad - bh - theme.gap("md", s) - y
  common.rows("touchlayout/" .. (M.selected or "all"), panelRows, px + pad, y, inner, listH, s, { bare = true })
  local xs, cw = kit.columns(px + pad, inner, 3, theme.gap("sm", s))
  local by = py + ph - pad - bh
  if kit.button("touchlayout/cancel", "CANCEL", xs[1], by, cw, bh, s) then M.cancel() return end
  if kit.button("touchlayout/reset", "RESET", xs[2], by, cw, bh, s,
    { hint = "Every control back where it started." }) then M.reset() end
  if kit.button("touchlayout/save", "SAVE", xs[3], by, cw, bh, s, { style = "primary", disabled = clash,
    default = true }) then
    M.save()
    return
  end
  handle(list, w, h, s)
end

return M
