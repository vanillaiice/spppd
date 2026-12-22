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
      if key:match("^mode%.") or key:match("^key%.") or key:match("^server%.") then used = true end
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
      -- A car's blurb is in English in the car's own file.
      for _, spec in ipairs(language ~= "en" and require("src.entities.garage") or {}) do
        if not lines["blurb." .. spec.id] then wrong[#wrong + 1] = "blurb." .. spec.id .. " is missing" end
      end
      for key in pairs(lines) do
        if not en[key] and not key:match("^blurb%.") then wrong[#wrong + 1] = key .. " isn't in en.lua" end
      end
      table.sort(wrong)
      h.assertEq(table.concat(wrong, "; "), "", language)
    end
  end)

  h.it("has the server's sentences word for word", function()
    local server = require("src.text.server")
    local code = {}
    for _, dir in ipairs({ "server", "src/tracks", "src/maps" }) do
      for _, name in ipairs(love.filesystem.getDirectoryItems(dir)) do
        if name:match("%.go$") and not name:match("_test%.go$") or name:match("%.lua$") and name ~= "manifest.lua" then
          code[name] = love.filesystem.read(dir .. "/" .. name)
        end
      end
    end
    local all = {}
    for _, source in pairs(code) do all[#all + 1] = source end
    all = table.concat(all, "\n")
    local wrong, known = {}, {}
    for name, line in pairs(server) do
      known[line] = true
      for part in (line .. "{}"):gmatch("(.-){%w*}") do
        -- What follows a number may be put together from a word: "minutes".
        if part:match("%a%a %a") and not all:find(part:gsub("^ ", ""), 1, true) then wrong[#wrong + 1] = name end
      end
    end
    table.sort(wrong)
    h.assertEq(table.concat(wrong, ", "), "", "not in the code")
    -- And the other way: a new refusal wants a line in every language. Race logs
    -- are sent quietly, and nobody sees what comes back.
    local missing = {}
    for name, source in pairs(code) do
      if name:match("%.go$") and name ~= "racelogs.go" and name ~= "dashboard.go" then
        for call, line in source:gmatch('(r?%.?%w+)%([^\n"]*"([A-Z][^"\n]+)"') do
          if (call:match("refuse$") or call:match("deny$")) and not known[line] and not line:find("%%") then
            missing[#missing + 1] = line
          end
        end
      end
    end
    h.assertEq(table.concat(missing, "; "), "", "not in src/text/server.lua")
  end)

  h.it("puts what the server says in the game's language", function()
    h.assertEq(text.said("That room is full"), "That room is full")
    text.use("fr")
    local fr = text.lines("fr")
    h.assertEq(text.said("That room is full"), fr["server.roomFull"])
    h.assertEq(text.said("You can rename again in 12 days"), (fr["server.renameLater"]:gsub("{n}", "12")))
    h.assertEq(text.said("Not a track the game can open (too long)"),
      (fr["server.cantOpenTrack"]:gsub("{why}", fr["server.tooLong"])))
    h.assertEq(text.said("Something new"), "Something new")
    text.use("en")
  end)

  h.it("follows the device unless a language is picked", function()
    h.assertEq(text.pick("auto", { "fr_CA", "en_US" }), "fr")
    h.assertEq(text.pick("auto", { "de-DE", "fr" }), "fr")
    h.assertEq(text.pick("auto", { "en_GB", "fr_FR" }), "en")
    h.assertEq(text.pick("auto", { "de_DE" }), "en")
    h.assertEq(text.pick("auto", {}), "en")
    h.assertEq(text.pick("en", { "fr_FR" }), "en")
    h.assertEq(text.pick("klingon", { "fr_FR" }), "fr", "a language this version hasn't got")
  end)

  h.it("fits the store, in every language it's listed in", function()
    local dir = "fastlane/metadata/android/"
    local LIMITS = { ["title.txt"] = 30, ["short_description.txt"] = 80, ["full_description.txt"] = 4000 }
    for _, note in ipairs(love.filesystem.getDirectoryItems(dir .. "en-US/changelogs")) do
      LIMITS["changelogs/" .. note] = 500
    end
    local wrong = {}
    for _, locale in ipairs(love.filesystem.getDirectoryItems(dir)) do
      for name, limit in pairs(LIMITS) do
        local words = love.filesystem.read(dir .. locale .. "/" .. name)
        if not words then
          wrong[#wrong + 1] = locale .. "/" .. name .. " is missing"
        else
          local _, letters = words:gsub("%s+$", ""):gsub("[^\128-\191]", "")
          if letters > limit then wrong[#wrong + 1] = locale .. "/" .. name .. " has " .. letters .. " of " .. limit end
        end
      end
    end
    h.assertEq(table.concat(wrong, ", "), "")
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
    h.assertEq(text.plain("ÉPINGLE à DROITE, CÔTE, é"), "EPINGLE à DROITE, COTE, é")
    h.assertEq(text.cut("DÉJÀ VU", 7), "DÉJÀ VU")
    h.assertEq(text.cut("DÉJÀ VU", 6), "DÉJÀ..")
    text.use("fr")
    h.assertEq(text.ordinal(1) .. text.ordinal(2) .. text.ordinal(11), "1ER2E11E")
    h.assertTrue(text("laps", { n = 0 }):find("TOUR$"), "French counts none as one")
    h.assertTrue(text("main.quitTitle"):find("\194\160?", 1, true), "a space that can't break")
    text.use("en")
  end)
end)
