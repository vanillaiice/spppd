-- The components every screen is built from. Each takes a rectangle in the
-- coordinates being drawn in plus s (ui.scale), draws itself, and returns what
-- happened. Each works the same by finger, mouse, keys and pad: a tap fires on
-- the lift and can be slid off, keys move a focus, and a phone gets targets a
-- finger can hit (theme.TOUCH).
--
-- Rules for screens: colours, sizes and gaps come from src/ui/theme.lua; chrome
-- (panels, bars, buttons, outlines) comes from here, not from love.graphics.
local ui = require("src.ui")
local theme = require("src.ui.theme")
local motion = require("src.ui.motion")

local t = require("src.text")

local kit = {}
local set = theme.set

-- Text ----------------------------------------------------------------------------

function kit.font(role, s)
  local t = theme.type[role] or theme.type.body
  return ui.fontFace(t.face, theme.textSize(role, s))
end

-- Prints str in a type role. align and w as love.graphics.printf.
function kit.text(role, s, str, x, y, color, align, w)
  if (theme.type[role] or theme.type.body).face == "pixel" then str = t.plain(str) end
  love.graphics.setFont(kit.font(role, s))
  set(color or "text")
  if align then
    love.graphics.printf(str, math.floor(x), math.floor(y), w, align)
  else
    love.graphics.print(str, math.floor(x), math.floor(y))
  end
end

-- Where a line of a role sits to look centred in a box h tall: by its capitals,
-- which is what menus are mostly written in.
function kit.middle(role, s, y, h)
  local font = kit.font(role, s)
  local size = theme.textSize(role, s)
  local caps = (theme.type[role].face == "pixel") and size or size * 0.7
  local top = font.getBaseline and (font:getBaseline() - caps) or 0
  return math.floor(y + (h - caps) / 2 - top + 0.5)
end

-- One line, centred in a box top to bottom; align across it.
function kit.label(role, s, str, x, y, w, h, color, align)
  kit.text(role, s, str, x, kit.middle(role, s, y, h), color, align or "left", w)
end

function kit.width(role, s, str)
  return kit.font(role, s):getWidth(str)
end

-- How tall str is in role, wrapped to w.
function kit.wrapHeight(role, s, str, w)
  local font = kit.font(role, s)
  local _, lines = font:getWrap(str, w)
  return #lines * font:getHeight() * font:getLineHeight()
end

-- Shapes --------------------------------------------------------------------------

-- A box with its top-left and bottom-right corners cut, like a pit board's.
function kit.shape(mode, x, y, w, h, cut)
  cut = math.min(cut or 0, w / 2, h / 2)
  if cut <= 0 then
    love.graphics.rectangle(mode, x, y, w, h)
    return
  end
  love.graphics.polygon(mode, x + cut, y, x + w, y, x + w, y + h - cut, x + w - cut, y + h, x, y + h, x, y + cut)
end

local function outline(x, y, w, h, s, cut, width)
  love.graphics.setLineWidth(math.max(1, (width or theme.LINE) * s))
  kit.shape("line", x, y, w, h, cut)
end

-- The red and white stripe: the game's mark for what's chosen.
function kit.kerb(x, y, w, h, s)
  local band = 6 * s
  local before = ui.clip(x, y, w, h)
  for i = 0, math.ceil(w / band) do
    set(i % 2 == 0 and "danger" or "text")
    local bx = x + i * band
    love.graphics.polygon("fill", bx, y + h, bx + band, y + h, bx + band + h * 0.5, y, bx + h * 0.5, y)
  end
  ui.unclip(before)
end

-- The focus, for keys and pads: an accent outline just outside the box.
function kit.focusRing(x, y, w, h, s, cut)
  -- It glides from one thing to the next rather than jumping.
  x, y = motion.to("ring:x", x, 28), motion.to("ring:y", y, 28)
  w, h = motion.to("ring:w", w, 28), motion.to("ring:h", h, 28)
  local g = 2 * s
  set("accent")
  outline(x - g, y - g, w + 2 * g, h + 2 * g, s, (cut or 0) + g, theme.FOCUS)
end

-- A surface to put things on: cards, sheets, bars.
function kit.panel(x, y, w, h, s, alpha, cut)
  set("surface", alpha or theme.alpha.card)
  kit.shape("fill", x, y, w, h, cut or theme.CUT * s)
end

-- Icons ----------------------------------------------------------------------------
-- Drawn with lines, so they scale with everything else. size is the box they fit.

local ICONS = {}

function ICONS.back(cx, cy, r)
  love.graphics.line(cx + r * 0.3, cy - r * 0.6, cx - r * 0.3, cy, cx + r * 0.3, cy + r * 0.6)
end

function ICONS.left(cx, cy, r) ICONS.back(cx, cy, r) end

function ICONS.right(cx, cy, r)
  love.graphics.line(cx - r * 0.3, cy - r * 0.6, cx + r * 0.3, cy, cx - r * 0.3, cy + r * 0.6)
end

function ICONS.close(cx, cy, r)
  local k = r * 0.5
  love.graphics.line(cx - k, cy - k, cx + k, cy + k)
  love.graphics.line(cx - k, cy + k, cx + k, cy - k)
end

function ICONS.plus(cx, cy, r)
  love.graphics.line(cx - r * 0.55, cy, cx + r * 0.55, cy)
  love.graphics.line(cx, cy - r * 0.55, cx, cy + r * 0.55)
end

function ICONS.minus(cx, cy, r)
  love.graphics.line(cx - r * 0.55, cy, cx + r * 0.55, cy)
