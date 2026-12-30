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
    rejects(minimal({ engine = { aspiration = "turbo", turbos = 3 } }), "engine.turbos")
    rejects(minimal({ engine = { cylinders = 5.5 } }), "engine.cylinders")
    rejects(minimal({ engine = { type = "w" } }), "engine.type")
    rejects(minimal({ engine = { race = "yes" } }), "engine.race")
    rejects(minimal({ looks = { exhaust = "triple" } }), "looks.exhaust")
  end)

  h.it("give a car one pipe each side unless told, and an electric one none", function()
    h.assertEq(schema.define(minimal()).exhaust, "split")
    h.assertEq(schema.define(minimal({ looks = { exhaust = "quad" } })).exhaust, "quad")
    local electric = minimal({ engine = { type = "electric" } })
    h.assertEq(schema.define(electric).exhaust, "none")
    local sprites = require("src.render.car_sprites")
    local pipes = { none = 0, center = 1, corner = 1, split = 2, quad = 4 }
    for _, layout in ipairs(schema.EXHAUSTS) do
      h.assertEq(#sprites.EXHAUST_TIPS[layout], pipes[layout], layout .. " pipes")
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
    local motor = schema.define(minimal({ engine = { type = "electric" } }))
    h.assertTrue(motor.motor and motor.cylinders == 0 and motor.turbos == 0, "a motor")
    rejects(minimal({ engine = { type = "electric", cylinders = 4 } }), "engine.cylinders")
    rejects(minimal({ engine = { type = "electric", aspiration = "turbo" } }), "engine.aspiration")
    h.assertTrue(schema.define(minimal({ engine = { type = "electric", speaker = true } })).speaker, "speakers")
    rejects(minimal({ engine = { type = "inline", cylinders = 4, speaker = true } }), "engine.speaker")
    rejects(minimal({ engine = { type = "inline", cylinders = 2 } }), "engine.cylinders")
    rejects(minimal({ engine = { type = "inline", cylinders = 8 } }), "engine.cylinders")
    rejects(minimal({ engine = { type = "flat", cylinders = 5 } }), "engine.cylinders")
    h.assertEq(schema.define(minimal({ engine = { type = "rotary", cylinders = 2 } })).cylinders, 2, "two rotors")
  end)

  h.it("only take a turbo's settings with a turbo, and a crank with a V8", function()
    rejects(minimal({ engine = { turboSize = 0.5 } }), "engine.turboSize")
    rejects(minimal({ engine = { aspiration = "supercharged", turbos = 2 } }), "engine.turbos")
    rejects(minimal({ engine = { aspiration = "turbo", sequential = true } }), "engine.sequential")
    rejects(minimal({ engine = { boostBar = 1 } }), "engine.boostBar")
    rejects(minimal({ engine = { type = "electric", boostBar = 1 } }), "engine.boostBar")
    h.assertEq(schema.define(minimal({ engine = { aspiration = "supercharged", boostBar = 0.8 } })).boostBar, 0.8)
    h.assertEq(schema.define(minimal({ engine = { aspiration = "turbo" } })).boostBar, nil, "left out, the gauge guesses")
    rejects(minimal({ engine = { type = "v", cylinders = 6, crank = "flat" } }), "engine.crank")
    local twin = schema.define(minimal({ engine = { aspiration = "twincharged", turbos = 2, sequential = true } }))
    h.assertTrue(twin.supercharged and twin.turbos == 2 and twin.sequential and twin.spool > 0, "twincharged")
    local na = schema.define(minimal())
    h.assertTrue(na.turbos == 0 and not na.supercharged and na.spool == 0, "no turbo, no lag")
  end)

  h.it("work the engine out from how it's built", function()
    local function car(e) return schema.define(minimal({ engine = e })) end
    local small, big = car({ aspiration = "turbo", turboSize = 0 }), car({ aspiration = "turbo", turboSize = 1 })
    h.assertTrue(big.spool > small.spool, "a bigger turbo lags more")
    h.assertTrue(big.torqueCurve[3][1] > small.torqueCurve[3][1], "and makes its boost later in the revs")
    h.assertTrue(car({ displacement = 6 }).engineBrake > car({ displacement = 2 }).engineBrake, "bigger engines brake harder")
    h.assertTrue(car({ race = true }).engineBrake < car({}).engineBrake, "race engines spin freely")
    h.assertTrue(car({ race = true }).idleRpm > car({}).idleRpm, "and idle high")
    h.assertEq(car({ type = "electric" }).idleRpm, 0, "a motor doesn't tick over")
    local sc, na = car({ aspiration = "supercharged" }), car({})
    h.assertTrue(sc.torqueCurve[1][2] > na.torqueCurve[1][2], "a supercharger fills the low end")
  end)

  h.it("take tyres from a compound, which a file can trim", function()
    local street = schema.define(minimal())
    h.assertEq(street.grip, schema.TYRES.street.grip, "street by default")
    local off = schema.define(minimal({ tyres = { compound = "offroad" } }))
    h.assertTrue(off.looseGrip > 1 and off.looseDrag < 1, "off-road tyres bite on grass")
    local trimmed = schema.define(minimal({ tyres = { compound = "slick", rearGrip = 1.35 } }))
    h.assertEq(trimmed.frontGrip, schema.TYRES.slick.grip, "the compound's front")
    h.assertEq(trimmed.rearGrip, 1.35, "its own rear")
    h.assertEq(trimmed.frontPeakSlip, schema.TYRES.slick.peakSlip, "the compound's peak")
    rejects(minimal({ tyres = { compound = "rain" } }), "tyres.compound")
    for _, name in ipairs(schema.COMPOUNDS) do h.assertTrue(schema.TYRES[name] ~= nil, name) end
  end)

  h.it("size the handbrake and boost to the car's weight", function()
    local light = schema.define(minimal({ chassis = { mass = 700 } }))
    local heavy = schema.define(minimal({ chassis = { mass = 2800 } }))
    h.assertNear(heavy.handbrakeForce / light.handbrakeForce, 4, 1e-9, "handbrake")
    h.assertNear(heavy.boostForce / light.boostForce, 4, 1e-9, "boost")
  end)

  h.it("take a player's tune the way the file would take it", function()
    local stock = garage.byId("apex")
    local tuned = garage.tuned("apex", { drivetrain = { finalDrive = 3.7 }, suspension = { rollBalance = 0.6 },
      engine = { turboSize = 0.2 } })
    h.assertEq(tuned.id, "apex")
    h.assertEq(tuned.finalDrive, 3.7)
    h.assertTrue(dynamics.gearingTopSpeed(tuned) > dynamics.gearingTopSpeed(stock), "taller gearing")
    h.assertTrue(tuned.spool < stock.spool, "a smaller turbo lags less, worked out again")
    h.assertEq(tuned.mass, stock.mass, "the rest stays")
    h.assertTrue(garage.tuned("apex") == stock, "no tune, the stock car")
    -- Tyres: the car's own stagger moves with the compound.
    local slicks = garage.tuned("apex", { tyres = { compound = "slick" } })
    h.assertNear(slicks.rearGrip / slicks.frontGrip, stock.rearGrip / stock.frontGrip, 1e-9, "same stagger")
    h.assertTrue(slicks.frontGrip > stock.frontGrip, "more grip")
    local dirt = garage.tuned("hot_hatch", { tyres = { compound = "offroad" } })
    h.assertEq(dirt.looseGrip, schema.TYRES.offroad.looseGrip, "off-road tyres off the road")
    -- And a tuned car drives.
    local c, vx = dynamics.new(tuned, "arcade"), 0
    for _ = 1, 240 do
      local fx = dynamics.step(c, { throttle = 1, brake = 0, steer = 0 }, vx, 0, 0, 1 / 120)
      vx = vx + fx / tuned.mass / 120
    end
    h.assertTrue(vx > 5, "pulls away: " .. vx)
  end)

  h.it("only tune what can be tuned, within the file's ranges", function()
    local data = require("src.entities.vehicles.apex")
    local function bad(tune, needle)
      local ok, err = pcall(schema.define, data, tune)
      h.assertTrue(not ok and tostring(err):find(needle, 1, true) ~= nil, needle .. ": " .. tostring(err))
    end
    bad({ chassis = { mass = 500 } }, "tune.chassis")
    bad({ engine = { peakTorque = 900 } }, "tune.engine.peakTorque")
    bad({ drivetrain = { finalDrive = 40 } }, "drivetrain.finalDrive")
    bad({ engine = { turboSize = 2 } }, "engine.turboSize")
    bad({ drivetrain = { gears = { 3, 3.2 } } }, "gear 2")
    local ok = pcall(schema.define, require("src.entities.vehicles.wedge"), { engine = { turboSize = 0.5 } })
    h.assertTrue(not ok, "no turbo to tune on an engine without one")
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
    h.assertEq(#garage, 24)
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

h.describe("engine character fields", function()
  local function engineCar(fields)
    local e = { type = "inline", cylinders = 4, displacement = 2, peakTorque = 300, redline = 7000 }
    for k, v in pairs(fields) do e[k] = v end
    return minimal({ engine = e })
  end

  h.it("turbo noises need a turbo, and a cam switch needs an engine without one", function()
    for _, k in ipairs({ "whistle", "blowoff", "antilag" }) do
      local value = k == "whistle" and 0.8 or k == "blowoff" and "none" or true
      h.assertTrue((failure(engineCar({ [k] = value })) or ""):find("engine." .. k, 1, true) ~= nil, k)
      h.assertEq(failure(engineCar({ [k] = value, aspiration = "turbo" })), nil, k .. " on a turbo")
    end
    h.assertTrue((failure(engineCar({ cam = "switch", aspiration = "turbo" })) or ""):find("engine.cam", 1, true) ~= nil)
    h.assertEq(failure(engineCar({ cam = "switch" })), nil)
  end)

  h.it("a motor has no character of its own to give, unless it plays an engine", function()
    local motor = minimal({ engine = { type = "electric", note = "howl", peakTorque = 500, redline = 12000 } })
    h.assertTrue((failure(motor) or ""):find("engine.note", 1, true) ~= nil)
    local quiet = minimal({ engine = { type = "electric", crackle = 0.5, peakTorque = 500, redline = 12000 } })
    h.assertTrue((failure(quiet) or ""):find("speaker", 1, true) ~= nil)
    local speaker = minimal({ engine = { type = "electric", speaker = true, crackle = 0.5, peakTorque = 500, redline = 7000 } })
    h.assertEq(failure(speaker), nil)
  end)

  h.it("a rotary has no headers or cams to change", function()
    local rotary = { type = "rotary", cylinders = 2, displacement = 1.3, peakTorque = 300, redline = 8500 }
    for _, field in ipairs({ { "headers", "unequal" }, { "cam", "switch" } }) do
      local e = {}
      for k, v in pairs(rotary) do e[k] = v end
      e[field[1]] = field[2]
      h.assertTrue((failure(minimal({ engine = e })) or ""):find("engine." .. field[1], 1, true) ~= nil, field[1])
    end
  end)
end)
