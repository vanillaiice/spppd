local h = require("tests.harness")
local menu = require("src.menu")
local settings = require("src.settings")
local garage = require("src.entities.garage")

h.describe("quick race", function()
  h.it("picks its own track and car, and leaves RACE's alone", function()
    local track, car = settings.track, settings.car
    for _ = 1, 20 do
      menu.rollQuick()
      local entry, spec = menu.quickPick()
      h.assertTrue(entry and entry.def, "a track")
      h.assertTrue(garage.byId(spec.id) == spec, "a car from the garage")
    end
    h.assertEq(settings.track, track, "RACE's track is as it was")
    h.assertEq(settings.car, car, "and its car")
  end)

  h.it("changes from one roll to the next, never the same track twice running", function()
    local tracks, cars, last = {}, {}, nil
    for _ = 1, 60 do
      menu.rollQuick()
      local entry, spec = menu.quickPick()
      h.assertTrue(entry.name ~= last, "the same track twice: " .. entry.name)
      last = entry.name
      tracks[entry.name], cars[spec.id] = true, true
    end
    local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
    h.assertTrue(count(tracks) >= 5, "most tracks come up")
    h.assertTrue(count(cars) >= 5, "and most cars")
  end)

  h.it("quitting a QUICK RACE before the end rolls a new one; quitting RACE doesn't", function()
    local rm = require("src.race_manager")
    local mode = settings.mode
    settings.mode = "race"
    -- No graphics here: the race is only its options, never finished.
    local real, started = {}, nil
    for _, k in ipairs({ "start", "opts", "race", "isFinished", "isOnline", "stop" }) do real[k] = rm[k] end
    rm.start = function(opts) started = opts end
    rm.opts = function() return started end
    rm.race = function() return started end
    rm.isFinished = function() return false end
    rm.isOnline = function() return false end
    rm.stop = function() started = nil end
    local function quit()
      for _, row in ipairs(menu.pauseRows()) do
        if row.label == "QUIT TO MENU" then row.activate() return end
      end
      error("no QUIT TO MENU")
    end
    local ok, err = pcall(function()
      local entry, spec = menu.quickPick()
      menu.startRace({ entry = entry, spec = spec, quick = true })
      quit()
      h.assertTrue(menu.quickPick().name ~= entry.name, "a new track after quitting")
      entry = menu.quickPick()
      menu.startRace({})
      quit()
      h.assertEq(menu.quickPick().name, entry.name, "RACE leaves QUICK RACE's pick alone")
    end)
    for k, f in pairs(real) do rm[k] = f end
    settings.mode = mode
    require("src.state").screen = "menu"
    if not ok then error(err, 0) end
  end)
end)
