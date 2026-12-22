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
--
-- What isn't here: car names and blurbs (each car's own file), track names,
-- drivers' names, and what the server says.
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
}

-- The languages there are, in the order a menu would offer them.
text.LANGUAGES = { "en" }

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
local function lines(language)
  if not loaded[language] then loaded[language] = text.flatten(require("src.text." .. language)) end
  return loaded[language]
end
text.lines = lines

-- Puts other words in for a language: for the text bench, as a file is edited.
function text.set(language, tree)
  loaded[language] = text.flatten(tree)
end

-- Something done to every line before its blanks are filled, or nil: the text
-- bench makes them longer.
text.alter = nil

function text.use(language)
  text.language = RULES[language] and language or "en"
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
