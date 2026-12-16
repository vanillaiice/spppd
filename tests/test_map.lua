local h = require("tests.harness")
local map = require("src.maps.map")
local mapCatalog = require("src.maps.catalog")
local model = require("src.editor_model")
local props = require("src.sim.props")
local config = require("src.config")
local Race = require("src.sim.race")
local garage = require("src.entities.garage")
local world = require("src.world")

local M = config.METER
local DT = config.PHYSICS_DT

local function run(race, seconds, stop)
  for i = 1, math.floor(seconds / DT) do
    race:step(DT)
    if stop and stop(race) then return i * DT end
  end
  return seconds
end

-- A map from rows of cells, started at sx, sy facing heading.
local function fromRows(rows, sx, sy, heading)
  local lines = { "map 1", "title TEST", string.format("size %d %d", #rows[1], #rows),
    string.format("start %d %d %d", sx or 0, sy or 0, heading or 0) }
  for _, r in ipairs(rows) do lines[#lines + 1] = "row " .. r end
  local def, why = map.parse(table.concat(lines, "\n"))
  assert(def, why)
  return def
end

h.describe("city maps", function()
  h.it("water brushes save, merge as solid banks and undo covered props", function()
    local doc = model.newMap()
    h.assertTrue(model.addProp(doc, "tree", 50, 50))
    model.checkpoint(doc)
    for x, kind in ipairs({ map.LAKE, map.QUAY, map.COAST }) do
      h.assertTrue(model.paint(doc, x, 1, kind))
    end
    h.assertEq(#doc.def.props, 0)
    h.assertTrue(not model.addProp(doc, "tree", 50, 50))
    local back = assert(map.parse(map.encode(doc.def)))
    for x, kind in ipairs({ map.LAKE, map.QUAY, map.COAST }) do
      h.assertEq(map.at(back, x, 1), kind)
    end
    h.assertTrue(model.undo(doc))
    h.assertEq(#doc.def.props, 1)
    h.assertTrue(model.redo(doc))
    h.assertEq(map.at(doc.def, 1, 1), map.LAKE)
    local def = fromRows({ "####", "LQC.", "....", "...." })
    local blocks = map.blocks(def)
    h.assertEq(#blocks, 1)
    h.assertEq(blocks[1].w, 3)
    local vertices = {}
    require("src.render.water").cell(vertices, map, def, 1, 1, "quay")
    h.assertTrue(#vertices > 0)
    for _, v in ipairs(vertices) do
      h.assertBetween(v[1], map.CELL * M, 2 * map.CELL * M)
      h.assertBetween(v[2], map.CELL * M, 2 * map.CELL * M)
    end
  end)

  h.it("roads join up into the shape their neighbours make", function()
    local want = {
      [0] = "none", [1] = "deadend", [2] = "deadend", [4] = "deadend", [8] = "deadend",
      [5] = "straight", [10] = "straight",
      [3] = "corner", [6] = "corner", [12] = "corner", [9] = "corner",
      [7] = "tee", [11] = "tee", [13] = "tee", [14] = "tee", [15] = "cross",
    }
    for mask = 0, 15 do h.assertEq(map.shape(mask), want[mask], "mask " .. mask) end
    -- A plus sign: the middle is a crossing, each tip a dead end.
    local def = fromRows({ "B#BB", "###B", "B#BB", "BBBB" }, 1, 1, 0)
    h.assertEq(map.mask(def, 1, 1), 15)
    h.assertEq(map.shape(map.mask(def, 1, 0)), "deadend")
    h.assertEq(map.mask(def, 0, 1), map.E)
  end)

  h.it("a map's text reads back the same", function()
    local def = map.new(16, 16, "ROUND TRIP")
    def.props[1] = { kind = "cones", x = 100.5, y = 20, rot = 1 }
    def.props[2] = { kind = "tree", x = 30, y = 300, rot = 0 }
    map.set(def, 2, 2, map.PARK)
    map.set(def, 1, 1, map.PLAZA)
    local text = map.encode(def)
    local back = assert(map.parse(text))
    h.assertEq(map.encode(back), text)
    h.assertEq(back.title, "ROUND TRIP")
    h.assertEq(#back.props, 2)
    h.assertEq(map.at(back, 2, 2), map.PARK)
  end)

  h.it("broken maps are refused, with why", function()
    local good = map.encode(map.new(8, 8))
    local cases = {
      { "not a map", good:gsub("map 1", "map 9") },
      { "unknown cell", good:gsub("row #", "row X", 1) },
      { "wrong length", good:gsub("row (#+)", "row %1#", 1) },
      { "too big", good:gsub("size 8 8", "size 99 99") },
      { "start off the map", good:gsub("start %d+ %d+", "start 40 2") },
      { "an unknown prop", good .. "prop rocket 10.0 10.0 0\n" },
      { "a prop off the map", good .. "prop cones 9000.0 10.0 0\n" },
      { "huge", string.rep("x", map.MAX_BYTES + 1) },
    }
    for _, c in ipairs(cases) do
      local def, why = map.parse(c[2])
      h.assertEq(def, nil, c[1])
      h.assertTrue(why ~= nil, c[1] .. " says why")
    end
    -- Lines a later game might add are skipped.
    h.assertTrue(map.parse(good .. "weather rain\n") ~= nil, "unknown lines skipped")
  end)

  h.it("tyres grip on the streets and slide in the parks", function()
    local def = fromRows({ "#.=B", "####", "BBBB", "BBBB" }, 0, 1, 0)
    local built = map.build(def)
    local c = built.cell
    h.assertEq(built:surfaceAt(0.5 * c, 0.5 * c), "asphalt", "road")
    -- The pavement beside a road drives as road does.
    h.assertEq(built:surfaceAt(0.05 * c, 0.05 * c), "asphalt", "pavement")
    h.assertEq(built:surfaceAt(1.5 * c, 0.5 * c), "grass", "park")
    h.assertEq(built:surfaceAt(2.5 * c, 0.5 * c), "asphalt", "plaza")
  end)

  h.it("buildings merge into as few walls as it takes", function()
    local def = fromRows({
      "BBB#",
      "BBB#",
      "B###",
      "B#BB",
    }, 3, 0, 1)
    local blocks = map.blocks(def)
    h.assertEq(#blocks, 3)
    local area = 0
    for _, b in ipairs(blocks) do area = area + b.w * b.h end
    h.assertEq(area, 10, "every building cell, once")
  end)

  h.it("the start must be on a road, and turns along it", function()
    local def = fromRows({ "B#BB", "B##B", "BBBB", "BBBB" }, 0, 0, 0)
    h.assertTrue(map.check(def) ~= nil, "a start in a building")
    def.start = { cx = 1, cy = 1, heading = 3 }
    h.assertEq(map.check(def), nil)
    local built = map.build(def)
    local cx, cy = built:cellAt(built.spawn.x, built.spawn.y)
    h.assertEq(cx, 1)
    h.assertEq(cy, 1)
    -- North, then on to the only other way the road goes: east.
    h.assertEq(map.nextHeading(def, 1, 1, 3), 0)
    h.assertEq(map.nextHeading(def, 1, 1, 0), 3)
  end)

  h.it("DOWNTOWN reads, has somewhere to start, and has every shape of road", function()
    local entry = mapCatalog.find("downtown")
    h.assertTrue(entry ~= nil, "built in")
    h.assertEq(map.check(entry.def), nil)
    local built = mapCatalog.build(entry)
    local seen = {}
    for _, r in ipairs(built.roads) do seen[r.shape] = true end
    for _, shape in ipairs({ "deadend", "straight", "corner", "tee", "cross" }) do
      h.assertTrue(seen[shape], "has a " .. shape)
    end
    h.assertTrue(#built.lamps == #built.roads, "a lamp to each road cell")
    h.assertTrue(mapCatalog.build(entry) == built, "built once and kept")
  end)

  h.it("painting, props and the start undo and redo", function()
    local doc = model.newMap("undo_test")
    model.checkpoint(doc)
    h.assertTrue(model.paint(doc, 1, 1, map.PARK))
    h.assertTrue(not model.paint(doc, 1, 1, map.PARK), "the same again changes nothing")
    h.assertTrue(model.addProp(doc, "tyres", 50, 50))
    h.assertTrue(not model.addProp(doc, "tyres", -5, 50), "not off the map")
    model.turnProp(doc, 1)
    h.assertEq(doc.def.props[1].rot, 1)
    model.undo(doc)
    h.assertEq(doc.def.props[1].rot, 0)
    model.undo(doc)
    h.assertEq(#doc.def.props, 0)
    model.undo(doc)
    h.assertEq(map.at(doc.def, 1, 1), map.BUILDING)
    model.redo(doc)
    h.assertEq(map.at(doc.def, 1, 1), map.PARK)
    h.assertTrue(not model.setMapStart(doc, 1, 2), "not in a building")
    h.assertTrue(model.setMapStart(doc, 4, 1))
    h.assertEq(doc.def.start.cx, 4)
    model.resizeMap(doc)
    h.assertEq(doc.def.w, 32)
    model.undo(doc)
    h.assertEq(doc.def.w, 24)
    local near = props.near({ { x = 0, y = 0 }, { x = 10, y = 0 } }, 9, 1, 5)
    h.assertEq(near, 2)
  end)

  h.it("a map saves and opens again", function()
    local def = map.new(16, 16, "SAVED MAP")
    h.assertTrue(mapCatalog.save("test_saved_map", def))
    local entry = mapCatalog.find("test_saved_map")
    h.assertTrue(entry ~= nil, "found")
    h.assertEq(map.encode(entry.def), map.encode(def))
    mapCatalog.remove("test_saved_map")
    h.assertEq(mapCatalog.find("test_saved_map"), nil)
  end)

  local function cityRace(opts)
    opts = opts or {}
    local built = mapCatalog.build(mapCatalog.find("downtown"))
    local race = Race.new({ mode = "freestyle", map = built, spec = garage[3], seed = 3, startDelay = 0,
      onRecover = opts.onRecover })
    return race, race.player, built
  end

  h.it("free roam on a map starts on its road and drives off, with no laps", function()
    local race, car, built = cityRace()
    h.assertEq(race.track, nil)
    h.assertNear(car.body:getX(), built.spawn.x, 1e-6)
    h.assertNear(car.body:getAngle(), built.spawn.angle, 1e-6)
    -- Its buildings, the fence round it, tree trunks and its props.
    h.assertTrue(#world.barriers > #built.blocks, "walls built")
    h.assertTrue(#race.cones > 0, "the plaza's cones")
    car.driver = { update = function(_, c) c.input.throttle = 0.6 c.input.steer = 0 end }
    run(race, 4)
    h.assertTrue(car:getSpeed() > 10, "moving")
    h.assertTrue(built.spawn.y - car.body:getY() > 30 * M, "up the boulevard")
    h.assertEq(car.wreck, nil)
    for i = 1, 4 do h.assertEq(car.model.wheels[i].surface, "asphalt") end
    race:destroy()
  end)

  h.it("a building wrecks a car, which goes back clear of it", function()
    local recoveries = 0
    local race, car, built = cityRace({ onRecover = function() recoveries = recoveries + 1 end })
    -- Across the boulevard at full speed, into the block to its east.
    local sp = built.spawn
    car:teleport(sp.x, sp.y, 0)
    car.body:setLinearVelocity(30 * M, 0)
    car.driver = { update = function(_, c) c.input.throttle = 1 c.input.steer = 0 end }
    run(race, 2, function() return car.wreck end)
    h.assertTrue(car.wreck, "should be wrecked")
    run(race, Race.WRECK_TIME + 0.1, function() return not car.wreck end)
    h.assertEq(recoveries, 1)
    local _, _, kind = built:cellAt(car.body:getX(), car.body:getY())
    h.assertTrue(kind ~= map.BUILDING, "back out of the building")
    race:respawn(car)
    h.assertNear(car.body:getX(), sp.x, 1e-6)
    h.assertNear(car.body:getAngle(), sp.angle, 1e-6, "facing the way the start does")
    race:destroy()
  end)
end)
