local h = require("tests.harness")
local assets = require("src.assets")
local check = require("tests.art_check")
local garage = require("src.entities.garage")
local sprites = require("src.render.car_sprites")

-- A car of the game's in all but name: every real one has art that ships.
local spec = {}
for k, v in pairs(garage.byId("wedge")) do spec[k] = v end
spec.id, spec.bodyStyle = "testcar", "testcar"

-- A plain body on its canvas, at ppm pixels to the metre.
local function body(ppm, paint)
  local w = math.floor((spec.length + assets.MARGIN * 2) * ppm)
  local t = math.floor((spec.width + assets.MARGIN * 2) * ppm)
  local data = love.image.newImageData(w, t)
  local hl, hw = spec.length / 2 * ppm, spec.width / 2 * ppm
  data:mapPixel(function(x, y)
    if math.abs(x + 0.5 - w / 2) <= hl and math.abs(y + 0.5 - t / 2) <= hw then
      return paint[1], paint[2], paint[3], 1
    end
    return 0, 0, 0, 0
  end)
  return data
end

local GREY, RED = { 1, 1, 1 }, { 1, 0, 0 }

-- Runs fn with these files in the save folder, then takes them away again.
local function with(files, fn)
  local fs = love.filesystem
  local made = {}
  for path, data in pairs(files) do
    fs.createDirectory(path:match("^(.*)/"))
    assert(fs.write(path, type(data) == "string" and data or data:encode("png")))
    made[#made + 1] = path
  end
  local print_ = print
  print = function() end
  local ok, err = pcall(fn)
  print = print_
  for _, path in ipairs(made) do fs.remove(path) end
  for _, dir in ipairs({ "assets/cars/testcar", "assets/cars/nonsuch", "assets/cars", "assets/textures", "assets/props", "assets" }) do
    fs.remove(dir)
  end
  assets.reset()
  if not ok then error(err, 0) end
end

local PAINT, DETAIL = "assets/cars/testcar/paint.png", "assets/cars/testcar/detail.png"

h.describe("assets", function()
  h.it("the art that ships is all as ART.md asks", function()
    local found = check.all()
    assets.reset()
    h.assertEq(table.concat(found, "\n"), "")
  end)

  h.it("a car with no art is drawn as ever, and nothing is said", function()
    h.assertEq(assets.car(spec), nil)
    h.assertEq(next(assets.problems), nil)
  end)

  h.it("a car's two layers are used, at the size they come at", function()
    for _, ppm in ipairs({ 44, 88 }) do
      with({ [PAINT] = body(ppm, GREY), [DETAIL] = body(ppm, RED) }, function()
        local art = assets.car(spec)
        h.assertTrue(art, "used at " .. ppm)
        h.assertTrue(math.abs(art.ppm - ppm) < 0.3, "its scale")
        h.assertEq(#check.car(spec, art), 0, "nothing wrong with it")
      end)
    end
  end)

  h.it("a picture of which way it faces is used if it fits, and the car does without if not", function()
    local NORMAL = "assets/cars/testcar/normal.png"
    with({ [PAINT] = body(44, GREY), [DETAIL] = body(44, RED), [NORMAL] = body(44, GREY) }, function()
      h.assertTrue(assets.car(spec).normal)
    end)
    with({ [PAINT] = body(44, GREY), [DETAIL] = body(44, RED), [NORMAL] = body(50, GREY) }, function()
      local art = assets.car(spec)
      h.assertTrue(art and not art.normal, "the rest still used")
      h.assertTrue((assets.problems[NORMAL] or ""):find("but paint.png is", 1, true))
    end)
  end)

  h.it("every model for the garage is whole", function()
    local count = 0
    for _, car in ipairs(garage) do
      local bytes = assets.carModel(car)
      if bytes then
        count = count + 1
        h.assertEq(bytes:sub(1, 4), "SPM1")
        local corners, n = love.data.unpack("<I2I4", bytes, 5)
        h.assertEq(#bytes, 10 + corners * 10 + n * 2, car.id)
        local long, wide = 0, 0
        for i = 0, corners - 1 do
          local x, y = love.data.unpack("<i2i2", bytes, 11 + i * 10)
          long, wide = math.max(long, math.abs(x) / 1000), math.max(wide, math.abs(y) / 1000)
        end
        -- A spare wheel, a bull bar or a mirror may stick out past the body.
        local pastEnd, pastSide = long - car.length / 2, wide - car.width / 2
        h.assertTrue(pastEnd > -0.02 and pastEnd < 0.3 and pastSide > -0.02 and pastSide < 0.3, car.id .. " is its real size")
        for i = 0, n - 1 do
          h.assertTrue(love.data.unpack("<I2", bytes, 11 + corners * 10 + i * 2) < corners, car.id)
        end
      end
    end
    h.assertEq(count, #garage, "one for every car")
  end)

  h.it("fire and light come from where the model has them", function()
    for _, car in ipairs(garage) do
      h.assertTrue(assets.carPoints(car), car.id .. " has its points")
      local points = sprites.points(car)
      h.assertEq(#points.tips == 0, car.exhaust == "none", car.id)
      h.assertTrue(points.head[1][2] < 0 and points.head[2][2] > 0, car.id .. ": left, then right")
      h.assertTrue(points.tail[1][2] < 0 and points.tail[2][2] > 0, car.id .. ": left, then right")
    end
    h.assertEq(#sprites.points(garage.byId("killer_b")).tips, 2, "its two pipes in the middle")
    local corner = sprites.points(garage.byId("tofu_runner")).tips
    h.assertTrue(#corner == 1 and corner[1][2] > 0, "one pipe, on the right")
  end)

  h.it("a car with no points, or with ones that can't be used, gets the usual places", function()
    local POINTS = "assets/cars/testcar/points.json"
    local plain = {}
    for k, v in pairs(spec) do plain[k] = v end
    plain.exhaust = "corner"
    h.assertEq(#sprites.points(plain).tips, 1)
    h.assertEq(next(assets.problems), nil)
    for text, why in pairs({ ["{"] = "JSON", ["{}"] = "exhaust list", ['{"exhaust":[{}]}'] = "no place",
      ['{"exhaust":[],"headlight_left":{"at":[1,1,1]}}'] = "place and size" }) do
      with({ [POINTS] = text }, function()
        h.assertEq(#sprites.points(plain).tips, 1, why)
        h.assertTrue((assets.problems[POINTS] or ""):find(why, 1, true), why)
      end)
    end
    with({ [POINTS] = '{"exhaust":[{"at":[-1.9,0.4,0.3]}],"tail_light":{"at":[-2,0,0.7],"size":[0.1,1.5,0.1]}}' }, function()
      local points = sprites.points(plain)
      h.assertEq(points.tips[1][2], -0.4, "left is up the picture")
      h.assertTrue(math.abs(points.tail[2][2] - 0.6) < 1e-9, "a bar shines near its ends")
    end)
  end)

  h.it("art that can't be used leaves the drawn car, and says why once", function()
    local good = body(44, GREY)
    local cases = {
      { { [PAINT] = good }, DETAIL, "missing" },
      { { [PAINT] = good, [DETAIL] = body(50, RED) }, DETAIL, "but paint.png is" },
      { { [PAINT] = "not a png", [DETAIL] = good }, PAINT, "can't be read" },
      { { [PAINT] = love.image.newImageData(200, 200), [DETAIL] = love.image.newImageData(200, 200) }, PAINT, "216 x 120" },
      { { [PAINT] = body(200, GREY), [DETAIL] = body(200, RED) }, PAINT, "pixels to the metre" },
    }
    for _, case in ipairs(cases) do
      with(case[1], function()
        h.assertEq(assets.car(spec), nil)
        h.assertTrue((assets.problems[case[2]] or ""):find(case[3], 1, true), case[3])
        h.assertTrue(love.filesystem.read("asset-problems.txt"):find(case[3], 1, true), "in the save folder")
      end)
      h.assertEq(love.filesystem.getInfo("asset-problems.txt"), nil, "cleared by the next launch")
    end
  end)

  h.it("the check finds colour in the paint, and a body of the wrong size", function()
    local art = { paint = body(44, RED), detail = body(44, RED), ppm = 44 }
    h.assertTrue(table.concat(check.car(spec, art), "\n"):find("colour", 1, true))
    art.paint = body(44, GREY)
    local short = {}
    for k, v in pairs(spec) do short[k] = v end
    short.length = spec.length - 0.5
    h.assertTrue(table.concat(check.car(short, art), "\n"):find("the car is", 1, true))
  end)

  h.it("a texture of the right size takes the drawn one's place", function()
    local tree = love.image.newImageData(256, 256)
    with({ ["assets/textures/tree1.png"] = tree, ["assets/textures/tree2.png"] = love.image.newImageData(100, 100),
      ["assets/textures/smoke.png"] = love.image.newImageData(128, 128) }, function()
      h.assertEq(assets.texture("tree1"):getWidth(), 256)
      h.assertEq(assets.texture("tree2"), nil, "not a power of two")
      h.assertEq(assets.texture("smoke"), nil, "a size of its own")
      h.assertEq(assets.texture("beam"), nil, "not there")
      h.assertEq(assets.problems["assets/textures/beam.png"], nil, "which is no fault")
    end)
  end)

  h.it("a prop has to be the shape of its canvas", function()
    with({ ["assets/props/cone.png"] = love.image.newImageData(64, 40) }, function()
      h.assertEq(assets.prop("cone"), nil)
      h.assertTrue((assets.problems["assets/props/cone.png"] or ""):find("1.6 x 1.6 m", 1, true))
      h.assertEq(assets.prop("nonsuch"), nil)
    end)
    local data = assets.prop("stand")
    h.assertTrue(data:getWidth() > data:getHeight())
  end)

  h.it("the check names files the game won't use", function()
    local tree = love.image.newImageData(64, 64)
    with({ ["assets/cars/nonsuch/paint.png"] = tree, ["assets/textures/hedge.png"] = tree }, function()
      local text = table.concat((check.all()), "\n")
      h.assertTrue(text:find("assets/cars/nonsuch", 1, true))
      h.assertTrue(text:find("hedge.png", 1, true))
    end)
  end)
end)
