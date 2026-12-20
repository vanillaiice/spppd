-- The selectable cars, in menu order: by class (schema.CLASSES), and within a
-- class as FILES lists them. Settings save a car's id, so the order is free to
-- change. Each file is plain data; the schema checks it and turns it into the
-- spec the game drives (see CARS.md).
local schema = require("src.entities.vehicles.schema")

local FILES = {
  "hot_hatch",
  "tartan",
  "4wd_monster",
  "boxer",
  "rocket",
  "six_shooter",
  "kaiju",
  "zigzag",
  "muscle_monster",
  "screamer",
  "samurai",
  "big_bull",
  "cyber",
  "zapper",
  "wedge",
  "quad_turbo",
  "baja_beast",
  "buckaroo",
  "open_wheeler",
  "formula_kid",
  "smiley",
  "tofu_runner",
  "apex",
  "killer_b",
}

local rank = {}
for i, class in ipairs(schema.CLASSES) do rank[class] = i end

local specs, files = {}, {}
for i, name in ipairs(FILES) do
  local data = require("src.entities.vehicles." .. name)
  files[data.id] = data
  specs[i] = schema.define(data)
  specs[i].fileOrder = i
end
table.sort(specs, function(a, b)
  if a.class ~= b.class then return rank[a.class] < rank[b.class] end
  return a.fileOrder < b.fileOrder
end)

local garage = {}
local index = {}
for i, spec in ipairs(specs) do
  spec.fileOrder = nil
  garage[i] = spec
  index[spec.id] = i
end

-- The car with this id; the first car if there's none.
function garage.byId(id)
  return garage[index[id] or 1]
end

-- The car with this id as a player has tuned it (see schema.TUNABLE). The same
-- car file, built again with the tune on top, so everything worked out from it
-- follows.
function garage.tuned(id, tune)
  local spec = garage.byId(id)
  if not tune then return spec end
  return schema.define(files[spec.id], tune)
end

-- Where the car with this id sits in the list, or nil.
function garage.indexOf(id)
  return index[id]
end

return garage
