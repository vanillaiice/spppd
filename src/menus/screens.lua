-- The screens that are a list, and a panel beside it when there's something to
-- show: SETTINGS (in tabs), the key and pad screens, the button list, PROFILE,
-- TRACKS ONLINE, MY TRACKS, the lap board and RANKINGS. Then CHANGELOG and
-- CREDITS, which are text.
local ui = require("src.ui")
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local garage = require("src.entities.garage")
local hud = require("src.hud")
local online = require("src.tracks.online")
local changelog = require("src.changelog")

local M = {}

-- A message the menu says for a moment (menu.say), over the screen.
local function toast(menu, w, s)
  local text, color = menu.noteText()
  if text then kit.toast(text, w / 2, theme.headerH(s) + theme.gap("md", s), s, color or theme.color.danger) end
end

-- A list down the left and, if preview is given, a panel beside it showing the
-- focused row (preview(row, x, y, w, h)). status: a line over the list, as when
-- loading failed.
local function listScreen(menu, w, h, s, opts)
  local bx, by, bw, bh = common.frame(opts.id, w, h, s, { title = opts.title, titleColor = opts.titleColor,
    help = opts.help })
  if opts.status then
    local sh = kit.wrapHeight("caption", s, opts.status, bw)
    kit.text("caption", s, opts.status, bx, by, "danger", "left", bw)
    by, bh = by + sh + theme.gap("sm", s), bh - sh - theme.gap("sm", s)
  end
  local lx, lw, px, pw = bx, bw, nil, nil
  if opts.preview then lx, lw, px, pw = common.split(bx, bw, s, opts.share) end
  if not opts.preview then
    -- One column of rows reads best not too wide.
    lw = math.min(bw, 520 * s)
    lx = bx + (bw - lw) / 2
  end
  local row = common.rows(opts.id, opts.rows, lx, by, lw, bh, s)
  if opts.preview and px and row then opts.preview(row, px, by, pw, bh) end
  toast(menu, w, s)
  return row
end
M.listScreen = listScreen

-- SETTINGS --------------------------------------------------------------------------

