local h = require("tests.harness")
local dynamics = require("src.sim.dynamics")
local garage = require("src.entities.garage")
local config = require("src.config")
local engine = require("src.sim.engine")

local DT = config.PHYSICS_DT
local G = config.GRAVITY

local body = require("tests.free_body")
local sim, input = body.sim, body.input

local function surface(s, name)
  for _, w in ipairs(s.c.wheels) do w.surface = name end
end

local function speedOf(s)
  return math.sqrt(s.vx ^ 2 + s.vy ^ 2)
end

-- Seconds to reach a yaw rate from a keyboard press at 30 m/s.
local function turnIn(spec, assist)
  local s = sim(spec, assist)
  s.vx = 30
  for i = 1, 2 / DT do
    s:step(input({ steer = 1, throttle = 0.4, keyboard = true }))
    if math.abs(s.r) >= 0.3 then return i * DT end
  end
  return math.huge
end

-- Speed kept after coasting through a long full-lock corner.
local function cornerCarry(spec, assist)
  local s = sim(spec, assist)
  s.vx = 30
  for _ = 1, 2.5 / DT do s:step(input({ steer = 1 })) end
  return speedOf(s) / 30
end

local function launch(spec, assist, targetSpeed, limit)
  local s = sim(spec, assist)
  local t = 0
  while s.vx < targetSpeed and t < (limit or 60) do
    s:step(input({ throttle = 1 }))
    t = t + DT
  end
  return t, s
end

