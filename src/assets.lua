-- Art made by people, in assets/: a file there is used in place of what the game
-- would draw for itself, and one that's missing or wrong leaves the game's own.
-- LÖVE looks in the save folder before the game, so a file put there, under the same
-- path, shows up in any build. ART.md says what each file has to be.
local assets = {}

local CARS, TEXTURES = "assets/cars", "assets/textures"
local PROBLEMS = "asset-problems.txt"  -- in the save folder, for a player with no terminal

-- Clear space round a car on its canvas, in metres on each side: 16 px at 44 to
-- the metre.
assets.MARGIN = 16 / 44
-- Pixels to the metre a car may come at. Finer costs a phone memory and shows nothing.
assets.MIN_PPM, assets.MAX_PPM = 40, 100
-- The textures that can be replaced, and their size where the drawing counts on it.
-- The rest are square, and their sides powers of two.
assets.TEXTURES = {
  blob = { 64, 64 }, smoke = { 64, 64 }, spark = { 32, 8 }, beam = { 256, 128 },
  tree1 = true, tree2 = true, tree3 = true, shrub = true, palm = true, pine = true,
  cypress = true, oleander = true, heather = true, gorse = true, rock = true, conifer = true,
}
local MIN_TEXTURE, MAX_TEXTURE = 32, 512

assets.problems = {}

-- Said once, on the terminal and in the save folder. src/sound_files.lua uses it too.
function assets.problem(path, text)
  if assets.problems[path] then return end
  assets.problems[path] = text
  local lines = {}
  for p, t in pairs(assets.problems) do lines[#lines + 1] = p .. ": " .. t end
  table.sort(lines)
  print("not used, " .. path .. ": " .. text)
  pcall(love.filesystem.write, PROBLEMS, table.concat(lines, "\n") .. "\n")
end

-- Forgets what an earlier launch found wrong.
function assets.reset()
  assets.problems = {}
  if love.filesystem.getInfo(PROBLEMS) then love.filesystem.remove(PROBLEMS) end
end

local problem = assets.problem

local function read(path)
  if not love.filesystem.getInfo(path, "file") then return nil, "missing" end
  local ok, data = pcall(love.image.newImageData, path)
  if not ok then return nil, "can't be read as a picture" end
  return data
end

-- Pixels to the metre of a car's canvas w by h, or nil and what's wrong with it.
function assets.carScale(spec, w, h)
  local long, wide = spec.length + assets.MARGIN * 2, spec.width + assets.MARGIN * 2
  local ppm = w / long
  local want = wide * ppm
  if math.abs(h - want) > math.max(2, want * 0.02) then
    return nil, ("%d x %d isn't this car's shape: at 44 pixels to the metre it's %d x %d"):format(
      w, h, math.floor(long * 44 + 1e-6), math.floor(wide * 44 + 1e-6))
  end
  if ppm < assets.MIN_PPM or ppm > assets.MAX_PPM then
    return nil, ("%.0f pixels to the metre, where %d to %d will do"):format(ppm, assets.MIN_PPM, assets.MAX_PPM)
  end
  return ppm
end

-- A car's art as { paint =, detail =, ppm = }, or nil to draw it as ever. It goes by
-- the drawing the car wears (looks.body), like the plans in car_plans.lua.
function assets.car(spec)
  local folder = CARS .. "/" .. spec.bodyStyle
  local paintPath, detailPath = folder .. "/paint.png", folder .. "/detail.png"
  local paint, paintError = read(paintPath)
  local detail, detailError = read(detailPath)
  if paintError == "missing" and detailError == "missing" then return nil end
  if not paint then return problem(paintPath, paintError) end
  if not detail then return problem(detailPath, detailError) end
  local w, h = paint:getDimensions()
  local dw, dh = detail:getDimensions()
  if w ~= dw or h ~= dh then
    return problem(detailPath, ("%d x %d, but paint.png is %d x %d"):format(dw, dh, w, h))
  end
  local ppm, why = assets.carScale(spec, w, h)
  if not ppm then return problem(paintPath, why) end
  return { paint = paint, detail = detail, ppm = ppm }
end

-- What's wrong with a texture's size, or nil.
function assets.textureSize(name, w, h)
  local size = assets.TEXTURES[name]
  if type(size) == "table" then
    if w ~= size[1] or h ~= size[2] then
      return ("%d x %d, and has to be %d x %d"):format(w, h, size[1], size[2])
    end
    return nil
  end
  local pot = 2 ^ math.floor(math.log(w) / math.log(2) + 0.5) == w
  if w ~= h or not pot or w < MIN_TEXTURE or w > MAX_TEXTURE then
    return ("%d x %d, and has to be square, with sides of 32, 64, 128, 256 or 512"):format(w, h)
  end
end

-- The ImageData that replaces a texture, or nil.
function assets.texture(name)
  if not assets.TEXTURES[name] then return nil end
  local path = TEXTURES .. "/" .. name .. ".png"
  local data, why = read(path)
  if why == "missing" then return nil end
  why = why or assets.textureSize(name, data:getDimensions())
  if why then return problem(path, why) end
  return data
end

return assets
