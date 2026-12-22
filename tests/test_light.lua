-- The light on the cars: which lamps they're under, and who stands in whose beams.
local h = require("tests.harness")
local light = require("src.render.car_light")
local environment = require("src.render.environment")
local garage = require("src.entities.garage")
local M = require("src.config").METER

local RANGE = 48 * M

local function car(x, y) return { drawX = x * M, drawY = y * M, width = 1.8 * M, length = 4.4 * M } end

h.describe("light on the cars", function()
  h.it("a car is under its two nearest lamps, the near one counting more", function()
    local lamps = light.lamps({ { x = 10 * M, y = 0 }, { x = -30 * M, y = 0 }, { x = 0, y = 45 * M }, { x = 900 * M, y = 0 } }, RANGE)
    local near = light.near(lamps, 0, 0, {})
    h.assertNear(near[1].d, 10 * M, 0.01)
    h.assertNear(near[2].d, 30 * M, 0.01)
    h.assertTrue(near[1].dx < -0.99, "the shadow falls away from the lamp")
    h.assertTrue(near[1].weight > near[2].weight and near[2].weight > 0, "the near one counts more")
  end)

  h.it("finds the same lamps as looking at every one", function()
    local rng = love.math.newRandomGenerator(4)
    local spots = {}
    for i = 1, 300 do spots[i] = { x = rng:random(-4000, 4000), y = rng:random(-4000, 4000) } end
    local lamps, out = light.lamps(spots, RANGE), {}
    for _ = 1, 200 do
      local x, y = rng:random(-4000, 4000), rng:random(-4000, 4000)
      local all = {}
      for i, s in ipairs(spots) do all[i] = math.sqrt((s.x - x) ^ 2 + (s.y - y) ^ 2) end
      table.sort(all)
      light.near(lamps, x, y, out)
      for i = 1, 2 do
        if all[i] < RANGE then h.assertNear(out[i].d, all[i], 0.01) else h.assertEq(out[i].weight, 0) end
      end
    end
  end)

  h.it("no lamp jumps in or out as a car drives past a row of them", function()
    local spots = {}
    for i = 0, 12 do spots[#spots + 1] = { x = i * 55 * M, y = (i % 2 == 0 and 9 or -9) * M } end
    local lamps, before, now = light.lamps(spots, RANGE), nil, {}
    for step = 0, 6000 do
      light.near(lamps, step * 0.1 * M, 0, now)
      -- By lamp, told apart by where it stands.
      local weights = {}
      for i = 1, 2 do
        if now[i].weight > 0 then
          weights[math.floor(step * 0.1 - now[i].dx * now[i].d / M + 0.5)] = now[i].weight
        end
      end
      for k, w in pairs(weights) do
        h.assertTrue(math.abs(w - (before and before[k] or before and 0 or w)) < 0.03, "a lamp jumped in at " .. step)
      end
      for k, w in pairs(before or {}) do h.assertTrue(weights[k] or w < 0.03, "a lamp jumped out at " .. step) end
      before = weights
    end
  end)

  h.it("only cars ahead and inside the beam stand in it, four at most", function()
    local me = car(0, 0)
    local n, list = light.blockers(me, { me, car(20, 1), car(-20, 0), car(20, 40), car(90, 0) }, 0, 0, 0, 74, 46)
    h.assertEq(n, 1)
    h.assertNear(list[1][1], 20, 0.01)
    h.assertNear(list[1][2], 1, 0.01)
    h.assertEq(list[2][3], 0, "the rest are blank")
    n = light.blockers(me, { car(0, 20) }, 0, 0, math.pi / 2, 74, 46)
    h.assertEq(n, 1, "it turns with the car")
    n = light.blockers(me, { car(10, 0), car(15, 0), car(20, 0), car(25, 0), car(30, 0) }, 0, 0, 0, 74, 46)
    h.assertEq(n, 4)
  end)

  h.it("every time of day has a shadow for the cars, longest at dusk", function()
    for name, env in pairs(environment.TIMES) do
      h.assertTrue(env.sunReach > 0, name)
      if name ~= "dusk" then h.assertTrue(env.sunReach < environment.TIMES.dusk.sunReach, name) end
    end
  end)

  h.it("a tall car throws a longer shadow than a low one", function()
    h.assertTrue(light.height(garage.byId("big_bull")) > light.height(garage.byId("open_wheeler")))
  end)

  h.it("the shading bench writes its numbers into car_look and nothing else", function()
    local bench = require("tests.shading_bench")
    local look = require("src.render.car_look")
    local f = assert(io.open("src/render/car_look.lua", "r"))
    local text = f:read("*a")
    f:close()
    local numbers, count = {}, 0
    for _, row in ipairs(bench.ROWS) do
      if row.key then
        numbers[row.key], count = look[row.key], count + 1
        h.assertTrue(look[row.key] >= row.min and look[row.key] <= row.max, row.key .. " is off its slider")
      end
    end
    for key in pairs(look) do
      h.assertTrue(numbers[key], key .. " has no slider")
      count = count - 1
    end
    h.assertEq(count, 0)
    h.assertEq(bench.patch(text, numbers), text)
    numbers.lit = 0.12345
    local out = (loadstring or load)(bench.patch(text, numbers))()
    h.assertNear(out.lit, 0.123, 1e-9)
    h.assertEq(out.shade, look.shade)
  end)
end)
