local h = require("tests.harness")
local assets = require("src.assets")
local damage = require("src.render.car_damage")
local garage = require("src.entities.garage")
local Track = require("src.sim.track")
local Race = require("src.sim.race")
local catalog = require("src.tracks.catalog")
local car_view = require("src.render.car_view")
local car_pieces = require("src.render.car_pieces")
local wreckage = require("src.render.wreckage")
local vfx = require("src.vfx_manager")

h.describe("crash damage", function()
  h.it("a dent folds the body in towards the middle where it hit", function()
    local dents = {}
    damage.dent(dents, 2.2, 0.6, 0.3)
    local dx, dy, wear = damage.at(dents, 2.2, 0.6)
    h.assertTrue(dx < -0.2 and dy < 0, "the nose corner goes back and in")
    h.assertBetween(wear, 0.5, 1, "and is scuffed")
    local fx, fy, far = damage.at(dents, -2.2, -0.9)
    h.assertTrue(math.abs(fx) + math.abs(fy) < 0.01 and far < 0.01, "the far corner is untouched")
  end)

  h.it("hits in one place deepen one dent, up to a limit", function()
    local dents = {}
    for _ = 1, 10 do damage.dent(dents, 2.2, 0.1, 0.3) end
    h.assertEq(#dents, 1)
    local dx, dy = damage.at(dents, 2.2, 0.1)
    h.assertTrue(math.sqrt(dx * dx + dy * dy) <= damage.MAX_PUSH + 1e-9, "never folds past the limit")
  end)

  h.it("keeps only the deepest few dents", function()
    local dents = {}
    damage.dent(dents, 2.2, 0, 0.1)
    damage.dent(dents, -2.2, 0, 0.3)
    damage.dent(dents, 0, 0.9, 0.3)
    damage.dent(dents, 0, -0.9, 0.3)
    h.assertEq(#dents, damage.MAX_DENTS)
    for _, d in ipairs(dents) do h.assertTrue(d.depth > 0.2, "the shallow one gave way") end
  end)

  h.it("a harder wreck folds deeper", function()
    h.assertTrue(damage.wreckDepth(40) > damage.wreckDepth(15))
    h.assertTrue(damage.wreckDepth(200) <= damage.MAX_PUSH)
  end)

  -- A sprite's size with nothing drawn on it: the grid only needs that.
  local function grid()
    local ppm = 24
    local spec = { length = 4.4, width = 1.8 }
    local w, h = (spec.length + 16 / 24) * ppm, (spec.width + 16 / 24) * ppm
    local sprite = { ppm = ppm, ox = w / 2, oy = h / 2, paint = { getDimensions = function() return w, h end } }
    return damage.grid(sprite, spec)
  end

  h.it("a torn-off piece takes only what's still on the body", function()
    local g, owner = grid(), {}
    local corner, cx = damage.claim(g, owner, "noseL")
    h.assertTrue(corner and cx > 1.5, "a corner comes off the nose")
    local front = damage.claim(g, owner, "front")
    h.assertTrue(#front > #corner, "the rest of the front follows")
    h.assertEq(damage.claim(g, owner, "noseL"), nil, "nothing's left to lose there")
    h.assertTrue(damage.gone(g, owner, 2.1, -0.5) and not damage.gone(g, owner, -1.5, 0), "the nose is gone, the tail isn't")
  end)

  h.it("the two halves are the whole car between them", function()
    local g, owner = grid(), {}
    local a, b = damage.claim(g, owner, "frontHalf"), damage.claim(g, owner, "rearHalf")
    h.assertEq(#a + #b, g.cols * g.rows)
  end)

  -- A car with no pieces.json, or the one called id with its own.
  local function withCar(fn, id)
    local carPieces, spec = assets.carPieces, {}
    for k, v in pairs(garage.byId(id or "hot_hatch")) do spec[k] = v end
    if not id then assets.carPieces = function() end end
    local saved = {}
    for _, k in ipairs({ "dust", "scrape", "smokeBurst", "steamBurst", "shatter", "flame", "clods" }) do
      saved[k], vfx[k] = vfx[k], function() end
    end
    local race = Race.new({ mode = "race", track = Track.new(catalog.find("mirage").def), laps = 1, opponents = 0,
      spec = spec, seed = 7, startDelay = 0.2 })
    wreckage.clear()
    local ok, err = pcall(fn, race.player)
    for k, f in pairs(saved) do vfx[k] = f end
    race:destroy()
    assets.carPieces = carPieces
    if not ok then error(err, 0) end
  end

  -- A contact at lx, ly on the car, in its own metres.
  local function hitAt(car, lx, ly)
    local x, y = car:toWorld(lx, ly)
    car_view.hit(car, x, y, 0.1, true)
  end

  local function wheelsGone(car)
    local list = {}
    for i, w in ipairs(car.model.wheels) do
      if car.fx.wheelGone[i] then list[#list + 1] = (w.front and "F" or "R") .. (w.y < 0 and "L" or "R") end
    end
    table.sort(list)
    return table.concat(list, " ")
  end

  h.it("a stagger knocks off the corner it hit, and no more than two stay off", function()
    withCar(function(car)
      hitAt(car, 2, -0.7)
      car_view.stagger(car, 10)
      h.assertEq(car.fx.missing[1], "noseL")
      hitAt(car, 2, -0.7)
      car_view.stagger(car, 10)
      h.assertEq(#car.fx.missing, 1, "that corner's already gone")
      hitAt(car, -2, 0.7)
      car_view.stagger(car, 10)
      hitAt(car, -2, -0.7)
      car_view.stagger(car, 10)
      h.assertEq(#car.fx.missing, 2, "two at most")
      h.assertEq(wheelsGone(car), "", "and it keeps its wheels")
    end)
  end)

  h.it("a hard knock near a lamp leaves it flickering, a lost corner's is out, a wreck's all are", function()
    withCar(function(car)
      local function hardAt(lx, ly)
        local x, y = car:toWorld(lx, ly)
        car_view.hit(car, x, y, 1, true)
      end
      for _, c in ipairs({ "noseL", "noseR", "tailL", "tailR" }) do
        h.assertEq(car_view.lampLevel(car, c), 1, c .. " lit whole")
      end
      hitAt(car, 2, 0.7)
      h.assertEq(car_view.lampLevel(car, "noseR"), 1, "a light touch leaves it")
      hardAt(0, 0.9)
      h.assertEq(car.fx.lamps.noseR, nil, "the middle of the side reaches no lamp")
      hardAt(2, 0.7)
      h.assertEq(car.fx.lamps.noseR, "flicker")
      local seen = {}
      for i = 0, 400 do
        car.fx.clock = i / 60
        seen[car_view.lampLevel(car, "noseR")] = true
      end
      h.assertTrue(seen[0] and seen[1], "it cuts out and comes back")
      h.assertEq(car_view.lampLevel(car, "noseL"), 1, "the other one's fine")
      hitAt(car, -2, -0.7)
      car_view.stagger(car, 10)
      h.assertEq(car.fx.lamps.tailL, "out", "gone with its corner")
      h.assertEq(car_view.lampLevel(car, "tailL"), 0)
      car.wreck, car.wreckHit = 1, 18
      h.assertEq(car_view.lampLevel(car, "noseL"), 0, "a wreck's lights are out")
      car_view.updateFx(car, 1 / 60)
      car.wreck = nil
      car_view.updateFx(car, 1 / 60)
      for _, c in ipairs({ "noseL", "noseR", "tailL", "tailR" }) do
        h.assertEq(car_view.lampLevel(car, c), 1, c .. " back with the car")
      end
    end)
  end)

  h.it("a wreck tears off the end it hit and that side's wheel, and the car comes back whole", function()
    withCar(function(car)
      hitAt(car, 2.1, 0.6)
      car.wreck, car.wreckHit = 1, 18
      car_view.updateFx(car, 1 / 60)
      h.assertEq(car.fx.missing[1], "front")
      h.assertEq(wheelsGone(car), "FR")
      h.assertTrue(#wreckage.list >= 1, "the wheel is thrown")
      car.wreck = nil
      car_view.updateFx(car, 1 / 60)
      h.assertEq(#car.fx.missing, 0)
      h.assertEq(wheelsGone(car), "")
    end)
  end)

  h.it("a wreck square on takes both wheels, and a big one tears the car in two", function()
    withCar(function(car)
      hitAt(car, -2.1, 0)
      car.wreck, car.wreckHit = 1, 18
      car_view.updateFx(car, 1 / 60)
      h.assertEq(car.fx.missing[1], "rear")
      h.assertEq(wheelsGone(car), "RL RR")
      car.wreck = nil
      car_view.updateFx(car, 1 / 60)
      hitAt(car, 2.1, 0.3)
      car.wreck, car.wreckHit = 1, 30
      car_view.updateFx(car, 1 / 60)
      h.assertEq(car.fx.missing[1], "frontHalf")
      h.assertEq(wheelsGone(car), "FL FR RL RR")
    end)
  end)

  h.it("a car with real parts loses the ones that were hit, and comes back whole", function()
    withCar(function(car)
      local function lost()
        local names = {}
        for name in pairs(car.fx and car.fx.gone or {}) do names[#names + 1] = name end
        table.sort(names)
        return table.concat(names, " ")
      end
      local function crash(lx, ly, hit)
        car.wreck = nil
        car_view.updateFx(car, 1 / 60)
        h.assertEq(lost(), "", "whole")
        hitAt(car, lx, ly)
        car.wreck, car.wreckHit = 1, hit
        car_view.updateFx(car, 1 / 60)
      end
      hitAt(car, 2, -0.6)
      car_view.stagger(car, 10)
      h.assertEq(lost(), "bumper_front")
      hitAt(car, 2, -0.6)
      car_view.stagger(car, 10)
      h.assertEq(lost(), "bumper_front headlight_left")
      h.assertEq(car_view.lampLevel(car, "noseL"), 0, "and its light with it")
      car.wreck = 1
      car_view.updateFx(car, 1 / 60)
      crash(0.2, 0.8, 18)
      h.assertEq(lost(), "door_right mirror_right")
      crash(-2, 0, 18)
      h.assertEq(lost(), "boot bumper_rear exhaust_left exhaust_right wing")
      crash(2, 0.5, 18)
      h.assertEq(lost(), "bonnet bumper_front headlight_right")
      h.assertEq(wheelsGone(car), "FR")
      crash(2, 0.5, 30)
      h.assertEq(#car_pieces.of(car.spec).list, select(2, lost():gsub("%S+", "")), "the lot")
      h.assertEq(car.fx.missing[1], "frontHalf")
    end, "rocket")
  end)

  h.it("every car has real parts to lose, wherever it's hit", function()
    for _, spec in ipairs(garage) do
      local set = car_pieces.of(spec)
      h.assertTrue(set, spec.id)
      local along = spec.length / 2 * 0.9
      for _, lx in ipairs({ along, -along }) do
        h.assertTrue(car_pieces.next(spec, {}, lx, 0.5), spec.id .. " at " .. lx)
        h.assertTrue(#car_pieces.wreck(spec, {}, lx, 0.5, false) > 0, spec.id)
      end
      local gone, count = {}, 0
      for _, name in ipairs(car_pieces.wreck(spec, {}, along, 0, true)) do gone[name] = true end
      for _ in pairs(gone) do count = count + 1 end
      h.assertEq(count, #car_pieces.wreck(spec, {}, along, 0, true), spec.id .. ": none twice")
      h.assertTrue(assets.carBroken(spec), spec.id .. " has their pictures")
      local w, height = assets.carBroken(spec).paint:getDimensions()
      for _, p in ipairs(set.list) do
        for _, box in ipairs({ p.on, p.off }) do
          h.assertTrue(box[1] >= 0 and box[2] >= 0 and box[1] + box[3] <= w and box[2] + box[4] <= height, spec.id .. " " .. p.name)
        end
      end
    end
  end)

  h.it("bits bounce, slide to a stop and are cleared away", function()
    wreckage.clear()
    wreckage.add({ x = 0, y = 0, a = 0, vx = 200, vy = 0, va = 3, z = 0.3, vz = 4, life = 4 })
    local bounces = 0
    wreckage.onBounce = function() bounces = bounces + 1 end
    for _ = 1, 180 do wreckage.update(1 / 60) end
    local bit = wreckage.list[1]
    h.assertTrue(bounces >= 2, "it bounced")
    h.assertTrue(bit.z == 0 and math.abs(bit.vx) < 1, "and stopped")
    for _ = 1, 70 do wreckage.update(1 / 60) end
    h.assertEq(#wreckage.list, 0, "then went")
    wreckage.onBounce = nil
  end)
end)
