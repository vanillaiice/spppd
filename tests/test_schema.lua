-- Car files: plain data, checked, and turned into the spec the game drives.
local h = require("tests.harness")
local schema = require("src.entities.vehicles.schema")
local garage = require("src.entities.garage")
local dynamics = require("src.sim.dynamics")
local sprites = require("src.render.car_sprites")

local function minimal(extra)
  local car = { id = "test_car", name = "TEST CAR", class = "exotic" }
  for k, v in pairs(extra or {}) do car[k] = v end
  return car
end

-- The error a bad car file gives, or nil if it's accepted.
local function failure(car)
  local ok, err = pcall(schema.define, car)
  if ok then return nil end
  return tostring(err)
end

local function rejects(car, needle, message)
  local err = failure(car)
  h.assertTrue(err ~= nil, (message or needle) .. ": should be rejected")
  h.assertTrue(err:find(needle, 1, true) ~= nil, "error should mention " .. needle .. ", got: " .. err)
end

h.describe("car files", function()
  h.it("need only an id, a name and a class to make a car that drives", function()
    local spec = schema.define(minimal())
    h.assertEq(spec.mass, 1400)
    h.assertEq(spec.bodyStyle, "4wd_monster")
    h.assertNear(spec.steerLock, math.rad(34), 1e-12, "lock given in degrees, kept in radians")
    h.assertTrue(spec.inertia > 0 and spec.brakeForce > 0, "derived numbers worked out")
    local c = dynamics.new(spec, "arcade")
    local vx = 0
    for _ = 1, 240 do
      local fx = dynamics.step(c, { throttle = 1, brake = 0, steer = 0 }, vx, 0, 0, 1 / 120)
      vx = vx + fx / spec.mass / 120
    end
    h.assertTrue(vx > 5, "pulls away: " .. vx)
  end)

  h.it("name the car and the field when something's wrong", function()
    rejects(minimal({ chassis = { mass = "heavy" } }), "chassis.mass")
    rejects(minimal({ chassis = { mass = 50 } }), "\"test_car\"")
    rejects(minimal({ chassis = { weightFront = 0.9 } }), "chassis.weightFront")
  end)

  h.it("catch typos in fields and sections", function()
    rejects(minimal({ chassis = { mas = 1200 } }), "chassis.mas")
    rejects(minimal({ engin = { redline = 8000 } }), "engin")
  end)

  h.it("only take the choices there are", function()
    rejects(minimal({ drivetrain = { drive = "4WD" } }), "drivetrain.drive")
    rejects(minimal({ class = "spaceship" }), "class")
    rejects(minimal({ class = false }), "class")
    rejects(minimal({ looks = { body = "spaceship" } }), "looks.body")
    rejects(minimal({ sound = { turbos = 3 } }), "sound.turbos")
    rejects(minimal({ sound = { cylinders = 5.5 } }), "sound.cylinders")
    rejects(minimal({ sound = { rotary = "yes" } }), "sound.rotary")
    rejects(minimal({ looks = { exhaust = "triple" } }), "looks.exhaust")
  end)

  h.it("give a car one pipe each side unless told, and an electric one none", function()
    h.assertEq(schema.define(minimal()).exhaust, "split")
    h.assertEq(schema.define(minimal({ looks = { exhaust = "quad" } })).exhaust, "quad")
    local electric = minimal({ engine = { curve = "motor" }, sound = { cylinders = 0 } })
    h.assertEq(schema.define(electric).exhaust, "none")
    local car_view = require("src.render.car_view")
    local pipes = { none = 0, center = 1, corner = 1, split = 2, quad = 4 }
    for _, layout in ipairs(schema.EXHAUSTS) do
      h.assertEq(#car_view.EXHAUST_TIPS[layout], pipes[layout], layout .. " pipes")
    end
    for _, spec in ipairs(garage) do
      h.assertEq(spec.exhaust == "none", spec.cylinders == 0, spec.name .. ": no pipes exactly when electric")
    end
  end)

  h.it("want gears that get taller", function()
    rejects(minimal({ drivetrain = { gears = { 3, 2, 2.5 } } }), "gear 3")
    rejects(minimal({ drivetrain = { gears = {} } }), "drivetrain.gears")
  end)

  h.it("want a usable id, name and colour", function()
    rejects(minimal({ id = "has space" }), "id")
    rejects(minimal({ id = 7 }), "id")
    rejects(minimal({ name = "" }), "name")
    rejects(minimal({ looks = { color = { 1, 2, 0 } } }), "looks.color")
  end)

  h.it("give an electric motor no cylinders, and a piston engine some", function()
    rejects(minimal({ engine = { curve = "motor" } }), "engine.curve")
    rejects(minimal({ sound = { cylinders = 0 } }), "engine.curve")
    h.assertTrue(schema.define(minimal({ engine = { curve = "motor" }, sound = { cylinders = 0 } })).motor, "a motor")
  end)

  h.it("list every problem at once", function()
    local errors = schema.check(minimal({ chassis = { mass = -1 }, tyres = { grip = 9 } }))
    h.assertEq(#errors, 2)
  end)

  h.it("don't share tables between cars", function()
    local a, b = schema.define(minimal()), schema.define(minimal({ id = "other" }))
    h.assertTrue(a.gears ~= b.gears and a.color ~= b.color, "own copies")
  end)

  h.it("have a template that lists every field at its default", function()
    local template = require("src.entities.vehicles._template")
    local spec, plain = schema.define(template), schema.define({ id = "template", name = "TEMPLATE", class = "exotic" })
    for k, v in pairs(plain) do
      if type(v) == "table" then
        for i, x in ipairs(v) do h.assertEq(spec[k][i], x, k .. "[" .. i .. "]") end
      elseif k ~= "blurb" then
        h.assertEq(spec[k], v, k)
      end
    end
    -- Every field is in it, at least as a comment.
    local text = love.filesystem.read("src/entities/vehicles/_template.lua")
    for _, section in ipairs(schema.SECTIONS) do
      for _, f in ipairs(section.fields) do
        h.assertTrue(text:find(f[1] .. " =", 1, true) ~= nil, section.name .. "." .. f[1] .. " is in the template")
      end
    end
  end)

  h.it("can only name bodies the renderer can draw", function()
    for _, body in ipairs(schema.BODIES) do
      h.assertTrue(sprites.hasStyle(body), body .. " has a drawing")
    end
  end)

  h.it("are all in the garage, and every one is valid", function()
    h.assertEq(#garage, 15)
    for _, spec in ipairs(garage) do
      h.assertTrue(type(spec.id) == "string" and spec.mass > 0, spec.name)
    end
  end)

  h.it("are plain data: no code, so they can come from players one day", function()
    for _, spec in ipairs(garage) do
      local path = "src/entities/vehicles/" .. spec.id .. ".lua"
      local text = love.filesystem.read(path)
      h.assertTrue(text ~= nil, path)
      h.assertTrue(not text:find("require", 1, true) and not text:find("math%.") and not text:find("function", 1, true),
        path .. " should be data only")
    end
  end)
end)
