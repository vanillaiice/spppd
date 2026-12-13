-- Writes the physics bench's changes back into a car file's own text: only the
-- values that changed, so its layout and comments stay as they were. A field the
-- file left out goes at the end of its section, and a section it left out goes
-- before the next one it has, in the schema's order.
local schema = require("src.entities.vehicles.schema")

local carfile = {}

-- A number as short as it can be written without losing what was set.
function carfile.number(v)
  if v % 1 == 0 and math.abs(v) < 1e9 then return string.format("%d", v) end
  for digits = 1, 6 do
    local s = string.format("%." .. digits .. "f", v)
    if math.abs(tonumber(s) - v) < 1e-9 then return s end
  end
  return (string.format("%.6f", v):gsub("0+$", ""))
end

function carfile.value(v)
  if type(v) == "number" then return carfile.number(v) end
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) == "boolean" then return tostring(v) end
  local parts = {}
  for i, x in ipairs(v) do parts[i] = carfile.value(x) end
  return "{ " .. table.concat(parts, ", ") .. " }"
end

-- Where the brace opening at `open` closes.
local function closing(text, open)
  local depth, i = 0, open
  while i <= #text do
    local ch = text:sub(i, i)
    if ch == "{" then
      depth = depth + 1
    elseif ch == "}" then
      depth = depth - 1
      if depth == 0 then return i end
    elseif ch == '"' then
      i = text:find('"', i + 1, true) or #text
    end
    i = i + 1
  end
end

-- A section's braces: where `{` opens and `}` closes, or nil.
local function section(text, name)
  local at = text:find("\n  " .. name .. " = {", 1, true)
  if not at then return nil end
  local open = text:find("{", at, true)
  return open, closing(text, open)
end

-- Where a value written out at `from` ends (the last character of it).
local function valueEnd(text, from)
  local ch = text:sub(from, from)
  if ch == "{" then return closing(text, from) end
  if ch == '"' then return text:find('"', from + 1, true) end
  local stop = text:find("[,%s}]", from)
  return stop - 1
end

local function setField(text, sec, key, v)
  local open, close = section(text, sec)
  local written = carfile.value(v)
  if open then
    local inside = text:sub(open, close)
    local s, e = inside:find("[{,%s]" .. key .. " = ")
    if s then
      local from = open + e
      return text:sub(1, from - 1) .. written .. text:sub(valueEnd(text, from) + 1)
    end
    -- Left out: on the end of the section.
    local before = text:sub(1, close - 1)
    if before:match("\n%s*$") then
      local trimmed = before:gsub("%s*$", "")
      local comma = trimmed:sub(-1) == "," and "" or ","
      return trimmed .. comma .. "\n    " .. key .. " = " .. written .. ",\n  " .. text:sub(close)
    end
    local trimmed = before:gsub("%s*$", "")
    local comma = (trimmed:sub(-1) == "," or trimmed:sub(-1) == "{") and "" or ","
    return trimmed .. comma .. " " .. key .. " = " .. written .. " " .. text:sub(close)
  end
  -- No such section: before the next one that is there.
  local line = "  " .. sec .. " = { " .. key .. " = " .. written .. " },\n"
  local seen = false
  for _, s in ipairs(schema.SECTIONS) do
    if seen then
      local at = text:find("\n  " .. s.name .. " = {", 1, true)
      if at then return text:sub(1, at) .. line .. text:sub(at + 1) end
    end
    if s.name == sec then seen = true end
  end
  local last = text:match(".*()\n}")
  return text:sub(1, last) .. line .. text:sub(last + 1)
end

local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do
    if not same(v, b[k]) then return false end
  end
  for k in pairs(b) do
    if a[k] == nil then return false end
  end
  return true
end
carfile.same = same

-- The fields that differ between two car files, as { section, key, value }.
-- A field set back to nothing can't be written; it's left as the file has it.
function carfile.changes(stored, edited)
  local out = {}
  for _, s in ipairs(schema.SECTIONS) do
    local a, b = stored[s.name] or {}, edited[s.name] or {}
    for _, f in ipairs(s.fields) do
      local key = f[1]
      if b[key] ~= nil and not same(a[key], b[key]) then out[#out + 1] = { s.name, key, b[key] } end
    end
  end
  return out
end

-- The file's text with the changes made, or nil and why not. What it writes is
-- read back and must come to the edited car, so a slip never lands in the file.
function carfile.patch(text, stored, edited)
  for _, c in ipairs(carfile.changes(stored, edited)) do
    text = setField(text, c[1], c[2], c[3])
  end
  local chunk, err = (loadstring or load)(text)
  if not chunk then return nil, "the result doesn't read: " .. err end
  local ok, data = pcall(chunk)
  if not ok or type(data) ~= "table" then return nil, "the result doesn't run" end
  local problems = schema.check(data)
  if #problems > 0 then return nil, problems[1] end
  for _, s in ipairs(schema.SECTIONS) do
    local want = edited[s.name] or {}
    for _, f in ipairs(s.fields) do
      local key = f[1]
      if want[key] ~= nil and not same(want[key], (data[s.name] or {})[key]) then
        return nil, "wrote " .. s.name .. "." .. key .. " wrong"
      end
    end
  end
  return text
end

return carfile
