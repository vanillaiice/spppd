-- For changing what the game says: `make text`, or `love . --visual text`. It's the
-- game, with every text that doesn't fit boxed in red, and src/text/*.lua read
-- again whenever one is saved, so an edit shows at once.
--
--   F2   the next language, then English made longer, as a translation might be
--   F3   the next size: desktop, a small window, a phone
--   F4   this bar, and the boxes
--
-- The bar says which line the mouse is over, by its key in src/text/en.lua.
-- SPPPD_SCENE=pause opens a scene from tests/visual.lua instead of the menu.
local ui = require("src.ui")
local text = require("src.text")
local settings = require("src.settings")
local watch = require("tests.text_watch")

local bench = {}

local SIZES = { { 1280, 720, "desktop" }, { 640, 480, "small window" }, { 800, 360, "phone", phone = true } }
local BAR = 40

local words, wordsIndex, sizeIndex = {}, 1, 1
local shown, saved, checked, mistake = true, {}, 0, nil
local found, texts, font = {}, {}, nil

local function useWords(i)
  wordsIndex = (i - 1) % #words + 1
  text.use(words[wordsIndex].language)
  text.alter = words[wordsIndex].alter
end

-- Reads a language's file again if it was saved since. A mistake in it leaves the
-- words as they were and says where it is.
local function reload()
  for _, language in ipairs(text.LANGUAGES) do
    local path = "src/text/" .. language .. ".lua"
    local info = love.filesystem.getInfo(path)
    local at = info and info.modtime
    if at and saved[language] and at ~= saved[language] then
      -- LÖVE 12 throws on a file that doesn't parse, and 11 returns why.
      local ok, tree = pcall(function() return assert(love.filesystem.load(path))() end)
      if ok and type(tree) == "table" then
        text.set(language, tree)
        mistake = nil
      else
        mistake = ok and path .. " doesn't return a table" or tostring(tree):gsub("^.-Syntax error: ", "")
      end
    end
    saved[language] = at or saved[language]
  end
end

local function setSize(i)
  sizeIndex = (i - 1) % #SIZES + 1
  local size = SIZES[sizeIndex]
  love.window.setMode(size[1], size[2], { resizable = not size.phone })
  ui.mobile = size.phone or false
  settings.touch = size.phone and "on" or "auto"
  require("src.touch").active = size.phone or false
end

local function drawBar(sw, sh)
  local g = love.graphics
  font = font or g.newFont(13)
  g.push("all")
  g.origin()
  g.setScissor()
  g.setFont(font)
  g.setLineWidth(2)
  g.setColor(1, 0.15, 0.15)
  for _, item in ipairs(found) do
    g.rectangle("line", item.x1 - 2, item.y1 - 2, item.x2 - item.x1 + 4, item.y2 - item.y1 + 4)
  end
  local mx, my = love.mouse.getPosition()
  local over
  for _, item in ipairs(texts) do
    if mx >= item.x1 and mx <= item.x2 and my >= item.y1 and my <= item.y2 then over = item end
  end
  if over then
    g.setColor(1, 0.8, 0.2)
    g.setLineWidth(1)
    g.rectangle("line", over.x1 - 1, over.y1 - 1, over.x2 - over.x1 + 2, over.y2 - over.y1 + 2)
  end
  g.setColor(0, 0, 0, 0.85)
  g.rectangle("fill", 0, sh - BAR, sw, BAR)
  g.setColor(1, 1, 1)
  g.print(string.format("F2 %s   F3 %s   F4 hide   %s", words[wordsIndex].words, SIZES[sizeIndex][3],
    #found == 0 and "all of it fits" or #found .. " don't fit"), 8, sh - BAR + 3)
  local line = "Point at a text to see its key"
  if mistake then
    g.setColor(1, 0.4, 0.4)
    line = mistake
  elseif over then
    g.setColor(1, 0.8, 0.2)
    local key = watch.key(over.str)
    line = key and key .. "   in src/text/" .. text.language .. ".lua" or "Not in src/text: a name, a number or the changelog"
  end
  g.print(line, 8, sh - BAR + 20)
  g.pop()
end

function bench.start()
  watch.install()
  for _, language in ipairs(text.LANGUAGES) do words[#words + 1] = { words = language, language = language } end
  words[#words + 1] = { words = "longer", language = "en", alter = watch.stretch }
  useWords(1)
  reload()
  local scene = os.getenv("SPPPD_SCENE")
  if scene == "" then scene = nil end
  if scene then
    local visual = require("tests.visual")
    visual.done = function() end
    visual.start({ "--visual", scene, "", "20" })
  else
    require("src.menu").enter()
  end

  local update, draw, keypressed = love.update, love.draw, love.keypressed
  love.update = function(dt)
    checked = checked + dt
    if checked > 0.3 then
      checked = 0
      reload()
    end
    update(dt)
  end
  love.draw = function()
    watch.begin()
    draw()
    found, texts = watch.finish()
    if shown then drawBar(love.graphics.getDimensions()) end
  end
  love.keypressed = function(key, ...)
    if key == "f2" then useWords(wordsIndex + 1)
    elseif key == "f3" then setSize(sizeIndex + 1)
    elseif key == "f4" then shown = not shown
    else keypressed(key, ...) end
  end
end

return bench