end

function ICONS.gear(cx, cy, r)
  love.graphics.circle("line", cx, cy, r * 0.42)
  for i = 0, 7 do
    local a = i * math.pi / 4
    love.graphics.line(cx + math.cos(a) * r * 0.55, cy + math.sin(a) * r * 0.55,
      cx + math.cos(a) * r * 0.8, cy + math.sin(a) * r * 0.8)
  end
end

function ICONS.news(cx, cy, r)
  love.graphics.rectangle("line", cx - r * 0.65, cy - r * 0.7, r * 1.3, r * 1.4)
  for i = -1, 1 do
    love.graphics.line(cx - r * 0.4, cy + i * r * 0.35, cx + r * 0.4, cy + i * r * 0.35)
  end
end

function ICONS.info(cx, cy, r)
  love.graphics.circle("line", cx, cy, r * 0.75)
  love.graphics.line(cx, cy - r * 0.05, cx, cy + r * 0.4)
  love.graphics.points(cx, cy - r * 0.35)
end

function ICONS.power(cx, cy, r)
  love.graphics.arc("line", "open", cx, cy + r * 0.05, r * 0.6, -math.pi * 0.3, math.pi * 1.3)
  love.graphics.line(cx, cy - r * 0.75, cx, cy - r * 0.1)
end

function ICONS.edit(cx, cy, r)
  love.graphics.line(cx - r * 0.55, cy + r * 0.55, cx + r * 0.45, cy - r * 0.45)
  love.graphics.line(cx - r * 0.55, cy + r * 0.55, cx - r * 0.6, cy + r * 0.25)
  love.graphics.line(cx - r * 0.55, cy + r * 0.55, cx - r * 0.25, cy + r * 0.6)
end

function kit.icon(name, cx, cy, size, s, color)
  local draw = ICONS[name]
  if not draw then return end
  set(color or "text")
  love.graphics.setLineWidth(math.max(1.5, 1.5 * s))
  love.graphics.setLineJoin("miter")
  draw(cx, cy, size / 2)
end

-- Buttons ----------------------------------------------------------------------------

-- Colours of a pressable thing, by style and state.
local function looks(style, held, hovered, disabled, on)
  if disabled then return "surface", "faint", "line" end
  if held then return "accent", "onAccent", nil end
  if style == "primary" or on then return hovered and "text" or "accent", "onAccent", nil end
  if style == "ghost" then return hovered and "raised" or nil, hovered and "text" or "dim", nil end
  if style == "danger" then return hovered and "raisedHi" or "raised", "danger", "danger" end
  return hovered and "raisedHi" or "raised", "text", "line"
end

-- Runs the press, focus and keys of a pressable thing. Returns held, fired, and
-- whether it has the focus.
local function pressable(id, x, y, w, h, opts)
  opts = opts or {}
  local focused = not opts.noFocus and ui.focusable(id, x, y, w, h, opts)
  if opts.disabled then
    -- It still takes a press on it, so the press doesn't land on what's under it.
    ui.hit(id, "body", x, y, w, h)
    return false, false, focused
  end
  local held, fired = ui.hit(id, "body", x, y, w, h)
  if focused and ui.nav.ok then
    ui.nav.ok = nil
    fired = true
  end
  if fired then
    ui.setFocus(id)
    ui.played = "select"
  end
  return held, fired, focused
end
kit.pressable = pressable

-- A labelled button. opts: style ("primary", "secondary", "ghost", "danger"),
-- icon (drawn before the label), disabled, hint, default, role (type role, "label").
function kit.button(id, label, x, y, w, h, s, opts)
  opts = opts or {}
  local held, fired, focused = pressable(id, x, y, w, h, opts)
  local hovered = ui.hovering(x, y, w, h)
  local fill, ink, line = looks(opts.style, held, hovered, opts.disabled, opts.on)
  local cut = theme.CUT * s
  -- A press squeezes it a little, and the hover fades in. Only the drawing
  -- moves: the press still lands on the button as it is.
  local press = motion.to(id .. ":press", held and 1 or 0, 40)
  local glow = motion.to(id .. ":hover", hovered and 1 or 0, 22)
  local squeezed = press > 0.01
  if squeezed then
    local k = 1 - 0.05 * press
    love.graphics.push()
    love.graphics.translate(x + w / 2, y + h / 2)
    love.graphics.scale(k, k)
    love.graphics.translate(-(x + w / 2), -(y + h / 2))
  end
  if not held and not opts.disabled and glow < 1 then
    local rest = looks(opts.style, false, false, false, opts.on)
    if rest then
      set(rest)
      kit.shape("fill", x, y, w, h, cut)
    end
    if fill and glow > 0.01 then
      set(fill, glow)
      kit.shape("fill", x, y, w, h, cut)
    end
  elseif fill then
    set(fill)
    kit.shape("fill", x, y, w, h, cut)
  end
  if line then
    set(line)
    outline(x, y, w, h, s, cut)
  end
  local role = opts.role or "label"
  if opts.icon and label and label ~= "" then
    local isz = math.min(h * 0.5, 12 * s)
    local tw = kit.width(role, s, label)
    local total = isz + 5 * s + tw
    local left = x + (w - total) / 2
    kit.icon(opts.icon, left + isz / 2, y + h / 2, isz, s, ink)
    kit.label(role, s, label, left + isz + 5 * s, y, tw + 2, h, ink)
  elseif opts.icon then
    kit.icon(opts.icon, x + w / 2, y + h / 2, math.min(h, w) * 0.5, s, ink)
  else
    kit.label(role, s, label, x, y, w, h, ink, "center")
  end
  if squeezed then love.graphics.pop() end
  if focused and ui.showFocus() then kit.focusRing(x, y, w, h, s, cut) end
  return fired
