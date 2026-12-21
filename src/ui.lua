-- Immediate-mode UI: the input under every widget (taps that fire on the lift,
-- drags, focus moved by keys and pads), one list widget, and text and shape
-- helpers. The components screens are built from are in src/ui/kit.lua, the
-- sizes and colours they use in src/ui/theme.lua.
local colors = require("src.colors")

local ui = {
  mx = 0, my = 0,
  clicked = false,
  nav = {},
  focus = {},
  editing = nil,
  fonts = {},
  usingMouse = false,
  -- The pointer last used was a finger, not a mouse: nothing hovers.
  usingTouch = false,
  -- SPPPD_PHONE=1 makes a desktop play the phone game (make run-phone).
  mobile = love._os == "Android" or love._os == "iOS" or os.getenv("SPPPD_PHONE") == "1",
  -- Above zero, widgets draw but take no input: a sheet is open over them.
  blocked = 0,
  -- What the focused thing says about itself, for the help bar.
  hint = nil,
}

local FONT = "assets/fonts/PressStart2P.ttf"

-- Layout unit: 1 at 640x360, 2 at 1280x720. A phone's screen is physically
-- small for its resolution, so everything goes up a size to read and tap.
function ui.scale(sw, sh)
  sw, sh = sw or love.graphics.getWidth(), sh or love.graphics.getHeight()
  local fit = math.min(sw / 640, sh / 360) * (ui.mobile and 1.5 or 1)
  return math.max(1, math.floor(fit * 2 + 0.25) / 2)
end

-- The part of the screen clear of a camera notch or rounded corners, as x, y, w,
-- h. The race and menu backdrops still fill the screen; what's read or pressed
-- sits in here. SPPPD_SAFE=left,top,right,bottom fakes a notch on a desktop.
function ui.safeArea(sw, sh)
  local fake = os.getenv("SPPPD_SAFE")
  if fake then
    local l, t, r, b = fake:match("^(%d+),(%d+),(%d+),(%d+)$")
    if l then return tonumber(l), tonumber(t), sw - l - r, sh - t - b end
  end
  if ui.mobile and love.window and love.window.getSafeArea then
    local ok, x, y, w, h = pcall(love.window.getSafeArea)
    if ok and w and w > sw * 0.5 and h > sh * 0.5 then
      return math.floor(x), math.floor(y), math.floor(math.min(w, sw - x)), math.floor(math.min(h, sh - y))
    end
  end
  return 0, 0, sw, sh
end

-- Draws fn(w, h) inside the safe area, with the origin at its corner.
function ui.inSafeArea(sw, sh, fn)
  local x, y, w, h = ui.safeArea(sw, sh)
  love.graphics.push()
  love.graphics.translate(x, y)
  fn(w, h)
  love.graphics.pop()
end

-- A clip in the current drawing's own coordinates, kept inside any clip already set.
-- Returns what to hand back to love.graphics.setScissor afterwards.
function ui.clip(x, y, w, h)
  local before = { love.graphics.getScissor() }
  local sx, sy = love.graphics.transformPoint(x, y)
  love.graphics.intersectScissor(sx, sy, w, h)
  return before
end

function ui.unclip(before)
  love.graphics.setScissor(unpack(before))
end

function ui.font(size)
  size = math.max(6, math.floor(size + 0.5))
  local font = ui.fonts[size]
  if not font then
    font = love.graphics.newFont(FONT, size)
    font:setFilter("nearest", "nearest")
    font:setLineHeight(1.5)
    ui.fonts[size] = font
  end
  return font
end

-- A font by face, from theme.FACES: the pixel one stays sharp-edged, the others
-- are smoothed like any type.
function ui.fontFace(face, size)
  if face == "pixel" then return ui.font(size) end
  size = math.max(6, math.floor(size + 0.5))
  local key = face .. size
  local font = ui.fonts[key]
  if not font then
    font = love.graphics.newFont(require("src.ui.theme").FACES[face], size)
    font:setLineHeight(1.15)
    ui.fonts[key] = font
  end
  return font
end

function ui.text(str, x, y, size, color, align, width)
  love.graphics.setFont(ui.font(size))
  love.graphics.setColor(color or colors.paint)
  if align then
    love.graphics.printf(str, math.floor(x), math.floor(y), width, align)
  else
    love.graphics.print(str, math.floor(x), math.floor(y))
  end
