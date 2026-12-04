-- Keeps images the game makes for itself (src/render/textures.lua, car sprites)
-- as PNG files, so they're made once rather than on every launch. Like
-- src/sound_cache.lua, each kind's folder is named after a hash of the code that
-- makes them, so changing that code makes them afresh. The builds ship the
-- folders already filled (bin/bake): LÖVE reads a file from the game when the
-- save folder hasn't got it. A cache that can't be read or written only costs
-- time: the image is made as usual.
local soundCache = require("src.sound_cache")

local cache = {}

local ROOT = "imagecache"

-- kind: a folder name of its own. files: the source files that decide the images.
function cache.open(kind, files)
  local c = {}
  pcall(function()
    local sources = {}
    for i, file in ipairs(files) do sources[i] = assert(love.filesystem.read(file)) end
    local root = ROOT .. "/" .. kind
    local folder = root .. "/" .. soundCache.key(sources)
    -- Anything older is from code that has changed since.
    if not love.filesystem.getInfo(folder, "directory") then soundCache.clear(root) end
    -- In the save folder too, even when the game ships it, so a missing image
    -- can still be written there.
    love.filesystem.createDirectory(folder)
    c.folder = folder
  end)
  return setmetatable(c, { __index = cache })
end

local function path(c, name)
  return c.folder and c.folder .. "/" .. name .. ".png"
end

-- The ImageData called name, or nil.
function cache:load(name)
  local p = path(self, name)
  if not (p and love.filesystem.getInfo(p)) then return nil end
  local ok, data = pcall(love.image.newImageData, p)
  return ok and data or nil
end

function cache:has(name)
  local p = path(self, name)
  return p ~= nil and love.filesystem.getInfo(p) ~= nil
end

function cache:save(name, data)
  local p = path(self, name)
  if not p then return false end
  local ok, written = pcall(function() return love.filesystem.write(p, data:encode("png")) end)
  return ok and written and true or false
end

return cache