end

-- A square button with an icon. A phone gets a finger's worth of it.
function kit.iconButton(id, icon, x, y, size, s, opts)
  opts = opts or {}
  opts.icon = icon
  opts.style = opts.style or "ghost"
  return kit.button(id, "", x, y, size, size, s, opts)
end

-- A tile on the main menu. opts: sub (a line under the title), hero (the wide
-- one: accent title and stripe, the picture under the words, and footer, a prompt
-- along its foot), art(x, y, w, h, held) (a picture, given the room the words
-- leave), plus a button's disabled, default and hint.
function kit.tile(id, title, x, y, w, h, s, opts)
  opts = opts or {}
  local held, fired, focused = pressable(id, x, y, w, h, opts)
  local hovered = ui.hovering(x, y, w, h)
  local cut = theme.CUT * 2 * s
  -- Picked out, by the pointer or the keys, it lifts off the page on a shadow,
  -- and settles back down as it's pressed.
  local up = (hovered or (focused and ui.showFocus())) and not held and not opts.disabled
  local lift = motion.to(id .. ":lift", up and 1 or 0, 18)
  local rise = math.floor(lift * 3 * s + 0.5)
  if lift > 0.01 then
    love.graphics.setColor(0, 0, 0, 0.3 * lift)
    kit.shape("fill", x + 2 * s, y + 2 * s, w, h, cut)
  end
  love.graphics.push()
  love.graphics.translate(0, -rise)
  set(held and "accent" or (hovered and "raised" or "surface"), held and 1 or theme.alpha.card)
  kit.shape("fill", x, y, w, h, cut)
  local pad = theme.gap("lg", s)
  if opts.hero and not held then
    set("accent")
    love.graphics.rectangle("fill", x, y + cut, 3 * s, h - cut)
  end
  local ink = held and "onAccent" or (opts.disabled and "faint" or (opts.hero and "accent" or "text"))
  local ty = y + pad
  local titleH = theme.textSize("title", s)
  kit.text("title", s, title, x + pad, ty, ink)
  local textBottom = ty + titleH
  -- A small tile keeps its words to the left and its picture to the right of them.
  local subW = opts.hero and (w - 2 * pad) or math.max(w * 0.5 - pad, kit.width("title", s, title) * 0.6)
  if opts.sub then
    local sy = textBottom + theme.gap("sm", s)
    kit.text("caption", s, opts.sub, x + pad, sy, held and "onAccent" or "dim", "left", subW)
    if opts.hero then textBottom = sy + kit.wrapHeight("caption", s, opts.sub, subW) end
  end
  local footH = 0
  if opts.footer then
    footH = theme.textSize("label", s) + 12 * s
    local fw = kit.width("label", s, opts.footer) + 34 * s
    local fx, fy = x + pad, y + h - pad - footH
    set(held and "onAccent" or "accent", held and 0.25 or 1)
    kit.shape("fill", fx, fy, fw, footH, theme.CUT * s)
    local fink = "onAccent"
    kit.label("label", s, opts.footer, fx + 10 * s, fy, fw, footH, fink)
    kit.icon("right", fx + fw - 12 * s, fy + footH / 2, 10 * s, s, fink)
  end
  if opts.art then
    local before = ui.clip(x, y, w, h)
    local gap = theme.gap("md", s)
    if opts.hero then
      local ay = textBottom + gap
      opts.art(x + pad, ay, w - 2 * pad, y + h - pad - (footH > 0 and footH + gap or 0) - ay, held)
    else
      local ax = x + pad + subW + gap
      local ay = textBottom + theme.gap("sm", s)
      opts.art(ax, ay, x + w - pad - ax, y + h - pad - ay, held)
    end
    ui.unclip(before)
  end
  if (focused and ui.showFocus()) or hovered then
    kit.kerb(x + pad, y + h - 5 * s, math.min(w - 2 * pad, 40 * s), 3 * s, s)
  end
  love.graphics.pop()
  if focused and ui.showFocus() then kit.focusRing(x, y - rise, w, h, s, cut) end
  return fired
end

-- Cards, bars and sheets ------------------------------------------------------------

-- A panel with an optional title. Returns the space inside it: x, y, w, h.
function kit.card(x, y, w, h, s, title, opts)
  opts = opts or {}
  kit.panel(x, y, w, h, s, opts.alpha)
  local pad = theme.gap(opts.pad or "md", s)
  if title then
    kit.text("title", s, title, x + pad, y + pad, opts.titleColor or "accent")
    local th = theme.textSize("title", s) + theme.gap("md", s)
    return x + pad, y + pad + th, w - 2 * pad, h - 2 * pad - th
  end
  return x + pad, y + pad, w - 2 * pad, h - 2 * pad
end

-- Dims everything already drawn, to the screen's edges, under a sheet.
function kit.scrim()
  love.graphics.push()
  love.graphics.origin()
  set({ 0, 0, 0 }, theme.alpha.scrim)
  love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
  love.graphics.pop()
end