h.describe("dynamics", function()
  h.it("CYBER matches a Model S Plaid", function()
    local spec = garage.byId("cyber")
    local s = sim(spec, "arcade")
    s.c.rpm = spec.redline * 0.72
    dynamics.launch(s.c)
    local t = 0
    while s.vx < 100 / 3.6 and t < 30 do
      s:step(input({ throttle = 1 }))
      t = t + DT
    end
    h.assertBetween(t, 1.9, 2.3, "0-100 km/h with a launch")
    h.assertBetween(dynamics.peakPower(spec) / 1000, 730, 800, "kW")
    h.assertBetween(dynamics.gearingTopSpeed(spec) * 3.6, 315, 335, "top speed")
    for _, other in ipairs(garage) do
      if other ~= spec then h.assertTrue(dynamics.peakPower(other) < dynamics.peakPower(spec), other.name) end
    end
  end)

  for _, spec in ipairs(garage) do
    h.it(spec.name .. " has believable performance", function()
      local t100 = launch(spec, "sim", 100 / 3.6, 30)
      local top = 0
      local s = sim(spec, "sim")
      for _ = 1, 60 / DT do s:step(input({ throttle = 1 })) top = math.max(top, s.vx) end

      local b = sim(spec, "sim")
      b.vx = 100 / 3.6
      local dist = 0
      while b.vx > 0.5 and dist < 200 do
        b:step(input({ brake = 1 }))
        dist = dist + b.vx * DT
      end
      print(string.format("        %-15s 0-100 %.1fs  top %3.0f km/h  100-0 %.1f m  %.0f kW",
        spec.name, t100, top * 3.6, dist, dynamics.peakPower(spec) / 1000))
      h.assertBetween(t100, 2.0, 8.5, "0-100 km/h")
      h.assertBetween(top * 3.6, 185, 385, "top speed")
      h.assertBetween(dist, 25, 52, "100-0 braking")
    end)

    h.it(spec.name .. " holds a steady corner near 1 g", function()
      local s = sim(spec, "sim")
      s.vx = 30
      local peak = 0
      for i = 1, 6 / DT do
        local v = math.sqrt(s.vx ^ 2 + s.vy ^ 2)
        s:step(input({ steer = 1, throttle = v < 30 and 0.5 or 0 }))
        if i > 2 / DT then peak = math.max(peak, math.abs(s.c.ay)) end
      end
      print(string.format("        %-15s lateral %.2f g", spec.name, peak / G))
      -- SIM's tyres grip 25% past real ones.
      h.assertBetween(peak / G, 0.75, 1.6, "lateral g")
    end)

    h.it(spec.name .. " stays controllable when steering hard at speed (default assists)", function()
      local s = sim(spec, "sport")
      s.vx = 40
      local maxBeta = 0
      for i = 1, 5 / DT do
        local steer = (i * DT) % 1.2 < 0.6 and 1 or -1
        s:step(input({ steer = steer, throttle = 1 }))
        maxBeta = math.max(maxBeta, math.abs(s.c.beta))
      end
      print(string.format("        %-15s slalom max slip angle %.1f deg", spec.name, math.deg(maxBeta)))
      -- Light rear-drive cars swing to the 30s on SPORT's arcade grip, and
      -- catch it. A car whose ECU lets more go (modes.PRESETS) swings further.
      local most = ({ nanny = 22, road = 36, sharp = 40, race = 35 })[require("src.sim.modes").preset(spec)]
      h.assertTrue(maxBeta < math.rad(most), "spun out in a slalom: " .. math.deg(maxBeta))
      -- And it's caught: straightened up, it's back in line and still going.
      for _ = 1, 2 / DT do s:step(input({ throttle = 0.5 })) end
      h.assertTrue(math.abs(s.c.beta) < math.rad(5) and s.vx > 20, "caught: " .. math.deg(s.c.beta))
    end)
  end

  for _, spec in ipairs(garage) do
    h.it(spec.name .. " corners hardest on arcade, nearly as hard on sport, and carries most on arcade", function()
      local g = function(assist)
        local s = sim(spec, assist)
        s.vx = 30
        local peak = 0
        for i = 1, 6 / DT do
          local v = speedOf(s)
          s:step(input({ steer = 1, throttle = v < 30 and 0.5 or 0 }))
          if i > 2 / DT then peak = math.max(peak, math.abs(s.c.ay)) end
        end
        return peak / G
      end
      local arcade, sport, simG = g("arcade"), g("sport"), g("sim")
      local carry = cornerCarry(spec, "arcade")
      print(string.format("        %-15s %.2f g (sport %.2f, sim %.2f)  keeps %.0f%% through a corner",
        spec.name, arcade, sport, simG, carry * 100))
      -- SPORT runs on ARCADE's tyres with less help; SIM has a share of them.
      h.assertTrue(arcade >= sport, "arcade should grip at least as hard as sport")
      h.assertTrue(sport >= arcade * 0.88, "sport should have arcade's pace in a corner")
      h.assertTrue(arcade >= simG * 1.15, "arcade should out-grip sim")
      -- Grippy for an arcade game, short of glued: the light and winged cars top it.
      h.assertBetween(arcade, 1.15, 1.85, "arcade lateral g")
      h.assertTrue(carry >= 0.85, "lost too much speed in a corner: " .. carry)
      h.assertTrue(carry > cornerCarry(spec, "sport"), "arcade should carry more speed than sport")
      h.assertTrue(cornerCarry(spec, "sport") > cornerCarry(spec, "sim"), "sport should carry more speed than sim")
    end)

    h.it(spec.name .. " turns in fastest on arcade", function()
      local arcade, sport, simT = turnIn(spec, "arcade"), turnIn(spec, "sport"), turnIn(spec, "sim")
      h.assertTrue(arcade <= sport and sport < simT,
        string.format("arcade %.2fs, sport %.2fs, sim %.2fs", arcade, sport, simT))
      h.assertTrue(arcade < simT * 0.8, string.format("arcade %.2fs, sim %.2fs", arcade, simT))
    end)

    h.it(spec.name .. " drifts on a handbrake flick and gathers itself up", function()
      local s = sim(spec, "arcade")
      s.vx = 30
      local slide = 0
      for _ = 1, 0.45 / DT do
        s:step(input({ steer = 1, handbrake = true, keyboard = true }))
        slide = math.max(slide, math.abs(s.c.beta))
      end
      for _ = 1, 1 / DT do
        s:step(input({ steer = 1, throttle = 1, keyboard = true }))
        slide = math.max(slide, math.abs(s.c.beta))
      end
      local kept = speedOf(s) / 30
      local recovered
      for i = 1, 2 / DT do
        s:step(input({ throttle = 1, keyboard = true }))
        if math.abs(s.c.beta) < math.rad(5) and math.abs(s.r) < 0.3 then recovered = i * DT break end
      end
      print(string.format("        %-15s %.0f deg, keeps %.0f%%, straight in %.2fs",
        spec.name, math.deg(slide), kept * 100, recovered or -1))
      h.assertBetween(math.deg(slide), 25, 65, "drift angle")
      -- The gas holds the drift through that second, which scrubs a little more.
      h.assertTrue(kept >= 0.83, "scrubbed too much speed: " .. kept)
      h.assertTrue(recovered ~= nil and recovered < 1, "did not straighten up by itself")
      h.assertTrue(s.vx > 0, "ended up going backwards")
    end)

    h.it(spec.name .. " can hold a long arcade drift without spinning", function()
      for _, start in ipairs({ 15, 30, 55 }) do
        local s = sim(spec, "arcade")
        s.vx = start
        local slide = 0
        for _ = 1, 4 / DT do
          s:step(input({ steer = 1, throttle = 1, handbrake = true, keyboard = true }))
          slide = math.max(slide, math.abs(s.c.beta))
        end
        print(string.format("        %-15s from %d m/s: %.0f deg", spec.name, start, math.deg(slide)))
        h.assertTrue(slide < math.rad(60), "spun at " .. start .. " m/s: " .. math.deg(slide))
        h.assertTrue(s.vx > 0, "ended up going backwards from " .. start .. " m/s")
      end
    end)

    h.it(spec.name .. " stays planted in an arcade slalom", function()
      local s = sim(spec, "arcade")
      s.vx = 40
      local maxBeta = 0
      for i = 1, 5 / DT do
        local steer = (i * DT) % 1.2 < 0.6 and 1 or -1
        s:step(input({ steer = steer, throttle = 1, keyboard = true }))
        maxBeta = math.max(maxBeta, math.abs(s.c.beta))
      end
      -- Light rear-drive cars swing to the low 20s on SPORT's extra grip, and catch it.
      h.assertTrue(maxBeta < math.rad(25), "spun out in a slalom: " .. math.deg(maxBeta))
    end)

    h.it(spec.name .. " shrugs off the grass on arcade", function()
      local s = sim(spec, "arcade")
      surface(s, "grass")
      s.vx = 40
      for _ = 1, 2 / DT do s:step(input({ throttle = 1 })) end
      h.assertTrue(speedOf(s) / 40 >= 0.85, "too slow on grass: " .. speedOf(s))
    end)
  end

  h.it("off-road speed loss depends on the car", function()
    local function lostOnGravel(spec)
      local s = sim(spec, "arcade")
      surface(s, "gravel")
      s.vx = 40
      for _ = 1, 3 / DT do s:step(input()) end
      return 40 - speedOf(s)
    end
    local samurai = lostOnGravel(garage.byId("samurai"))
    local monster = lostOnGravel(garage.byId("4wd_monster"))
    local hatch = lostOnGravel(garage.byId("hot_hatch"))
    local rocket = lostOnGravel(garage.byId("rocket"))
    h.assertTrue(samurai < monster and monster < hatch and hatch < rocket,
      string.format("%.1f %.1f %.1f %.1f", samurai, monster, hatch, rocket))
  end)

  h.it("sport takes about 30% off the off-road penalty across the garage", function()
    local total = 0
    for _, spec in ipairs(garage) do
      h.assertTrue(spec.looseDrag <= 1, spec.name .. " would pay more than the full penalty")
      total = total + (1 - dynamics.ASSISTS.sport.offroad) * spec.looseDrag
    end
    h.assertBetween(total / #garage, 0.68, 0.72, "average penalty left")
  end)

  h.it("every car still pays for leaving the road", function()
    for _, spec in ipairs(garage) do
      local function speedAfter(name)
        local s = sim(spec, "arcade")
        surface(s, name)
        s.vx = 40
        for _ = 1, 3 / DT do s:step(input()) end
        return speedOf(s)
      end
      h.assertTrue(speedAfter("grass") < speedAfter("asphalt"), spec.name .. " on grass")
      h.assertTrue(speedAfter("gravel") < speedAfter("grass"), spec.name .. " on gravel")
    end
  end)

  -- Everything measured over the 3 s after letting go of a handbrake turn.
  local function afterDrift(spec, steer, throttle)
    local s = sim(spec, "arcade")
    s.vx = 35
    for _ = 1, 0.6 / DT do s:step(input({ steer = 0.6, throttle = 0.5, keyboard = true })) end
    for _ = 1, 0.5 / DT do s:step(input({ steer = 1, handbrake = true, keyboard = true })) end
    local side = s.c.beta > 0 and 1 or -1
    local swing, jump, last = 0, 0, nil
    for _ = 1, 3 / DT do
      local r = s.r
      s:step(input({ steer = steer, throttle = throttle, keyboard = true }))
      local yawAccel = (s.r - r) / DT
      if last then jump = math.max(jump, math.abs(yawAccel - last)) end
      last = yawAccel
      if s.c.beta * side < 0 then swing = math.max(swing, math.abs(s.c.beta)) end
    end
    return swing, jump
  end

  -- Held for a while at full lock, so the drift has fully settled.
  local function heldDrift(spec, seconds, throttle)
    local s = sim(spec, "arcade")
    s.vx = 35
    for _ = 1, seconds / DT do
      s:step(input({ steer = 1, handbrake = true, throttle = throttle, keyboard = true }))
    end
    return s
  end

  for _, spec in ipairs(garage) do
    h.it(spec.name .. " stays in a drift for as long as the handbrake is held", function()
      for _, throttle in ipairs({ 0, 1 }) do
        local s = heldDrift(spec, 1, throttle)
        local low, high = math.huge, 0
        for _ = 1, 2.5 / DT do
          s:step(input({ steer = 1, handbrake = true, throttle = throttle, keyboard = true }))
          if speedOf(s) > 12 then
            local slip = math.abs(s.c.beta)
            low, high = math.min(low, slip), math.max(high, slip)
          end
        end
        h.assertTrue(low > math.rad(25), "fell out of the drift: " .. math.deg(low))
        h.assertTrue(high < math.rad(52), "ran too wide: " .. math.deg(high))
      end
    end)

    h.it(spec.name .. " lets go of a long drift without a snap or a fishtail", function()
      -- The last two light the boost on the way out, whose bite is strongest in a drift.
      for _, case in ipairs({ { 0, 0 }, { 0, 1 }, { 0.5, 1 }, { 0, 1, true }, { 0.5, 1, true } }) do
        local s = heldDrift(spec, 2.5, case[2])
        local side = s.c.beta > 0 and 1 or -1
        local swing, jump, last = 0, 0, nil
        for _ = 1, 3 / DT do
          local r = s.r
          s:step(input({ steer = case[1], throttle = case[2], boost = case[3], keyboard = true }))
          local yawAccel = (s.r - r) / DT
          if last then jump = math.max(jump, math.abs(yawAccel - last)) end
          last = yawAccel
          if s.c.beta * side < 0 then swing = math.max(swing, math.abs(s.c.beta)) end
        end
        local label = string.format("steer %.1f throttle %d%s", case[1], case[2], case[3] and " boost" or "")
        h.assertTrue(swing < math.rad(8), label .. " swung " .. math.deg(swing))
        h.assertTrue(jump < 4, label .. " yaw kick in one step " .. jump)
      end
    end)

    h.it(spec.name .. " straightens gently if the steering comes off mid-drift", function()
      local s = heldDrift(spec, 2, 1)
      local side = s.c.beta > 0 and 1 or -1
      local swing = 0
      for _ = 1, 2 / DT do
        s:step(input({ steer = 0, handbrake = true, throttle = 1, keyboard = true }))
        if s.c.beta * side < 0 then swing = math.max(swing, math.abs(s.c.beta)) end
      end
      h.assertTrue(math.abs(s.c.beta) < math.rad(12), "still sliding: " .. math.deg(s.c.beta))
      h.assertTrue(swing < math.rad(8), "swung the other way " .. math.deg(swing))
    end)

    h.it(spec.name .. " can be flicked across or caught with the handbrake held", function()
      local across = heldDrift(spec, 1.5, 1)
      local side = across.c.beta > 0 and 1 or -1
      local spun = 0
      for _ = 1, 2.5 / DT do
        across:step(input({ steer = -1, handbrake = true, throttle = 1, keyboard = true }))
        spun = math.max(spun, math.abs(across.c.beta))
      end
      h.assertTrue(across.c.beta * side < 0 or math.abs(across.c.beta) < math.rad(45),
        "countersteer has no effect: " .. math.deg(across.c.beta))
      h.assertTrue(spun < math.rad(70), "spun: " .. math.deg(spun))
      h.assertTrue(across.vx > 0, "ended up going backwards")
    end)
  end

  -- A handbrake entry at 30 m/s, let go, then held on the gas steering into the
  -- corner (K.HOLD_INTO 2).
  local holdSteer = 0.7
  local function letGo(spec, assist)
    local s = sim(spec, assist)
    s.vx = 30
    for _ = 1, 0.3 / DT do s:step(input({ steer = 0.6, throttle = 0.5 })) end
    for _ = 1, 0.5 / DT do s:step(input({ steer = 1, handbrake = true })) end
    return s
  end

  -- Seconds the slide stays past 20 degrees once let go.
  local function heldFor(spec, assist)
    local s = letGo(spec, assist)
    local side = s.c.beta > 0 and 1 or -1
    local t = 0
    for i = 1, 6 / DT do
      s:step(input({ throttle = 1, steer = holdSteer }))
      if math.abs(s.c.beta) > math.rad(20) and s.c.beta * side > 0 then t = i * DT end
    end
    return t, speedOf(s)
  end

  for _, spec in ipairs(garage) do
    h.it(spec.name .. " holds a drift on the gas once the handbrake is let go", function()
      local arcade, speed = heldFor(spec, "arcade")
      local sport = heldFor(spec, "sport")
      print(string.format("        %-15s %s held %.2fs (sport %.2fs), %.0f m/s left",
        spec.name, spec.drive, arcade, sport, speed))
      h.assertBetween(arcade, spec.driftHold * 0.8, spec.driftHold * 1.2, "arcade hold")
      -- SPORT's turn help keeps catching a handbrake slide (ecu.stability), so it
      -- lets go a little straighter and holds a little shorter.
      h.assertBetween(sport, spec.driftHold * 0.5, arcade * 1.1, "sport hold")
      h.assertTrue(speed > 15, "scrubbed the speed away: " .. speed)
    end)

    h.it(spec.name .. " lets go of a held drift cleanly", function()
      -- Lift, centre the stick, lift while countersteering, or light the
      -- boost, a second into the hold.
      local cases = {
        { "lift", { throttle = 0, steer = holdSteer } },
        { "centre", { throttle = 1, steer = 0 } },
        { "countersteer", { throttle = 0, steer = -0.6 } },
        { "boost", { throttle = 1, steer = 0, boost = true } },
      }
      for _, case in ipairs(cases) do
        local s = letGo(spec, "arcade")
        for _ = 1, 1 / DT do s:step(input({ throttle = 1, steer = holdSteer })) end
        local side = s.c.beta > 0 and 1 or -1
        local swing, jump, last, straight = 0, 0, nil, nil
        for i = 1, 3 / DT do
          local r = s.r
          s:step(input(case[2]))
          case[2].boost = false
          local yawAccel = (s.r - r) / DT
          if last then jump = math.max(jump, math.abs(yawAccel - last)) end
          last = yawAccel
          if s.c.beta * side < 0 then swing = math.max(swing, math.abs(s.c.beta)) end
          if not straight and math.abs(s.c.beta) < math.rad(5) and math.abs(s.r) < 0.3 then straight = i * DT end
        end
        -- Countersteering swings the loaded outside front tyre through no slip,
        -- where it's stiffest, so its force flips hardest of all. The stick
        -- jumps from into the corner to against it in one step here, so HOT
        -- HATCH's driven front flips hardest (6.2; the rest stay under 3.6).
        local most = case[1] == "countersteer" and 6.5 or 4
        h.assertTrue(jump < most, case[1] .. " yaw kick in one step " .. jump)
        if case[1] == "countersteer" then
          -- Held against the slide, the car turns the other way, as it does
          -- caught straight off the handbrake (10-14 degrees), a little more
          -- on ARCADE's grip, and HOT HATCH's front drive holds it deep enough
          -- to swing back near 19 (19.4 with the drift's carry).
          h.assertTrue(swing < math.rad(20), case[1] .. " swung " .. math.deg(swing))
        else
          h.assertTrue(swing < math.rad(8), case[1] .. " swung " .. math.deg(swing))
          h.assertTrue(straight ~= nil and straight < 1.5, case[1] .. " still sliding")
        end
      end
    end)
  end

  h.it("rear drive holds a drift longest, front drive shortest", function()
    local by, n = { RWD = 0, AWD = 0, FWD = 0 }, { RWD = 0, AWD = 0, FWD = 0 }
    local tofu = heldFor(garage.byId("tofu_runner"), "arcade")
    local hatch = heldFor(garage.byId("hot_hatch"), "arcade")
    for _, spec in ipairs(garage) do
      local t = heldFor(spec, "arcade")
      by[spec.drive], n[spec.drive] = by[spec.drive] + t, n[spec.drive] + 1
      if spec.id ~= "tofu_runner" then h.assertTrue(t < tofu, spec.name .. " outlasts TOFU RUNNER") end
      if spec.id ~= "hot_hatch" then h.assertTrue(t > hatch, spec.name .. " gives up before HOT HATCH") end
    end
    local rwd, awd, fwd = by.RWD / n.RWD, by.AWD / n.AWD, by.FWD / n.FWD
    h.assertTrue(rwd > awd and awd > fwd, string.format("RWD %.2f AWD %.2f FWD %.2f", rwd, awd, fwd))
  end)

  h.it("the AI and plain cornering never get a held drift", function()
    -- Hard cornering with no handbrake leaves the hold alone.
    local s = sim(garage.byId("tofu_runner"), "arcade")
    s.vx = 35
    for _ = 1, 3 / DT do s:step(input({ steer = 1, throttle = 1, keyboard = true })) end
    h.assertEq(s.c.hold, 0, "hold without a handbrake")
  end)

  for _, spec in ipairs(garage) do
    h.it(spec.name .. " comes out of a drift without a snap or a fishtail", function()
      for _, case in ipairs({ { 0, 0 }, { 0, 1 }, { 0.5, 1 } }) do
        local swing, jump = afterDrift(spec, case[1], case[2])
        local label = string.format("steer %.1f throttle %d", case[1], case[2])
        h.assertTrue(swing < math.rad(8), label .. " swung " .. math.deg(swing))
        h.assertTrue(jump < 4, label .. " yaw kick in one step " .. jump)
      end
    end)
  end

  h.it("revving spins the engine against a limiter and doesn't move the car", function()
    local spec = garage[1]
    local s = sim(spec, "arcade")
    local lowest, highest = math.huge, 0
    for i = 1, 2 / DT do
      s:step({ throttle = 0, brake = 0, steer = 0, rev = 1 })
      if i > 1 / DT then
        lowest = math.min(lowest, s.c.rpm)
        highest = math.max(highest, s.c.rpm)
      end
    end
    h.assertEq(s.vx, 0, "the clutch is in")
    h.assertBetween(highest, spec.redline * 0.95, spec.redline * 1.02, "reaches the limiter")
    h.assertTrue(lowest < spec.redline * 0.93, "and bounces off it: " .. lowest)
    h.assertTrue(lowest > spec.redline * 0.9, "a tight bounce: " .. lowest)
    h.assertEq(s.c.throttle, 1, "the engine sounds loaded")
    h.assertTrue(s.c.limiting, "and it's up against the limiter")
    for _ = 1, 1 / DT do s:step(input()) end
    h.assertTrue(s.c.rpm < spec.idleRpm * 1.2, "falls back to idle: " .. s.c.rpm)
    h.assertTrue(not s.c.limiting, "and leaves the limiter")
  end)

  h.it("an electric motor holds its revs at the lights without bouncing", function()
    local spec = garage.byId("cyber")
    local s = sim(spec, "arcade")
    local lowest = math.huge
    for i = 1, 8 / DT do
      s:step({ throttle = 0, brake = 0, steer = 0, rev = 1 })
      if i > 6 / DT then lowest = math.min(lowest, s.c.rpm) end
      h.assertTrue(not s.c.limiting, "no limiter")
    end
    h.assertTrue(lowest > spec.redline * 0.97, "steady: " .. lowest)
    h.assertEq(s.vx, 0, "the clutch is in")
  end)

  h.it("the limiter bounces quickly, but the launch window is still slow to fill", function()
    local spec = garage[1]
    local s = sim(spec, "arcade")
    local crossings, above = 0, false
    for i = 1, 2 / DT do
      s:step({ throttle = 0, brake = 0, steer = 0, rev = 1 })
      if i > 1 / DT then
        local now = s.c.rpm > spec.redline * 0.945
        if now and not above then crossings = crossings + 1 end
        above = now
      end
    end
    h.assertTrue(crossings >= 7, "bounces a second: " .. crossings)
    local held = sim(spec, "arcade")
    for _ = 1, 3 / DT do held:step({ throttle = 0, brake = 0, steer = 0, rev = 0.68 }) end
    h.assertBetween(held.c.rpm / spec.redline, dynamics.LAUNCH_LOW, dynamics.LAUNCH_HIGH, "holds the window")
    h.assertTrue(not held.c.limiting, "nowhere near the limiter")
  end)

  h.it("a launch is judged by the revs when the lights go out", function()
    local spec = garage[1]
    local c = dynamics.new(spec, "arcade")
    local function at(ratio)
      c.rpm = spec.redline * ratio
      return dynamics.launchQuality(c)
    end
    h.assertEq(at(0.7), 1, "in the window")
    h.assertEq(at(dynamics.LAUNCH_LOW), 1, "bottom of the window")
    h.assertEq(at(dynamics.LAUNCH_HIGH), 1, "top of the window")
    h.assertEq(at(0.2), 0, "bogged down")
    h.assertTrue(at(0.9) < 1, "sitting on the limiter isn't perfect")
    h.assertTrue(at(0.9) > at(0.95), "and it gets worse towards redline")
  end)

  -- Speed after two seconds on full throttle from a launch at these revs.
  local function launched(spec, ratio, throttle)
    local s = sim(spec, "arcade")
    s.c.rpm = spec.redline * ratio
    dynamics.launch(s.c)
    for _ = 1, 2 / DT do s:step(input({ throttle = throttle })) end
    return s.vx
  end

  for _, spec in ipairs(garage) do
    h.it(spec.name .. " gets a real shove from a perfect launch", function()
      local gain = launched(spec, 0.72, 1) - launched(spec, 0.2, 1)
      print(string.format("        %-15s perfect launch +%.1f m/s after 2s", spec.name, gain))
      h.assertBetween(gain, 2.5, 6, "speed gained")
    end)
  end

  h.it("a launch needs the throttle down", function()
    h.assertTrue(launched(garage[1], 0.72, 0) < 0.5, "the car stays put without gas")
  end)

  h.it("SIM keeps the realistic physics, with a share of ARCADE's grip", function()
    local arcade, assist = dynamics.ASSISTS.arcade, dynamics.ASSISTS.sim
    for _, field in ipairs({ "transfer", "keyRate", "brake", "shift" }) do
      h.assertEq(assist[field], 1, "sim " .. field)
    end
    for _, field in ipairs({ "grip", "carry" }) do
      h.assertTrue(assist[field] < arcade[field], "sim less " .. field .. " than arcade")
    end
    h.assertTrue(assist.grip > 1, "sim grips a little more than real tyres")
    h.assertEq(assist.turn, 0, "sim turn help")
    h.assertEq(assist.brakeKick, 0, "sim brake kick")
    h.assertEq(assist.hold, 0, "sim hold")
    h.assertEq(assist.drift, 0, "sim drift")
  end)

  h.it("SPORT is ARCADE's pace with less of its help", function()
    local arcade, sport = dynamics.ASSISTS.arcade, dynamics.ASSISTS.sport
    for _, field in ipairs({ "grip", "speedGrip", "shift" }) do
      h.assertEq(sport[field], arcade[field], "sport " .. field)
    end
    for _, field in ipairs({ "turn", "turnHold", "carry", "brakeKick", "brake", "keyRate", "offroad" }) do
      h.assertTrue(sport[field] < arcade[field], "sport less " .. field .. " than arcade")
    end
    h.assertTrue(sport.tyreC > arcade.tyreC, "a sport slide keeps less grip past the peak")
    h.assertTrue(sport.drift > 0 and sport.drift < arcade.drift, "sport drift share")
    -- SPORT's gas holds a let-go handbrake slide, more mildly than ARCADE's.
    h.assertTrue(sport.hold > 0 and sport.hold < arcade.hold, "sport hold")
  end)

  h.it("the handbrake locks the rear on SIM instead of starting a drift", function()
    local s = sim(garage[1], "sim")
    s.vx = 30
    for _ = 1, 1 / DT do s:step(input({ steer = 1, handbrake = true })) end
    h.assertEq(s.c.drift, 0, "sim should lock the rear, not drift")
  end)

  -- 4WD MONSTER's SPORT hairpin (2026-12-20): braking, then the handbrake held
  -- on full lock and full gas swung the car past 70 degrees and back. A share
  -- of the held drift, by the car's ECU map, keeps it at the car's own angle:
  -- tame cars tighter, sharp and racing cars wider.
  h.it("a held handbrake slide on SPORT holds at the car's angle, wider on sharper maps", function()
    local modes = require("src.sim.modes")
    local function slide(id)
      local s = sim(garage.byId(id), "sport")
      s.vx = 140 / 3.6
      for _ = 1, 0.3 / DT do s:step(input({ brake = 1, steer = 0.75 })) end
      local most = 0
      for _ = 1, 2.5 / DT do
        s:step(input({ throttle = 1, steer = 1, handbrake = true }))
        most = math.max(most, math.abs(s.c.beta))
      end
      return math.deg(most), speedOf(s)
    end
    local hatch = slide("hot_hatch")
    local monster, speed = slide("4wd_monster")
    local rocket = slide("rocket")
    h.assertBetween(monster, 25, 55, "4WD MONSTER slide")
    h.assertTrue(speed > 20, "carried through: " .. speed)
    h.assertTrue(hatch < monster and monster < rocket, string.format("%.0f %.0f %.0f", hatch, monster, rocket))
    for _, name in ipairs(modes.PRESET_NAMES) do
      local drift = modes.PRESETS[name].sport.drift
      h.assertTrue(drift > 0 and drift < 1, name .. " sport drift share")
    end
    h.assertTrue(modes.PRESETS.nanny.sport.drift > modes.PRESETS.race.sport.drift, "tame cars help more")
  end)

  h.it("the handbrake still stops an arcade car at low speed", function()
    local s = sim(garage[1], "arcade")
    s.vx = 8
    for _ = 1, 3 / DT do s:step(input({ handbrake = true })) end
    h.assertEq(s.c.drift, 0, "no drift at parking speed")
    h.assertBetween(s.vx, 0, 2, "speed after handbrake")
  end)

  h.it("stops dead on the brakes and doesn't creep or jitter", function()
    local spec = garage[1]
    local s = sim(spec, "sport")
    s.vx = 20
    while s.vx > 0.05 do s:step(input({ brake = 1 })) end
    for _ = 1, 3 / DT do s:step(input()) end
    h.assertBetween(math.abs(s.vx), 0, 0.2, "settled speed")
    h.assertBetween(math.abs(s.vy), 0, 0.05, "side creep")
    h.assertBetween(math.abs(s.r), 0, 0.05, "yaw creep")
  end)

  h.it("reverses when brake is held from a stop, and throttle cancels it", function()
    local s = sim(garage[1], "sport")
    for _ = 1, 2 / DT do s:step(input({ brake = 1 })) end
    h.assertBetween(s.vx, -12, -2, "reversing speed")
    h.assertTrue(s.c.reverse, "reverse flag")
    for _ = 1, 3 / DT do s:step(input({ throttle = 1 })) end
    h.assertTrue(s.vx > 2, "should drive forward again: " .. s.vx)
    h.assertTrue(s.c.gear == 1 or s.vx > 8, "sane gear after reversing")
    h.assertTrue(not s.c.reverse, "reverse flag cleared")
  end)

  h.it("rear-drive car with no assists breaks traction; assists stop it", function()
    local spec = garage.byId("muscle_monster")
    local raw = sim(spec, "sim")
    local tamed = sim(spec, "full")
    raw.vx, tamed.vx = 12, 12
    local rawSlide, tamedSlide = 0, 0
    for _ = 1, 2.5 / DT do
      raw:step(input({ throttle = 1, steer = 0.7 }))
      tamed:step(input({ throttle = 1, steer = 0.7 }))
      rawSlide = math.max(rawSlide, math.abs(raw.c.beta))
      tamedSlide = math.max(tamedSlide, math.abs(tamed.c.beta))
    end
    print(string.format("        raw %.0f deg, assisted %.0f deg", math.deg(rawSlide), math.deg(tamedSlide)))
    h.assertTrue(rawSlide > math.rad(25), "SIM should be able to spin the car")
    h.assertTrue(tamedSlide < math.rad(20), "FULL assists should keep it pointing straight")
  end)

  h.it("handbrake swings the tail out", function()
    local s = sim(garage[3], "sport")
    s.vx = 25
    local maxBeta = 0
    for i = 1, 2 / DT do
      s:step(input({ steer = 1, handbrake = i < 0.8 / DT }))
      maxBeta = math.max(maxBeta, math.abs(s.c.beta))
    end
    h.assertTrue(maxBeta > math.rad(14), "handbrake should rotate the car: " .. math.deg(maxBeta))
  end)

  h.it("grass cuts grip and slows the car", function()
    local spec = garage[1]
    local s = sim(spec, "sport")
    s.vx = 35
    for _, w in ipairs(s.c.wheels) do w.surface = "grass" end
    for _ = 1, 3 / DT do s:step(input()) end
    h.assertTrue(s.vx < 26, "grass should scrub speed: " .. s.vx)
  end)

  h.it("boost switches on and off with each press and saves what's left", function()
    local spec = garage[1]
    local s = sim(spec, "sport")
    s:step(input({ boost = true }))
    h.assertEq(s.c.boostState, "active")
    for _ = 1, 0.5 / DT do s:step(input({ boost = true })) end
    h.assertEq(s.c.boostState, "active", "holding the button is still one press")
    s:step(input())
    s:step(input({ boost = true }))
    h.assertEq(s.c.boostState, "ready", "second press turns it off")
    h.assertBetween(s.c.boostTank, spec.boostTime - 0.6, spec.boostTime - 0.4, "tank kept")
  end)

  h.it("an empty tank locks boost out until it has refilled a little", function()
    local spec = garage[1]
    local s = sim(spec, "sport")
    s:step(input({ boost = true }))
    for _ = 1, (spec.boostTime + 0.1) / DT do s:step(input()) end
    h.assertEq(s.c.boostState, "cooldown", "after burn")
    s:step(input({ boost = true }))
    h.assertEq(s.c.boostState, "cooldown", "no refire on an empty tank")
    s:step(input())
    for _ = 1, (spec.boostCooldown + 0.1) / DT do s:step(input()) end
    h.assertEq(s.c.boostState, "ready", "refilled")
    h.assertNear(s.c.boostTank, spec.boostTime, 0.001, "full tank")
  end)

  h.it("braking shuts the boost off", function()
    local s = sim(garage[1], "sport")
    s.vx = 30
    s:step(input({ boost = true }))
    s:step(input({ brake = 1 }))
    h.assertEq(s.c.boostState, "ready")
    s:step(input({ brake = 1, boost = true }))
    h.assertEq(s.c.boostState, "ready", "can't light it on the brakes")
  end)

  -- Speed gained in 1.5 s on full throttle, after settling into a gear.
  h.it("boost can't be lit at the lights, and a held button needs a fresh press", function()
    local spec = garage[1]
    local s = sim(spec, "sport")
    s:step(input({ rev = 1, boost = true }))
    h.assertEq(s.c.boostState, "ready", "no firing at the lights")
    h.assertEq(s.c.boostTank, spec.boostTime, "and the tank stays full")
    s:step(input({ boost = true }))
    h.assertEq(s.c.boostState, "ready", "still held at lights out")
    s:step(input())
    s:step(input({ boost = true }))
    h.assertEq(s.c.boostState, "active", "a new press lights it")
  end)

  local function pull(spec, startSpeed, steer, boost)
    local s = sim(spec, "arcade")
    s.vx = startSpeed
    for _ = 1, 0.5 / DT do s:step(input({ throttle = 1, steer = steer })) end
    local before = speedOf(s)
    for _ = 1, 1.5 / DT do s:step(input({ throttle = 1, steer = steer, boost = boost })) end
    return speedOf(s) - before
  end

  for _, spec in ipairs(garage) do
    h.it(spec.name .. " feels boost in low gears and out of corners", function()
      for _, case in ipairs({ { 0, 0 }, { 12, 0 }, { 20, 0.5 } }) do
        local gain = pull(spec, case[1], case[2], true) - pull(spec, case[1], case[2], false)
        h.assertTrue(gain > 3, string.format("%d m/s, steer %.1f: only %.1f", case[1], case[2], gain))
      end
    end)
  end

  h.it("boost actually accelerates the car harder", function()
    local spec = garage[2]
    local a, b = sim(spec, "sport"), sim(spec, "sport")
    while a.vx < 35 do a:step(input({ throttle = 1 })) end
    while b.vx < 35 do b:step(input({ throttle = 1 })) end
    for _ = 1, 2 / DT do
      a:step(input({ throttle = 1 }))
      b:step(input({ throttle = 1, boost = true }))
    end
    h.assertTrue(b.vx > a.vx + 1.5, string.format("boost %.1f vs %.1f", b.vx, a.vx))
  end)

  -- A slide set up with the handbrake, then let go and steered straight for a
  -- second: how far it carries the car sideways, and how fast it ends.
  local function save(spec, boost, ground)
    local s = sim(spec, "arcade")
    s.vx = 32
    for _ = 1, 0.4 / DT do s:step(input({ throttle = 1, steer = 1 })) end
    for _ = 1, 0.6 / DT do s:step(input({ throttle = 1, steer = 1, handbrake = true })) end
    surface(s, ground or "asphalt")
    local side = 0
    for _ = 1, 1 / DT do
      s:step(input({ throttle = 1, boost = boost }))
      side = side + math.abs(s.vy) * DT
    end
    return side, speedOf(s)
  end

  for _, spec in ipairs(garage) do
    h.it(spec.name .. " boost takes a slide where the nose points", function()
      for _, ground in ipairs({ "asphalt", "grass" }) do
        local side, speed = save(spec, false, ground)
        local boostSide, boostSpeed = save(spec, true, ground)
        -- Centring the stick lets a plain slide go too (K.HOLD_INTO 2), so
        -- boost's lead is smaller: 0.69-0.88 of the plain distance (CYBER and
        -- OPEN WHEELER on grass the least).
        h.assertTrue(boostSide < side * 0.9,
          string.format("%s: %.1f m sideways with boost, %.1f without", ground, boostSide, side))
        h.assertTrue(boostSpeed > speed + 2, string.format("%s: %.1f vs %.1f m/s", ground, boostSpeed, speed))
      end
    end)
  end

  -- The bite swings the travel towards the nose and never turns the nose, so a
  -- turn on grip, where the two already agree, is hardly any tighter.
  -- It's measured as turn per metre: a boosted car covers more ground in the
  -- second, so it's further across the road on the very same line.
  h.it("boost doesn't make a car corner much harder", function()
    for _, spec in ipairs(garage) do
      local function tightness(boost)
        local s = sim(spec, "arcade")
        s.vx = 30
        local metres = 0
        for _ = 1, 1 / DT do
          s:step(input({ throttle = 1, steer = 1, boost = boost }))
          metres = metres + speedOf(s) * DT
        end
        return math.abs(s.a + math.atan2(s.vy, s.vx)) / metres
      end
      local plain, boosted = tightness(false), tightness(true)
      h.assertTrue(boosted < plain * 1.1, string.format("%s: x%.3f the turn per metre", spec.name, boosted / plain))
    end
  end)

  -- A key or a full stick is all there is on most players' hands, so all of the
  -- steering has to be about the most the car will turn, not well past it.
  h.it("full steering turns about as hard as any less of it", function()
    local function hold(spec, mode, speed, steer)
      local s = sim(spec, mode)
      s.vx = speed
      for g, ratio in ipairs(spec.gears) do
        s.c.gear = g
        if speed / spec.wheelRadius * ratio * spec.finalDrive * 9.55 < spec.redline * 0.6 then break end
      end
      local lateral, slip, n = 0, 0, 0
      for i = 1, 3 / DT do
        local gas = math.max(0, math.min(1, (speed - speedOf(s)) * 0.5 + 0.25))
        s:step(input({ throttle = gas, steer = math.min(steer, i * DT * 2), manual = true }))
        if i > 2 / DT then
          lateral, n = lateral + math.abs(s.r) * speedOf(s), n + 1
          slip = slip + math.abs(s.c.wheels[1].alpha) / s.c.wheels[1].peakSlip
        end
      end
      return lateral / n, slip / n
    end
    for _, spec in ipairs(garage) do
      for mode, most in pairs({ arcade = 1.6, sport = 1.9 }) do
        for _, speed in ipairs({ 12, 20, 30 }) do
          local full, slip = hold(spec, mode, speed, 1)
          local label = string.format("%s %s at %d m/s", spec.name, mode, speed)
          for _, steer in ipairs({ 0.4, 0.6, 0.8 }) do
            -- Near the peak at 20 m/s SPORT's stability control leans in, which
            -- costs a heavy car up to 13%.
            h.assertTrue(full > hold(spec, mode, speed, steer) * (mode == "sport" and 0.85 or 0.9), label .. " turns harder on " .. steer)
          end
          h.assertTrue(slip < most, string.format("%s: fronts at %.2f of their peak slip", label, slip))
        end
      end
    end
  end)

  h.it("steering and stability control know grass from tarmac, and a wing from none", function()
    local function road(id, ground, speed)
      local s = sim(garage.byId(id), "sim")
      surface(s, ground)
      s.vx = speed
      s:step(input())
      return s.c.roadGrip, dynamics.steerLimit(s.c, speed)
    end
    local tar, tarLimit = road("hot_hatch", "asphalt", 20)
    local grass, grassLimit = road("hot_hatch", "grass", 20)
    h.assertNear(tar, 1, 0.02, "tarmac")
    h.assertNear(grass / tar, dynamics.SURFACES.grass.grip, 0.001, "grass on SIM")
    h.assertTrue(grassLimit < tarLimit, "and less steering to ask it with")
    h.assertTrue(road("open_wheeler", "asphalt", 60) > 1.4, "OPEN WHEELER's wings at 216 km/h")
  end)

  -- A drift's carry, boost, a launch and a tow push the car at its middle. They
  -- used to tip it as if the tyres had done it: 3.3 g of it on a car whose tyres
  -- were pulling 1.3, with its inside wheels off the ground.
  h.it("only what the road does to a car shifts its weight", function()
    -- Boost blows from the tailpipes, below the middle: it sits the car down by a
    -- share of what the tyres would (K.BOOST_TIP).
    local function pushed(boost)
      local s = sim(garage.byId("boxer"), "sim")
      s.c.gear = 4
      for _ = 1, 0.6 / DT do
        s.vx = 30
        s:step(input({ throttle = 0.75, manual = true, boost = boost }))
      end
      return s.c.roadAx, s.c.ax
    end
    local road, all = pushed(false)
    local boostRoad, boostAll = pushed(true)
    h.assertTrue(boostAll > all + 3, "boost pushes the car")
    h.assertNear((boostRoad - road) / (boostAll - all), dynamics.K.BOOST_TIP, 0.02, "and tips it by its share")

    local s = sim(garage.byId("tofu_runner"), "arcade")
    s.vx = 40
    local tyres, whole = 0, 0
    for i = 1, 2 / DT do
      s:step(input({ throttle = 1, steer = 0.8, handbrake = i < 60 }))
      if i > 60 then tyres, whole = tyres + math.abs(s.c.roadAy), whole + math.abs(s.c.ay) end
    end
    h.assertTrue(whole > tyres * 1.4, "a fast drift's carry isn't the tyres'")
  end)

  -- 14 of 24 used to, most of them at under half the stick.
  h.it("a skilled driver's steady hands don't spin a car at speed on SIM", function()
    for _, spec in ipairs(garage) do
      for _, speed in ipairs({ 30, 50 }) do
        for _, steer in ipairs({ 0.2, 0.4 }) do
          for _, lift in ipairs({ false, true }) do
            local s = sim(spec, "sim")
            s.vx = speed
            for g, ratio in ipairs(spec.gears) do
              s.c.gear = g
              if speed / spec.wheelRadius * ratio * spec.finalDrive * 9.55 < spec.redline * 0.6 then break end
            end
            local worst = 0
            for i = 1, 4 / DT do
              local gas = math.max(0, math.min(1, (speed - speedOf(s)) * 0.5 + 0.25))
              if lift and i > 1.5 / DT then gas = 0 end
              s:step(input({ throttle = gas, steer = math.min(steer, i * DT * 2), manual = true }))
              worst = math.max(worst, math.abs(s.c.beta))
            end
            h.assertTrue(worst < math.rad(34), string.format("%s spun at %d m/s on %.1f of the stick%s: %.0f deg",
              spec.name, speed, steer, lift and ", lifting" or "", math.deg(worst)))
          end
        end
      end
    end
  end)

  h.it("a lift holds the car back through the gears, hardest in the lowest", function()
    for _, spec in ipairs(garage) do
      local top = #spec.gears
      local function coast(gear, throttle)
        local s = sim(spec, "sim")
        s.vx, s.c.gear = 15, gear
        for _ = 1, 0.5 / DT do s:step(input({ manual = true, throttle = throttle })) end
        return s.c.inputTorque
      end
      if top > 1 then
        -- The ratio counts twice: it turns the engine faster, and multiplies its drag.
        h.assertTrue(coast(1) < coast(top) * 2.5 and coast(top) < 0, spec.name .. " in first")
      else
        h.assertTrue(coast(1) < 0, spec.name .. " slows on its motor")
      end
    end
    -- And changing gear, nothing's connected.
    local s = sim(garage.byId("boxer"), "sim")
    s.vx, s.c.gear, s.c.shiftTimer = 15, 2, 0.1
    s:step(input({ manual = true }))
    h.assertEq(s.c.inputTorque, 0, "mid-shift")
  end)

  -- Lifting to 19% gas used to give back all the turn help and 20% none of it,
  -- and engine braking switched off at 2%.
  h.it("the pedal eases from a lift to the gas, with no step on the way", function()
    for _, mode in ipairs({ "arcade", "sport" }) do
      for _, id in ipairs({ "rocket", "hot_hatch", "4wd_monster" }) do
        local spec, torque, help = garage.byId(id), nil, nil
        local full = spec.peakTorque * spec.gears[3] * spec.finalDrive
        for step = 0, 40 do
          local s = sim(spec, mode)
          s.vx, s.c.gear = 25, 3
          for _ = 1, 1.5 / DT do s:step(input({ throttle = step / 100, steer = 0.4, manual = true })) end
          local label = string.format("%s %s at %d%% gas: ", spec.name, mode, step)
          if torque then
            h.assertNear(s.c.inputTorque, torque, full * 0.05, label .. "torque")
            h.assertNear(s.c.turnIn, help, 0.1, label .. "turn help")
          end
          torque, help = s.c.inputTorque, s.c.turnIn
        end
      end
    end
  end)

  -- A respawn is a new start: nothing of the run up to it is left, and whatever
  -- the model gains later has to be named in dynamics.lua to outlive one.
  h.it("a car put back on the road starts as new, with what it earned", function()
    for _, mode in ipairs({ "arcade", "sport", "sim" }) do
      local spec = garage.byId("rocket")
      local s = sim(spec, mode)
      s.vx = 40
      for i = 1, 2 / DT do
        s:step(input({ throttle = 1, steer = 0.8, handbrake = i < 60, boost = i > 100, brake = i > 200 and 1 or 0 }))
      end
      dynamics.unsettle(s.c, 1)
      local tank, travel, wheels = s.c.boostTank, s.c.travel, s.c.wheels
      h.assertTrue(tank < spec.boostTime and travel > 0)
      dynamics.reset(s.c)
      h.assertEq(s.c.boostTank, tank, "the tank")
      h.assertEq(s.c.travel, travel, "the distance")
      h.assertTrue(s.c.wheels == wheels, "the same wheels")
      local fresh = dynamics.new(spec, mode)
      local kept = { boostTank = true, boostState = true, boostHeld = true, travel = true, wheels = true }
      local function same(a, b, where)
        for k, v in pairs(a) do
          if type(v) ~= "table" and not (where == "" and kept[k]) then h.assertEq(v, b[k], mode .. " " .. where .. k) end
        end
      end
      same(s.c, fresh, "")
      same(fresh, s.c, "")
      for i = 1, 4 do
        same(wheels[i], fresh.wheels[i], "wheel ")
        same(fresh.wheels[i], wheels[i], "wheel ")
      end
    end
  end)

  h.it("automatic gearbox shifts up and back down", function()
    local s = sim(garage[1], "sport")
    local topGear = 1
    for _ = 1, 15 / DT do
      s:step(input({ throttle = 1 }))
      topGear = math.max(topGear, s.c.gear)
    end
    h.assertTrue(topGear >= 4, "should reach 4th: " .. topGear)
    for _ = 1, 6 / DT do s:step(input({ brake = 1 })) end
    h.assertTrue(s.c.gear <= 2, "should drop to 1st/2nd: " .. s.c.gear)
  end)

  h.it("automatic gearbox takes the driver's shifts and holds them a while", function()
    local s = sim(garage.byId("boxer"), "sim")
    s.vx, s.c.gear = 20, 3
    s:step(input({ throttle = 0.2 }))
    local gear = s.c.gear
    s:step(input({ throttle = 0.2, shiftUp = true }))
    h.assertEq(s.c.gear, gear + 1, "shifts up when asked")
    for _ = 1, 2 / DT do s:step(input({ throttle = 0.2 })) end
    h.assertEq(s.c.gear, gear + 1, "keeps the driver's gear")
    for _ = 1, 2 / DT do s:step(input({ throttle = 0.2 })) end
    h.assertTrue(s.c.gear <= gear, "then takes over again: " .. s.c.gear)
    -- A downshift that would throw the revs past redline is refused.
    local fast = sim(garage.byId("boxer"), "sim")
    fast.vx, fast.c.gear = 40, 3
    fast:step(input({ throttle = 1 }))
    local before = fast.c.gear
    fast:step(input({ throttle = 1, shiftDown = true }))
    h.assertEq(fast.c.gear, before, "no over-revving downshift")
  end)

  h.it("automatic gearbox holds its gear in a slide, and shifts up when the tyres spin near the top", function()
    local function slide(vy)
      local s = sim(garage.byId("boxer"), "sim")
      s.vx, s.vy, s.c.gear = 14, vy, 4
      for _ = 1, 0.3 / DT do s:step(input({ throttle = 1 })) end
      return s.c.gear
    end
    h.assertTrue(slide(0) < 4, "drops a gear on the straight")
    h.assertEq(slide(7), 4, "holds it sideways")
    -- Slowed right down in a tall gear, the slide over: straight to one that pulls.
    for _, spec in ipairs(garage) do
      if #spec.gears >= 4 then
        local s = sim(spec, "arcade")
        s.vx, s.c.gear, s.c.cornerHold = 14, #spec.gears, dynamics.K.CORNER_HOLD_TIME
        for _, w in ipairs(s.c.wheels) do w.omega = 14 / spec.wheelRadius end
        local left
        for i = 1, 0.6 / DT do
          local was = s.c.gear
          s:step(input({ throttle = 1 }))
          if not left and s.c.gear ~= was then left = i * DT end
        end
        h.assertTrue(left and left > 0.2 and left < 0.4, spec.name .. " lets the tall gear go")
        h.assertTrue(s.c.gear <= 3, spec.name .. " in gear " .. s.c.gear)
      end
    end
    -- Road speed at 85% of the upshift point, the driven wheels spinning past it.
    local s = sim(garage.byId("rocket"), "sim")
    local spec, c = s.c.spec, s.c
    local rpmPerMs = spec.gears[2] * spec.finalDrive * 60 / (2 * math.pi) / spec.wheelRadius
    s.vx, c.gear = spec.redline * 0.965 * 0.85 / rpmPerMs, 2
    s:step(input({ throttle = 1 }))
    for i = 3, 4 do c.wheels[i].omega = spec.redline * 1.01 / rpmPerMs / spec.wheelRadius end
    s:step(input({ throttle = 1 }))
    h.assertEq(c.gear, 3, "shifts up off the limiter")
  end)

  h.it("is frame-rate independent enough to race fairly", function()
    -- Same launch at half the step size must land within 1%.
    local spec = garage[2]
    local fine = sim(spec, "sport")
    local coarse = sim(spec, "sport")
    for _ = 1, 8 / DT do coarse:step(input({ throttle = 1 })) end
    local realDT = DT
    for _ = 1, 16 / DT do
      local fx, fy, mz = dynamics.step(fine.c, input({ throttle = 1 }), fine.vx, fine.vy, fine.r, realDT / 2)
      fine.vx = fine.vx + fx / spec.mass * realDT / 2
      fine.vy = fine.vy + fy / spec.mass * realDT / 2
      fine.r = fine.r + mz / spec.inertia * realDT / 2
    end
    h.assertNear(fine.vx, coarse.vx, coarse.vx * 0.01, "speed after 8s")
  end)
end)

-- Gas and brake together near a stop: the driven tyres spin, the others hold.
h.describe("burnouts", function()
  local function firstWith(drive)
    for _, spec in ipairs(garage) do
      if spec.drive == drive then return spec end
    end
  end

  local function burn(spec, t, seconds)
    local s = sim(spec, "arcade")
    for _ = 1, seconds / DT do s:step(input(t)) end
    return s
  end

  local function spins(s, front)
    local w = s.c.wheels[front and 1 or 3]
    return w.spin
  end

  local SPINS = { RWD = { false, true }, FWD = { true, false }, AWD = { true, true } }
  for _, spec in ipairs(garage) do
    local drive = spec.drive
    local frontSpins, rearSpins = SPINS[drive][1], SPINS[drive][2]
    h.it(spec.name .. " (" .. drive .. ") spins only its driven tyres, on the limiter in first", function()
      local s = burn(spec, { throttle = 1, brake = 1 }, 2)
      h.assertTrue(s.c.burnout > 0, "in a burnout")
      h.assertEq(spins(s, true) > 20, frontSpins, "front tyres spinning")
      h.assertEq(spins(s, false) > 20, rearSpins, "rear tyres spinning")
      h.assertEq(s.c.gear, 1)
      if not spec.motor then h.assertTrue(s.c.rpm > spec.redline * 0.85, "revs up high") end
      h.assertTrue(not s.c.reverse, "not backing up")
      if drive == "AWD" then
        h.assertBetween(s.vx, 0.5, 2, "AWD crawls: its brakes can't hold all four")
      else
        h.assertTrue(speedOf(s) < 0.3, "held on the spot")
      end
    end)
  end

  h.it("steered, RWD swings round the most and FWD the least", function()
    local function yaw(drive)
      return math.abs(burn(firstWith(drive), { throttle = 1, brake = 1, steer = 1 }, 2).r)
    end
    local rwd, fwd, awd = yaw("RWD"), yaw("FWD"), yaw("AWD")
    h.assertTrue(rwd > 0.8, "RWD turns on the spot: " .. rwd)
    h.assertTrue(fwd < awd and awd < rwd, string.format("FWD %.2f < AWD %.2f < RWD %.2f", fwd, awd, rwd))
  end)

  h.it("lets go into a launch when the brake comes off", function()
    local spec = firstWith("RWD")
    local s = burn(spec, { throttle = 1, brake = 1 }, 1)
    for _ = 1, 1.5 / DT do s:step(input({ throttle = 1 })) end
    h.assertTrue(s.c.burnout == 0 and s.vx > 4, "drives off")
  end)

  -- Off the brake, the smoke is no speed to shift up on: the car goes in first,
  -- on a launch's shove, and beats a plain start to 100 km/h.
  local function to100(s)
    for i = 1, 20 / DT do
      s:step(input({ throttle = 1 }))
      if i * DT < 0.8 then h.assertEq(s.c.gear, 1, "stays in first off the line") end
      if s.vx >= 100 / 3.6 then return i * DT end
    end
    return math.huge
  end
  for _, drive in ipairs({ "RWD", "FWD", "AWD" }) do
    h.it(drive .. " launches out of a burnout quicker than from standing", function()
      local spec = firstWith(drive)
      local standing = to100(sim(spec, "arcade"))
      local s = burn(spec, { throttle = 1, brake = 1 }, 1)
      local burnt = to100(s)
      h.assertTrue(burnt < standing - 0.2, string.format("%.2f s vs %.2f s", burnt, standing))
    end)
  end

  h.it("a dab of the brake is no burnout launch", function()
    local s = burn(firstWith("RWD"), { throttle = 1, brake = 1 }, 0.1)
    s:step(input({ throttle = 1 }))
    h.assertEq(s.c.launchTimer, 0)
  end)

  h.it("a burnout at the lights let go after the green is a good launch", function()
    local s = burn(firstWith("RWD"), { rev = 1, brake = 1 }, 1.5)
    dynamics.launch(s.c)
    s:step(input({ throttle = 1, brake = 1 }))
    s:step(input({ throttle = 1 }))
    h.assertTrue(s.c.launch >= 0.8 and s.c.launchTimer > 0, "launch " .. s.c.launch)
  end)

  h.it("is plain braking at speed", function()
    local s = sim(firstWith("RWD"), "arcade")
    s.vx = 20
    s:step(input({ throttle = 1, brake = 1 }))
    h.assertEq(s.c.burnout, 0)
  end)

  h.it("smokes at the lights without moving the car or backing it up", function()
    for _, drive in ipairs({ "RWD", "FWD", "AWD" }) do
      local s = burn(firstWith(drive), { rev = 1, brake = 1 }, 1.5)
      h.assertTrue(s.c.burnout > 0, drive .. " burning at the lights")
      h.assertTrue(speedOf(s) < 0.05, drive .. " stays on its spot")
      h.assertTrue(not s.c.reverse, drive .. " not in reverse")
    end
  end)

  h.it("shows on a car another game drives, from its pedals", function()
    local c = dynamics.new(firstWith("FWD"), "arcade")
    c.throttle, c.brake = 1, 1
    dynamics.showBurnout(c, 0)
    h.assertTrue(c.wheels[1].spin > 20 and c.wheels[3].spin == 0, "front tyres smoke")
    c.brake = 0
    dynamics.showBurnout(c, 0)
    h.assertEq(c.wheels[1].spin, 0, "and stop when it lets go")
  end)
end)

-- What each part of the handling added with diffs, per-axle tyres and turbos
-- is for.
h.describe("car character", function()

  local function variant(spec, changes)
    local copy = {}
    for k, v in pairs(spec) do copy[k] = v end
    for k, v in pairs(changes) do copy[k] = v end
    return copy
  end

  -- The rear wheels' drive, the one carrying more load first, over the last
  -- half second of a steady part-throttle corner.
  -- On fixed handling (SIM's tyres and the electronics SPORT had before it took
  -- ARCADE's), so a retune of a mode doesn't move what this measures.
  local function diffBench(spec)
    local modes = require("src.sim.modes")
    local t = modes.flat(modes.resolve(spec, "sim"))
    for k, v in pairs({ tc = 0.6, abs = 1, esc = 0.45, escSlide = math.rad(9), escUnder = 0.4, tcSlide = 0.45,
      steer = 0.9, caster = 0.75, hold = 0.75, slideDrop = 0.05, turn = 3, push = 0.4, carry = 0.5,
      brakeKick = 0.6, vector = 0.3, rollRear = 0.15, brakePull = 0.15, driftCarry = 0.6,
      throttleMap = 1, steering = 1 }) do t[k] = v end
    return t
  end
  local function rearDrive(spec, assist, throttle)
    -- Held in first, under the limiter: this is about the diff, not the gearbox.
    local s = sim(spec, "sim")
    s.c.assist = diffBench(spec)
    s.vx, s.c.gear = 12, 1
    local outside, inside = 0, 0
    for i = 1, 2.5 / DT do
      s:step(input({ steer = 0.5, throttle = throttle, manual = true }))
      if i > 2 / DT then
        local l, r = s.c.wheels[3], s.c.wheels[4]
        if l.fz < r.fz then l, r = r, l end
        outside, inside = outside + l.fx, inside + r.fx
      end
    end
    return outside, inside
  end

  h.it("a limited-slip diff sends the drive to the loaded outside wheel on the gas", function()
    local spec = garage.byId("muscle_monster")
    h.assertEq(spec.diff, "lsd")
    local outside, inside = rearDrive(spec, "diff", 0.35)
    local evenOut, evenIn = rearDrive(variant(spec, { diff = "even" }), "diff", 0.35)
    print(string.format("        lsd %.0f / %.0f N, even %.0f / %.0f N", outside, inside, evenOut, evenIn))
    h.assertTrue(outside > inside * 1.2, "outside wheel gets more")
    h.assertTrue(outside / inside > evenOut / evenIn + 0.1, "more than an even split gives it")
  end)

  h.it("off the gas a limited-slip diff shares evenly, so a lift stays calm", function()
    local spec = garage.byId("muscle_monster")
    local outside, inside = rearDrive(spec, "diff", 0)
    local evenOut, evenIn = rearDrive(variant(spec, { diff = "even" }), "diff", 0)
    h.assertNear(outside, evenOut, math.abs(evenOut) * 0.02 + 1, "outside")
    h.assertNear(inside, evenIn, math.abs(evenIn) * 0.02 + 1, "inside")
  end)

  -- Speed gained pulling out of a tight corner flat out.
  local function exitGain(spec, assist)
    local s = sim(spec, assist)
    s.vx = 12
    for _ = 1, 1 / DT do s:step(input({ steer = 0.45, throttle = 0.3 })) end
    local v0 = speedOf(s)
    for _ = 1, 1.2 / DT do s:step(input({ steer = 0.45, throttle = 1 })) end
    return speedOf(s) - v0
  end

  h.it("an open diff loses drive out of a tight corner, and traction control gives most of it back", function()
    local spec = garage.byId("samurai")
    h.assertEq(spec.diff, "open")
    local even = variant(spec, { diff = "even" })
    local simOpen, simEven = exitGain(spec, "sim"), exitGain(even, "sim")
    local fullOpen, fullEven = exitGain(spec, "full"), exitGain(even, "full")
    print(string.format("        sim open %.2f / even %.2f m/s, full open %.2f / even %.2f m/s", simOpen, simEven, fullOpen, fullEven))
    h.assertTrue(simOpen < simEven - 0.2, "the light wheel holds it back")
    h.assertTrue(fullEven - fullOpen < simEven - simOpen, "traction control brakes the spinning wheel")
  end)

  h.it("a locked diff pushes wide while both its wheels bite", function()
    local spec = garage.byId("baja_beast")
    h.assertEq(spec.diff, "locked")
    -- A moderate corner on a whiff of throttle. Harder, the truck lifts its
    -- inside wheel, and a locked axle then shoves the outside one round as a
    -- welded diff does.
    local function yaw(s)
      s.vx = 15
      local sum, n = 0, 0
      for i = 1, 2 / DT do
        s:step(input({ steer = 0.12, throttle = 0.15 }))
        if i * DT > 0.5 then sum, n = sum + math.abs(s.r), n + 1 end
      end
      return sum / n
    end
    local locked, even = yaw(sim(spec, "sport")), yaw(sim(variant(spec, { diff = "even" }), "sport"))
    print(string.format("        locked %.3f rad/s, even %.3f rad/s", locked, even))
    h.assertTrue(locked < even * 0.97, "turns less")
    h.assertTrue(locked > even * 0.6, "but still turns")
  end)

  h.it("a rear tyre that breaks away stays broken until it grips under its peak again", function()
    local spec = garage.byId("smiley")
    local s = sim(spec, "sim")
    s.vx = 18
    local flips, last, broke = 0, 0, false
    for i = 1, 3 / DT do
      s:step(input({ steer = i < 0.4 / DT and 1 or -0.3, throttle = 1 }))
      local target = s.c.wheels[4].breakTarget or 0
      if target ~= last then flips = flips + 1 end
      last = target
      if s.c.wheels[4].broken > 0.9 then broke = true end
    end
    print(string.format("        %d changes in 3 s of a power slide", flips))
    h.assertTrue(broke, "a power slide breaks the tail away")
    h.assertTrue(flips <= 6, "it doesn't flicker: " .. flips)
  end)

  h.it("loses next to no grip to breaking away in a steady corner at the limit", function()
    local function steady(spec, drop)
      local s = sim(spec, "sport")
      local copy = {}
      for k, v in pairs(require("src.sim.modes").flat(s.c.assist)) do copy[k] = v end
      copy.slideDrop = drop
      s.c.assist = copy
      s.vx = 30
      local peak = 0
      for i = 1, 6 / DT do
        s:step(input({ steer = 1, throttle = speedOf(s) < 30 and 0.5 or 0 }))
        if i > 2 / DT then peak = math.max(peak, math.abs(s.c.ay)) end
      end
      return peak
    end
    for _, spec in ipairs(garage) do
      local with, without = steady(spec, dynamics.ASSISTS.sport.slideDrop), steady(spec, 0)
      h.assertTrue(with > without * 0.985, string.format("%s %.3f g, %.3f without", spec.name, with / G, without / G))
    end
  end)

  -- Overspeed entry: full lock from 40 m/s for 0.8 s. How far the nose turned
  -- past the path, and how far the path turned (degrees).
  local function entry(spec, assist, brake, push)
    local s = sim(spec, assist)
    if push then
      local copy = {}
      for k, v in pairs(require("src.sim.modes").flat(s.c.assist)) do copy[k] = v end
      copy.push = push
      s.c.assist = copy
    end
    s.vx = 40
    local yaw = 0
    for _ = 1, 0.8 / DT do
      s:step(input({ steer = 1, brake = brake }))
      yaw = yaw + s.r * DT
    end
    local beta = math.atan2(s.vy, s.vx)
    return math.deg(math.abs(beta)), math.deg(math.abs(yaw - beta))
  end

  h.it("the arcade turn help won't swing the nose round past what the front tyres carry", function()
    for _, id in ipairs({ "muscle_monster", "baja_beast", "big_bull" }) do
      local spec = garage.byId(id)
      local nose = entry(spec, "arcade", 0)
      local free = entry(spec, "arcade", 0, 0)
      h.assertTrue(nose < free, string.format("%s nose %.1f deg, without the limit %.1f deg", spec.name, nose, free))
    end
  end)

  h.it("braking into a corner taken too fast tightens the line", function()
    for _, spec in ipairs(garage) do
      for _, assist in ipairs({ "arcade", "sport" }) do
        local _, path = entry(spec, assist, 0)
        local _, braked = entry(spec, assist, 0.4)
        h.assertTrue(braked > path + 2, string.format("%s %s: %.1f deg braked, %.1f not", spec.name, assist, braked, path))
      end
    end
  end)

  h.it("lifting mid-corner tucks an arcade car's nose in without spinning it", function()
    for _, spec in ipairs(garage) do
      local s = sim(spec, "arcade")
      s.vx = 24
      for _ = 1, 2.5 / DT do s:step(input({ throttle = speedOf(s) < 24 and 0.7 or 0.25, steer = 0.8 })) end
      local before, peak, slide = math.abs(s.r), 0, 0
      for _ = 1, 0.7 / DT do
        s:step(input({ steer = 0.8 }))
        peak = math.max(peak, math.abs(s.r))
        slide = math.max(slide, math.abs(s.c.beta))
      end
      -- A locked axle fights the tuck, as it fights any turn: it only has to
      -- hold its line rather than run wide.
      local least = spec.diff == "locked" and 1 or 1.02
      h.assertBetween(peak / before, least, 2, spec.name .. " yaw after the lift against before")
      h.assertTrue(slide < math.rad(15), spec.name .. " slid " .. math.deg(slide))
    end
  end)

  h.it("a turbo engine has the same peak power and more pull in the middle", function()
    local spec = garage.byId("rocket")
    h.assertEq(spec.curve, "turbo")
    local piston = variant(spec, { torqueCurve = engine.CURVES.piston, spool = 0 })
    local flat = variant(spec, { spool = 0 })
    h.assertNear(dynamics.peakPower(flat), dynamics.peakPower(piston), dynamics.peakPower(piston) * 0.01, "peak power")
    local function to100(car)
      local s = sim(car, "arcade")
      local t = 0
      while s.vx < 100 / 3.6 do s:step(input({ throttle = 1 })); t = t + DT end
      return t
    end
    h.assertTrue(to100(flat) < to100(piston), "quicker to 100")
  end)

  h.it("a turbo comes on boost over its spool time, and drops off it on a lift", function()
    local spec = garage.byId("quad_turbo")
    h.assertTrue(spec.spool > 0.2, "QUAD TURBO has lag")
    local s = sim(spec, "arcade")
    s.vx = 20
    -- Held in one gear: a shift lets the pressure go.
    for _ = 1, 1 / DT do s:step(input({ manual = true })) end
    h.assertTrue(s.c.spool < 0.1, "off boost after a lift: " .. s.c.spool)
    for _ = 1, 0.1 / DT do s:step(input({ throttle = 1, manual = true })) end
    h.assertBetween(s.c.spool, 0.15, 0.5, "building")
    for _ = 1, spec.spool / DT do s:step(input({ throttle = 1, manual = true })) end
    h.assertTrue(s.c.spool > 0.99, "on boost")
    s:step(input({ throttle = 1, manual = true, shiftUp = true }))
    for _ = 1, 0.08 / DT do s:step(input({ throttle = 1, manual = true })) end
    h.assertTrue(s.c.spool < 0.9, "a shift lets some go: " .. s.c.spool)
  end)

  h.it("a wheel running onto a kerb fast strikes it once, a slow one doesn't", function()
    local spec = garage[1]
    local function onto(speed)
      local c = dynamics.new(spec, "arcade")
      local go = { throttle = 0.5, brake = 0, steer = 0 }
      dynamics.step(c, go, speed, 0, 0, DT)
      c.wheels[2].surface, c.wheels[4].surface = "kerb", "kerb"
      dynamics.step(c, go, speed, 0, 0, DT)
      return c
    end
    h.assertTrue((onto(10).kerbStrike or 0) == 0, "slow: no strike")
    local c = onto(40)
    h.assertTrue(c.kerbStrike > 0.7, "fast: strikes " .. tostring(c.kerbStrike))
    h.assertTrue(c.wheels[2].bump > 0 and c.wheels[1].bump == 0, "only the wheels on it")
    c.kerbStrike = nil
    dynamics.step(c, { throttle = 0.5, brake = 0, steer = 0 }, 40, 0, 0, DT)
    h.assertEq(c.kerbStrike, nil, "riding along it is no new strike")
    for _ = 1, 1 / DT do dynamics.step(c, { throttle = 0.5, brake = 0, steer = 0 }, 40, 0, 0, DT) end
    h.assertEq(c.wheels[2].bump, 0, "the wheel settles")
  end)

  h.it("a kerb struck on one side twitches the car that way, a little", function()
    local spec = garage[1]
    local function twitch(a, b)
      local c = dynamics.new(spec, "arcade")
      local go = { throttle = 0.5, brake = 0, steer = 0 }
      local vx, vy, r, yaw = 50, 0, 0, 0
      dynamics.step(c, go, vx, vy, r, DT)
      c.wheels[a].surface, c.wheels[b].surface = "kerb", "kerb"
      for _ = 1, 1 / DT do
        local fx, fy, mz = dynamics.step(c, go, vx, vy, r, DT)
        vy = vy + (fy / spec.mass - r * vx) * DT
        r = r + mz / spec.inertia * DT
        yaw = yaw + r * DT
      end
      return math.deg(yaw)
    end
    local right, left = twitch(2, 4), twitch(1, 3)
    h.assertBetween(right, 0.5, 4, "towards the struck side")
    h.assertBetween(left, -4, -0.5, "and the other way")
  end)

  -- Two wheels on one side run off onto grass at speed for a second: how far
  -- the car turns, in degrees, and the speed it keeps.
  local function offOnto(a, b, speed, tier)
    local spec = garage[1]
    local c = dynamics.new(spec, tier or "arcade")
    local go = { throttle = 0.5, brake = 0, steer = 0 }
    local vx, vy, r, yaw = speed, 0, 0, 0
    dynamics.step(c, go, vx, vy, r, DT)
    c.wheels[a].surface, c.wheels[b].surface = "grass", "grass"
    for _ = 1, 1 / DT do
      local fx, fy, mz = dynamics.step(c, go, vx, vy, r, DT)
      vx = vx + (fx / spec.mass + r * vy) * DT
      vy = vy + (fy / spec.mass - r * vx) * DT
      r = r + mz / spec.inertia * DT
      yaw = yaw + r * DT
    end
    return math.deg(yaw), vx, c
  end

  h.it("running onto grass fast digs in: a jolt once, and a tug that way", function()
    local K = dynamics.K
    local right, kept, c = offOnto(2, 4, 40)
    h.assertTrue(c.dugIn and c.dugIn > 0.9, "a full dig at 40 m/s")
    h.assertTrue(c.wheels[2].dig < 0.2, "and it settles")
    local left = offOnto(1, 3, 40)
    local twist, roll = K.DIG_TWIST, K.DIG_ROLL
    K.DIG_TWIST, K.DIG_ROLL = 0, 0
    local plain, plainKept = offOnto(2, 4, 40)
    K.DIG_TWIST, K.DIG_ROLL = twist, roll
    print(string.format("        right %.2f deg (%.2f without digging in), left %.2f, kept %.1f of %.1f m/s",
      right, plain, left, kept, plainKept))
    h.assertTrue(right > plain + 0.5 and right < 6, "pulled towards the grass, a little")
    h.assertTrue(left < -0.5, "the other way on the other side")
    h.assertTrue(math.abs(kept - plainKept) < 1, "a tug, not a brake")
    local _, _, slow = offOnto(2, 4, 10)
    h.assertEq(slow.dugIn, nil, "a slow wheel doesn't dig in")
  end)

  h.it("the AI plans its corners from the grip each car really holds", function()
    for _, spec in ipairs(garage) do
      local mu = dynamics.cornerGrip(spec, "arcade")
      h.assertBetween(mu / (spec.grip * dynamics.ASSISTS.arcade.grip), 0.85, 1.12, spec.name)
      h.assertEq(dynamics.cornerGrip(spec, "arcade"), mu, "worked out once")
    end
  end)

  h.it("each car's held drift runs at its own angle", function()
    local function angle(spec)
      local s = sim(spec, "arcade")
      s.vx = 35
      local sum, n = 0, 0
      for i = 1, 2.5 / DT do
        s:step(input({ steer = 1, handbrake = true, throttle = 1, keyboard = true }))
        if i > 1.5 / DT then sum, n = sum + math.abs(s.c.beta), n + 1 end
      end
      return math.deg(sum / n)
    end
    local tofu, hatch = angle(garage.byId("tofu_runner")), angle(garage.byId("hot_hatch"))
    print(string.format("        TOFU RUNNER %.0f deg, HOT HATCH %.0f deg", tofu, hatch))
    h.assertTrue(tofu > hatch + 3, "the drift car runs wider")
  end)
end)

h.describe("kicks", function()
  -- At 25 m/s: half a second straight, an entry, then steered in for 0.3 s
  -- (a feint, 0.5 s) and held on the gas steering into the corner. The longest stretch past
  -- 15 degrees, the most it slid, and the biggest kick.
  local function entry(spec, assist, kind, extra)
    local s = sim(spec, assist)
    s.vx = 25
    local function step(t)
      for k, v in pairs(extra or {}) do t[k] = v end
      s:step(input(t))
    end
    for _ = 1, 0.5 / DT do step({ throttle = 0.5, keyboard = true }) end
    if kind == "feint" then
      for _ = 1, 0.25 / DT do step({ throttle = 0.5, steer = -1, keyboard = true }) end
    elseif kind == "lift" then
      for _ = 1, 1.2 / DT do step({ throttle = 1, steer = 1, keyboard = true }) end
    elseif kind == "clutch" then
      for _ = 1, 0.6 / DT do step({ throttle = 1, steer = 1, keyboard = true }) end
      step({ throttle = 1, steer = 1, keyboard = true, shiftDown = true })
    end
    local slid, peak, kick, t = 0, 0, s.c.kick, 0
    for _ = 1, 3 / DT do
      t = t + DT
      local steerIn = kind == "feint" and 0.5 or 0.3
      step({ throttle = (kind == "lift" and t < 0.25) and 0 or 1, steer = t < steerIn and 1 or 0.7, keyboard = true })
      kick = math.max(kick, s.c.kick)
      local beta = math.abs(s.c.beta)
      peak = math.max(peak, beta)
      if beta > math.rad(15) then slid = slid + DT end
    end
    return slid, math.deg(peak), kick
  end

  h.it("a feint out of a straight starts a held drift in every car", function()
    for _, spec in ipairs(garage) do
      local slid, peak = entry(spec, "arcade", "feint")
      local plain = select(2, entry(spec, "arcade", "none"))
      h.assertTrue(slid > 0.8, string.format("%s slid %.2fs", spec.name, slid))
      h.assertBetween(peak, 25, 60, spec.name .. " drift angle")
      h.assertTrue(plain < 15, spec.name .. " slid without a feint: " .. plain)
    end
  end)

  h.it("a feint on SPORT loosens the tail, and SIM leaves it to the tyres", function()
    local spec = garage.byId("tofu_runner")
    h.assertTrue(entry(spec, "sport", "feint") > 0.3, "sport")
    h.assertEq(select(3, entry(spec, "sim", "feint")), 0, "no kick on sim")
  end)

  h.it("the AI and AUTO GAS never kick", function()
    local spec = garage.byId("tofu_runner")
    for _, kind in ipairs({ "feint", "lift", "clutch" }) do
      h.assertEq(select(3, entry(spec, "arcade", kind, { ai = true })), 0, kind .. " by the AI")
      h.assertEq(select(3, entry(spec, "arcade", kind, { autoGas = true })), 0, kind .. " on AUTO GAS")
    end
  end)

  -- Held flat, a car picks up speed through a long corner and the turn opens out.
  local function heldTurn(spec, assist, kmh, extra)
    local s = sim(spec, assist)
    s.vx = kmh / 3.6
    local t = { steer = 1, throttle = 1, keyboard = true }
    for k, v in pairs(extra or {}) do t[k] = v end
    for _ = 1, 3 / DT do s:step(input(t)) end
    return speedOf(s) * 3.6, speedOf(s) / math.abs(s.r)
  end

  h.it("AUTO GAS eases off in a hard turn, so the car holds its line", function()
    for _, spec in ipairs(garage) do
      local flatSpeed, flatRadius = heldTurn(spec, "arcade", 72)
      local autoSpeed, autoRadius = heldTurn(spec, "arcade", 72, { autoGas = true })
      -- OPEN WHEELER slows least: flat, it runs so wide that it gains little speed.
      h.assertTrue(autoSpeed < flatSpeed * 0.95, string.format("%s %.0f km/h (flat %.0f)", spec.name, autoSpeed, flatSpeed))
      h.assertTrue(autoRadius < flatRadius * 0.9, string.format("%s %.0f m (flat %.0f)", spec.name, autoRadius, flatRadius))
    end
  end)

  h.it("AUTO GAS keeps the gas in a drift and on boost", function()
    local spec = garage.byId("hot_hatch")
    local c = dynamics.new(spec, "arcade")
    c.steerInput = 1
    for _ = 1, 0.5 / DT do
      dynamics.step(c, input({ steer = 1, throttle = 1, keyboard = true, autoGas = true, handbrake = true }), 25, 0, 0, DT)
    end
    h.assertEq(c.autoGas or 1, 1, "drifting")
    c = dynamics.new(spec, "arcade")
    c.steerInput, c.boostTank = 1, spec.boostTime
    -- One press lights it.
    for i = 1, 0.3 / DT do
      dynamics.step(c, input({ steer = 1, throttle = 1, keyboard = true, autoGas = true, boost = i == 1 }), 25, 0, 0, DT)
    end
    h.assertEq(c.boostState, "active", "lit")
    h.assertEq(c.autoGas or 1, 1, "boosting")
  end)

  h.it("ARCADE grips harder with speed, so a fast car still turns", function()
    for _, spec in ipairs(garage) do
      local arcade = dynamics.ASSISTS.arcade
      h.assertEq(dynamics.tierGrip(arcade, 20), arcade.grip, "no change at 72 km/h")
      h.assertEq(dynamics.tierGrip(dynamics.ASSISTS.sim, 60), dynamics.ASSISTS.sim.grip, "SIM is left as it was")
      h.assertTrue(dynamics.tierGrip(dynamics.ASSISTS.sport, 60) > dynamics.ASSISTS.sport.grip, "SPORT has it too")
      local _, radius = heldTurn(spec, "arcade", 180, { throttle = 0.6 })
      local flat = spec.grip * arcade.grip * G
      -- Without it the radius is v^2 over the tyres' grip, about 130-200 m here.
      h.assertTrue(radius < (180 / 3.6) ^ 2 / flat, string.format("%s %.0f m", spec.name, radius))
    end
  end)

  h.it("lifting all at once at the limit kicks the tail out", function()
    for _, spec in ipairs(garage) do
      local slid, _, kick = entry(spec, "arcade", "lift")
      h.assertTrue(kick > 0, spec.name .. " no kick")
      h.assertTrue(slid > 0.3, string.format("%s slid %.2fs", spec.name, slid))
    end
  end)

  h.it("a clutch kick needs drive at the back", function()
    h.assertTrue(entry(garage.byId("tofu_runner"), "arcade", "clutch") > 1, "RWD")
    h.assertTrue(entry(garage.byId("4wd_monster"), "arcade", "clutch") > 0.5, "AWD")
    h.assertEq(select(3, entry(garage.byId("hot_hatch"), "arcade", "clutch")), 0, "FWD")
  end)

  h.it("a slalom out of a straight is not a feint", function()
    local s = sim(garage.byId("tofu_runner"), "arcade")
    s.vx = 30
    for _ = 1, 0.6 / DT do s:step(input({ throttle = 1, keyboard = true })) end
    local kicked = 0
    for i = 1, 4 / DT do
      -- The first swing back is a feint; after it the steering is never steady.
      local steer = (i * DT) % 1.2 < 0.6 and 1 or -1
      s:step(input({ steer = steer, throttle = 1, keyboard = true }))
      if s.c.kick > 0 and i * DT > 1 then kicked = kicked + 1 end
    end
    h.assertEq(kicked, 0, "kicked mid-slalom")
  end)
end)

h.describe("downshift bite", function()
  local RPM = 60 / (2 * math.pi)
  -- Peak slip angle off the gas in a corner at 28 m/s, with or without a downshift.
  local function corner(spec, assist, steer, down)
    local s = sim(spec, assist)
    s.vx = 28
    for g = 1, #spec.gears do
      s.c.gear = g
      if 28 / spec.wheelRadius * spec.gears[g] * spec.finalDrive * RPM < spec.redline * 0.6 then break end
    end
    for _ = 1, 1.5 / DT do s:step(input({ throttle = 0.3, steer = steer, manual = true })) end
    s:step(input({ steer = steer, manual = true, shiftDown = down }))
    local peak = 0
    for _ = 1, 1.2 / DT do
      s:step(input({ steer = steer, manual = true }))
      peak = math.max(peak, math.abs(s.c.beta))
    end
    return math.deg(peak), s.c
  end

  h.it("steps a rear-drive tail out on SIM", function()
    for _, id in ipairs({ "tofu_runner", "rocket", "smiley", "apex" }) do
      local spec = garage.byId(id)
      -- Short of the limit: at 0.12 TOFU RUNNER's inside rear is in the air, and
      -- a wheel off the road has nothing to slide on.
      local lift, down = corner(spec, "sim", 0.1, false), corner(spec, "sim", 0.1, true)
      h.assertTrue(down > lift + 5, string.format("%s %.1f deg, %.1f on a lift", spec.name, down, lift))
    end
  end)

  h.it("is blipped away on ARCADE and FULL", function()
    for _, assist in ipairs({ "arcade", "full" }) do
      local _, c = corner(garage.byId("tofu_runner"), assist, 0.3, true)
      h.assertEq(c.engineBite, 0, assist)
    end
  end)
end)

h.describe("gutters", function()
  -- Mean sideways g over a held full-lock right-hander at 22 m/s, the inside
  -- (right) wheels in a gutter or not.
  local function corner(spec, hooked)
    local s = sim(spec, "arcade")
    s.vx = 22
    local sum, n = 0, 0
    for i = 1, 4 / DT do
      if hooked then
        for _, k in ipairs({ 2, 4 }) do s.c.wheels[k].hookX, s.c.wheels[k].hookY = 0, 1 end
      end
      s:step(input({ throttle = speedOf(s) < 22 and 0.6 or 0, steer = 1 }))
      if i > 2 / DT then sum, n = sum + math.abs(s.c.ay), n + 1 end
    end
    return sum / n / G
  end

  h.it("hold a car round a corner harder than its tyres alone", function()
    for _, spec in ipairs(garage) do
      local plain, hooked = corner(spec, false), corner(spec, true)
      h.assertTrue(hooked > plain + 0.05, string.format("%s %.2f g, %.2f without", spec.name, hooked, plain))
    end
  end)

  h.it("only push a wheel back in, never out", function()
    local spec = garage.byId("tofu_runner")
    local c = dynamics.new(spec, "arcade")
    for _, w in ipairs(c.wheels) do w.hookX, w.hookY = 0, 1 end
    -- Sliding further in, towards the gutter: the wall has nothing to do.
    local _, inward = dynamics.step(c, input(), 20, 2, 0, DT)
    local free = dynamics.new(spec, "arcade")
    local _, plain = dynamics.step(free, input(), 20, 2, 0, DT)
    h.assertTrue(math.abs(inward - plain) < 1, "pushed while sliding in")
  end)
end)

h.describe("brake tap", function()
  -- A tier with the tap, whichever take ARCADE is on.
  local function tapSim(spec, kick)
    local s = sim(spec, "arcade")
    local copy = {}
    for k, v in pairs(require("src.sim.modes").flat(s.c.assist)) do copy[k] = v end
    copy.brakeKick = kick or 1
    s.c.assist = copy
    s.vx = 25
    return s
  end
  -- Steer in, press the brake for `press` seconds, then hold the gas: the most
  -- the tail swings out.
  local function slide(spec, press, extra, kick)
    local s = tapSim(spec, kick)
    for _ = 1, 0.4 / DT do s:step(input({ steer = 0.8, throttle = 0.6 })) end
    for _ = 1, press / DT do s:step(input({ steer = 0.8, brake = 1 })) end
    local most = 0
    for _ = 1, 1.5 / DT do
      local i = input({ steer = 0.8, throttle = 1 })
      for k, v in pairs(extra or {}) do i[k] = v end
      s:step(i)
      most = math.max(most, math.abs(s.c.beta))
    end
    return math.deg(most)
  end

  h.it("a quick tap while steering hard starts a drift, on every drive", function()
    for _, id in ipairs({ "hot_hatch", "4wd_monster", "rocket", "smiley" }) do
      local spec = garage.byId(id)
      h.assertTrue(slide(spec, 0.15) > 20, spec.name .. " slid only " .. slide(spec, 0.15))
    end
  end)

  h.it("and with AUTO GAS, which holds no other kick", function()
    local spec = garage.byId("rocket")
    h.assertTrue(slide(spec, 0.15, { autoGas = true }) > 20)
  end)

  h.it("braking for the corner isn't a tap", function()
    for _, id in ipairs({ "hot_hatch", "rocket" }) do
      local spec = garage.byId(id)
      h.assertNear(slide(spec, 0.8), slide(spec, 0.8, nil, 0), 1e-9, spec.name .. " slides as it would without the tap")
      h.assertTrue(slide(spec, 0.15, nil, 0) < 15, spec.name .. " doesn't slide from a tap without it")
    end
  end)
end)


h.describe("engine character", function()
  local function variant(spec, changes)
    local copy = {}
    for k, v in pairs(spec) do copy[k] = v end
    for k, v in pairs(changes) do copy[k] = v end
    return engine.build(copy)
  end

  -- rpm after revving a free engine at the lights for this long.
  local function revved(spec, seconds)
    local c = dynamics.new(spec, "arcade")
    c.rpm = spec.idleRpm
    for _ = 1, seconds / DT do engine.run(c, 0, 0, DT, 1) end
    return c.rpm
  end

  h.it("a light flywheel revs up quicker and a heavy one slower, and none of it changes the pull", function()
    local spec = garage.byId("wedge")
    local light, stock, heavy = variant(spec, { flywheel = "light" }), variant(spec, { flywheel = "stock" }),
      variant(spec, { flywheel = "heavy" })
    h.assertTrue(revved(light, 0.3) > revved(stock, 0.3) + 300, "light snaps up")
    h.assertTrue(revved(heavy, 0.3) < revved(stock, 0.3) - 300, "heavy swells")
    h.assertEq(dynamics.peakPower(light), dynamics.peakPower(heavy))
  end)

  h.it("anti-lag holds the boost through a lift, so the pull comes back sooner", function()
    local spec = garage.byId("4wd_monster")
    h.assertTrue(spec.antilag, "4WD MONSTER runs anti-lag")
    local function liftThenGas(s)
      local c = dynamics.new(s, "arcade")
      c.rpm, c.spool = s.redline * 0.6, 1
      for _ = 1, 1 / DT do engine.run(c, 0, c.rpm, DT) end
      return c.spool, engine.run(c, 1, c.rpm, DT)
    end
    local heldSpool, heldPull = liftThenGas(spec)
    local lostSpool, lostPull = liftThenGas(variant(spec, { antilag = false }))
    h.assertTrue(heldSpool > 0.8 and lostSpool < 0.05, "spool after a second off")
    h.assertTrue(heldPull > lostPull * 1.2, "more pull straight back on the gas")
  end)

  h.it("a second cam kicks in at its switch with the same kind of peak power", function()
    local spec = garage.byId("hot_hatch")
    h.assertEq(spec.curve, "cam")
    h.assertEq(spec.turbos, 0)
    local below = engine.shape(spec, engine.CAM_SWITCH - 0.03)
    local above = engine.shape(spec, engine.CAM_SWITCH + 0.03)
    h.assertTrue(above > below * 1.15, "a step in the pull, not a slope")
    local plain = variant(spec, { cam = "fixed" })
    h.assertTrue(engine.shape(plain, 0.5) > engine.shape(spec, 0.5), "softer low down than a plain engine")
  end)

  h.it("an engine that says nothing of its character gets what any engine of its build did", function()
    local spec = garage.byId("tofu_runner")
    local plain = variant(spec, { note = "plain", flywheel = "stock" })
    h.assertEq(plain.revRate, 1)
    h.assertEq(plain.blowoff, "none", "no turbo, nothing to vent")
    h.assertEq(garage.byId("apex").blowoff, "flutter", "a sequential pair chops the air")
    h.assertEq(garage.byId("open_wheeler").blowoff, "none", "a race wastegate just opens")
    h.assertEq(garage.byId("six_shooter").blowoff, "valve")
  end)
end)

h.describe("fast arcade corners", function()
  -- Accelerate through the automatic gears so spool and shifts match a run-up.
  local function approach(spec, speed)
    local s = sim(spec, "arcade")
    local gas = input({ throttle = 1 })
    for _ = 1, 30 / DT do
      s:step(gas)
      if s.vx >= speed then return s end
    end
    error(spec.name .. " did not reach entry speed")
  end

  local function corner(spec, speed, steer, tap, unwind)
    local s = approach(spec, speed)
    local gas = input({ throttle = 1, steer = steer })
    local peak = 0
    for tick = 1, 2 / DT do
      gas.handbrake = tick <= tap
      if unwind and tick > tap + unwind then gas.steer = 0 end
      s:step(gas)
      for i = 1, 2 do
        local w = s.c.wheels[i]
        peak = math.max(peak, math.abs(w.alpha) / w.peakSlip)
      end
    end
    return s, math.deg(s.a + math.atan2(s.vy, s.vx)), peak
  end

  h.it("a fast held slide bends the path and keeps exit speed", function()
    for _, id in ipairs({ "tofu_runner", "4wd_monster" }) do
      local spec = garage.byId(id)
      for _, sign in ipairs({ -1, 1 }) do
        -- A full second of handbrake, so the entry earns its hold (K.HOLD_GRADE).
        local s, path = corner(spec, 45, sign * 0.75, 120)
        -- The drift's carry (K.DRIFT_CARRY) takes it round: about 50 degrees
        -- in the 2 s before it, 102 with it on TOFU. MONSTER holds its drifts
        -- for less (driftHold), so it carries less (K.DRIFT_CARRY_HOLD): 86.
        local lo, hi = 98, 110
        if id == "4wd_monster" then lo, hi = 82, 92 end
        h.assertBetween(path * sign, lo, hi, id .. " travel")
        -- Held steering into the corner, it settles near 22 degrees.
        h.assertTrue(s.c.hold > 0.2 and math.abs(s.c.beta) > math.rad(18), id .. " still sliding")
        h.assertTrue(speedOf(s) > (id == "tofu_runner" and 40.3 or 42.6), id .. " speed")
      end
    end
  end)

  h.it("centring the stick lets a fast hold go, and slower entries hold", function()
    local spec = garage.byId("tofu_runner")
    local centred = corner(spec, 45, 0.75, 120, 12)
    h.assertEq(centred.c.hold, 0, "centred")
    local slow, path = corner(spec, 30, 0.75, 120)
    h.assertBetween(path, 57, 64, "slow path")
    h.assertTrue(slow.c.hold > 0.55, "slow hold")
  end)

  h.it("eases the lift response back in after a catch", function()
    local s = sim(garage.byId("tofu_runner"), "arcade")
    s.vx, s.c.rollWait = 30, 1
    local coast = input()
    for _ = 1, 0.25 / DT do s:step(coast) end
    h.assertEq(s.c.rollOff, 0, "still settling")
    for _ = 1, 0.5 / DT do s:step(coast) end
    h.assertBetween(s.c.rollOff, 0.4, 0.7, "partial return")
    for _ = 1, 0.5 / DT do s:step(coast) end
    h.assertTrue(s.c.rollOff > 0.95, "ready for the next lift")
  end)

  h.it("reward easing off for a tighter line and staying on the gas for exit speed", function()
    for _, spec in ipairs(garage) do
      local function exit(throttle)
        local s = approach(spec, 35)
        local drive = input({ throttle = throttle, steer = 1 })
        for _ = 1, 2 / DT do s:step(drive) end
        return math.deg(s.a + math.atan2(s.vy, s.vx)), speedOf(s)
      end
      local wide, fast = exit(1)
      local tight, slow = exit(0.2)
      h.assertTrue(tight > wide + 0.5, spec.name .. " throttle changes the line")
      h.assertTrue(fast > slow + 2, spec.name .. " full throttle earns exit speed")
    end
  end)

  h.it("powered AWD has steering range before front scrub", function()
    for _, spec in ipairs(garage) do
      if spec.drive == "AWD" then
        local _, shallow = corner(spec, 45, 0.35, 0)
        local s, full, peak = corner(spec, 45, 1, 0)
        h.assertTrue(full > shallow + 6 and full > 44, spec.name .. " steering range")
        h.assertTrue(peak < 1, spec.name .. " front slip " .. peak)
        h.assertEq(s.c.hold, 0, spec.name .. " plain turn")
      end
    end
  end)

  -- A hard stop from 40 m/s, untouched wheel: how far the nose turns.
  local function stopTurn(spec, assist, brake, travel, ai, noABS)
    local s = sim(spec, assist)
    if noABS then
      local copy = require("src.sim.modes").flat(s.c.assist)
      copy.abs = 0
      s.c.assist = copy
    end
    s.vx, s.c.travel = 40, travel
    for _ = 1, 6 / DT do
      if math.sqrt(s.vx ^ 2 + s.vy ^ 2) < 1 then break end
      s:step(input({ brake = brake, ai = ai }))
    end
    return math.deg(s.a)
  end

  h.it("a hard stop pulls a little to one side, more without ABS", function()
    local spec = garage.byId("wedge")
    local left, right = stopTurn(spec, "arcade", 1, 0), stopTurn(spec, "arcade", 1, 37)
    h.assertTrue(left * right < 0, "stops pull both ways")
    h.assertBetween(math.abs(left), 0.5, 3, "arcade pull")
    h.assertBetween(math.abs(stopTurn(spec, "sport", 1, 0)), 1.5, 5, "sport pull")
    -- SIM keeps the car's ABS, so even stamped on it only pulls; without ABS
    -- the rears lock and swap ends.
    h.assertBetween(math.abs(stopTurn(spec, "sim", 0.7, 0)), 1.5, 10, "sim threshold pull")
    h.assertBetween(math.abs(stopTurn(spec, "sim", 1, 0)), 1, 10, "sim stamped on, with ABS")
    h.assertTrue(math.abs(stopTurn(garage.byId("smiley"), "sim", 1, 0, nil, true)) > 90, "locked rears spin")
    h.assertEq(stopTurn(spec, "arcade", 1, 0, true), 0, "the AI stops straight")
    h.assertEq(stopTurn(spec, "full", 1, 0), 0, "full stops straight")
    -- The same stop pulls the same way every time.
    h.assertEq(stopTurn(spec, "arcade", 1, 0), left, "repeatable")
  end)
end)
