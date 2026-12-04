-- Built tracks kept as Lua files, so a built-in track is built once rather than
-- at every race start, and the builds ship them built (bin/bake). Like
-- src/sound_cache.lua, the folder is named after a hash of the code that builds
-- tracks, so changing that code builds them afresh; each file is named after a
-- hash of the track's own definition. A file that can't be read or written only
-- costs time: the track is built as usual.
--
-- A Track is plain data (numbers, booleans, strings and tables of them), written
-- out exactly: numbers to 17 digits, and a list of samples as one list per field,
-- which loads several times faster than a table per sample.
local Track = require("src.sim.track")
local soundCache = require("src.sound_cache")

local store = {
  prepare = nil,  -- function(track), run on a track before it's kept
}

local ROOT = "trackcache"
-- Everything a kept track depends on: the track itself, and where the renderer
-- puts its scenery (track_renderer, with the boards, sponsors and themes it reads).
local SOURCES = {
  "src/sim/track.lua", "src/config.lua", "src/compat.lua",
  "src/render/track_renderer.lua", "src/render/boards.lua", "src/render/environment.lua", "src/sponsors.lua",
}

local format, concat, sort = string.format, table.concat, table.sort

local function number(v)
  if v ~= v then return "0/0" end
  if v == math.huge then return "1/0" end
  if v == -math.huge then return "-1/0" end
  if v == math.floor(v) and math.abs(v) < 2 ^ 53 then return format("%d", v) end
  return format("%.17g", v)
end

local function scalar(v)
  local t = type(v)
  if t == "number" then return number(v) end
  if t == "boolean" then return v and "true" or "false" end
  if t == "string" then return format("%q", v) end
  return nil
end

-- The keys of a table in a fixed order, so the same track writes the same file.
local function sortedKeys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  sort(keys, function(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta < tb end
    return a < b
  end)
  return keys
end

-- A list of tables holding only scalars under string keys, such as the samples.
local function isRecordList(t)
  local n = #t
  if n < 8 then return false end
  local count = 0
  for _ in pairs(t) do count = count + 1 end
  if count ~= n then return false end
  for i = 1, n do
    local r = t[i]
    if type(r) ~= "table" or getmetatable(r) then return false end
    for k, v in pairs(r) do
      if type(k) ~= "string" or scalar(v) == nil then return false end
    end
  end
  return true
end

-- Writes v into out. Fails (error) on anything it can't give back exactly: a
-- function, a metatable, or one table in two places.
local function write(v, out, seen)
  local s = scalar(v)
  if s then
    out[#out + 1] = s
    return
  end
  assert(type(v) == "table", "can't keep a " .. type(v))
  assert(not seen[v], "a table in two places")
  assert(getmetatable(v) == nil or getmetatable(v) == Track, "a table with a metatable")
  seen[v] = true
  if isRecordList(v) then
    local fields, have = {}, {}
    for i = 1, #v do
      for k in pairs(v[i]) do
        if not have[k] then have[k] = true fields[#fields + 1] = k end
      end
    end
    sort(fields)
    out[#out + 1] = "R(" .. #v .. ",{"
    for _, k in ipairs(fields) do
      out[#out + 1] = format("[%q]={", k)
      local column = {}
      for i = 1, #v do
        local x = v[i][k]
        column[i] = x == nil and "N" or scalar(x)
      end
      out[#out + 1] = concat(column, ",")
      out[#out + 1] = "},"
    end
    out[#out + 1] = "})"
    return
  end
  out[#out + 1] = "{"
  local n = #v
  for i = 1, n do
    write(v[i], out, seen)
    out[#out + 1] = ","
  end
  for _, k in ipairs(sortedKeys(v)) do
    if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) then
      local key = scalar(k)
      assert(key, "a key that isn't a number, string or boolean")
      out[#out + 1] = "[" .. key .. "]="
      write(v[k], out, seen)
      out[#out + 1] = ","
    end
  end
  out[#out + 1] = "}"
end

-- The text of a Lua chunk that gives value back, or nil and why not.
function store.serialize(value)
  local out = { "local N=nil\n",
    "local function R(n,c) local l={} for i=1,n do l[i]={} end for k,col in pairs(c) do ",
    "for i=1,n do local x=col[i] if x~=nil then l[i][k]=x end end end return l end\n",
    "return " }
  local ok, err = pcall(write, value, out, {})
  if not ok then return nil, err end
  out[#out + 1] = "\n"
  return concat(out)
end

-- The value a serialize text gives back, or nil.
function store.deserialize(text, name)
  local chunk = (loadstring or load)(text, name or "=track")
  if not chunk then return nil end
  if setfenv then setfenv(chunk, { pairs = pairs }) end
  local ok, value = pcall(chunk)
  return ok and value or nil
end

local folder  -- false once it can't be used
local function cacheFolder()
  if folder ~= nil then return folder end
  folder = false
  pcall(function()
    local sources = {}
    for i, file in ipairs(SOURCES) do sources[i] = assert(love.filesystem.read(file)) end
    local path = ROOT .. "/" .. soundCache.key(sources)
    if not love.filesystem.getInfo(path, "directory") then soundCache.clear(ROOT) end
    love.filesystem.createDirectory(path)
    folder = path
  end)
  return folder
end

-- A track definition's file name: a hash of all of it.
function store.nameOf(def)
  local text = store.serialize(def)
  return text and soundCache.key({ text }) or nil
end

-- The Track for def: from its file if there is one, otherwise built, and kept
-- when keep is true (the built-in tracks; a player's own change too often).
function store.track(def, keep)
  local dir = cacheFolder()
  local name = dir and store.nameOf(def)
  local path = name and dir .. "/" .. name .. ".lua"
  if path and love.filesystem.getInfo(path) then
    local text = love.filesystem.read(path)
    local value = text and store.deserialize(text, "=" .. path)
    if type(value) == "table" and value.samples then return setmetatable(value, Track) end
  end
  local track = Track.new(def)
  if path and keep then
    -- Anything else worked out from the track alone goes in its file too: the
    -- renderer sets this to place the scenery.
    if store.prepare then pcall(store.prepare, track) end
    local text = store.serialize(track)
    if text then pcall(love.filesystem.write, path, text) end
  end
  return track
end

-- The Track for a catalog entry.
function store.entry(entry)
  return store.track(entry.def, entry.builtin == true)
end

return store
