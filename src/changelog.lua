-- CHANGELOG.md, read for the menu's CHANGELOG screen (after the xoroz fork): its
-- Markdown turned into blocks of plain text, each a heading, a bullet or a
-- paragraph, with the lines Markdown wraps joined up again so the screen can wrap
-- them to its own width. The font only has ASCII, so the few other characters the
-- file uses are spelled in ASCII.
local t = require("src.text")

local changelog = {}

local ASCII = {
  ["Ö"] = "O", ["ö"] = "o", ["Ü"] = "U", ["ü"] = "u", ["Ä"] = "A", ["ä"] = "a", ["é"] = "e", ["è"] = "e",
  ["°"] = " deg", ["—"] = " - ", ["–"] = "-", ["’"] = "'", ["‘"] = "'", ["“"] = '"', ["”"] = '"',
  ["→"] = "->", ["←"] = "<-", ["×"] = "x", ["…"] = "...", ["·"] = "-", ["²"] = "2", ["³"] = "3",
}

-- Inline Markdown, and anything the font can't draw.
function changelog.plain(text)
  text = text:gsub("%[([^%]]*)%]%([^%)]*%)", "%1")  -- [text](link)
  text = text:gsub("%*%*(.-)%*%*", "%1"):gsub("`([^`]*)`", "%1")
  text = text:gsub("[\194-\244][\128-\191]*", function(c) return ASCII[c] or "" end)
  return text
end

-- Blocks in file order: { kind = "version" | "section" | "bullet" | "text", text }.
function changelog.parse(raw)
  local blocks = {}
  local open  -- the block a wrapped line continues
  for line in (raw .. "\n"):gmatch("(.-)\r?\n") do
    local h, title = line:match("^(#+)%s+(.*)$")
    if h then
      -- The file's own "# Changelog" is the screen's title already.
      if #h >= 2 then blocks[#blocks + 1] = { kind = #h == 2 and "version" or "section", text = changelog.plain(title) } end
      open = nil
    elseif line:match("^%s*$") then
      open = nil
    elseif line:match("^%s*[-*]%s") then
      open = { kind = "bullet", text = changelog.plain(line:gsub("^%s*[-*]%s+", "")) }
      blocks[#blocks + 1] = open
    elseif open then
      open.text = open.text .. " " .. changelog.plain(line:gsub("^%s+", ""))
    else
      open = { kind = "text", text = changelog.plain(line) }
      blocks[#blocks + 1] = open
    end
  end
  return blocks
end

local cached
function changelog.blocks()
  if not cached then
    local raw = love.filesystem.read("CHANGELOG.md")
    cached = raw and changelog.parse(raw) or { { kind = "text", text = t("changelog.missing") } }
  end
  return cached
end

return changelog
