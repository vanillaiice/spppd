-- Finds city maps: the built-ins in src/maps/builtin, then the ones saved from
-- the editor into the save folder's maps/. Maps are plain text (src/maps/map.lua).
local map = require("src.maps.map")

local catalog = {}

local BUILTIN = { "downtown" }
local BUILTIN_DIR = "src/maps/builtin"
local USER_DIR = "maps"
local EXT = ".map"

local builtins, users
-- Built maps, kept by definition: building one is cheap, but a restart shouldn't.
local built = setmetatable({}, { __mode = "k" })

local function read(path)
  local text = love.filesystem.read(path)
  if not text then return nil end
  return map.parse(text)
end

function catalog.builtin()
  if builtins then return builtins end
  builtins = {}
  for _, name in ipairs(BUILTIN) do
    local def = read(BUILTIN_DIR .. "/" .. name .. EXT)
    if def then builtins[#builtins + 1] = { name = name, title = def.title, def = def, builtin = true } end
  end
  return builtins
end

function catalog.user()
  if users then return users end
  users = {}
  if not love.filesystem.getInfo(USER_DIR) then return users end
  for _, file in ipairs(love.filesystem.getDirectoryItems(USER_DIR)) do
    local name = file:match("^(.+)%.map$")
    local def = name and read(USER_DIR .. "/" .. file)
    if def then users[#users + 1] = { name = name, title = def.title, def = def } end
  end
  table.sort(users, function(a, b) return a.name < b.name end)
  return users
end

function catalog.refresh()
  users = nil
end

function catalog.all()
  local out = {}
  for _, e in ipairs(catalog.builtin()) do out[#out + 1] = e end
  for _, e in ipairs(catalog.user()) do out[#out + 1] = e end
  return out
end

function catalog.find(name)
  for _, e in ipairs(catalog.all()) do
    if e.name == name then return e end
  end
  return nil
end

function catalog.build(entry)
  local b = built[entry.def]
  if not b then
    b = map.build(entry.def)
    built[entry.def] = b
  end
  return b
end

-- A file name for a new map with this title that no map has yet.
function catalog.uniqueName(title)
  local name = (title or ""):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
  if name == "" then name = "my_map" end
  local base, n = name, 1
  while catalog.find(name) do
    n = n + 1
    name = base .. "_" .. n
  end
  return name
end

function catalog.save(name, def)
  love.filesystem.createDirectory(USER_DIR)
  local ok = love.filesystem.write(USER_DIR .. "/" .. name .. EXT, map.encode(def))
  catalog.refresh()
  return ok
end

function catalog.remove(name)
  local ok = love.filesystem.remove(USER_DIR .. "/" .. name .. EXT)
  catalog.refresh()
  return ok
end

return catalog
