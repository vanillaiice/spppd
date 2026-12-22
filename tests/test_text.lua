-- src/text: every line the code asks for is there, none is left over, and each
-- language says all of it, with the same blanks, in letters the fonts have.
local h = require("tests.harness")
local text = require("src.text")

local function files(dir, out)
  for _, name in ipairs(love.filesystem.getDirectoryItems(dir)) do
    local path = dir .. "/" .. name
    if love.filesystem.getInfo(path, "directory") then
      if path ~= "src/lib" and path ~= "src/text" then files(path, out) end
    elseif name:match("%.lua$") and name ~= "manifest.lua" then
      out[path] = love.filesystem.read(path)
    end
  end
  return out
end
local source = files("src", {})

local function forms(line)
  return type(line) == "table" and { line.one, line.many } or { line }
end

local function blanksOf(line)
  local names = {}
  for name in line:gmatch("{(%w+)}") do names[name] = true end
  local list = {}
  for name in pairs(names) do list[#list + 1] = name end
  table.sort(list)
  return table.concat(list, " ")
end

h.describe("text", function()
  h.it("has every line the code asks for by name", function()
    local missing = {}
    for path, code in pairs(source) do
      for key, more in code:gmatch('%f[%w_.]t%("([%w.]+)"%s*(%.?)') do
        if more ~= "." and not text.has(key) then missing[#missing + 1] = path .. ": " .. key end
      end
    end
    h.assertEq(table.concat(missing, ", "), "")
  end)

  h.it("has nothing the code doesn't use", function()
    local all = {}
    for _, code in pairs(source) do all[#all + 1] = code end
    all = table.concat(all, "\n")
    -- Names put together from two parts: t("bind.axis" .. side).
    local prefixes, unused = {}, {}
    for prefix in all:gmatch('%f[%w_.]t%("([%w.]+)" %.%.') do prefixes[#prefixes + 1] = prefix end
    for key in pairs(text.lines("en")) do
      -- By its whole key, or by its group and its last name, as rows and choices are.
      local group, last = key:match("^(.*)%.([^.]+)$")
      local used = all:find('"' .. key .. '"', 1, true)
      if not used and group then
        used = all:find('"' .. group .. '"', 1, true) or all:find('"' .. group .. '.', 1, true)
        used = used and (tonumber(last) or all:find("%f[%w_]" .. last:gsub("Again$", ""):gsub("Sub$", "") .. "%f[^%w_]"))
      end
      for _, prefix in ipairs(prefixes) do used = used or key:sub(1, #prefix) == prefix end
      -- By a mode's id, and by LÖVE's names for keys.
      if key:match("^mode%.") or key:match("^key%.") then used = true end
      if not used then unused[#unused + 1] = key end
    end
    table.sort(unused)
    h.assertEq(table.concat(unused, ", "), "")
  end)

  h.it("names every row the menus and the editor make", function()
    local missing = {}
    for path, code in pairs(source) do
      if path == "src/menu.lua" or path == "src/editor.lua" then
        for id, after in code:gmatch('{ id = "(%w+)", (%w+)') do
          if after ~= "label" and after ~= "rows" and after ~= "color" and not text.has("row." .. id) then missing[#missing + 1] = id end
        end
        for id in code:gmatch('[%s(]%w*[sS]tepper%("(%w+)"') do
          if not text.has("row." .. id) then missing[#missing + 1] = id end
        end
      end
    end
    h.assertEq(table.concat(missing, ", "), "")
  end)

  h.it("says all of it in every language, with the same blanks", function()
    local en = text.lines("en")
    for _, language in ipairs(text.LANGUAGES) do
      local lines, wrong = text.lines(language), {}
      for key, line in pairs(en) do
        local theirs = lines[key]
        if not theirs then
          wrong[#wrong + 1] = key .. " is missing"
        elseif type(theirs) ~= type(line) then
          wrong[#wrong + 1] = key .. " needs " .. (type(line) == "table" and "one and many" or "a single line")
        else
          local ours, said = forms(line), forms(theirs)
          for i, form in ipairs(said) do
            if blanksOf(form) ~= blanksOf(ours[i]) then
              wrong[#wrong + 1] = key .. " has the blanks {" .. blanksOf(form) .. "}, not {" .. blanksOf(ours[i]) .. "}"
            end
          end
        end
      end
      for key in pairs(lines) do
        if not en[key] then wrong[#wrong + 1] = key .. " isn't in en.lua" end
      end
      table.sort(wrong)
      h.assertEq(table.concat(wrong, "; "), "", language)
    end
  end)

  h.it("only uses letters the fonts have", function()
    local FACES = require("src.ui.theme").FACES
    for face, path in pairs(FACES) do
      local font = love.font.newRasterizer(path, 12)
      for _, language in ipairs(text.LANGUAGES) do
        for key, line in pairs(text.lines(language)) do
          for _, form in ipairs(forms(line)) do
            for letter in form:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
              if letter ~= "\n" then h.assertTrue(font:hasGlyphs(letter), language .. " " .. key .. ": " .. letter .. " in " .. face) end
            end
          end
        end
      end
    end
  end)

  h.it("fills blanks, counts, and falls back to English", function()
    local lines = text.lines("en")
    h.assertEq(text("laps", { n = 1 }), "1 " .. lines.laps.one:match("{n} (.*)"))
    h.assertEq(text("laps", { n = 0 }), "0 " .. lines.laps.many:match("{n} (.*)"))
    h.assertTrue(text("race.isOut", { name = "50% {x}" }):find("50% {x}", 1, true), "a name is put in as it is")
    h.assertTrue(not pcall(text, "no.such.line"))
    h.assertEq(text.group("time").nonsense, nil)
    text.use("xx")
    h.assertEq(text.language, "en")
  end)

  h.it("puts places and capitals right", function()
    h.assertEq(text.ordinal(1) .. text.ordinal(2) .. text.ordinal(3) .. text.ordinal(11) .. text.ordinal(22)
      .. text.ordinal(113), "1ST2ND3RD11TH22ND113TH")
    h.assertEq(text.upper("Déjà ÷ œuf"), "DÉJÀ ÷ ŒUF")
  end)
end)