-- A sheet over a scrim: a panel with a kerb under its title. Returns the space
-- inside it. Draw what's under it between ui.block() and ui.unblock().
function kit.sheet(x, y, w, h, s, title, titleColor)
  kit.scrim()
  set("surface", theme.alpha.bar)
  kit.shape("fill", x, y, w, h, theme.CUT * 2 * s)
  kit.kerb(x, y, w, 3 * s, s)
  local pad = theme.gap("lg", s)
  local top = y + 3 * s + pad
  if title then
    kit.text("title", s, title, x, top, titleColor or "accent", "center", w)
    top = top + theme.textSize("title", s) + theme.gap("lg", s)
  end
  return x + pad, top, w - 2 * pad, y + h - pad - top
end

-- The bar across a screen's top. opts: title (and titleRole), back (a BACK
-- button, default true), actions ({ { id =, icon =, hint = } ... }, at the right), tabs and tab
-- (the tabs, and the one showing), titleColor, notice (a short word to press,
-- after the title). Returns the bar's height and what was pressed: { back =,
-- action =, tab =, notice = }.
function kit.header(id, x, y, w, s, opts)
  opts = opts or {}
  local h = theme.headerH(s)
  local out = {}
  set("bg", theme.alpha.bar)
  love.graphics.rectangle("fill", x, y, w, h)
  kit.kerb(x, y + h - 2 * s, w, 2 * s, s)
  local pad = theme.gap("md", s)
  local left = x + pad
  local bh = h - 2 * s
  local by = y
  if opts.back ~= false then
    local bw = math.max(bh, kit.width("label", s, t("row.back")) + bh * 0.9)
    if kit.button(id .. "/back", t("row.back"), left, by, bw, bh, s, { style = "ghost", icon = "back", noFocus = true }) then
      out.back = true
    end
    left = left + bw + pad
  end
  if opts.title then
    local role = opts.titleRole or "title"
    -- The logo lines up with the page's margin, not the BACK button's.
    if opts.back == false and role == "display" then left = x + theme.gap("lg", s) end
    kit.label(role, s, opts.title, left, y, w, h - 2 * s, opts.titleColor or "accent")
    left = left + kit.width(role, s, opts.title) + 2 * pad
  end
  -- A word that wants a press, after the title: the main menu's "4.5.0 IS OUT".
  if opts.notice then
    local nh = math.floor(bh * 0.7)
    local nw = kit.width("label", s, opts.notice) + nh
    if kit.button(id .. "/notice", opts.notice, left, by + (bh - nh) / 2, nw, nh, s, { style = "primary" }) then
      out.notice = true
    end
    left = left + nw + pad
  end
  local right = x + w - pad
  for i = #(opts.actions or {}), 1, -1 do
    local a = opts.actions[i]
    right = right - bh
    if kit.iconButton(id .. "/" .. a.id, a.icon, right, by, bh, s, { hint = a.hint }) then out.action = a.id end
    right = right - theme.gap("sm", s)
  end
  if opts.tabs then
    local tw = right - left
    local got = kit.tabs(id .. "/tabs", opts.tabs, opts.tab, left, by, tw, bh, s)
    if got then out.tab = got end
  end
  return h, out
end