function M.settings(menu, w, h, s)
  local tabs = menu.settingsTabs()
  local labels = {}
  for i, tab in ipairs(tabs) do labels[i] = tab.label end
  menu.settingsTab = math.max(1, math.min(#tabs, menu.settingsTab or 1))
  local bx, by, bw, bh, out = common.frame("settings", w, h, s, { title = "SETTINGS", tabs = labels,
    tab = menu.settingsTab, help = true })
  if out.tab then menu.settingsTab = out.tab end
  local tab = tabs[menu.settingsTab]
  local cw = math.min(bw, 560 * s)
  common.rows("settings/" .. tab.label, tab.rows, bx + (bw - cw) / 2, by, cw, bh, s)
  toast(menu, w, s)
end

function M.keys(menu, w, h, s)
  local title, color = menu.remapTitle("KEYBOARD")
  listScreen(menu, w, h, s, { id = "keys", title = title, titleColor = color, rows = menu.rows("keys"),
    help = "Pick an action, then press the key for it. What had that key gets this one's." })
end

function M.pad(menu, w, h, s)
  local title, color = menu.remapTitle("PAD")
  listScreen(menu, w, h, s, { id = "pad", title = title, titleColor = color, rows = menu.rows("pad"),
    help = "Pick an action, then press the button for it." })
end

function M.wheel(menu, w, h, s)
  local title, color = menu.remapTitle("WHEEL")
  listScreen(menu, w, h, s, { id = "wheel", title = title, titleColor = color, rows = menu.rows("wheel"),
    help = "Pick a row, then turn the wheel, press the pedal or press the button for it." })
end

function M.buttons(menu, w, h, s)
  local rows = {}
  for _, r in ipairs(menu.buttonRows()) do rows[#rows + 1] = { label = r[1], value = r[2], disabled = true } end
  listScreen(menu, w, h, s, { id = "buttons", title = "BUTTON LIST", rows = rows })
end

-- PROFILE: its rows, and what the server said or a driver is for beside them.
function M.profile(menu, w, h, s)
  listScreen(menu, w, h, s, { id = "profile", title = "PROFILE", rows = menu.rows("profile"), share = 0.5,
    preview = function(_, x, y, pw, ph)
      local ix, iy, iw = kit.card(x, y, pw, ph, s, "DRIVER")
      kit.text("body", s, menu.profileText(), ix, iy, "text", "left", iw)
    end })
end

-- TRACKS ONLINE and MY TRACKS -------------------------------------------------------

local THEME_NAMES = { meadow = "MEADOW", desert = "DESERT", marina = "MARINA", riviera = "RIVIERA", moor = "MOOR", forest = "FOREST", woods = "WOODS", lake = "LAKE", quay = "QUAY", coast = "COAST" }

local function trackPreview(row, x, y, w, h, s)
  local track = row.track
  if not track then return end
  kit.panel(x, y, w, h, s)
  local detail = THEME_NAMES[track.theme] or ""
  if track.added then detail = detail .. "  " .. track.added end
  common.trackCard(x, y, w, h, s, track.title, function(cx, cy, size)
    common.outlinePoints(track.outline or {}, cx, cy, size, s)
  end, {
    { "BY " .. (track.author or "?"), track.metres and string.format("%.2f KM", track.metres / 1000) or nil },
    { detail ~= "" and detail or nil, nil },
    { track.hint or "GET SAVES IT TO YOUR TRACKS", nil },
  })
end

function M.tracks(menu, w, h, s)
  listScreen(menu, w, h, s, { id = "tracks", title = "TRACKS ONLINE", rows = menu.rows("tracks"),
    status = online.status == "error" and online.message or nil,
    preview = function(row, x, y, pw, ph) trackPreview(row, x, y, pw, ph, s) end })
end

function M.mytracks(menu, w, h, s)
  listScreen(menu, w, h, s, { id = "mytracks", title = "MY TRACKS", rows = menu.rows("mytracks"),
    preview = function(row, x, y, pw, ph) trackPreview(row, x, y, pw, ph, s) end })
end

-- LAP BOARD and RANKINGS -------------------------------------------------------------

local SETUP_NAMES = { arcade = "ARCADE", sport = "SPORT", sim = "SIM", auto = "AUTO", manual = "MANUAL" }

local function lapPreview(row, x, y, w, h, s)
  local lap = row.lap
  if not lap then return end
  local spec = garage.byId(lap.car)
  local ch = math.min(h, 120 * s + theme.textSize("caption", s) * 3)
  local ix, iy, iw = kit.card(x, y, w, ch, s, lap.name)
  kit.text("number", s, hud.formatTime(lap.time), x, y + theme.gap("md", s), "record", "right", w - theme.gap("md", s))
  if spec then common.car(spec, spec.color, ix + 30 * s, iy + 22 * s, 56 * s, 0) end
  local tx = ix + 66 * s
  kit.text("label", s, spec and spec.name or string.upper(lap.car), tx, iy, "text")
  local ly = iy + theme.textSize("label", s) + 4 * s
  kit.text("caption", s, (SETUP_NAMES[lap.handling] or "") .. "  " .. (SETUP_NAMES[lap.gearbox] or ""), tx, ly, "dim")
  if lap.date then kit.text("caption", s, lap.date, tx, ly + theme.textSize("caption", s) + 3 * s, "dim") end
  kit.text("caption", s, ui.mobile and "TAP TO RACE THIS GHOST" or "PRESS TO RACE THIS GHOST", ix,
    y + ch - theme.gap("md", s) - theme.textSize("caption", s), "dim", "left", iw)
end

function M.board(menu, w, h, s)
  local board = menu.boardState()
  listScreen(menu, w, h, s, { id = "board", title = "LAP BOARD  " .. (board.title or ""), rows = menu.rows("board"),
    status = board.status == "error" and board.message or nil,
    preview = function(row, x, y, pw, ph) lapPreview(row, x, y, pw, ph, s) end })
end

function M.rankings(menu, w, h, s)
  local ranks = menu.ranksState()
  listScreen(menu, w, h, s, { id = "rankings", title = "RANKINGS", rows = menu.rows("rankings"),
    status = ranks.status == "error" and ranks.message or nil })
end

-- CHANGELOG ----------------------------------------------------------------------------
-- The file wrapped to the screen, dragged with a finger or the mouse, or moved by
-- the wheel and up and down. menu.changelogScroll is how far down it is.

local ROLES = { version = "heading", section = "label", bullet = "body", text = "body" }
local COLORS = { version = "accent", section = "danger", bullet = "text", text = "dim" }
local wrapped

local function wrap(width, s)
  local key = width .. ":" .. s
  if wrapped and wrapped.key == key then return wrapped end
  local lines, y = {}, 0
  for _, block in ipairs(changelog.blocks()) do
    local role = ROLES[block.kind] or "body"
    local font = kit.font(role, s)
    local lineH = math.floor(font:getHeight() * 1.25 + 0.5)
    if block.kind == "version" and #lines > 0 then y = y + lineH end
    local indent = block.kind == "bullet" and font:getWidth("-  ") or 0
    local _, parts = font:getWrap(block.text, width - indent)
    for i, part in ipairs(parts) do
      local first = i == 1 and block.kind == "bullet"
      lines[#lines + 1] = { text = first and "-  " .. part or part, x = first and 0 or indent, y = y, role = role,
        color = COLORS[block.kind] or "dim" }
      y = y + lineH
    end
  end
  wrapped = { key = key, lines = lines, height = y }
  return wrapped
end

function M.changelog(menu, w, h, s)
  local bx, by, bw, bh = common.frame("changelog", w, h, s, { title = "CHANGELOG" })
  local cw = math.min(bw - 2 * theme.gap("md", s), 640 * s)
  local cx = bx + (bw - cw) / 2
  local text = wrap(cw - 8 * s, s)
  local step = theme.rowH(s) * 2
  if ui.blocked == 0 then
    if ui.nav.down then menu.changelogScroll = menu.changelogScroll + step ui.nav.down = nil end
    if ui.nav.up then menu.changelogScroll = menu.changelogScroll - step ui.nav.up = nil end
  end
  kit.scrollTo("changelog", menu.changelogScroll)
  local inset = theme.gap("md", s)
  kit.panel(cx - inset, by, cw + 2 * inset, bh, s)
  menu.changelogScroll = kit.scroll("changelog", cx, by + inset, cw, bh - 2 * inset, s, function(x, y)
    local _, bottom = love.graphics.inverseTransformPoint(0, 0)
    local _, foot = love.graphics.inverseTransformPoint(0, love.graphics.getHeight())
    for _, line in ipairs(text.lines) do
      local ly = y + line.y
      if ly + 40 * s >= bottom and ly <= foot then kit.text(line.role, s, line.text, x + line.x, ly, line.color) end
    end
    return text.height
  end)
end

function M.credits(_, w, h, s)
  local bx, by, bw, bh = common.frame("credits", w, h, s, { title = "CREDITS" })
  local cw = math.min(bw, 420 * s)
  local ch = math.min(bh, 150 * s)
  local ix, iy, iw = kit.card(bx + (bw - cw) / 2, by, cw, ch, s, "SPPPD")
  local lines = {
    { "label", "Created by VANILLAIICE", "text" },
    { "body", "Fonts: Press Start 2P by CodeMan38, Barlow by Jeremy Tribby", "dim" },
    { "body", "Built with LOVE", "dim" },
  }
  for _, l in ipairs(lines) do
    kit.text(l[1], s, l[2], ix, iy, l[3], "left", iw)
    iy = iy + kit.wrapHeight(l[1], s, l[2], iw) + theme.gap("md", s)
  end
end

return M
