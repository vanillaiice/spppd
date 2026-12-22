-- PLAY: every way to race alone, as tiles (src/modes). Picking one opens its setup.
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local art = require("src.menus.art")
local modes = require("src.modes")

local t = require("src.text")

local M = {}

-- Each mode's picture, by its id; one without draws RACE's.
local ART = {
  race = art.race,
  trial = art.trial,
  freestyle = art.freestyle,
  elimination = art.elimination,
  drift = art.drift,
}

-- Three to a row on anything wide, two on something narrow.
function M.draw(menu, w, h, s)
  local bx, by, bw, bh = common.frame("play", w, h, s, { title = t("row.play"), help = true })
  local rows = menu.rows("play")
  local perRow = bw / s < 420 and 2 or 3
  local lines = math.ceil(#rows / perRow)
  local gap = theme.gap("md", s)
  local tileH = (bh - (lines - 1) * gap) / lines
  for line = 1, lines do
    local first = (line - 1) * perRow + 1
    local count = math.min(perRow, #rows - first + 1)
    local xs, cw = kit.columns(bx, bw, count, gap)
    for i = 1, count do
      local row = rows[first + i - 1]
      local draw = ART[row.mode] or art.race
      if kit.tile("play/" .. row.id, row.label, xs[i], by + (line - 1) * (tileH + gap), cw, tileH, s,
        { sub = row.sub, default = first + i - 1 == 1,
          art = draw and function(x, y, tw, th) draw(x, y, tw, th, s) end }) then
        row.activate()
        return
      end
    end
  end
end

-- The rows behind the tiles, one a mode, for menu.rows("play").
function M.rows(pick)
  local rows = {}
  for _, mode in ipairs(modes.all()) do
    rows[#rows + 1] = { id = mode.id, label = mode.name, sub = mode.sub, mode = mode.id, activate = function() pick(mode) end }
  end
  return rows
end

return M
