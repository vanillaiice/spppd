local h = require("tests.harness")
local cheats = require("src.cheats")
local settings = require("src.settings")
local audio = require("src.audio")

local function typeWord(word)
  local effect
  for char in word:gmatch(".") do effect = cheats.type(char) or effect end
  return effect
end

h.describe("cheats", function()
  -- The real words are only kept as hashes, so these use stand-ins.
  local function withCodes(codes, fn)
    local saved, savedLengths = cheats.CODES, cheats.LENGTHS
    cheats.CODES, cheats.LENGTHS = {}, {}
    local lengths = {}
    for word, effect in pairs(codes) do
      cheats.CODES[cheats.hash(word)] = effect
      lengths[#word] = true
    end
    for length in pairs(lengths) do table.insert(cheats.LENGTHS, length) end
    local ok, err = pcall(fn)
    cheats.CODES, cheats.LENGTHS = saved, savedLengths
    if not ok then error(err, 0) end
  end

  h.it("a code word typed in among other letters is caught", function()
    withCodes({ QJXVK = "flames", ZQZQZ = "tuneHorn", VKX = "neon" }, function()
      cheats.reset()
      h.assertEq(typeWord("xxZqZqz"), "tuneHorn")
      h.assertEq(typeWord("ZQZQ"), nil)
      -- The buffer clears on a match, so its tail can't finish another word.
      cheats.reset()
      h.assertEq(typeWord("qjxvk"), "flames")
      h.assertEq(typeWord("vk"), nil)
      h.assertEq(typeWord("x"), "neon")
    end)
  end)

  h.it("a whole word from the menu toggles its effect", function()
    withCodes({ QJX = "neon" }, function()
      local saved = settings.neon
      settings.neon = false
      h.assertEq(cheats.enter("nope"), nil)
      local effect = cheats.enter("qjx")
      h.assertEq(effect, "neon")
      h.assertEq(cheats.apply(effect), "NEON ON")
      h.assertTrue(settings.neon)
      h.assertEq(cheats.apply(effect), "NEON OFF")
      h.assertTrue(not settings.neon)
      settings.neon = saved
      settings.save()
    end)
  end)

  h.it("the real codes cover each effect once, at the listed lengths", function()
    local seen = {}
    for _, effect in pairs(cheats.CODES) do
      h.assertTrue(not seen[effect], effect .. " twice")
      seen[effect] = true
    end
    h.assertTrue(seen.flames and seen.tuneHorn and seen.neon and seen.burst)
    h.assertEq(cheats.enter("nope"), nil)
  end)

  h.it("the flame code fires once per entry", function()
    cheats.reset()
    h.assertEq(cheats.apply("flames"), "FLAMES ARMED")
    h.assertTrue(cheats.take("flames"))
    h.assertTrue(not cheats.take("flames"))
  end)

  h.it("the burst fires one explosion and two rounds, a wreck stops it, and electric cars have none", function()
    local car_view = require("src.render.car_view")
    local garage = require("src.entities.garage")
    -- No particles without a window.
    local vfx = require("src.vfx_manager")
    local saved = { density = vfx.density }
    vfx.density = 1
    for _, k in ipairs({ "backfire", "flame", "embers", "exhaustAir", "tyreSmoke", "dust", "scrape", "smokeBurst", "steamBurst", "shatter", "clods" }) do
      saved[k], vfx[k] = vfx[k], function() end
    end
    local spits = 0
    vfx.backfire = function() spits = spits + 1 end
    local ok, err = pcall(function()
      for id, magazine in pairs({ rocket = 25, wedge = 25, cyber = 0, zapper = 0 }) do
        local race = require("src.sim.race").new({ mode = "race", laps = 1, opponents = 0, spec = garage.byId(id),
          track = require("src.sim.track").new(require("src.tracks.catalog").find("mirage").def),
          assist = "arcade", seed = 7, startDelay = 0.2 })
        local car = race.player
        car_view.burst(car)
        spits = 0
        local shots, time, booms, pauses, last = 0, 0, 0, 0, nil
        while car_view.shotsLeft(car) > 0 and time < 10 do
          local before = car.fx.pops or 0
          car_view.updateFx(car, 1 / 60)
          shots, time = shots + (car.fx.pops or 0) - before, time + 1 / 60
          local fired = car_view.fired(car)
          if fired then
            if fired == "boom" then booms = booms + 1 h.assertEq(shots, 1, "the explosion comes first") end
            if last and time - last > 0.3 then pauses = pauses + 1 end
            last = time
          end
        end
        h.assertEq(shots, magazine, id)
        h.assertEq(spits, magazine * #car.fx.tips, id .. " fires every tailpipe each time")
        h.assertTrue(magazine == 0 or time > 2.6 and time < 3.4, "took " .. time)
        h.assertEq(booms, magazine > 0 and 1 or 0)
        h.assertEq(pauses, magazine > 0 and 2 or 0, "after the explosion, and between the rounds")
        car_view.burst(car)
        car_view.updateFx(car, 1 / 60)
        car.remoteWreck = true
        car_view.updateFx(car, 1 / 60)
        h.assertEq(car_view.shotsLeft(car), 0)
      end
    end)
    vfx.density = nil
    for k, f in pairs(saved) do vfx[k] = f end
    if not ok then error(err, 0) end
  end)

  h.it("the tune horn plays its tune and loops", function()
    local ratio, sounding = audio.hornTuneNote(0)
    h.assertNear(ratio, 2 ^ (-5 / 12), 1e-9)
    h.assertTrue(sounding)
    local length = audio.hornTuneLength()
    local again = audio.hornTuneNote(length + 0.01)
    h.assertNear(again, ratio, 1e-9)
    -- Repeated notes part: the end of the first G is silent.
    local _, tail = audio.hornTuneNote(0.125)
    h.assertTrue(not tail)
  end)

  h.it("a tap of the tune horn plays the whole song, once", function()
    local car = { hornTune = true, horn = true }
    local dt = 1 / 60
    audio.hornStep(car, dt)
    h.assertTrue(car.hornSounding)
    car.horn = false
    local played, t = 0, dt
    while car.tuneTime do
      audio.hornStep(car, dt)
      if car.hornSounding then played = played + dt end
      t = t + dt
    end
    h.assertNear(t, audio.hornTuneLength(), 2 * dt)
    h.assertTrue(played > audio.hornTuneLength() * 0.5, "sounded for " .. played)
    audio.hornStep(car, dt)
    h.assertTrue(not car.hornSounding, "silent once it's over")
  end)

  h.it("a held tune horn plays the song again, and the plain horn just honks", function()
    local car = { hornTune = true, horn = true }
    for _ = 1, math.ceil(audio.hornTuneLength() * 60) + 2 do audio.hornStep(car, 1 / 60) end
    h.assertTrue(car.tuneTime and car.tuneTime < 0.1, "started over")
    local plain = { horn = true }
    audio.hornStep(plain, 1 / 60)
    h.assertEq(plain.hornRatio, 1)
    h.assertTrue(plain.hornSounding)
  end)

  h.it("other drivers learn about the cheats, and older games ignore it", function()
    local network = require("src.network_manager")
    local packet = network.packLook({ round = 4, neon = true, tune = false, flames = 2, flameLeft = 2.5 })
    local look = network.unpackLook(packet)
    h.assertEq(look.round, 4)
    h.assertTrue(look.neon and not look.tune)
    h.assertEq(look.flames, 2)
    h.assertNear(look.flameLeft, 2.5, 0.01)
    h.assertEq(look.bursts, 0)
    look = network.unpackLook(network.packLook({ bursts = 3, shotsLeft = 21 }))
    h.assertEq(look.bursts, 3)
    h.assertEq(look.shotsLeft, 21)
    -- A game from before the burst sends six fields.
    h.assertEq(network.unpackLook("look|1|1|0|2|1.00").shotsLeft, 0)
    h.assertEq(network.unpackLook("look|1|2|0|0|0"), nil)
    h.assertEq(network.unpackLook("look|1|1|1|1|999").flameLeft, 5)
    -- A game from before reads only the packets it knows.
    h.assertEq(network.unpackState(packet), nil)
  end)
end)
