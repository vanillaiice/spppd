-- What's wrong with the art in assets/, beyond what the loader (src/assets.lua)
-- turns away: `love . --art-check` lists it (make art-check), and the suite fails on
-- any of it. ART.md is what it checks against.
local assets = require("src.assets")
local garage = require("src.entities.garage")
local schema = require("src.entities.vehicles.schema")

local check = {}

local CAR_FILES = { ["paint.png"] = true, ["detail.png"] = true, ["normal.png"] = true, ["model.bin"] = true, ["points.json"] = true,
  ["pieces.json"] = true, ["broken_paint.png"] = true, ["broken_detail.png"] = true, ["broken_normal.png"] = true }
local WHITE = { blob = true, smoke = true, beam = true }  -- the game colours these

local function set(list)
  local out = {}
  for _, name in ipairs(list) do out[name] = true end
  return out
end

-- The solid part of a picture: its box in pixels, or nil when there's none, and the
-- most colour (0 is grey) and the least brightness in it.
function check.solid(data)
  local w, h = data:getDimensions()
  local left, right, top, bottom, colour, dimmest = w, -1, h, -1, 0, 1
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local r, g, b, a = data:getPixel(x, y)
      if a > 0.5 then
        left, right, top, bottom = math.min(left, x), math.max(right, x), math.min(top, y), math.max(bottom, y)
        colour = math.max(colour, math.max(r, g, b) - math.min(r, g, b))
        dimmest = math.min(dimmest, r, g, b)
      end
    end
  end
  if right < 0 then return nil end
  return { left = left, right = right + 1, top = top, bottom = bottom + 1, colour = colour, dimmest = dimmest }
end

-- Whether any of a picture's outermost pixels show.
function check.touchesEdge(data)
  local w, h = data:getDimensions()
  local function shows(x, y)
    local _, _, _, a = data:getPixel(x, y)
    return a > 0.1
  end
  for x = 0, w - 1 do if shows(x, 0) or shows(x, h - 1) then return true end end
  for y = 0, h - 1 do if shows(0, y) or shows(w - 1, y) then return true end end
  return false
end

-- What's wrong with a car's art, as a list of lines.
function check.car(spec, art)
  local faults = {}
  local function fault(...) faults[#faults + 1] = string.format(...) end
  local box = check.solid(art.paint)
  if not box then
    fault("paint.png is empty")
    return faults
  end
  local long, wide = (box.right - box.left) / art.ppm, (box.bottom - box.top) / art.ppm
  if math.abs(long - spec.length) > 0.2 or math.abs(wide - spec.width) > 0.15 then
    fault("the body in paint.png is %.2f x %.2f m, and the car is %.2f x %.2f m", long, wide, spec.length, spec.width)
  end
  local w, h = art.paint:getDimensions()
  local offX, offY = ((box.left + box.right) - w) / 2 / art.ppm, ((box.top + box.bottom) - h) / 2 / art.ppm
  if math.abs(offX) > 0.1 or math.abs(offY) > 0.1 then
    fault("the body in paint.png is off the middle by %.2f m along and %.2f m across", offX, offY)
  end
  if box.colour > 0.08 then fault("paint.png has colour in it: it has to be white and greys") end
  for _, name in ipairs({ "paint", "detail" }) do
    if check.touchesEdge(art[name]) then fault("%s.png reaches the edge of its canvas", name) end
  end
  if not check.solid(art.detail) then fault("detail.png is empty") end
  return faults
end

-- What's wrong with a car's points.json, as a list of lines: every place in it has to be on the car.
function check.points(spec, points)
  local faults = {}
  local function on(name, at)
    if math.abs(at[1]) > spec.length / 2 + 0.3 or math.abs(at[2]) > spec.width / 2 + 0.05 then
      faults[#faults + 1] = ("points.json has %s off the car, at %.2f, %.2f m"):format(name, at[1], at[2])
    end
  end
  for i, pipe in ipairs(points.exhaust) do on("pipe " .. i, pipe.at) end
  for name, lamp in pairs(points) do if name ~= "exhaust" then on(name, lamp.at) end end
  if (#points.exhaust > 0) ~= (spec.exhaust ~= "none") then
    faults[#faults + 1] = "points.json has pipes and the car's file has none, or the other way round"
  end
  return faults
end

-- What's wrong with a texture the loader takes, as a list of lines.
function check.texture(name, data)
  local faults = {}
  local box = check.solid(data)
  if not box and not WHITE[name] then faults[1] = "it's empty" end
  if box and WHITE[name] and box.dimmest < 0.9 then faults[#faults + 1] = "it has to be white: the game colours it" end
  -- A headlight's beam starts at the edge, on purpose.
  if name ~= "beam" and check.touchesEdge(data) then faults[#faults + 1] = "it reaches the edge of its canvas" end
  return faults
end

-- Everything wrong in assets/, as a list of lines, and how many cars, textures and
-- props there are.
function check.all()
  local found = {}
  local function add(path, text) found[#found + 1] = path .. ": " .. text end
  local fs = love.filesystem
  assets.problems = {}

  local cars, bodies = 0, set(schema.BODIES)
  for _, body in ipairs(fs.getDirectoryItems("assets/cars")) do
    local folder = "assets/cars/" .. body
    if not bodies[body] then
      add(folder, "no car goes by that name")
    else
      cars = cars + 1
      for _, file in ipairs(fs.getDirectoryItems(folder)) do
        if not CAR_FILES[file] then
          add(folder .. "/" .. file, "the game doesn't use it: source files go in art/")
        end
      end
      for _, spec in ipairs(garage) do
        local art = spec.bodyStyle == body and assets.car(spec)
        if art then
          for _, text in ipairs(check.car(spec, art)) do add(folder, text) end
          local points = assets.carPoints(spec)
          if points then for _, text in ipairs(check.points(spec, points)) do add(folder, text) end end
        end
      end
    end
  end

  local textures = 0
  for _, file in ipairs(fs.getDirectoryItems("assets/textures")) do
    local path = "assets/textures/" .. file
    local name = file:match("^(.*)%.png$")
    if not (name and assets.TEXTURES[name]) then
      add(path, "the game doesn't use it: see ART.md for the names, and source files go in art/")
    else
      textures = textures + 1
      local data = assets.texture(name)
      if data then for _, text in ipairs(check.texture(name, data)) do add(path, text) end end
    end
  end

  local props = 0
  for _, file in ipairs(fs.getDirectoryItems("assets/props")) do
    local path = "assets/props/" .. file
    local name = file:match("^(.*)%.png$")
    if not (name and assets.PROPS[name]) then
      add(path, "the game doesn't use it: see ART.md for the names, and source files go in art/")
    else
      props = props + 1
      local data = assets.prop(name)
      if data and not check.solid(data) then add(path, "it's empty") end
      -- The gantry is laid end to end, so it does reach.
      if data and name ~= "gantry" and check.touchesEdge(data) then add(path, "it reaches the edge of its canvas") end
    end
  end

  for path, text in pairs(assets.problems) do add(path, text) end
  table.sort(found)
  return found, cars, textures, props
end

-- Prints it all. False when there's anything wrong.
function check.run()
  local found, cars, textures, props = check.all()
  for _, line in ipairs(found) do print(line) end
  print(("%d cars, %d textures and %d props in assets/, %s"):format(cars, textures, props,
    #found == 0 and "nothing wrong" or #found .. " things to fix"))
  return #found == 0
end

return check
