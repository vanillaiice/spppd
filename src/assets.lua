-- Art made by people, in assets/: a file there is used in place of what the game
-- would draw for itself, and one that's missing or wrong leaves the game's own.
-- LÖVE looks in the save folder before the game, so a file put there, under the same
-- path, shows up in any build. ART.md says what each file has to be.
local json = require("src.lib.json")

local assets = {}

local CARS, TEXTURES, PROPS = "assets/cars", "assets/textures", "assets/props"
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
-- The buildings and things beside the road, and how many metres wide and deep each
-- one's canvas is. src/render/props.lua places them.
assets.PROPS = {
  stand = { 62.4, 8.6 }, container = { 12.5, 2.8 }, cone = { 1.6, 1.6 }, tyres = { 5, 5 }, gantry = { 1.5, 2.4 }, lights = { 1.4, 6 },
  crane = { 13, 24.6 }, shed = { 30.8, 12.8 }, tank = { 8.6, 8.6 }, bollard = { 2, 2 },
  tent_red = { 6.8, 7.8 }, tent_blue = { 6.8, 7.8 }, lodge = { 18, 10 }, hut = { 10.8, 6.8 }, table = { 3.2, 2.6 },
  jetty = { 7.6, 13 }, lilies = { 4.8, 3.8 }, buoy = { 1.2, 1.2 },
  villa = { 28, 13 }, fountain = { 8.4, 8.4 }, searock = { 6, 6 }, lounger = { 1.5, 3 },
  parasol_red = { 3.8, 3.8 }, parasol_orange = { 3.8, 3.8 }, parasol_blue = { 3.8, 3.8 }, parasol_pink = { 3.8, 3.8 },
  roof_ac = { 3.4, 2.8 }, roof_fans = { 4.8, 2.8 }, roof_hut = { 4.6, 3.8 }, roof_tank = { 3.8, 3.8 },
  roof_glass = { 5, 3.2 }, roof_solar = { 6.2, 4.2 }, roof_vents = { 3, 3 },
}
local MIN_PROP, MAX_PROP = 16, 64  -- pixels to the metre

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

-- A car's art as { paint =, detail =, normal =, ppm = }, or nil to draw it as ever. It
-- goes by the drawing the car wears (looks.body), like the plans in car_plans.lua.
-- normal, which way each spot of it faces, is left out when there's no picture of it.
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
  local normalPath = folder .. "/normal.png"
  local normal, normalError = read(normalPath)
  if normalError and normalError ~= "missing" then problem(normalPath, normalError) end
  if normal and (normal:getWidth() ~= w or normal:getHeight() ~= h) then
    problem(normalPath, ("%d x %d, but paint.png is %d x %d"):format(normal:getWidth(), normal:getHeight(), w, h))
    normal = nil
  end
  return { paint = paint, detail = detail, normal = normal, ppm = ppm }
end

-- A car's model for the garage: its bytes (src/render/car_model.lua reads them), or nil.
function assets.carModel(spec)
  local path = CARS .. "/" .. spec.bodyStyle .. "/model.bin"
  if not love.filesystem.getInfo(path, "file") then return nil end
  return love.filesystem.read(path), path
end

local function isPoint(p)
  return type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and type(p[3]) == "number"
end

-- Where a car's fire and light come from, or nil: the ends of its tailpipes and its lamps, by
-- name, in metres from its middle on the floor: forward, left, up. See ART.md.
function assets.carPoints(spec)
  local path = CARS .. "/" .. spec.bodyStyle .. "/points.json"
  if not love.filesystem.getInfo(path, "file") then return nil end
  local ok, points = pcall(json.decode, (love.filesystem.read(path)))
  if not ok or type(points) ~= "table" then return problem(path, "can't be read as JSON") end
  if type(points.exhaust) ~= "table" then return problem(path, "has no exhaust list, which may be empty") end
  for i, pipe in ipairs(points.exhaust) do
    if type(pipe) ~= "table" or not isPoint(pipe.at) then return problem(path, ("pipe %d has no place"):format(i)) end
  end
  for name, lamp in pairs(points) do
    if name ~= "exhaust" and not (type(lamp) == "table" and isPoint(lamp.at) and isPoint(lamp.size)) then
      return problem(path, name .. " needs its place and size")
    end
  end
  return points
end

local function isBox(b, n)
  if type(b) ~= "table" or #b ~= n then return false end
  for _, v in ipairs(b) do if type(v) ~= "number" then return false end end
  return true
end

-- What a crash can knock off a car, lowest first, or nil: each has a name, at (its corner on
-- the car's picture) and on and off, its places on the broken_*.png sheets.
function assets.carPieces(spec)
  local path = CARS .. "/" .. spec.bodyStyle .. "/pieces.json"
  if not love.filesystem.getInfo(path, "file") then return nil end
  local ok, found = pcall(json.decode, (love.filesystem.read(path)))
  if not ok or type(found) ~= "table" or type(found.pieces) ~= "table" then return problem(path, "can't be read as a list of pieces") end
  for i, p in ipairs(found.pieces) do
    if type(p) ~= "table" or type(p.name) ~= "string" or not (isBox(p.at, 2) and isBox(p.on, 4) and isBox(p.off, 4)) then
      return problem(path, ("piece %d needs its name, at, on and off"):format(i))
    end
  end
  return found.pieces
end

-- The sheets those are on: { paint =, detail =, normal = } as ImageData, or nil.
function assets.carBroken(spec)
  local folder, out = CARS .. "/" .. spec.bodyStyle, {}
  for _, layer in ipairs({ "paint", "detail", "normal" }) do
    local path = folder .. "/broken_" .. layer .. ".png"
    local data, why = read(path)
    if not data then return problem(path, why) end
    if out.paint and (data:getWidth() ~= out.paint:getWidth() or data:getHeight() ~= out.paint:getHeight()) then
      return problem(path, "isn't the size of broken_paint.png")
    end
    out[layer] = data
  end
  return out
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

-- What's wrong with a prop's size, or nil.
function assets.propSize(name, w, h)
  local wide, deep = assets.PROPS[name][1], assets.PROPS[name][2]
  local ppm = w / wide
  if math.abs(h - deep * ppm) > math.max(2, h * 0.02) then
    return ("%d x %d, and has to be the shape of %g x %g m"):format(w, h, wide, deep)
  end
  if ppm < MIN_PROP - 0.5 or ppm > MAX_PROP + 0.5 then
    return ("%.0f pixels to the metre, where %d to %d will do"):format(ppm, MIN_PROP, MAX_PROP)
  end
end

-- A prop's ImageData, or nil to draw it as ever.
function assets.prop(name)
  if not assets.PROPS[name] then return nil end
  local path = PROPS .. "/" .. name .. ".png"
  local data, why = read(path)
  if why == "missing" then return nil end
  why = why or assets.propSize(name, data:getDimensions())
  if why then return problem(path, why) end
  return data
end

return assets