-- Tabs in a row. Left and right on them, or the shoulder buttons and Q/E
-- anywhere, change tab at once. Returns the new tab, or nil.
function kit.tabs(id, labels, current, x, y, w, h, s)
  local widths, total = {}, 0
  local pad = theme.gap("lg", s)
  for i, l in ipairs(labels) do
    widths[i] = kit.width("label", s, l) + 2 * pad
    total = total + widths[i]
  end
  -- Too many for the room: share it out.
  if total > w then
    for i = 1, #labels do widths[i] = w / #labels end
  end
  local focused = ui.focusable(id, x, y, math.min(w, total), h, { keeps = { left = true, right = true } })
  local chosen
  local function step(d) chosen = ((current - 1 + d) % #labels) + 1 end
  if ui.blocked == 0 then
    if ui.nav.prevTab then step(-1) ui.nav.prevTab = nil end
    if ui.nav.nextTab then step(1) ui.nav.nextTab = nil end
    if focused and ui.nav.left then step(-1) ui.nav.left = nil end
    if focused and ui.nav.right then step(1) ui.nav.right = nil end
  end
  local tx = x
  for i, l in ipairs(labels) do
    local tw = widths[i]
    local held, fired = ui.hit(id, i, tx, y, tw, h)
    if fired then chosen = i ui.setFocus(id) end
    local on = i == current
    local hovered = ui.hovering(tx, y, tw, h)
    if held then
      set("accent")
      love.graphics.rectangle("fill", tx, y, tw, h)
    elseif hovered then
      set("raised")
      love.graphics.rectangle("fill", tx, y, tw, h)
    end
    kit.label("label", s, l, tx, y, tw, h, held and "onAccent" or (on and "accent" or "dim"), "center")
    if on then
      -- The underline slides over to a new tab.
      local ux = motion.to(id .. ":tabx", tx + pad * 0.5, 22)
      local uw = motion.to(id .. ":tabw", tw - pad, 22)
      set("accent")
      love.graphics.rectangle("fill", ux, y + h - 3 * s, uw, 3 * s)
    end
    tx = tx + tw
  end
  if focused and ui.showFocus() then kit.focusRing(x, y, math.min(w, total), h, s, 0) end
  if chosen and chosen ~= current then
    ui.played = "click"
    return chosen
  end
end

-- The focused thing's hint, along the foot of a screen. Returns its height.
function kit.helpBar(x, y, w, s, text)
  text = text or ui.hint
  if not text or text == "" then return 0 end
  kit.text("caption", s, text, x, y, "dim", "left", w)
  return kit.wrapHeight("caption", s, text, w)
end

-- A short message over everything, near the top: an answer or an error.
function kit.toast(text, cx, y, s, color)
  local pad = theme.gap("lg", s)
  local w = kit.width("label", s, text) + 2 * pad
  local h = theme.target(s, 16)
  local x = cx - w / 2
  set("surface", theme.alpha.bar)
  kit.shape("fill", x, y, w, h, theme.CUT * s)
  set(color or "accent")
  love.graphics.rectangle("fill", x, y + h - 2 * s, w, 2 * s)
  kit.label("label", s, text, x, y, w, h, color or "text", "center")
end

-- Controls ------------------------------------------------------------------------------

-- Choices side by side, the chosen one lit. choices: names; current: index.
-- Returns the index tapped, or nil. hy, hh: the height a finger can press it
-- over, when that's taller than it's drawn (the whole row it sits in).
local function segments(id, choices, current, x, y, w, h, s, active, hy, hh)
  local n = #choices
  local cw = w / n
  local picked
  set("bg", 0.6)
  kit.shape("fill", x, y, w, h, theme.CUT * s)
  -- The picked one's block slides along to a new pick.
  if current and current >= 1 and current <= n then
    local at = motion.to(id .. ":seg", current, 24)
    set(active and "accent" or "raisedHi")
    kit.shape("fill", x + (at - 1) * cw + 2 * s, y + 2 * s, cw - 4 * s, h - 4 * s, theme.CUT * s)
  end
  for i, name in ipairs(choices) do
    local cx = x + (i - 1) * cw
    local held, fired = ui.hit(id, "seg" .. i, cx, hy or y, cw, hh or h)
    if fired then picked = i end
    local on = i == current
    if held then
      set("text")
      kit.shape("fill", cx + 2 * s, y + 2 * s, cw - 4 * s, h - 4 * s, theme.CUT * s)
    end
    local ink = (on or held) and (active and "onAccent" or "text") or "dim"
    if held then ink = "onAccent" end
    kit.label("label", s, name, cx, y, cw, h, ink, "center")
  end
  return picked
end

-- Whether choices fit side by side in w.
local function segmentsFit(choices, w, s)
  local widest = 0
  for _, name in ipairs(choices) do widest = math.max(widest, kit.width("label", s, name)) end
  return (widest + 12 * s) * #choices <= w
end

-- < value >: for choices too many or too wide to sit side by side, and numbers.
-- Returns -1, 1 or nil. The boxes are as wide as a finger and as tall as hh.
local function arrows(id, text, x, y, w, h, s, active, canLeft, canRight, hy, hh)
  local box = math.max(h, theme.isMobile() and theme.TOUCH or 0)
  box = math.min(box, w / 3)
  local step
  for _, side in ipairs({ { -1, x, "left", canLeft }, { 1, x + w - box, "right", canRight } }) do
    local d, bx, icon, can = side[1], side[2], side[3], side[4] ~= false
    local held, fired = ui.hit(id, icon, bx, hy or y, box, hh or h)
    if fired and can then step = d end
    set(held and "accent" or "raised")
    kit.shape("fill", bx, y, box, h, theme.CUT * s)
    kit.icon(icon, bx + box / 2, y + h / 2, math.min(box, h) * 0.55, s,
      held and "onAccent" or (can and "text" or "faint"))
  end
  kit.label("label", s, text, x + box, y, w - 2 * box, h, active and "accent" or "text", "center")
  return step
end

-- on is how far on it is, 0..1, so the knob can slide across.
local function toggleSwitch(on, x, y, h, s)
  local tw, th = h * 1.7, h * 0.62
  local tx, ty = x, y + (h - th) / 2
  set("line")
  love.graphics.rectangle("fill", tx, ty, tw, th, th / 2)
  if on > 0.01 then
    set("accent", on)
    love.graphics.rectangle("fill", tx, ty, tw, th, th / 2)
  end
  local k = th - 4 * s
  local kx = tx + 2 * s + (tw - k - 4 * s) * on
  set(on > 0.5 and "onAccent" or "text")
  love.graphics.rectangle("fill", kx, ty + 2 * s, k, k, k / 2)
  return tw
end

-- A row of a settings list: a label on the left and its control on the right.
-- spec:
--   label, hint, disabled, default
--   kind = "choice": choices = { names }, index = fn() -> i, set = fn(i)
--   kind = "toggle": get = fn() -> bool, set = fn(bool)
--   kind = "number": get, set, min, max, step (default 1), format (fn(v) -> text)
--   kind = "slider": get, set, min, max, step, format (keys step it, a drag sets it)
--   kind = "cycle": text = string or fn(), step = fn(-1 or 1), run (OK, if not a step)
--   kind = "action": run = fn(), value = string or fn() (shown right, with a >)
-- Returns true when it changed something or ran.
function kit.option(id, x, y, w, h, s, spec)
  local kind = spec.kind or "action"
  if kind == "info" then return kit.info(x, y, w, h, s, spec.label, spec.value) end
  local keeps = (kind ~= "action") and { left = true, right = true } or nil
  local focused = ui.focusable(id, x, y, w, h, { keeps = keeps, hint = spec.hint, default = spec.default })
  local live = focused and not spec.disabled and ui.blocked == 0
  local changed = false
  local pad = theme.gap("md", s)
  local hovered = ui.hovering(x, y, w, h)
  local cut = theme.CUT * s
  local ring = focused and ui.showFocus()

  if hovered or ring then
    set("raised", 0.9)
    kit.shape("fill", x, y, w, h, cut)
  end
  if ring then kit.kerb(x, y + h * 0.5 - 2.5 * s, 6 * s, 5 * s, s) end
  local labelInk = spec.disabled and "faint" or (ring and "accent" or "text")
  local controlW = math.min(w * 0.55, 210 * s)
  if kind == "toggle" then controlW = math.min(w * 0.3, 60 * s) end
  if kind == "action" then controlW = math.min(w * 0.5, 160 * s) end
  local cx = x + w - pad - controlW
  kit.label("label", s, spec.label, x + pad + 6 * s, y, cx - x - 2 * pad, h, labelInk)
  local ch = math.max(10 * s, h - 8 * s)
  if not theme.isMobile() then ch = math.min(ch, 16 * s) end
  local cy = y + (h - ch) / 2

  local function shift(d)
    if kind == "choice" then
      local n = #spec.choices
      spec.set(((spec.index() - 1 + d) % n) + 1)
    elseif kind == "cycle" then
      spec.step(d)
    elseif kind == "toggle" then
      spec.set(not spec.get())
    else
      local stepBy = spec.step or 1
      local v = spec.get() + d * stepBy
      v = math.max(spec.min, math.min(spec.max, v))
      if v ~= spec.get() then spec.set(v) end
    end
    changed = true
    ui.played = "click"
  end

  if live then
    if keeps and ui.nav.left then ui.nav.left = nil shift(-1) end
    if keeps and ui.nav.right then ui.nav.right = nil shift(1) end
    if ui.nav.ok then
      ui.nav.ok = nil
      if kind == "action" then
        if spec.run then spec.run() end
        changed = true
        ui.played = "select"
      elseif kind == "cycle" and spec.run then
        spec.run()
        changed = true
        ui.played = "select"
      elseif kind ~= "number" and kind ~= "slider" then
        shift(1)
      end
    end
  end

  -- The control claims a press before the row around it does.
  local tapped, step, picked
  local off = spec.disabled
  if kind == "choice" then
    local i = spec.index()
    if segmentsFit(spec.choices, controlW, s) then
      picked = segments(off and id .. "/off" or id, spec.choices, i, cx, cy, controlW, ch, s, not off, y, h)
      if off then picked = nil end
    else
      step = arrows(id, spec.choices[i] or "", cx, cy, controlW, ch, s, false, true, true, y, h)
    end
  elseif kind == "cycle" then
    local text = spec.text
    if type(text) == "function" then text = text() end
    step = arrows(id, text or "", cx, cy, controlW, ch, s, false, true, true, y, h)
  elseif kind == "number" then
    local v = spec.get()
    local text = spec.format and spec.format(v) or tostring(v)
    step = arrows(id, text, cx, cy, controlW, ch, s, false, v > spec.min, v < spec.max, y, h)
  elseif kind == "slider" then
    local v = spec.get()
    local numW = 40 * s
    local tx, tw = cx, controlW - numW - pad
    ui.dragArea(id .. "/slide", "x", tx - 8 * s, y, tw + 16 * s, h)
    local dragging = ui.drag(id .. "/slide")
    local held, fired = ui.hit(id, "track", tx - 8 * s, y, tw + 16 * s, h)
    if (dragging or held or fired) and not off then
      local px = ui.pointer()
      local f = math.max(0, math.min(1, (px - tx) / tw))
      local stepBy = spec.step or 1
      local nv = spec.min + math.floor(f * (spec.max - spec.min) / stepBy + 0.5) * stepBy
      if nv ~= v then
        spec.set(nv)
        v, changed = nv, true
        ui.played = "click"
      end
    end
    local frac = (v - spec.min) / (spec.max - spec.min)
    local ty = y + h / 2
    set("line")
    love.graphics.rectangle("fill", tx, ty - 2 * s, tw, 4 * s)
    set(off and "faint" or "accent")
    love.graphics.rectangle("fill", tx, ty - 2 * s, tw * frac, 4 * s)
    local k = 7 * s
    set((held or dragging) and "text" or (off and "faint" or "accent"))
    love.graphics.rectangle("fill", tx + tw * frac - k / 2, ty - k, k, 2 * k)
    local text = spec.format and spec.format(v) or tostring(v)
    kit.label("label", s, text, tx + tw, y, numW + pad, h, off and "faint" or "text", "right")
  elseif kind == "toggle" then
    toggleSwitch(motion.to(id .. ":on", spec.get() and 1 or 0, 22), x + w - pad - ch * 1.7, cy, ch, s)
  end

  local rowHeld, rowFired = false, false
  if not off then rowHeld, rowFired = ui.hit(id, "row", x, y, w, h) end
  if rowFired then ui.setFocus(id) end
  if picked and picked ~= spec.index() then
    spec.set(picked)
    changed = true
    ui.played = "select"
    ui.setFocus(id)
  elseif step and not off then
    shift(step)
    ui.setFocus(id)
  elseif rowFired then
    tapped = true
  end

  if kind == "action" then
    local value = spec.value
    if type(value) == "function" then value = value() end
    local ink = rowHeld and "accent" or (off and "faint" or "dim")
    kit.icon("right", x + w - pad - 5 * s, y + h / 2, 10 * s, s, ink)
    if value then kit.label("label", s, value, cx, y, controlW - 16 * s, h, ink, "right") end
    if tapped and spec.run then
      spec.run()
      changed = true
      ui.played = "select"
    end
  elseif tapped and (kind == "toggle" or kind == "choice" or kind == "cycle") then
    -- A tap on the row beside the control steps on, as > does.
    if kind == "cycle" and spec.run then
      spec.run()
      changed = true
    else
      shift(1)
    end
  end
  if rowHeld then
    set("accent", 0.18)
    kit.shape("fill", x, y, w, h, cut)
  end
  return changed
end

-- A line that only says something: a label, and a value at the right. Nothing
-- to press, so it takes no focus.
function kit.info(x, y, w, h, s, label, value, color)
  local pad = theme.gap("md", s)
  if type(value) == "function" then value = value() end
  kit.label("label", s, label, x + pad + 6 * s, y, w - 2 * pad, h, color or "dim")
  if value then kit.label("label", s, value, x, y, w - pad, h, "text", "right") end
  return false
end

-- A standalone choice of a few, side by side: returns the new index or nil.
-- Keys: left and right while it has the focus.
function kit.segmented(id, choices, current, x, y, w, h, s, opts)
  opts = opts or {}
  local focused = ui.focusable(id, x, y, w, h, { keeps = { left = true, right = true }, hint = opts.hint })
  local chosen = segments(id, choices, current, x, y, w, h, s, true)
  if focused and ui.blocked == 0 then
    if ui.nav.left then ui.nav.left = nil chosen = math.max(1, current - 1) end
    if ui.nav.right then ui.nav.right = nil chosen = math.min(#choices, current + 1) end
  end
  if focused and ui.showFocus() then kit.focusRing(x, y, w, h, s, theme.CUT * s) end
  if chosen and chosen ~= current then
    ui.setFocus(id)
    ui.played = "click"
    return chosen
  end
end

-- Carousel ------------------------------------------------------------------------------
-- One of count things at a time, with < and > at the sides. A finger swipes it,
-- and the next one follows the finger in. draw(i, x, y, w, h) draws thing i.

local slides = {}

function kit.carousel(id, count, index, x, y, w, h, s, draw, opts)
  opts = opts or {}
  local st = slides[id] or { offset = 0 }
  slides[id] = st
  local focused = ui.focusable(id, x, y, w, h, { keeps = { left = true, right = true }, hint = opts.hint,
    default = opts.default })
  local box = math.min(theme.target(s, 20), h * 0.4)
  local step

  ui.dragArea(id, "x", x, y, w, h)
  local dragging, _, _, total, _, ended = ui.drag(id)
  if dragging then
    st.offset = total
    if ended then
      if total < -w * 0.18 then step = 1 elseif total > w * 0.18 then step = -1 end
    end
  else
    local dt = love.timer and love.timer.getDelta() or 0.016
    st.offset = st.offset * math.max(0, 1 - dt * 14)
    if math.abs(st.offset) < 0.5 then st.offset = 0 end
  end

  if focused and ui.blocked == 0 then
    if ui.nav.left then ui.nav.left = nil step = -1 end
    if ui.nav.right then ui.nav.right = nil step = 1 end
  end

  -- The arrows.
  local by = y + (h - box) / 2
  for _, side in ipairs({ { -1, x, "left" }, { 1, x + w - box, "right" } }) do
    local d, bx, icon = side[1], side[2], side[3]
    local held, fired = ui.hit(id, icon, bx, by, box, box)
    if fired then step = d ui.setFocus(id) end
    set(held and "accent" or "raised", held and 1 or 0.8)
    kit.shape("fill", bx, by, box, box, theme.CUT * s)
    kit.icon(icon, bx + box / 2, by + box / 2, box * 0.5, s, held and "onAccent" or "text")
  end

  if step and count > 1 then
    local wrap = opts.wrap ~= false
    local nextIndex = index + step
    if wrap then nextIndex = ((nextIndex - 1) % count) + 1 end
    if nextIndex >= 1 and nextIndex <= count then
      -- What's coming in starts where the finger left it, or a little way out.
      st.offset = (dragging and st.offset or 0) + step * w * (dragging and 1 or 0.35)
      index = nextIndex
      ui.played = "click"
    else
      step = nil
    end
  end

  -- What's showing, and its neighbour while it slides.
  local inner = x + box + theme.gap("sm", s)
  local innerW = w - 2 * (box + theme.gap("sm", s))
  local before = ui.clip(inner, y, innerW, h)
  local off = st.offset
  love.graphics.push()
  love.graphics.translate(off, 0)
  draw(index, inner, y, innerW, h)
  love.graphics.pop()
  if math.abs(off) > 1 and count > 1 then
    local other = off > 0 and index - 1 or index + 1
    other = ((other - 1) % count) + 1
    love.graphics.push()
    love.graphics.translate(off + (off > 0 and -innerW or innerW), 0)
    draw(other, inner, y, innerW, h)
    love.graphics.pop()
  end
  ui.unclip(before)

  -- Where it is among them.
  if count > 1 and count <= 24 and opts.dots ~= false then
    local d = 3 * s
    local gap = 3 * s
    local dw = count * d + (count - 1) * gap
    local dx = x + (w - dw) / 2
    for i = 1, count do
      set(i == index and "accent" or "line")
      love.graphics.rectangle("fill", dx + (i - 1) * (d + gap), y + h - d - 2 * s, d, d)
    end
  end
  if focused and ui.showFocus() then kit.focusRing(x, y, w, h, s, theme.CUT * s) end
  if step then
    ui.setFocus(id)
    return index
  end
end

-- Scrolling -------------------------------------------------------------------------------
-- A window onto content taller than it: dragged by a finger, wheeled by a mouse,
-- and scrolled to whatever the keys focus in it. draw(x, y, w) draws the content
-- from y down and returns how tall it was.

local scrolled = {}

function kit.scroll(id, x, y, w, h, s, draw)
  local st = scrolled[id] or { y = 0, h = 0 }
  scrolled[id] = st
  local room = math.max(0, st.h - h)

  ui.dragArea(id, "y", x, y, w, h)
  local dragging, _, dy = ui.drag(id)
  if dragging then st.y = st.y - dy end
  if ui.wheel and ui.wheel ~= 0 and ui.hovering(x, y, w, h) then
    st.y = st.y - ui.wheel * theme.rowH(s)
    ui.wheel = 0
  end
  local fy, fh = ui.focusIn(id)
  if fy then
    local margin = theme.gap("md", s)
    if fy < st.y then st.y = fy - margin end
    if fy + fh > st.y + h then st.y = fy + fh - h + margin end
  end
  st.y = math.max(0, math.min(room, st.y))

  local before = ui.clip(x, y, w, h)
  ui.pushHit(x, y, w, h)
  love.graphics.push()
  love.graphics.translate(0, -math.floor(st.y))
  ui.pushScroll(id, y)
  local contentH = draw(x, y, w) or 0
  ui.popScroll()
  love.graphics.pop()
  ui.popHit()
  ui.unclip(before)
  st.h = contentH

  -- Where the window is in it.
  if contentH > h + 1 then
    local barH = math.max(12 * s, h * h / contentH)
    local barY = y + (h - barH) * (st.y / math.max(1, contentH - h))
    set("line", 0.8)
    love.graphics.rectangle("fill", x + w - 2 * s, y, 2 * s, h)
    set("accent")
    love.graphics.rectangle("fill", x + w - 2 * s, barY, 2 * s, barH)
  end
  return st.y
end

-- Scrolls id back to the top, as a screen does when it opens.
function kit.scrollTop(id)
  if scrolled[id] then scrolled[id].y = 0 end
end

-- Scrolls id to y down its contents; the next draw keeps it in range.
function kit.scrollTo(id, y)
  scrolled[id] = scrolled[id] or { y = 0, h = 0 }
  scrolled[id].y = y
end

-- A row of a list of things (tracks, laps, drivers): a label, a value at the
-- right and a line under it. opts: sub, selected, hint, disabled, labelColor,
-- valueColor. Returns fired, focused.
function kit.listRow(id, label, value, x, y, w, h, s, opts)
  opts = opts or {}
  local held, fired, focused = pressable(id, x, y, w, h, opts)
  local hovered = ui.hovering(x, y, w, h)
  local pad = theme.gap("md", s)
  if held then
    set("accent")
    love.graphics.rectangle("fill", x, y, w, h)
  elseif opts.selected then
    set("accent", 0.16)
    love.graphics.rectangle("fill", x, y, w, h)
  elseif hovered or (focused and ui.showFocus()) then
    set("raised", 0.9)
    love.graphics.rectangle("fill", x, y, w, h)
  end
  set("line", 0.6)
  love.graphics.rectangle("fill", x + pad, y + h - 1, w - 2 * pad, 1)
  if focused and ui.showFocus() then kit.kerb(x, y + h * 0.5 - 2.5 * s, 6 * s, 5 * s, s) end
  local ink = held and "onAccent" or (opts.disabled and "faint" or (opts.labelColor or "text"))
  if opts.sub then
    local lh = theme.textSize("label", s)
    local top = y + (h - lh - theme.textSize("caption", s) - 2 * s) / 2
    kit.text("label", s, label, x + pad + 6 * s, top, ink)
    kit.text("caption", s, opts.sub, x + pad + 6 * s, top + lh + 2 * s, held and "onAccent" or "dim")
  else
    kit.label("label", s, label, x + pad + 6 * s, y, w, h, ink)
  end
  if value then
    kit.label(opts.valueRole or "label", s, value, x, y, w - pad, h,
      held and "onAccent" or (opts.valueColor or "dim"), "right")
  end
  return fired, focused
end

-- A text field: what's typed, with a cursor while typing. Tapping it, or OK on
-- it, calls start(). editing: whether it's being typed in now.
function kit.textField(id, value, editing, x, y, w, h, s, start, opts)
  opts = opts or {}
  local held, fired, focused = pressable(id, x, y, w, h, opts)
  set("bg", 0.8)
  kit.shape("fill", x, y, w, h, theme.CUT * s)
  set(editing and "accent" or (held and "text" or "line"))
  outline(x, y, w, h, s, theme.CUT * s, editing and 2 or 1)
  local pad = theme.gap("md", s)
  local shown = value
  if editing then shown = value .. ((love.timer.getTime() % 1 < 0.5) and "_" or " ") end
  if shown == "" and opts.placeholder then
    kit.label("label", s, opts.placeholder, x + pad, y, w - 2 * pad, h, "faint")
  else
    kit.label("label", s, shown, x + pad, y, w - 2 * pad, h, "text")
  end
  if focused and ui.showFocus() then kit.focusRing(x, y, w, h, s, theme.CUT * s) end
  if fired and start then start() end
  return fired
end

-- Grids --------------------------------------------------------------------------------

-- Cuts w into n columns with gap between, returning each column's x and the width.
function kit.columns(x, w, n, gap)
  local cw = (w - gap * (n - 1)) / n
  local xs = {}
  for i = 1, n do xs[i] = x + (i - 1) * (cw + gap) end
  return xs, cw
end

return kit
