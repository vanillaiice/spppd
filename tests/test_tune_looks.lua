-- 5.x groundwork: tunes and liveries saved per car, built into the cars a race
-- here uses, kept off the boards and out of online. No screen sets them yet.
local h = require("tests.harness")
local settings = require("src.settings")
local garage = require("src.entities.garage")
local liveries = require("src.render.liveries")
local sprites = require("src.render.car_sprites")
local laps = require("src.laps")

h.describe("tunes and looks", function()
  local function keep(fn)
    local tunes, looks = settings.tunes, settings.looks
    settings.tunes, settings.looks = {}, {}
    local ok, err = pcall(fn)
    settings.tunes, settings.looks = tunes, looks
    if not ok then error(err, 0) end
  end

  -- A stripe down the middle, for the tests only.
  liveries.register("test_stripe", {
    name = "TEST STRIPE",
    draw = function(hl, hw)
      love.graphics.setColor(1, 1, 1)
      love.graphics.rectangle("fill", -hl * 0.9, -hw * 0.2, hl * 1.8, hw * 0.4)
    end,
  })

  h.it("a saved tune builds the car, marked tuned; none, the stock car", function()
    keep(function()
      local stock = garage.byId("apex")
      h.assertTrue(settings.carFor(stock) == stock)
      settings.tunes.apex = { drivetrain = { finalDrive = 3.7 } }
      local tuned = settings.carFor(stock)
      h.assertTrue(tuned ~= stock and tuned.tuned, "tuned")
      h.assertEq(tuned.id, "apex")
      h.assertTrue(not stock.tuned, "the stock car is left as it was")
      -- An empty tune is no tune.
      settings.tunes.apex = {}
      h.assertTrue(settings.carFor(stock) == stock)
    end)
  end)

  h.it("tunes and looks the cars won't take are dropped on load", function()
    keep(function()
      settings.tunes = {
        apex = { drivetrain = { finalDrive = 3.7 } },
        hot_hatch = { engine = { cylinders = 12 } },   -- not tunable
        nope = { tyres = { compound = "slick" } },     -- no such car
        smiley = "fast",
      }
      settings.looks = {
        apex = { livery = "test_stripe", liveryColor = { 1, 0, 0 } },
        smiley = { livery = "no_such_livery" },
        wedge = { livery = "test_stripe", liveryColor = "red" },
        cyber = {},
      }
      settings.cleanCars()
      h.assertTrue(settings.tunes.apex, "a good tune stays")
      h.assertEq(settings.tunes.hot_hatch, nil)
      h.assertEq(settings.tunes.nope, nil)
      h.assertEq(settings.tunes.smiley, nil)
      h.assertTrue(settings.looks.apex, "a good look stays")
      h.assertEq(settings.looks.smiley, nil)
      h.assertEq(settings.looks.wedge, nil)
      h.assertTrue(settings.looks.cyber, "no livery is fine")
    end)
  end)

  -- Sprites need graphics, which tests run without: the visual scene "livery"
  -- draws it, and this runs there and anywhere graphics are up.
  h.it("a livery is its own sprite layer, cached apart from the plain car", function()
    keep(function()
      local spec = garage.byId("wedge")
      settings.looks.wedge = { livery = "test_stripe", liveryColor = { 0, 1, 0 } }
      local _, livery = settings.carFor(spec)
      h.assertEq(livery.id, "test_stripe")
      h.assertEq(livery.color[2], 1)
      if not love.graphics then return end
      local plain = sprites.get(spec)
      local dressed = sprites.get(spec, nil, "test_stripe")
      h.assertTrue(plain ~= dressed, "cached apart")
      h.assertTrue(not plain.livery and dressed.livery, "the layer")
      h.assertTrue(sprites.get(spec, nil, "test_stripe") == dressed, "and cached")
      h.assertTrue(sprites.get(spec, nil, "no_such_livery") == plain, "unknown: the plain car")
      -- Something is drawn, in the middle of the car, and nothing at its corner.
      local data = require("src.compat").readback(dressed.livery)
      local w, hgt = data:getDimensions()
      local _, _, _, a = data:getPixel(math.floor(w / 2), math.floor(hgt / 2))
      h.assertTrue(a > 0.5, "the stripe")
      local _, _, _, corner = data:getPixel(1, 1)
      h.assertEq(corner, 0)
    end)
  end)

  h.it("a tuned car's laps stay off the boards", function()
    local lap = { mode = "trial", rules = "clean", entry = { builtin = true }, handling = "sport", tuned = true }
    h.assertEq(laps.refusal(lap), "tuned cars stay off the boards")
  end)

  h.it("a race here drives the tuned car and wears the livery; online, the stock car", function()
    keep(function()
      local menu = require("src.menu")
      local rm = require("src.race_manager")
      local saved = { settings.car, settings.mode, settings.players }
      settings.car, settings.mode, settings.players = "apex", "freestyle", 1
      settings.tunes.apex = { drivetrain = { finalDrive = 3.7 } }
      settings.looks.apex = { livery = "test_stripe", liveryColor = { 0, 0, 1 } }
      local started
      local real = rm.start
      rm.start = function(opts) started = opts end
      local ok, err = pcall(function()
        menu.startRace({})
        h.assertTrue(started.spec.tuned, "tuned")
        h.assertEq(started.livery.id, "test_stripe")
        menu.startRace({ online = true })
        h.assertTrue(not started.spec.tuned, "online: stock")
        h.assertEq(started.livery, nil)
      end)
      rm.start = real
      settings.car, settings.mode, settings.players = saved[1], saved[2], saved[3]
      require("src.state").screen = "menu"
      if not ok then error(err, 0) end
    end)
  end)
end)
