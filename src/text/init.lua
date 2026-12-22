-- Everything the game says, by key: t("results.finished", { place = "2ND" }).
-- The words are in src/text/en.lua, one file a language, so they can be changed
-- without touching the code. A language that hasn't got a line falls back to
-- English. Call it as things are drawn, not as a file loads, or a change of
-- language won't reach it.
--
--   t(key, blanks)   the line, with {name} filled in from blanks. A line with
--                    `one` and `many` is picked by blanks.n
--   t.has(key)       whether there is one
--   t.group(prefix)  a table that looks its keys up as they're read:
--                    t.group("time").day is t("time.day"), or nil
--   t.list(prefix)   a list of lines, such as "onlineNotes"
--   t.label(row)     a menu row's label: its own, or "row." and its id
--   t.ordinal(n)     1ST, 2ND
--   t.upper(s)       capitals, accents too, which string.upper leaves alone
--   t.cut(s, n)      no more than n letters, ending in ".." if that lost any
--   t.plain(s)       É as E: for the pixel font, which squashes them
--   t.said(line)     what the server said, in this language if src/text/server.lua
--                    has it
--   t.blurb(spec)    the line on a car's card
--
-- What isn't here: car names, their blurbs in English (each car's own file), track
-- names and drivers' names.
local text = { language = "en" }

-- How each language counts: whether n takes the `one` line, and a place.
local RULES = {
  en = {
    one = function(n) return n == 1 end,
    ordinal = function(n)
      local tens, ones = n % 100, n % 10
      if tens >= 11 and tens <= 13 then return n .. "TH" end
      return n .. (({ "ST", "ND", "RD" })[ones] or "TH")
    end,
  },
  fr = {
    one = function(n) return n < 2 end,
    ordinal = function(n) return n .. (n == 1 and "ER" or "E") end,
    -- French puts a space before these, and it mustn't end a line.
    tidy = function(line) return (line:gsub(" ([?!:;%%])", "\194\160%1")) end,
  },
}

-- The languages there are, in the order a menu would offer them.
text.LANGUAGES = { "en", "fr" }
-- What each calls itself.
text.NAMES = { en = "ENGLISH", fr = "FRANÇAIS" }

local function isPlural(v)
  return type(v) == "table" and type(v.many) == "string"
end

-- A language file's nested tables as one, by dotted key.
local function flatten(tree, prefix, out)
  for k, v in pairs(tree) do
    local key = prefix .. k
    if type(v) == "table" and not isPlural(v) then flatten(v, key .. ".", out) else out[key] = v end
  end
  return out
end
text.flatten = function(tree) return flatten(tree, "", {}) end

local loaded = {}

-- Puts a language's words in, from its file's table: also for the text bench, as
-- the file is edited.
function text.set(language, tree)
  local flat = text.flatten(tree)
  local tidy = RULES[language].tidy
  for key, line in pairs(flat) do
    if tidy then
      flat[key] = type(line) == "table" and { one = tidy(line.one), many = tidy(line.many) } or tidy(line)
    end
  end
  -- The server's sentences are English already.
  if language == "en" then
    for name, line in pairs(require("src.text.server")) do flat["server." .. name] = line end
  end
  loaded[language] = flat
end

local function lines(language)
  if not loaded[language] then text.set(language, require("src.text." .. language)) end
  return loaded[language]
end
text.lines = lines

-- Something done to every line before its blanks are filled, or nil: the text
-- bench makes them longer.
text.alter = nil

function text.use(language)
  text.language = RULES[language] and language or "en"
end

-- The language for a setting ("auto" or one of LANGUAGES) and the device's own
-- locales, best first.
function text.pick(setting, locales)
  if RULES[setting] then return setting end
  for _, locale in ipairs(locales or {}) do
    local code = tostring(locale):lower():match("^%a+")
    if RULES[code] then return code end
  end
  return "en"
end

function text.has(key)
  return lines("en")[key] ~= nil
end

local function find(key)
  return lines(text.language)[key] or lines("en")[key]
end

local function fill(line, blanks)
  if text.alter then line = text.alter(line) end
  if not blanks then return line end
  return (line:gsub("{(%w+)}", function(name)
    local v = blanks[name]
    return v ~= nil and tostring(v) or nil
  end))
end

function text.get(key, blanks)
  local line = find(key)
  if not line then error("no text for " .. tostring(key), 2) end
  if type(line) == "table" then
    line = blanks and RULES[text.language].one(blanks.n) and line.one or line.many
  end
  return fill(line, blanks)
end
setmetatable(text, { __call = function(_, key, blanks) return text.get(key, blanks) end })

function text.group(prefix)
  return setmetatable({}, { __index = function(_, k)
    local key = prefix .. "." .. tostring(k)
    return text.has(key) and text.get(key) or nil
  end })
end

function text.list(prefix)
  local out = {}
  while text.has(prefix .. "." .. #out + 1) do out[#out + 1] = text.get(prefix .. "." .. #out + 1) end
  return out
end

function text.label(row)
  return row.label or text.get("row." .. row.id)
end

function text.ordinal(n)
  return RULES[text.language].ordinal(n)
end

function text.blurb(spec)
  return spec.blurb and (lines(text.language)["blurb." .. spec.id] or spec.blurb)
end

-- The server's sentences as patterns, for the ones with something in them.
local patterns
function text.said(line)
  if text.language == "en" or type(line) ~= "string" then return line end
  if not patterns then
    patterns = {}
    for name, sentence in pairs(require("src.text.server")) do
      local blanks = {}
      local pattern = sentence:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("{(%w+)}", function(blank)
        blanks[#blanks + 1] = blank
        return blank == "n" and "(%d+)" or "(.+)"
      end)
      patterns[#patterns + 1] = { key = "server." .. name, pattern = "^" .. pattern .. "$", blanks = blanks }
    end
  end
  for _, p in ipairs(patterns) do
    local found = { line:match(p.pattern) }
    if found[1] then
      local values = {}
      for i, blank in ipairs(p.blanks) do values[blank] = text.said(found[i]) end
      return text.get(p.key, values)
    end
  end
  return line
end

-- Press Start 2P has eight pixels for a letter and its accent, so its É is a small e
-- in the middle of a word. Capitals do without in French, and small letters fit.
local PLAIN = {}
for letters, plain in pairs({ ["ÀÁÂÃÄÅ"] = "A", ["Ç"] = "C", ["ÈÉÊË"] = "E", ["ÌÍÎÏ"] = "I", ["Ñ"] = "N",
  ["ÒÓÔÕÖ"] = "O", ["ÙÚÛÜ"] = "U" }) do
  for letter in letters:gmatch("\195[\128-\191]") do PLAIN[letter] = plain end
end
function text.plain(s)
  if type(s) ~= "string" or not s:find("\195", 1, true) then return s end
  return (s:gsub("\195[\128-\159]", PLAIN))
end

function text.cut(s, n)
  local kept, count = {}, 0
  for letter in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    count = count + 1
    kept[count] = letter
  end
  if count <= n then return s end
  return table.concat(kept, "", 1, n - 2) .. ".."
end

-- Two-byte letters of Latin-1 (à to þ, but not ÷), and œ and ÿ.
local CAPITALS = { ["œ"] = "Œ", ["ÿ"] = "Ÿ" }
function text.upper(s)
  s = tostring(s):upper():gsub("[\197\195][\128-\191]", CAPITALS)
  return (s:gsub("\195([\160-\190])", function(c)
    if c == "\183" then return nil end
    return "\195" .. string.char(c:byte() - 32)
  end))
end

return text
