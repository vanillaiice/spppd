-- Driving modes: the game's profiles and each car's own ECU map on top
-- (src/sim/modes.lua, src/sim/ecu.lua).
local h = require("tests.harness")
local schema = require("src.entities.vehicles.schema")
local garage = require("src.entities.garage")
local dynamics = require("src.sim.dynamics")
local modes = require("src.sim.modes")
local body = require("tests.free_body")
local DT = require("src.config").PHYSICS_DT

local function car(ecu)
  return { id = "ecu_car", name = "ECU CAR", class = "exotic", ecu = ecu }
end

local function rejects(data, needle)
  local ok, err = pcall(schema.define, data)
  h.assertTrue(not ok, needle .. ": should be rejected")
  h.assertTrue(tostring(err):find(needle, 1, true) ~= nil, "error should mention " .. needle .. ", got: " .. tostring(err))
end

h.describe("ECU maps", function()
  h.it("every car picks a preset, and a car file may change any value on any mode", function()
    for _, spec in ipairs(garage) do
      h.assertTrue(modes.PRESETS[modes.preset(spec)] ~= nil, spec.name)
    end
    local spec = schema.define(car({ preset = "nanny", sport = { escSlide = 9, blip = true }, sim = { throttle = "soft" } }))
    local sport, sim = modes.resolve(spec, "sport"), modes.resolve(spec, "sim")
    h.assertNear(sport.escSlide, math.rad(9), 1e-9, "its own")
    h.assertEq(sport.tc, modes.PRESETS.nanny.sport.tc, "the preset's")
    h.assertEq(sport.downshift, 0, "a blip takes the downshift's drag away")
    h.assertEq(sim.throttleMap, modes.THROTTLE.soft)
    h.assertEq(sport.grip, modes.PROFILES.sport.grip, "the game's rules come from the mode")
  end)

  h.it("turn away a map with a mistake, naming it", function()
    rejects(car({ preset = "comfy" }), "ecu.preset")
    rejects(car({ track = {} }), "ecu.track")
    rejects(car({ arcade = { grip = 2 } }), "ecu.arcade.grip")
    rejects(car({ sim = { tc = 3 } }), "ecu.sim.tc")
    rejects(car({ sport = { throttle = "wild" } }), "ecu.sport.throttle")
    rejects(car({ sport = { blip = 1 } }), "ecu.sport.blip")
  end)

  h.it("give a car without one a map by its drive, layout and power", function()
    local function preset(extra)
      local data = car(nil)
      for k, v in pairs(extra) do data[k] = v end
      return modes.preset(schema.define(data))
    end
    h.assertEq(preset({ drivetrain = { drive = "FWD" } }), "nanny")
    h.assertEq(preset({ drivetrain = { drive = "AWD" } }), "nanny")
    h.assertEq(preset({ drivetrain = { drive = "RWD" }, engine = { peakTorque = 300 } }), "road")
    h.assertEq(preset({ drivetrain = { drive = "RWD" }, chassis = { layout = "mid" } }), "sharp")
    h.assertEq(preset({ class = "formula" }), "race")
  end)

  h.it("switch traction and stability control off on sim, and keep a road car's ABS", function()
    for _, spec in ipairs(garage) do
      local sim = modes.resolve(spec, "sim")
      h.assertEq(sim.tc, 0, spec.name)
      h.assertEq(sim.esc, 0, spec.name)
      h.assertEq(sim.abs, spec.class == "formula" and 0 or 1, spec.name .. " ABS")
      h.assertTrue(sim.steer > 0, spec.name .. " steering held near the peak")
    end
  end)

  h.it("let a sharp car's tail out further than a nanny's before catching it", function()
    for _, mode in ipairs({ "arcade", "sport" }) do
      h.assertTrue(modes.resolve(garage.byId("screamer"), mode).escSlide
        > modes.resolve(garage.byId("hot_hatch"), mode).escSlide, mode)
    end
  end)

  -- FULL's esc is past 1, and its cut used to go past closed: floored in a slide,
  -- the engine drove the wheels backwards.
  h.it("cut the gas in a slide, never into reverse", function()
    for _, id in ipairs({ "rocket", "4wd_monster", "hot_hatch" }) do
      local s = body.sim(garage.byId(id), "full")
      s.vx, s.c.gear = 30, 3
      local gas = body.input({ throttle = 1, ai = true })
      for _ = 1, 0.5 / DT do s:step(gas) end
      h.assertTrue(s.c.inputTorque > 0, id .. " pulls in a straight line")
      local slide = math.rad(25)
      s.vx, s.vy, s.r = 30 * math.cos(slide), 30 * math.sin(slide), 0
      s:step(gas)
      h.assertEq(s.c.escActive > 0, true, id .. " stability control")
      -- Closed, the engine only brakes the car, as on any lift.
      local lift = -s.c.spec.engineBrake * s.c.spec.gears[s.c.gear] * s.c.spec.finalDrive
      h.assertBetween(s.c.inputTorque, lift, 0, id .. " wheel torque")
    end
  end)

  -- It used to put its own push, next to nothing on these maps, in place of the
  -- turn help's, so a car running a little wide lost the help mid-corner.
  h.it("leave the turn help on a car that runs wide", function()
    local ecu = require("src.sim.ecu")
    for _, id in ipairs({ "zapper", "big_bull", "rocket" }) do
      local s = body.sim(garage.byId(id), "sport")
      s:step(body.input())
      s.c.slideAngle = 0
      for _, side in ipairs({ 1, -1 }) do
        local help = side * 2500
        local moment = ecu.stability(s.c, help, 1, side * 1, side * -0.4, 0, 0, 0)
        h.assertTrue(moment * side >= 2500, id .. " kept " .. moment)
        -- And turning too much, it still pushes back.
        h.assertTrue(ecu.stability(s.c, 0, 1, side * 0.5, side * 0.6, 0, 0, 0) * side < 0, id .. " catches a spin")
      end
    end
  end)

  h.it("leave the AI on its mode's own map, and give AUTO GAS the car's", function()
    local spec = garage.byId("screamer")
    local s = body.sim(spec, "arcade")
    s:step(body.input({ ai = true }))
    h.assertTrue(s.c.assist.ai, "the AI's map")
    h.assertEq(s.c.assist.tc, modes.PROFILES.arcade.tc)
    h.assertEq(s.c.assist.escSlide, nil, "the mode's catch")
    s:step(body.input({ autoGas = true }))
    h.assertTrue(not s.c.assist.ai, "back on the car's map for a person")
    h.assertEq(s.c.assist, modes.resolve(spec, "arcade"))
  end)

  h.it("map a person's part pedal, never the AI's or AUTO GAS's", function()
    local function pull(spec, mode, flags)
      local s = body.sim(spec, mode)
      s.vx = 20
      local i = { throttle = 0.4 }
      for k, v in pairs(flags or {}) do i[k] = v end
      for _ = 1, 0.5 / DT do s:step(body.input(i)) end
      return s.vx
    end
    local spec = garage.byId("rocket")
    h.assertTrue(modes.resolve(spec, "sim").throttleMap < 1, "a sharp map on sim")
    local linear = {}
    for k, v in pairs(spec) do linear[k] = v end
    linear.ecu = { sim = { throttle = "linear" } }
    h.assertTrue(pull(spec, "sim") > pull(linear, "sim") + 0.05, "sharp gives more at part pedal")
    local ai = body.sim(spec, "sim")
    h.assertEq(require("src.sim.ecu").throttle(ai.c, { ai = true }, 0.4), 0.4, "the AI's pedal as it is")
    h.assertEq(require("src.sim.ecu").throttle(ai.c, { autoGas = true }, 0.4), 0.4, "AUTO GAS's as it is")
  end)

  h.it("share one resolved map between cars of the same kind on the same mode", function()
    local spec = garage.byId("tofu_runner")
    h.assertEq(dynamics.new(spec, "sport").assist, dynamics.new(spec, "sport").assist)
    h.assertEq(dynamics.new(spec, "nonsense").assist.mode, "arcade", "an unknown mode is arcade")
  end)
end)
