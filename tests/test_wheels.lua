local h = require("tests.harness")
local body = require("tests.free_body")
local dynamics = require("src.sim.dynamics")
local garage = require("src.entities.garage")
local schema = require("src.entities.vehicles.schema")
local dt = require("src.config").PHYSICS_DT
local abs = math.abs
local gas, brake, coast = body.input({ throttle = 1 }), body.input({ brake = 1 }), body.input()

local function variant(id, fields)
  local spec = {}
  for key, value in pairs(garage.byId(id)) do spec[key] = value end
  for key, value in pairs(fields) do spec[key] = value end
  return spec
end

local function drive(s, ticks, input)
  for i = 1, ticks do s:step(input) end
end

h.describe("car files", function()
  h.it("resolve AWD hardware before applying independent player settings", function()
    local stock = garage.byId("boxer")
    local setup = { drivetrain = { awdFront = stock.centreMin } }
    local a = garage.tuned("boxer", setup)
    setup.drivetrain.awdFront = stock.centreMax
    local b = garage.tuned("boxer", setup)
    h.assertEq(a.awdFront, stock.centreMin)
    h.assertEq(a.tune.drivetrain.awdFront, stock.centreMin)
    h.assertEq(b.awdFront, stock.centreMax)
    local evo = garage.byId("4wd_monster")
    h.assertEq(garage.tuned("4wd_monster", { drivetrain = { vectorStrength = 0 } }).vectorStrength, 0)
    h.assertEq(garage.tuned("4wd_monster", {}).vectorStrength, evo.vectorStrength)
    h.assertEq(garage.tuned("boxer").awdFront, 0.41)
    h.assertEq(garage.tuned("samurai", {}).centreTorque, 0)
    local function rejected(id, field, value)
      local ok, why = pcall(garage.tuned, id, { drivetrain = { [field] = value } })
      h.assertTrue(not ok and why:find(field, 1, true), field)
    end
    rejected("boxer", "awdFront", stock.centreMin - 0.01)
    rejected("boxer", "awdFront", stock.centreMax + 0.01)
    rejected("4wd_monster", "vectorStrength", evo.vectorStrength + 0.01)
    rejected("boxer", "vectorStrength", 0.1)
    rejected("boxer", "wheelInertia", 2)
    rejected("boxer", "centreTorque", 200)
    rejected("4wd_monster", "vectorTorque", 200)
    rejected("samurai", "vectorStrength", 0.1)
    rejected("samurai", "awdFront", 0.5)
    for _, d in ipairs({
      { drive = "RWD", centreTorque = 500 }, { drive = "FWD", vectorTorque = 100 },
      { drive = "AWD", vectorStrength = 0.1 }, { drive = "AWD", diff = "locked", vectorTorque = 200 },
      { wheelInertia = 0 },
    }) do
      local data = { id = "trial", name = "TRIAL", class = "awd", drivetrain = d }
      h.assertTrue(#schema.check(data) > 0)
    end
  end)
end)

h.describe("dynamics wheels", function()
  h.it("start rolling in either direction and reset after a powered turn", function()
    local c = dynamics.new(garage.byId("boxer"), "sim")
    for _, v in ipairs({ 0, 10, -10 }) do
      dynamics.resetWheels(c)
      dynamics.step(c, coast, v, 0, 0, dt)
      h.assertNear(c.wheels[1].omega * c.spec.wheelRadius, v, 0.05)
      h.assertNear(c.wheels[1].slipRatio, 0, 0.005)
    end
    dynamics.step(c, body.input({ throttle = 0.4, steer = 0.1 }), 10, 0, 0, dt)
    dynamics.resetWheels(c)
    h.assertEq(c.frontShare, c.spec.awdFront)
    h.assertEq(c.vectorTransfer, 0)
    for i = 1, 240 do
      local fx = dynamics.step(c, coast, 0, 0, 0, dt)
      h.assertEq(fx, 0)
      h.assertEq(c.wheels[1].omega, 0)
    end
  end)

  h.it("brake to rest without reversal, lock on Sim and roll again after release", function()
    for _, tier in ipairs({ "sim", "sport", "full", "arcade" }) do
      local s = body.sim(garage.byId("rocket"), tier)
      s.vx = 25
      local lock, absHit = false, false
      for i = 1, 480 do
        s:step(brake)
        if s.c.reverse then break end
        h.assertTrue(s.vx >= -1e-7, tier)
        absHit = absHit or s.c.absActive > 0
        for _, w in ipairs(s.c.wheels) do
          h.assertTrue(w.omega >= -1e-7, tier)
          if s.vx > 5 and w.omega == 0 then lock = true end
        end
      end
      h.assertTrue(s.c.reverse)
      -- Every mode keeps a road car's ABS; only a racing car has none on SIM.
      h.assertEq(lock, false, tier)
      h.assertEq(absHit, true, tier)
    end
    local s = body.sim(garage.byId("open_wheeler"), "sim")
    s.vx = 25
    local lock = false
    for _ = 1, 480 do
      s:step(brake)
      if s.c.reverse then break end
      for _, w in ipairs(s.c.wheels) do if s.vx > 5 and w.omega == 0 then lock = true end end
    end
    h.assertTrue(lock, "a racing car locks on SIM")
    local s = body.sim(garage.byId("rocket"), "sim")
    s.vx = 20
    drive(s, 25, body.input({ handbrake = true }))
    h.assertEq(s.c.wheels[3].omega, 0)
    drive(s, 60, coast)
    h.assertNear(s.c.wheels[3].slipRatio, 0, 0.03)
  end)

  h.it("balance wheel torque with contact force through power, braking and coast", function()
    for _, id in ipairs({ "hot_hatch", "rocket", "4wd_monster", "baja_beast", "cyber", "boxer" }) do
      local spec = garage.byId(id)
      local s = body.sim(spec, "sport")
      local before = {}
      for tick = 1, 720 do
        for i, w in ipairs(s.c.wheels) do before[i] = w.omega end
        s:step(tick <= 600 and gas or tick <= 660 and brake or coast)
        for i, w in ipairs(s.c.wheels) do
          local torque = w.driveTorque + w.tcTorque + w.brakeTorque - w.fx * spec.wheelRadius
          h.assertNear(w.inertia * (w.omega - before[i]) / dt, torque, 1e-5, id)
          h.assertTrue(abs(w.omega) < 1000 and abs(w.slipRatio) <= 2)
        end
      end
    end
  end)

  h.it("keep the original realistic straight-line performance envelope (the AI's FULL)", function()
    -- Five seconds at full throttle, followed separately by a 100 km/h stop
    -- (shorter since each car got its own brake bias).
    for _, row in ipairs({
      { "hot_hatch", 29.60, 28.8 }, { "rocket", 39.89, 27.9 },
      { "4wd_monster", 36.72, 28.7 }, { "samurai", 33.33, 31.0 },
      { "cyber", 46.79, 28.8 }, { "boxer", 35.63, 29.1 },
    }) do
      local spec = garage.byId(row[1])
      local s = body.sim(spec, "full")
      drive(s, 600, gas)
      h.assertNear(s.vx, row[2], row[2] * 0.05, spec.id)
      s = body.sim(spec, "full")
      s.vx = 100 / 3.6
      for tick = 1, 600 do
        s:step(brake)
        if s.vx < 0.05 then break end
      end
      h.assertNear(s.x, row[3], row[3] * 0.05, spec.id)
    end
  end)

  h.it("load the engine again on returning from gravel", function()
    local s = body.sim(garage.byId("boxer"), "sim")
    s.vx = 8
    local light = body.input({ throttle = 0.2 })
    drive(s, 60, light)
    local rolling = s.c.rpm
    for _, w in ipairs(s.c.wheels) do w.surface = "gravel" end
    local peak = 0
      for tick = 1, 60 do
        s:step(gas)
        if abs(s.r) > abs(peak) then peak = s.r end
      end
    local spinning = s.c.rpm
    h.assertTrue(s.c.wheels[3].slipRatio > 0.2 and spinning > rolling + 1500)
    for _, w in ipairs(s.c.wheels) do w.surface = "asphalt" end
    drive(s, 60, light)
    h.assertTrue(s.c.rpm < spinning - 1000)
    h.assertNear(s.c.wheels[3].slipRatio, 0, 0.02)
    h.assertNear(s.c.frontShare, s.c.spec.awdFront, 1e-6)
  end)

  h.it("mirror split grip and distinguish independent, limited-slip and locked shafts", function()
    local function split(diff, side)
      local s = body.sim(variant("rocket", { diff = diff }), "sim")
      local w = s.c.wheels
      w[side].surface, w[side + 2].surface = "grass", "grass"
      local peak = 0
      for tick = 1, 60 do
        s:step(gas)
        if abs(s.r) > abs(peak) then peak = s.r end
      end
      return peak, abs(w[3].omega - w[4].omega), abs(w[3].fx - w[4].fx)
    end
    local left, open, force = split("open", 1)
    local right = split("open", 2)
    local _, lsd = split("lsd", 1)
    local _, locked, scrub = split("locked", 1)
    h.assertNear(left, -right, 1e-6)
    h.assertTrue(abs(left) > 0.01 and force > 100)
    h.assertTrue(open > lsd and lsd > locked)
    h.assertTrue(locked == 0 and scrub > 100)
  end)

  h.it("apply loose-surface aids separately from AWD hardware", function()
    local function contact(tier, boost)
      local s = body.sim(garage.byId("samurai"), tier)
      s.vx = 15
      for _, w in ipairs(s.c.wheels) do w.surface = "gravel" end
      s:step(body.input({ boost = boost }))
      h.assertEq(s.c.centreTransfer, 0)
      h.assertEq(s.c.vectorTransfer, 0)
      return s.c.wheels[1]
    end
    local raw, sport, arcade = contact("sim"), contact("sport"), contact("arcade")
    local boosted = contact("sim", true)
    h.assertTrue(arcade.maxForce > sport.maxForce and sport.maxForce > raw.maxForce)
    h.assertTrue(arcade.drag < sport.drag and sport.drag < raw.drag)
    h.assertNear(boosted.maxForce, raw.maxForce, 1e-6)
    h.assertNear(boosted.drag, raw.drag * dynamics.K.BOOST_LOOSE, 1e-6)
  end)

  h.it("improve either axle on gravel with centre coupling alone", function()
    for _, axle in ipairs({ 1, 3 }) do
      for _, tier in ipairs({ "sport", "sim" }) do
        local function launch(centre)
          local s = body.sim(variant("boxer", { centreTorque = centre }), tier)
          s.c.wheels[axle].surface, s.c.wheels[axle + 1].surface = "gravel", "gravel"
          for tick = 1, 180 do
            local share = s.c.frontShare
            s:step(gas)
            local c = s.c
            h.assertEq(c.vectorTransfer, 0)
            h.assertTrue(abs(c.frontShare - share) <= c.spec.centreRate * dt + 1e-6)
            h.assertBetween(c.frontShare, c.spec.centreMin, c.spec.centreMax)
            h.assertTrue(abs(c.centreTransfer) <= centre + 1e-6)
            if centre == 0 then h.assertEq(c.frontShare, c.spec.awdFront) end
          end
          return s.vx
        end
        local fixed, active = launch(0), launch(garage.byId("boxer").centreTorque)
        h.assertTrue(active > fixed + 1, tier .. " axle " .. axle)
      end
    end
  end)

  h.it("reduce exit yaw error in both directions within available shaft power", function()
    local function corner(side, strength, centre, yaw, ticks)
      local s = body.sim(variant("4wd_monster", { vectorStrength = strength, centreTorque = centre }), "sim")
      -- Held in second: this is about the vectoring, not the gearbox.
      s.vx, s.r, s.c.gear = 20, yaw, 2
      local input = body.input({ throttle = 0.6, steer = side * 0.1, manual = true })
      local c = s.c
      if yaw == 0 then
        drive(s, 120, body.input({ throttle = 0.15, steer = side * 0.1, manual = true }))
      end
      local before = {}
      local peak = 0
      for tick = 1, ticks do
        for i, w in ipairs(c.wheels) do before[i] = w.omega end
        local previous = c.vectorTransfer
        s:step(input)
        local power, torque = 0, 0
        for i, w in ipairs(c.wheels) do
          power = power + before[i] * w.driveTorque
          torque = torque + w.driveTorque
          h.assertTrue(w.fx^2 + w.fy^2 <= w.maxForce^2 + 1e-5)
          h.assertTrue(w.driveTorque >= 0)
        end
        local f = c.spec.awdFront
        local shaft = ((before[1] + before[2]) * f + (before[3] + before[4]) * (1 - f)) / 2
        h.assertTrue(power <= shaft * c.inputTorque + 1e-5)
        h.assertNear(torque, c.outputTorque, 1e-6)
        local cap = c.spec.vectorTorque * strength
        h.assertTrue(abs(c.vectorTransfer) <= cap)
        h.assertTrue(abs(c.vectorTransfer) <= abs(previous) + cap * 6 * dt + 1e-6)
        if abs(c.vectorTransfer) > abs(peak) then peak = c.vectorTransfer end
      end
      -- The most it moved: a step on the limiter has nothing to move.
      return abs(s.vx * math.tan(c.steer) / c.spec.wheelbase - s.r), peak, s
    end
    for _, centre in ipairs({ 0, 1200 }) do
      local off = corner(1, 0, centre, 0, 60)
      local right, transfer = corner(1, 0.8, centre, 0, 60)
      local left, mirrored = corner(-1, 0.8, centre, 0, 60)
      h.assertTrue(transfer > 0 and right < off - 0.01)
      h.assertNear(left, right, 1e-6)
      h.assertNear(mirrored, -transfer, 1e-6)
      local _, straight = corner(0, 0.8, centre, 0, 60)
      h.assertEq(straight, 0)
      local over, correction = corner(1, 0.8, centre, 0.8, 3)
      h.assertTrue(correction < 0 and over <= corner(1, 0, centre, 0.8, 3))
      local settled = corner(1, 0.8, centre, 0.8, 60)
      h.assertTrue(settled <= corner(1, 0, centre, 0.8, 60))
    end
    local _, _, saturated = corner(1, 0.8, 1200, 0, 60)
    saturated.c.wheels[3].omega = saturated.c.wheels[3].omega * 2
    saturated:step(body.input({ throttle = 0.6, steer = 0.1 }))
    h.assertEq(saturated.c.vectorTransfer, 0)
    for _, input in ipairs({ coast, brake, body.input({ throttle = 1, handbrake = true }),
        body.input({ throttle = 1, manual = true, shiftUp = true }) }) do
      local _, _, s = corner(1, 0.8, 1200, 0, 60)
      s:step(input)
      h.assertEq(s.c.vectorTransfer, 0)
    end
  end)
end)
