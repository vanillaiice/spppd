-- The race setup's car stats.
local h = require("tests.harness")
local garage = require("src.entities.garage")
local stats = require("src.sim.car_stats")

h.describe("car stats", function()
  h.it("ship for every car, and match how each car drives now (else run make car-stats)", function()
    for _, spec in ipairs(garage) do
      local shipped = stats.shipped[spec.id]
      h.assertTrue(shipped ~= nil, spec.name .. " has no shipped stats")
      local now = stats.round(stats.measure(spec))
      for _, key in ipairs(stats.ORDER) do
        if key == "control" then
          for _, mode in ipairs(stats.MODES) do
            h.assertNear(shipped.control[mode], now.control[mode], math.abs(now.control[mode]) * 0.005 + 0.051,
              spec.name .. " control on " .. mode)
          end
        else
          h.assertNear(shipped[key], now[key], math.abs(now[key]) * 0.005 + 1e-9, spec.name .. " " .. key)
        end
      end
    end
  end)

  h.it("give every car all six, each scored 0..1", function()
    for _, spec in ipairs(garage) do
      local s = stats.of(spec)
      for _, key in ipairs(stats.ORDER) do
        h.assertTrue(s[key] ~= nil, key)
        h.assertBetween(s[key].score, 0, 1, spec.name .. " " .. key)
        h.assertTrue(#s[key].text > 0, key .. " text")
      end
      h.assertTrue(stats.of(spec) == s, "worked out once")
    end
  end)

  h.it("rank the obvious ones the obvious way", function()
    local quad, hatch = stats.of(garage.byId("quad_turbo")), stats.of(garage.byId("hot_hatch"))
    h.assertTrue(quad.speed.value > hatch.speed.value, "QUAD TURBO is faster than the HOT HATCH")
    h.assertTrue(quad.accel.value < hatch.accel.value, "and gets to 100 sooner")
    local tofu, bull = stats.of(garage.byId("tofu_runner")), stats.of(garage.byId("big_bull"))
    h.assertTrue(tofu.handling.score > bull.handling.score, "TOFU RUNNER handles better than BIG BULL")
  end)

  -- Each car's ECU map sets how much it forgives (src/sim/modes.lua).
  h.it("rate a hot hatch easier to control than a mid-engined exotic, and every mode harder than the last", function()
    for _, mode in ipairs(stats.MODES) do
      local hatch = stats.of(garage.byId("hot_hatch"), mode).control
      for _, id in ipairs({ "screamer", "wedge", "rocket", "open_wheeler" }) do
        h.assertTrue(stats.of(garage.byId(id), mode).control.value > hatch.value + 2, id .. " on " .. mode)
      end
    end
    h.assertEq(stats.of(garage.byId("hot_hatch"), "arcade").control.text, "easy")
    h.assertEq(stats.of(garage.byId("open_wheeler"), "sim").control.text, "expert")
    -- All-wheel drive forgives more than rear drive, on every mode.
    local function mean(drive, mode)
      local sum, n = 0, 0
      for _, spec in ipairs(garage) do
        if spec.drive == drive then sum, n = sum + stats.of(spec, mode).control.value, n + 1 end
      end
      return sum / n
    end
    local last = 0
    for _, mode in ipairs(stats.MODES) do
      h.assertTrue(mean("AWD", mode) < mean("RWD", mode) - 2, "AWD easier on " .. mode)
      local all = (mean("AWD", mode) + mean("RWD", mode) + mean("FWD", mode)) / 3
      h.assertTrue(all > last, mode .. " harder than the mode before")
      last = all
    end
  end)
end)

h.describe("the garage", function()
  h.it("goes class by class, in the classes' order", function()
    local schema = require("src.entities.vehicles.schema")
    local rank = {}
    for i, class in ipairs(schema.CLASSES) do rank[class] = i end
    for i = 2, #garage do
      h.assertTrue(rank[garage[i - 1].class] <= rank[garage[i].class],
        garage[i - 1].name .. " comes before " .. garage[i].name)
    end
    for _, spec in ipairs(garage) do
      h.assertTrue(require("src.text").has("carClass." .. spec.class), spec.name .. "'s class has a name")
      h.assertEq(garage.byId(spec.id), spec)
      h.assertEq(garage[garage.indexOf(spec.id)], spec)
    end
    h.assertEq(garage.byId("no_such_car"), garage[1], "an unknown id gets the first car")
  end)
end)

h.describe("formula kid", function()
  local kid = garage.byId("formula_kid")

  h.it("is in the garage, after OPEN WHEELER in its class", function()
    h.assertEq(kid.id, "formula_kid")
    h.assertEq(garage.indexOf("formula_kid"), garage.indexOf("open_wheeler") + 1)
  end)

  -- A junior single-seater: mechanical grip below the Grand Prix car's, and
  -- the lowest top speed in the garage.
  h.it("grips less than OPEN WHEELER and has the lowest top speed", function()
    local mine = stats.of(kid)
    h.assertTrue(mine.tires.value < stats.of(garage.byId("open_wheeler")).tires.value, "tyres under OPEN WHEELER")
    for _, spec in ipairs(garage) do
      if spec ~= kid then
        h.assertTrue(mine.speed.value < stats.of(spec).speed.value, "slower than " .. spec.name)
      end
    end
  end)
end)

h.describe("smiley and apex", function()
  h.it("are in their classes", function()
    h.assertEq(garage.byId("smiley").class, "lightweight")
    h.assertEq(garage.byId("apex").class, "exotic")
  end)

  h.it("SMILEY is a lighter TOFU RUNNER that gives up the straights for the corners", function()
    local smiley, tofu = garage.byId("smiley"), garage.byId("tofu_runner")
    local a, b = stats.of(smiley), stats.of(tofu)
    h.assertTrue(smiley.mass < tofu.mass, "lighter")
    h.assertTrue(a.handling.value > b.handling.value, "handles better")
    h.assertTrue(a.tires.value > b.tires.value, "grips harder")
    h.assertTrue(a.speed.value < b.speed.value, "slower at the top")
    h.assertTrue(smiley.driftHold < tofu.driftHold, "TOFU RUNNER still holds a slide longest")
  end)

  h.it("APEX is a rotary with sequential turbos, which only change its sound", function()
    local apex = garage.byId("apex")
    h.assertTrue(apex.rotary and apex.sequential, "rotary and sequential")
    h.assertEq(apex.turbos, 2)
    h.assertEq(apex.drive, "RWD")
  end)
end)

h.describe("car blurbs", function()
  -- The car card keeps one line for the blurb on a phone and cuts anything longer
  -- short. 4WD MONSTER's line is the widest seen to fit whole on one (2026-12-13);
  -- a blurb past it lost its words there.
  h.it("fit one line of a phone's car card", function()
    local theme = require("src.ui.theme")
    local utf8 = require("utf8")
    -- Measured glyph by glyph: the headless tests have no graphics module.
    local font = love.font.newRasterizer(theme.FACES.medium, 100)
    local function width(text)
      local w = 0
      for _, code in utf8.codes(text) do w = w + font:getGlyphData(code):getAdvance() end
      return w
    end
    local budget = 2190
    local text = require("src.text")
    local long = {}
    for _, language in ipairs(text.LANGUAGES) do
      for _, spec in ipairs(garage) do
        h.assertTrue(spec.blurb ~= nil, spec.name .. " has a blurb")
        local w = width(language == "en" and spec.blurb or text.lines(language)["blurb." .. spec.id] or "")
        if w > budget then long[#long + 1] = string.format("%s %s %d", language, spec.id, w) end
      end
    end
    h.assertEq(table.concat(long, ", "), "", "blurbs wider than " .. budget)
  end)
end)