end

-- Input --------------------------------------------------------------------

-- A button fires when the finger lifts, not when it lands, and only if it lifts on
-- the button it landed on, so sliding off cancels the tap. ui.press is where it
-- landed; the list drawn that frame claims it for whatever row is under it.
-- ui.clicked means "lifted this frame".
function ui.mousepressed(x, y, button, istouch)
  ui.mx, ui.my = x, y
  -- A tap arrives with no movement before it.
  ui.usingMouse = true
  if istouch ~= nil then ui.usingTouch = istouch end
  if button == 1 then
    ui.press = { x = x, y = y, cx = x, cy = y, fresh = true, drags = {} }
    ui.down = true
  end
end

function ui.mousereleased(x, y, button)
  if button ~= 1 then return end
  ui.mx, ui.my = x, y
  ui.down = false
  ui.clicked = true
end

-- Whatever the finger is on can no longer fire: the screen changed under it.
function ui.cancelPress()
  ui.press = nil
end

-- The mouse wheel, for a long list. Turned into scrolling by the list drawn next.
function ui.wheelmoved(_, y)
  ui.wheel = (ui.wheel or 0) + y
end

-- How far a finger goes before a press becomes a drag, in units.
ui.DRAG_SLOP = 10

function ui.mousemoved(x, y, _, _, istouch)
  ui.mx, ui.my = x, y
  ui.usingMouse = true
  if istouch ~= nil then ui.usingTouch = istouch end
  local p = ui.press
  if not (p and ui.down) then return end
  p.cx, p.cy = x, y
  -- Past the slop, a press on something that scrolls becomes a drag along the
  -- way it went, taken by the innermost area that moves that way. A drag never
  -- fires the button it started on.
  if not p.dragging and #p.drags > 0 then
    local dx, dy = x - p.x, y - p.y
    if dx * dx + dy * dy > ui.DRAG_SLOP * ui.DRAG_SLOP then
      local axis = math.abs(dx) > math.abs(dy) and "x" or "y"
      for i = #p.drags, 1, -1 do
        local d = p.drags[i]
        if d.axis == axis or d.axis == "xy" then
          p.dragging, p.dragOwner, p.rx, p.ry = true, d.id, p.x, p.y
          break
        end
      end
    end
  end
end

local NAV_KEYS = {
  up = "up", down = "down", left = "left", right = "right",
  w = "up", s = "down", a = "left", d = "right",
  ["return"] = "ok", kpenter = "ok", space = "ok",
  escape = "back", backspace = "back",
  -- A screen's tabs.
  q = "prevTab", e = "nextTab", pageup = "prevTab", pagedown = "nextTab", tab = "nextTab",
}

