-- The physics bench (`make physics`): what it lets a developer tune, and that what
-- it writes back into a car file is what was tuned.
local h = require("tests.harness")
local schema = require("src.entities.vehicles.schema")
local garage = require("src.entities.garage")
local dynamics = require("src.sim.dynamics")
local engine = require("src.sim.engine")
local carfile = require("tests.physics_file")

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

local function read(id)
  local f = assert(io.open("src/entities/vehicles/" .. id .. ".lua", "r"))
  local text = f:read("*a")
  f:close()
  return text
end

h.describe("physics bench", function()
  h.it("tunes every section of a car file but its looks, the sound's fields too", function()
    local bench = require("tests.physics_bench")
    local names = {}
    for _, p in ipairs(bench.pages()) do names[p.name] = p end
    for _, section in ipairs(schema.SECTIONS) do
      h.assertEq(names[section.name:upper()] ~= nil, section.name ~= "looks", section.name)
    end
    local labels = {}
    for _, row in ipairs(names.ENGINE.rows) do labels[row.label] = true end
    h.assertTrue(labels["note  (sound)"], "the engine's note is there")
    h.assertTrue(labels.peakTorque, "and its torque")
    h.assertTrue(names.CORE and names["ENGINE CORE"] and names.TIER, "and the tier and the constants")
  end)

  h.it("has the model's constants in dynamics.K and engine.K", function()
    for _, k in ipairs({ "DRIFT_ENTRY", "AUTO_LIFT_FROM", "SPEED_GRIP_REAR", "BREAK_ENTER", "ASPHALT_ROLL" }) do
      h.assertEq(type(dynamics.K[k]), "number", k)
    end
    for _, k in ipairs({ "REV_RISE", "SPOOL_LOW", "ENGINE_BRAKE", "IDLE_SHARE" }) do
      h.assertEq(type(engine.K[k]), "number", k)
    end
    h.assertEq(engine.K.FLYWHEEL.stock, 1)
  end)

  h.it("writes changes into every car's file and reads back as tuned", function()
    for _, spec in ipairs(garage) do
      local stored = require("src.entities.vehicles." .. spec.id)
      local edited = copy(stored)
      edited.chassis.mass = edited.chassis.mass + 12.5
      edited.suspension = edited.suspension or {}
      edited.suspension.rollBalance = 0.51
      edited.steering = edited.steering or {}
      edited.steering.lock = 37
      edited.brakes = edited.brakes or {}
      edited.brakes.bias = 0.6
      edited.drivetrain = edited.drivetrain or {}
      edited.drivetrain.finalDrive = 3.9
      edited.drivetrain.wheelInertia = 1.5
      if spec.id == "boxer" then edited.drivetrain.centreTorque = 1100 end
      if spec.id == "4wd_monster" then
        edited.drivetrain.centreTorque = 900
        edited.drivetrain.vectorStrength = 0.6
      end
      local out, why = carfile.patch(read(spec.id), stored, edited)
      h.assertTrue(out ~= nil, spec.id .. ": " .. tostring(why))
      local data = (loadstring or load)(out)()
      h.assertEq(data.chassis.mass, edited.chassis.mass, spec.id)
      h.assertEq(data.steering.lock, 37, spec.id)
      h.assertTrue(carfile.same(data.drivetrain, edited.drivetrain), spec.id .. " drivetrain")
      -- What wasn't touched stays as it was.
      h.assertTrue(carfile.same(data.looks, stored.looks), spec.id .. " looks")
    end
  end)

  h.it("leaves a file alone when nothing changed", function()
    local stored = require("src.entities.vehicles.rocket")
    local text = read("rocket")
    h.assertEq(carfile.patch(text, stored, copy(stored)), text)
  end)

  h.it("won't write a car the schema turns down", function()
    local stored = require("src.entities.vehicles.hot_hatch")
    local edited = copy(stored)
    edited.drivetrain.gears = { 2, 3 }
    local out, why = carfile.patch(read("hot_hatch"), stored, edited)
    h.assertEq(out, nil)
    h.assertTrue(why:find("gear", 1, true) ~= nil, why)
  end)
end)
