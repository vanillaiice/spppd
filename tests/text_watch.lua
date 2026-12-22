-- Watches what the game writes on the screen and finds what doesn't fit: for
-- `make text-check` (tests/text_check.lua) and `make text` (tests/text_bench.lua).
-- It wraps the functions all text is drawn through, so the game itself has no
-- hooks for it.
--
-- Each frame, between watch.begin() and watch.finish(), it finds:
--   wraps      a line meant to stay on one, in a box too narrow for it
--   word       a word wider than the paragraph it's in
--   off        text past the screen's edge, or cut off by a clip at the side
--   over       two texts on top of each other
local ui = require("src.ui")
local kit = require("src.ui.kit")
local text = require("src.text")

local watch = { texts = {} }

local FULL, SEE_THROUGH = 0.3, 0.7

-- What the game asked for lately, by how it reads: "HOST A ROOM" is row.hostARoom.
local keyOf = {}
local seenKeys = {}
watch.seenKeys = seenKeys

local lineOnly = false

local function note(str, font, x, y, align, w)
  local alpha = select(4, love.graphics.getColor())
  str = tostring(str)
  if not str:find("%S") or alpha < 0.1 then return end
  local single = lineOnly or not align
  local width = font:getWidth(str)
  local lines = 1
  local item = { str = str, font = font }
  if align then
    local widest, parts = font:getWrap(str, w)
    lines = #parts
    if single and width > w + 1 and not str:find("\n") then
      item.problem, item.size, item.room = "wraps", width, w
    end
    if not single then
      for word in str:gmatch("%S+") do
        if font:getWidth(word) > w + 1 then item.problem, item.size, item.room = "word", font:getWidth(word), w end
      end
    end
    width = math.min(width, math.max(widest, 1))
  end
  local left = x
  if align == "center" then left = x + (w - width) / 2 elseif align == "right" then left = x + w - width end
  local h = font:getHeight()
  local x1, y1 = love.graphics.transformPoint(left, y)
  local x2, y2 = love.graphics.transformPoint(left + width, y + h * font:getLineHeight() * (lines - 1) + h)
  if x2 < x1 then x1, x2 = x2, x1 end
  if y2 < y1 then y1, y2 = y2, y1 end
  local sw, sh = love.graphics.getDimensions()
  local cx, cy, cw, ch = love.graphics.getScissor()
  if cx then
    -- Scrolled out of its window: nobody sees it.
    if y2 <= cy + 2 or y1 >= cy + ch - 2 or x1 >= cx + cw or x2 <= cx then return end
  end
  local edgeL, edgeR = cx or 0, cx and cx + cw or sw
  if not item.problem and (x1 < edgeL - 1 or x2 > edgeR + 1 or (not cx and (y1 < -h * 0.3 or y2 > sh + h * 0.3))) then
    item.problem = "off"
    item.past = math.ceil(math.max(edgeL - x1, x2 - edgeR, cx and 0 or -y1, cx and 0 or y2 - sh))
  end
  if cx then y1, y2 = math.max(y1, cy), math.min(y2, cy + ch) end
  item.x1, item.y1, item.x2, item.y2 = x1, y1, x2, y2
  watch.texts[#watch.texts + 1] = item
end

-- A panel drawn over text hides it: the menu under a dialog is no clash.
local function cover(x, y, w, h)
  local alpha = select(4, love.graphics.getColor())
  if alpha < FULL then return end
  local x1, y1 = love.graphics.transformPoint(x, y)
  local x2, y2 = love.graphics.transformPoint(x + w, y + h)
  local sw, sh = love.graphics.getDimensions()
  local whole = x1 <= 1 and y1 <= 1 and x2 >= sw - 1 and y2 >= sh - 1
  if not whole and alpha < SEE_THROUGH then return end
  for _, item in ipairs(watch.texts) do
    local mx, my = (item.x1 + item.x2) / 2, (item.y1 + item.y2) / 2
    if mx > x1 and mx < x2 and my > y1 and my < y2 then item.hidden = true end
  end
end

local installed = false
function watch.install()
  if installed then return end
  installed = true
  local uiText, kitText, kitLabel, kitShape, rectangle, get = ui.text, kit.text, kit.label, kit.shape,
    love.graphics.rectangle, text.get
  function ui.text(str, x, y, size, color, align, width)
    uiText(str, x, y, size, color, align, width)
    if not watch.on then return end
    -- The HUD's and the editor's lines are all single ones.
    lineOnly = true
    note(str, ui.font(size), x, y, align, width)
    lineOnly = false
  end
  function kit.text(role, s, str, x, y, color, align, w)
    kitText(role, s, str, x, y, color, align, w)
    if watch.on then note(str, kit.font(role, s), x, y, align, w) end
  end
  function kit.label(...)
    lineOnly = true
    kitLabel(...)
    lineOnly = false
  end
  function kit.shape(mode, x, y, w, h, cut)
    kitShape(mode, x, y, w, h, cut)
    if watch.on and mode == "fill" then cover(x, y, w, h) end
  end
  function love.graphics.rectangle(mode, x, y, w, h, ...)
    rectangle(mode, x, y, w, h, ...)
    if watch.on and mode == "fill" then cover(x, y, w, h) end
  end
  function text.get(key, blanks)
    local str = get(key, blanks)
    keyOf[str], keyOf[text.upper(str)] = key, key
    seenKeys[key] = true
    return str
  end
end

function watch.begin()
  watch.texts, watch.on = {}, true
end

-- Whether str is, as it stands, a line in the language the game is in.
local spoken = {}
function watch.isLine(str)
  local language = text.language
  if not spoken[language] then
    spoken[language] = {}
    for _, line in pairs(text.lines(language)) do
      if type(line) == "string" then spoken[language][line] = true end
    end
  end
  return spoken[language][str] or false
end

-- The key a drawn text came from, or of the longest line in it; nil for a name.
function watch.key(str)
  if keyOf[str] then return keyOf[str] end
  local best, length = nil, 2
  for line, key in pairs(keyOf) do
    if #line > length and str:find(line, 1, true) then best, length = key, #line end
  end
  return best
end

-- Ends the frame and returns what didn't fit: { problem, str, x1, y1, x2, y2,
-- size, room, other }.
function watch.finish()
  watch.on = false
  local found, seen = {}, {}
  for _, item in ipairs(watch.texts) do
    if not item.hidden then
      seen[#seen + 1] = item
      if item.problem then found[#found + 1] = item end
    end
  end
  for i, a in ipairs(seen) do
    for j = i + 1, #seen do
      local b = seen[j]
      -- The same words twice are a text and its shadow.
      if a.str ~= b.str then
        local ox = math.min(a.x2, b.x2) - math.max(a.x1, b.x1)
        local oy = math.min(a.y2, b.y2) - math.max(a.y1, b.y1)
        if ox > 3 and oy > 0.35 * math.min(a.y2 - a.y1, b.y2 - b.y1) then
          found[#found + 1] = { problem = "over", str = a.str, other = b.str, x1 = math.min(a.x1, b.x1),
            y1 = math.min(a.y1, b.y1), x2 = math.max(a.x2, b.x2), y2 = math.max(a.y2, b.y2) }
        end
      end
    end
  end
  return found, seen
end

-- How a problem reads in a report.
local function quoted(str)
  local key = watch.key(str)
  -- A running clock would read as another problem every frame.
  str = str:gsub("\n", " / "):gsub("%d+:%d%d%.%d+", "0:00.00")
  return '"' .. str .. '"' .. (key and (" (" .. key .. ")") or "")
end

function watch.describe(item)
  if item.problem == "english" then return 'in English  "' .. item.str .. '" (' .. item.key .. ")" end
  local str = quoted(item.str)
  if item.problem == "over" then return "overlaps    " .. str .. " and " .. quoted(item.other) end
  if item.problem == "off" then return "cut off     " .. str .. string.format(": %d past the edge", item.past) end
  local room = string.format(": %d wide, room for %d", item.size, item.room)
  if item.problem == "wraps" then return "too wide    " .. str .. room end
  return "long word   " .. str .. room
end

-- Every line longer, as another language's might be: short ones by 40%, the rest
-- by 25%. In letters nothing else uses, so they show.
local FILLER, CAPITALS = { "é", "à", "ù", "ê", "ô", "î" }, { "É", "À", "Ù", "Ê", "Ô", "Î" }
function watch.stretch(line)
  local plain = line:gsub("{%w+}", "")
  local n = #plain
  if n < 3 or not plain:find("%a%a") then return line end
  local filler = plain:find("%l") and FILLER or CAPITALS
  local out = { line }
  if n > 12 then out[2] = " " end
  for i = 1, math.ceil(n * (n <= 12 and 0.4 or 0.25)) do
    out[#out + 1] = (n > 12 and i % 8 == 0) and " " or filler[(i - 1) % #filler + 1]
  end
  return table.concat(out)
end

return watch