-- Shift tapped on its own (nothing pressed while it's down) is the next panel too,
-- for the hand off the mouse; held with Tab it turns Tab round.
local shiftTap, shiftHeld = false, {}
local SHIFTS = { lshift = true, rshift = true }

local PAD_NAV = {
  dpup = "up", dpdown = "down", dpleft = "left", dpright = "right",
  a = "ok", b = "back", start = "ok",
  leftshoulder = "prevTab", rightshoulder = "nextTab",
}

local function stopEditing()
  ui.editing = nil
  if love.keyboard.hasScreenKeyboard() then love.keyboard.setTextInput(false) end
end

function ui.keypressed(key)
  if ui.editing then
    if key == "return" or key == "kpenter" then
      local e = ui.editing
      stopEditing()
      e.done(e.value)
    elseif key == "escape" then
      stopEditing()
    elseif key == "backspace" then
      ui.editing.value = ui.editing.value:sub(1, -2)
    elseif key == "v" and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
      ui.textinput(love.system.getClipboardText() or "")
    end
    return
  end
  shiftTap = SHIFTS[key] and true or false
  if SHIFTS[key] then shiftHeld[key] = true end
  local nav = NAV_KEYS[key]
  if key == "tab" and (shiftHeld.lshift or shiftHeld.rshift) then nav = "prevTab" end
  if nav then
    ui.nav[nav] = true
    ui.usingMouse = false
  end
end

function ui.keyreleased(key)
  shiftHeld[key] = nil
  if SHIFTS[key] and shiftTap and not ui.editing then
    ui.nav.nextTab = true
    ui.usingMouse = false
  end
  shiftTap = false
end

function ui.gamepadpressed(button)
  local nav = PAD_NAV[button]
  if nav then
    ui.nav[nav] = true
    ui.usingMouse = false
  end
end

-- Text arrives a letter at a time when typed, or all at once when pasted: a
-- phone's keyboard pastes this way, and so does ctrl+V. Letters the field doesn't
-- take are dropped, so a pasted code can carry spaces and line breaks.
function ui.textinput(t)
  local e = ui.editing
  if not e then return end
  for c in t:gmatch(".") do
    if #e.value >= (e.max or 24) then break end
    if c:match(e.pattern or "^[%w_%.:%- ]$") then e.value = e.value .. c end
  end
end

function ui.startEditing(value, done, pattern, maxLength)
  ui.editing = { value = value, done = done, pattern = pattern, max = maxLength }
  if love.keyboard.hasScreenKeyboard() then love.keyboard.setTextInput(true) end
  return ui.editing
end

-- Drops what's typed, as Escape would: the screen it was on is going.
function ui.cancelEditing()
  if ui.editing then stopEditing() end
end

-- Takes what's typed so far, as Enter would.
function ui.commitEditing()
  local e = ui.editing
  if not e then return end
  stopEditing()
  e.done(e.value)
end

-- Clicks and key presses live for one frame only, so changing screen can't
-- carry a press through to whatever appears underneath.
function ui.endFrame()
  ui.endFocusFrame()
  require("src.ui.motion").endFrame()
  ui.clicked = false
  ui.nav = {}
  ui.wheel = 0
  -- Only the frame a press lands in can claim it, so a list that turns up under
  -- a finger already down (the pause menu after II) doesn't fire when it lifts.
  if ui.press then
    ui.press.fresh = false
    if not ui.down then ui.press = nil end
  end
end

function ui.consumeBack()
  local back = ui.nav.back
  ui.nav.back = nil
  return back
end

-- The pointer in the coordinates being drawn in, which differ from the screen's
-- inside the safe area.
local function pointer()
  return love.graphics.inverseTransformPoint(ui.mx, ui.my)
end

-- Where presses can land, in screen coordinates: a scrolling area's window, so
-- rows scrolled out of it can't be pressed. A stack, innermost last.
local hitClips = {}

function ui.pushHit(x, y, w, h)
  local x1, y1 = love.graphics.transformPoint(x, y)
  local x2, y2 = love.graphics.transformPoint(x + w, y + h)
  local top = hitClips[#hitClips]
  if top then
    x1, y1 = math.max(x1, top[1]), math.max(y1, top[2])
    x2, y2 = math.min(x2, top[3]), math.min(y2, top[4])
  end
  hitClips[#hitClips + 1] = { x1, y1, x2, y2 }
end

function ui.popHit()
  hitClips[#hitClips] = nil
end

local function hittable(px, py)
  local c = hitClips[#hitClips]
  return not c or (px >= c[1] and px < c[3] and py >= c[2] and py < c[4])
end

local function within(px, py, x, y, w, h)
  if not hittable(px, py) then return false end
  local mx, my = love.graphics.inverseTransformPoint(px, py)
  return mx >= x and mx < x + w and my >= y and my < y + h
end

-- While a sheet is open, everything drawn under it is blocked.
function ui.block() ui.blocked = ui.blocked + 1 end
function ui.unblock() ui.blocked = math.max(0, ui.blocked - 1) end

local function inside(x, y, w, h)
  return within(ui.mx, ui.my, x, y, w, h)
end

-- Whether the press is on this part of this list. A press that's new this frame
-- is claimed by the first part drawn under it.
local function claims(id, item, part, x, y, w, h)
  local p = ui.press
  if not p or ui.blocked > 0 then return false end
  if p.fresh and not p.claim and within(p.x, p.y, x, y, w, h) then
    p.claim = { list = id, item = item, part = part }
    ui.played = "click"
  end
  local c = p.claim
  return c ~= nil and c.list == id and c.item == item and c.part == part
end

-- A claimed part looks held while the finger is still on it, and fires if it
-- lifts there.
local function pressState(id, item, part, x, y, w, h)
  if not claims(id, item, part, x, y, w, h) then return false, false end
  if ui.press.dragging then return false, false end
  local on = inside(x, y, w, h)
  return on and ui.down, on and ui.clicked
end

-- The same for a widget of the kit: whether a finger holds it, and whether it
-- lifted on it this frame. A fired press is used up.
function ui.hit(id, part, x, y, w, h)
  local held, fired = pressState(id, part or "", "hit", x, y, w, h)
  if fired then ui.clicked = false end
  return held, fired
end

-- Whether the pointer is over this, for a mouse's hover.
function ui.hovering(x, y, w, h)
  return ui.usingMouse and not ui.usingTouch and ui.blocked == 0 and inside(x, y, w, h)
end

-- Where the pointer is, in the coordinates being drawn in.
function ui.pointer()
  return love.graphics.inverseTransformPoint(ui.mx, ui.my)
end

-- Dragging -------------------------------------------------------------------

-- An area that moves under a finger, along "x", "y" or "xy". Call it each frame
-- before drawing what's in it.
function ui.dragArea(id, axis, x, y, w, h)
  local p = ui.press
  if not p or not p.fresh or ui.blocked > 0 then return end
  if within(p.x, p.y, x, y, w, h) then p.drags[#p.drags + 1] = { id = id, axis = axis } end
end

-- Whether this area is being dragged, how far the finger went since last asked,
-- how far in all, and whether it lifted this frame.
function ui.drag(id)
  local p = ui.press
  if not (p and p.dragging and p.dragOwner == id) then return false, 0, 0, 0, 0, false end
  local dx, dy = p.cx - p.rx, p.cy - p.ry
  p.rx, p.ry = p.cx, p.cy
  return true, dx, dy, p.cx - p.x, p.cy - p.y, not ui.down
end

-- Focus -------------------------------------------------------------------------
-- Keys and pads move the focus between whatever was drawn last frame, to the
-- nearest thing in the way pressed. A widget can keep some ways for itself: a
-- row with choices keeps left and right to change its value.

ui.focusId = nil
local registered, previous = {}, {}
local resolved = false
local forget = false
local scrolls = {}

-- Takes up to the nearest edge in the way pressed, and twice how far off to the
-- side it is, so a thing straight ahead beats a nearer one at an angle.
local function directional(a, b, dir)
  local acx, acy, bcx, bcy = a.x + a.w / 2, a.y + a.h / 2, b.x + b.w / 2, b.y + b.h / 2
  local along, across
  if dir == "down" or dir == "up" then
    if (dir == "down" and bcy <= acy + 1) or (dir == "up" and bcy >= acy - 1) then return nil end
    along = dir == "down" and b.y - (a.y + a.h) or a.y - (b.y + b.h)
    local overlap = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x)
    across = overlap > 0 and 0 or math.abs(bcx - acx)
  else
    if (dir == "right" and bcx <= acx + 1) or (dir == "left" and bcx >= acx - 1) then return nil end
    along = dir == "right" and b.x - (a.x + a.w) or a.x - (b.x + b.w)
    local overlap = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y)
    across = overlap > 0 and 0 or math.abs(bcy - acy)
  end
  return math.max(0, along) + 2 * across
end

local function find(list, id)
  for _, f in ipairs(list) do
    if f.id == id then return f end
  end
end

-- Moves the focus for this frame's keys, once, before anything is drawn on it.
local function resolveNav()
  if resolved then return end
  resolved = true
  local dir = (ui.nav.up and "up") or (ui.nav.down and "down") or (ui.nav.left and "left")
    or (ui.nav.right and "right")
  if #previous == 0 then return end
  local current = find(previous, ui.focusId)
  if not current then
    -- Nothing focused yet: the first key shows where it is, and moves nothing.
    if not (dir or ui.nav.ok) then return end
    local pick = previous[1]
    for _, f in ipairs(previous) do
      if f.default then pick = f break end
    end
    ui.focusId = pick.id
    if dir then ui.nav[dir] = nil end
    ui.nav.ok = nil
    ui.played = "click"
    return
  end
  if not dir or (current.keeps and current.keeps[dir]) then return end
  local best, bestScore
  for _, f in ipairs(previous) do
    if f ~= current then
      local score = directional(current, f, dir)
      if score and (not bestScore or score < bestScore) then best, bestScore = f, score end
    end
  end
  if best then
    ui.focusId = best.id
    ui.played = "click"
    ui.focusMoved = true
  end
  ui.nav[dir] = nil
end

-- Says this can take the focus, at x, y, w, h in the coordinates being drawn in,
-- and returns whether it has it. opts: keeps = { left = true, ... }, default
-- (where the focus starts), hint (for the help bar).
function ui.focusable(id, x, y, w, h, opts)
  resolveNav()
  if ui.blocked > 0 then return false end
  local x1, y1 = love.graphics.transformPoint(x, y)
  local x2, y2 = love.graphics.transformPoint(x + w, y + h)
  local scroll = scrolls[#scrolls]
  local f = { id = id, x = x1, y = y1, w = x2 - x1, h = y2 - y1,
    keeps = opts and opts.keeps, default = opts and opts.default, hint = opts and opts.hint,
    scroll = scroll and scroll.id, ly = scroll and (y - scroll.y0), lh = h }
  registered[#registered + 1] = f
  -- A mouse over it takes the focus, as it does in a list.
  if ui.hovering(x, y, w, h) and not (ui.press and ui.press.dragging) then
    if ui.focusId ~= id then ui.played = ui.played or "click" end
    ui.focusId = id
  end
  if ui.focusId == id and f.hint then ui.nextHint = f.hint end
  return ui.focusId == id
end

-- Whether to draw the focus: only for keys and pads. A finger or a mouse sees
-- what it touches instead.
function ui.showFocus()
  return not ui.usingMouse
end

-- Gives the focus to id, as a tap on it does.
function ui.setFocus(id)
  ui.focusId = id
end

-- The screen changed: last frame's widgets are gone, so the next key waits for
-- this frame's. focusId, if given, is where the focus goes.
function ui.newScreen(focusId)
  forget = true
  -- On a new screen the focus starts where it lands, not gliding in from the old one.
  local motion = require("src.ui.motion")
  for _, k in ipairs({ "ring:x", "ring:y", "ring:w", "ring:h" }) do motion.snap(k) end
  ui.focusId = focusId
end

-- A scrolling area tells the focus about itself while its contents draw, so
-- it can be scrolled to whatever the keys focus in it. y0 is where its contents
-- start, in the coordinates they are drawn in.
function ui.pushScroll(id, y0)
  scrolls[#scrolls + 1] = { id = id, y0 = y0 }
end

function ui.popScroll()
  scrolls[#scrolls] = nil
end

-- The focused thing inside scrolling area id, as it was last frame, in its
-- contents' coordinates: y and height. Only once the keys moved it there.
function ui.focusIn(id)
  resolveNav()
  if not ui.focusMoved then return nil end
  local f = find(previous, ui.focusId)
  if f and f.scroll == id then return f.ly, f.lh end
end

function ui.endFocusFrame()
  -- With keys or a pad, something always has the focus: where the screen says
  -- it starts. After a finger or a mouse, the first key shows it instead.
  if not forget and not ui.usingMouse and #registered > 0 and not find(registered, ui.focusId) then
    local pick = registered[1]
    for _, f in ipairs(registered) do
      if f.default then pick = f break end
    end
    ui.focusId = pick.id
  end
  previous = forget and {} or registered
  registered, resolved, forget = {}, false, false
  ui.hint, ui.nextHint = ui.nextHint, nil
  ui.focusMoved = false
  hitClips, scrolls = {}, {}
end

-- For tests: what was drawn last frame that can take the focus.
function ui.focusables()
  return previous
end

-- Drawing helpers ----------------------------------------------------------

-- The kerb stripe marks whatever is selected.
function ui.kerb(x, y, w, h, s)
  local band = 6 * s
  local columns = math.ceil(w / band)
  local before = ui.clip(x, y, w, h)
  for i = 0, columns do
    local c = i % 2 == 0 and colors.kerb or colors.paint
    love.graphics.setColor(c)
    local bx = x + i * band
    love.graphics.polygon("fill", bx, y + h, bx + band, y + h, bx + band + h * 0.5, y, bx + h * 0.5, y)
  end
  ui.unclip(before)
end

-- What a finger is holding down: lit until it lifts or slides off.
local function heldBar(x, y, w, h)
  love.graphics.setColor(colors.marshal)
  love.graphics.rectangle("fill", x, y, w, h)
end

-- A phone's < or > on a row with choices.
-- onBar: the row it's on is held, so it's drawn dark on the lit bar.
local function arrowBox(glyph, x, y, w, h, size, s, held, bright, onBar)
  local inset = 3 * s
  local bx, by, bw, bh = x + inset, y + inset, w - 2 * inset, h - 2 * inset
  local c = onBar and colors.asphaltDeep or (bright and colors.paint or colors.muted)
  if held then
    love.graphics.setColor(colors.marshal)
    love.graphics.rectangle("fill", bx, by, bw, bh)
    c = colors.asphaltDeep
  else
    love.graphics.setColor(c)
    love.graphics.setLineWidth(math.max(1, s))
    love.graphics.rectangle("line", bx, by, bw, bh)
  end
  ui.text(glyph, x, y + (h - size) / 2, size, c, "center", w)
end

-- A lone button, such as a phone's BACK in a screen's header. It fires as a row
-- does, on the lift, and returns true in that frame.
function ui.button(id, label, x, y, w, h, size, s)
  local held, fired = pressState(id, "button", "button", x, y, w, h)
  arrowBox(label, x, y, w, h, size, s, held, true)
  if fired then
    ui.clicked = false
    ui.played = "select"
  end
  return fired
end

function ui.panel(x, y, w, h, alpha)
  local c = colors.asphaltDeep
  love.graphics.setColor(c[1], c[2], c[3], alpha or 0.88)
  love.graphics.rectangle("fill", x, y, w, h)
end

-- List widget ---------------------------------------------------------------

-- On a phone, a row with choices has a < and a > to tap, each box wide. The <
-- stands in one column for the whole list, clear of the widest value, so it
-- doesn't jump about. Returns that column (nil without such rows) and each row's
-- value as shown.
function ui.arrowColumn(items, first, last, x, w, box, size, s)
  local values, leftX = {}, nil
  local font = ui.font(size)
  for i = first, last do
    local value = items[i].value
    if type(value) == "function" then value = value() end
    values[i] = value
    if ui.mobile and value and (items[i].left or items[i].right) then
      local at = x + w - 2 * box - font:getWidth(value) - 8 * s
      leftX = math.min(leftX or at, at)
    end
  end
  return leftX, values
end
-- items: { label =, value = string|nil, activate = fn, left = fn, right = fn,
--          disabled = bool, hint = string }
-- Returns the focused item so a screen can show context for it.
-- maxRows, if given, is as many rows as there's room for. A longer list scrolls:
-- with the focus, with the wheel, and with a MORE row at either end to tap.
ui.scroll = {}

-- The first and last items shown when the list starts at first, and whether a
-- MORE row stands above or below them.
local function window(first, count, slots)
  first = math.max(1, math.min(count, first))
  local above = first > 1
  local room = slots - (above and 1 or 0)
  local below = first + room - 1 < count
  if below then room = room - 1 end
  return first, math.min(count, first + room - 1), above, below, room
end

function ui.list(id, items, x, y, w, rowH, size, s, maxRows)
  local focus = ui.focus[id] or 1
  local count = #items
  focus = math.max(1, math.min(count, focus))

  local function step(direction)
    for _ = 1, count do
      focus = (focus - 1 + direction) % count + 1
      if not items[focus].disabled then break end
    end
  end
  local live = ui.blocked == 0
  if live and ui.nav.up then step(-1) ui.played = "click" end
  if live and ui.nav.down then step(1) ui.played = "click" end
  if items[focus].disabled then step(1) end

  -- Which rows show, and the MORE rows around them.
  local first, last, above, below, room = 1, count, false, false, count
  local scrolls = maxRows and maxRows >= 3 and count > maxRows
  -- items.pinLast keeps the last item in the bottom slot on every page, so a
  -- screen's main action is always in reach. The rest page above it.
  local pinned = scrolls and items.pinLast and maxRows >= 4
  local paged = pinned and count - 1 or count
  local slots = pinned and maxRows - 1 or maxRows
  if scrolls then
    first = ui.scroll[id] or 1
    if ui.wheel and ui.wheel ~= 0 then
      first = first - ui.wheel
      ui.wheel = 0
    end
    first, last, above, below, room = window(first, paged, slots)
    -- A tap on a MORE row turns a page.
    -- Only a MORE row that's there can take the press, or row 1 would lose it.
    local up = above and select(2, pressState(id, "more", "up", x, y, w, rowH))
    local down = below and select(2, pressState(id, "more", "down", x, y + (slots - 1) * rowH, w, rowH))
    if up then
      first, ui.clicked, ui.played = first - room, false, "click"
    elseif down then
      first, ui.clicked, ui.played = first + room, false, "click"
    end
    -- The furthest it goes still fills the window.
    first = math.min(first, paged - slots + 2)
    first, last, above, below, room = window(first, paged, slots)
    if not ui.usingMouse and focus <= paged then
      -- The keys and the pad move the focus, and the window follows it.
      if focus < first then first = focus end
      first, last, above, below, room = window(first, paged, slots)
      if focus > last then
        first, last, above, below, room = window(focus - room + 1, paged, slots)
        if focus > last then first, last, above, below, room = window(first + 1, paged, slots) end
      end
    end
    ui.scroll[id] = first
    for slot, more in pairs({ [0] = above, [slots - 1] = below }) do
      if more then
        local ry = y + slot * rowH
        local held = pressState(id, "more", slot == 0 and "up" or "down", x, ry, w, rowH)
        local hovered = ui.usingMouse and inside(x, ry, w, rowH)
        if held then heldBar(x, ry, w, rowH) end
        ui.text("- MORE -", x + 14 * s, ry + (rowH - size) / 2, size,
          held and colors.asphaltDeep or (hovered and colors.marshal or colors.muted))
      end
    end
  end
  local offset = above and 1 or 0

  local box = rowH
  local leftX, values = ui.arrowColumn(items, first, last, x, w, box, size, s)

  local shown = {}
  for i = first, last do shown[#shown + 1] = { i, y + (i - first + offset) * rowH } end
  if pinned then shown[#shown + 1] = { count, y + (maxRows - 1) * rowH } end

  for _, at in ipairs(shown) do
    local i, ry = at[1], at[2]
    local item = items[i]
    local hovered = live and ui.usingMouse and inside(x, ry, w, rowH) and not item.disabled
    if hovered then
      if focus ~= i then ui.played = "click" end
      focus = i
    end
    local selected = i == focus
    local boxes = ui.mobile and leftX and values[i] and (item.left or item.right)

    -- The arrows are claimed before the row they sit in.
    local heldLeft, fireLeft, heldRight, fireRight, held, fire = false, false, false, false, false, false
    if not item.disabled then
      if boxes then
        heldLeft, fireLeft = pressState(id, i, "left", leftX, ry, box, rowH)
        heldRight, fireRight = pressState(id, i, "right", x + w - box, ry, box, rowH)
      end
      held, fire = pressState(id, i, "row", x, ry, w, rowH)
    end

    if held then heldBar(x, ry, w, rowH) end
    local labelColor = item.disabled and colors.muted or (selected and colors.marshal or colors.paint)
    if held then labelColor = colors.asphaltDeep end

    if selected then
      ui.kerb(x, ry + rowH * 0.5 - 2.5 * s, 8 * s, 5 * s, s)
    end
    local textX = x + 14 * s
    local textY = ry + (rowH - size) / 2
    ui.text(item.label, textX, textY, size, labelColor)

    local value = values[i]
    if value then
      local valueColor = held and colors.asphaltDeep or (selected and colors.paint or colors.muted)
      if boxes then
        arrowBox("<", leftX, ry, box, rowH, size, s, heldLeft, selected, held)
        arrowBox(">", x + w - box, ry, box, rowH, size, s, heldRight, selected, held)
        ui.text(value, leftX + box, textY, size, valueColor, "center", x + w - leftX - 2 * box)
      else
        local arrows = (item.left or item.right) and selected
        local shown = arrows and ("< " .. value .. " >") or value
        ui.text(shown, x, textY, size, valueColor, "right", w)
      end
    end

    local run
    if fireLeft then
      run = item.left
    elseif fireRight then
      run = item.right
    elseif fire then
      if boxes then
        -- The rest of the row steps on, as > does.
        run = item.right or item.left
      elseif item.left and pointer() < x + w * 0.62 then
        run = item.left
      else
        run = item.right or item.activate
      end
    end
    if run then
      focus = i
      run()
      ui.played = "select"
      ui.clicked = false
    end
  end

  local current = items[focus]
  if live and not current.disabled then
    if ui.nav.left and current.left then current.left() ui.played = "click" end
    if ui.nav.right and current.right then current.right() ui.played = "click" end
    if ui.nav.ok and current.activate then
      ui.nav.ok = nil
      current.activate()
      ui.played = "select"
    end
  end
  ui.focus[id] = focus
  return current
end

return ui
