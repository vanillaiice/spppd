-- The main menu: one wide tile that starts a race straight away, the ways to
-- play beside it, and what's seldom needed (settings, news, credits) as icons
-- in the header. Back asks before quitting.
local ui = require("src.ui")
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local art = require("src.menus.art")
local settings = require("src.settings")
local web = require("src.web")
local live = require("src.live")
local config = require("src.config")
local setup = require("src.menus.setup")

local M = { quitting = false }

-- What a tile says under its name.
local SUBS = {
  ["ONLINE"] = "RACE PEOPLE",
  ["TRACKS ONLINE"] = "TRACKS PLAYERS MADE",
  ["TRACK EDITOR"] = "DRAW YOUR OWN",
}

-- PLAY's: every mode there is, by name.
do
  local names = {}
  for i, mode in ipairs(require("src.modes").all()) do names[i] = mode.name end
  SUBS["PLAY"] = table.concat(names, ", ")
end

-- The header's icons, by the main menu's row each one stands for.
local ICONS = { CHANGELOG = "news", CREDITS = "info", SETTINGS = "gear" }

-- Quitting: not in a browser, where it would leave a frozen page, and not on an
-- iPhone, where apps never close themselves.
function M.canQuit()
  return not web.on and love.system.getOS() ~= "iOS"
end

local function find(rows, label)
  for _, row in ipairs(rows) do
    if row.label == label then return row end
  end
end

-- Each tile's picture (src/menus/art.lua).
local ART = {
  ["PLAY"] = function(_, x, y, w, h, s) art.race(x, y, w, h, s) end,
  ["ONLINE"] = function(_, x, y, w, h, s) art.online(x, y, w, h, s) end,
  ["TRACKS ONLINE"] = function(menu, x, y, w, h, s) art.tracks(menu, x, y, w, h, s) end,
  ["TRACK EDITOR"] = function(menu, x, y, w, h, s) art.editor(menu, x, y, w, h, s) end,
}

local function tileArt(menu, label, s)
  local draw = ART[label]
  return draw and function(x, y, w, h) draw(menu, x, y, w, h, s) end
end

-- The quick race's track, as big as the tile allows, with its car lapping it.
local function quickArt(menu, s)
  return function(x, y, w, h)
    local entry, spec = menu.quickPick()
    local ok, data = pcall(menu.cachedTrack, entry)
    if ok then
      art.lap(data, spec, spec.color, x, y, w, h, s)
    else
      common.car(spec, spec.color, x + w / 2, y + h / 2, math.min(w, h) * 0.5, 0)
    end
  end
end

function M.draw(menu, w, h, s)
  local rows = menu.rows("main")
  local actions = {}
  for _, label in ipairs({ "CHANGELOG", "CREDITS", "SETTINGS" }) do
    if find(rows, label) then actions[#actions + 1] = { id = label, icon = ICONS[label] } end
  end
  if M.canQuit() and not ui.mobile then actions[#actions + 1] = { id = "QUIT", icon = "power" } end
  if M.quitting then ui.block() end

  -- A newer version is out (src/live.lua): its download page.
  local notice = live.newer and live.newer .. " IS OUT" or nil
  local bx, by, bw, bh, out = common.frame("main", w, h, s, { title = "SPPPD", titleRole = "display", back = false,
    actions = actions, dim = 0.35, notice = notice })
  if out.notice then
    love.system.openURL(config.DOWNLOAD_URL)
  elseif out.action == "QUIT" then
    M.quitting = true
  elseif out.action then
    find(rows, out.action).activate()
    return
  end

  -- The tiles: QUICK RACE down the left; PLAY (every mode) and ONLINE beside it;
  -- the tracks along the foot.
  local gap = theme.gap("md", s)
  local heroW = math.floor(bw * 0.4)
  local restX, restW = bx + heroW + gap, bw - heroW - gap
  local footH = math.max(theme.target(s, 34), bh * 0.24)
  local rowH = (bh - footH - 2 * gap) / 2

  local quick = find(rows, "QUICK RACE")
  local entry, spec = menu.quickPick()
  local lapsText = settings.laps == 1 and "1 LAP" or settings.laps .. " LAPS"
  if kit.tile("main/QUICK RACE", "QUICK RACE", bx, by, heroW, bh, s, { hero = true, default = true,
    sub = (entry and entry.title or "") .. "  .  " .. spec.name .. "  .  " .. lapsText,
    footer = ui.mobile and "TAP TO RACE" or "RACE NOW", art = quickArt(menu, s) }) then
    quick.activate()
    return
  end

  local present = {}
  for _, label in ipairs({ "PLAY", "ONLINE" }) do
    if find(rows, label) then present[#present + 1] = label end
  end
  local xs, cw = kit.columns(restX, restW, #present, gap)
  for i, label in ipairs(present) do
    if kit.tile("main/" .. label, label, xs[i], by, cw, 2 * rowH + gap, s,
      { sub = SUBS[label], art = tileArt(menu, label, s) }) then
      find(rows, label).activate()
      return
    end
  end
  local foot = {}
  for _, label in ipairs({ "TRACKS ONLINE", "TRACK EDITOR" }) do
    if find(rows, label) then foot[#foot + 1] = label end
  end
  local fx, fw = kit.columns(restX, restW, #foot, gap)
  for i, label in ipairs(foot) do
    if kit.tile("main/" .. label, label, fx[i], by + 2 * (rowH + gap), fw, footH, s,
      { sub = SUBS[label], art = tileArt(menu, label, s) }) then
      find(rows, label).activate()
      return
    end
  end
  -- Q and E (L1 and R1) step through the tiles in reading order, as the other
  -- screens' panels.
  if not M.quitting then
    local tiles = { "main/QUICK RACE" }
    for _, label in ipairs(present) do tiles[#tiles + 1] = "main/" .. label end
    for _, label in ipairs(foot) do tiles[#tiles + 1] = "main/" .. label end
    setup.jumpIslands("main", tiles)
  end
  common.version(w - kit.width("caption", s, "v" .. config.versionName()) - theme.gap("lg", s),
    h - theme.textSize("caption", s) - 2 * s, s)

  if M.quitting then
    ui.unblock()
    M.drawQuit(w, h, s)
  end
end

function M.drawQuit(w, h, s)
  local sw, sh = math.min(w - 32 * s, 260 * s), theme.buttonH(s) + 70 * s
  sh = math.max(sh, theme.buttonH(s) + theme.textSize("title", s) + theme.textSize("body", s) + 48 * s)
  local x, y = (w - sw) / 2, (h - sh) / 2
  local ix, iy, iw, ih = kit.sheet(x, y, sw, sh, s, "QUIT SPPPD?")
  kit.text("body", s, "Your settings and best laps are saved.", ix, iy, "dim", "center", iw)
  local bh = theme.buttonH(s)
  local xs, bw = kit.columns(ix, iw, 2, theme.gap("md", s))
  if kit.button("quit/stay", "STAY", xs[1], iy + ih - bh, bw, bh, s, { default = true }) then M.quitting = false end
  if kit.button("quit/yes", "QUIT", xs[2], iy + ih - bh, bw, bh, s, { style = "danger" }) then love.event.quit() end
end

-- Back on the main menu: asks to quit, or stops asking.
function M.back()
  if M.quitting then
    M.quitting = false
  elseif M.canQuit() then
    M.quitting = true
    ui.newScreen("quit/stay")
  end
  return true
end

return M
