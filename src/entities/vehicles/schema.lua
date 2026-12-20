-- What a car file may say, and how it becomes the spec the game drives.
--
-- A car file is plain data: one table, grouped into sections, with angles in
-- degrees and no code. `schema.define` checks it, fills in what it leaves out,
-- and flattens it into the spec everything else reads (`spec.mass`,
-- `spec.steerLock` in radians, `spec.bodyStyle`...). CARS.md describes every
-- field and what it does to the feel; `_template.lua` lists them all.
local config = require("src.config")
local engine = require("src.sim.engine")

local schema = {}

local RAD = math.pi / 180

-- The drawings a car can wear: one per car, under its id (src/render/car_plans.lua).
schema.BODIES = {
  "hot_hatch", "4wd_monster", "rocket", "muscle_monster", "samurai", "big_bull", "cyber",
  "wedge", "quad_turbo", "baja_beast", "open_wheeler", "formula_kid", "smiley",
  "tofu_runner", "apex", "six_shooter", "boxer", "tartan", "screamer", "killer_b",
  "buckaroo", "zapper", "kaiju", "zigzag",
}
schema.DRIVES = { "RWD", "FWD", "AWD" }
-- The classes the garage is sorted into, in the order it shows them, and the
-- name each goes by on the car card.
schema.CLASSES = {
  "hot_hatch", "awd", "rwd", "gt", "american", "suv", "electric", "supercar", "offroad",
  "formula", "lightweight", "exotic",
}
schema.CLASS_NAMES = {
  hot_hatch = "HOT HATCH", awd = "AWD MONSTER", rwd = "RWD ROCKET", gt = "GT", american = "AMERICAN",
  suv = "FAST SUV", electric = "ELECTRIC", supercar = "SUPERCAR", offroad = "OFF ROAD",
  formula = "FORMULA", lightweight = "CORNER DEMON", exotic = "EXOTIC",
}
schema.LAYOUTS = { "front", "mid", "rear" }
-- Tyre compounds: what each sets, unless the file gives its own. grip is the
-- friction coefficient, peakSlip the slip angle (rad) where it peaks, looseGrip
-- the grip kept on grass and gravel and looseDrag the share of the off-road speed
-- penalty paid. A car file can trim any of them for its own balance.
schema.COMPOUNDS = { "street", "sport", "semi", "slick", "allterrain", "offroad" }
schema.TYRES = {
  street = { grip = 1.1, peakSlip = 0.15, looseGrip = 1, looseDrag = 1 },
  sport = { grip = 1.22, peakSlip = 0.15, looseGrip = 1, looseDrag = 0.85 },
  semi = { grip = 1.28, peakSlip = 0.14, looseGrip = 1, looseDrag = 0.85 },
  slick = { grip = 1.3, peakSlip = 0.12, looseGrip = 1, looseDrag = 1 },
  allterrain = { grip = 1.2, peakSlip = 0.15, looseGrip = 1.2, looseDrag = 0.7 },
  offroad = { grip = 1.18, peakSlip = 0.15, looseGrip = 1.6, looseDrag = 0.6 },
}
schema.DIFFS = { "even", "open", "lsd", "locked" }

-- How the engine's place in the car sets its yaw inertia, against a box of its
-- size: a mid engine keeps the weight near the middle, so the car turns sooner.
-- A rear engine hangs out past the axle, so it doesn't: what it does is put the
-- weight on the back, which `weightFront` says.
schema.LAYOUT_INERTIA = { front = 1, mid = 0.93, rear = 1 }
-- Yaw inertia against a box of the car's size and mass. Measured road cars come
-- out near 0.85 (Previati, Mastinu and Gobbi, 2024); the game's cars carry more,
-- so they turn in with a little more weight to them. By choice.
schema.INERTIA_BOX = 1.05
-- Where the tailpipes come out, which is where boost blows its air: one in the
-- middle, one at a corner, one each side, or two each side.
schema.EXHAUSTS = { "none", "center", "corner", "split", "quad" }

-- Each field: the name it has in the spec, its default, and what it may be.
-- `min`/`max` bound numbers; `oneOf` lists the allowed values; `deg` converts
-- degrees to radians. A default of `nil` means the field is optional and the
-- spec works it out (see `derive`).
local SECTIONS = {
  { name = "chassis", fields = {
    { "mass", default = 1400, min = 200, max = 6000 },             -- kg
    { "weightFront", default = 0.52, min = 0.3, max = 0.7 },       -- share of the weight on the front axle
    { "cgHeight", default = 0.52, min = 0.1, max = 1.5 },          -- m
    { "wheelbase", default = 2.65, min = 1.5, max = 5 },           -- m
    { "track", default = 1.6, min = 1, max = 2.5 },                -- m, between the wheels across
    { "length", default = 4.5, min = 2, max = 8 },                 -- m, also the body's size on screen
    { "width", default = 1.85, min = 1, max = 3 },                 -- m
    { "inertia", optional = true, min = 100, max = 30000 },        -- kg m^2; worked out from the size if left out
    { "layout", default = "front", oneOf = schema.LAYOUTS },       -- where the engine sits
    { "inertiaScale", optional = true, min = 0.5, max = 1.5 },     -- overrides what the layout does to the inertia
  } },
  { name = "suspension", fields = {
    { "rollBalance", default = 0.55, min = 0.2, max = 0.8 },       -- share of sideways load transfer on the front axle
  } },
  { name = "tyres", fields = {
    { "compound", default = "street", oneOf = schema.COMPOUNDS },  -- sets the four below; see TYRES
    { "grip", optional = true, min = 0.5, max = 2 },               -- friction coefficient
    { "peakSlip", optional = true, min = 0.05, max = 0.35 },       -- slip angle at peak grip (rad)
    { "frontGrip", optional = true, min = 0.5, max = 2 },          -- each axle's own grip, for staggered tyres
    { "rearGrip", optional = true, min = 0.5, max = 2 },
    { "frontPeakSlip", optional = true, min = 0.05, max = 0.35 },
    { "rearPeakSlip", optional = true, min = 0.05, max = 0.35 },
    { "looseGrip", optional = true, min = 0.2, max = 2.5 },        -- grip multiplier on grass and gravel
    { "looseDrag", optional = true, min = 0, max = 1 },            -- share of the off-road speed penalty this car pays
  } },
  -- The engine as it's built. Everything else about it (the torque curve, a
  -- turbo's lag, tick-over, engine braking, the sound) is worked out from these
  -- by src/sim/engine.lua.
  { name = "engine", fields = {
    { "type", spec = "engineType", default = "v", oneOf = engine.TYPES },  -- how the cylinders sit, or electric
    { "cylinders", default = 8, min = 1, max = 16, integer = true },       -- rotors on a rotary
    { "crank", default = "cross", oneOf = engine.CRANKS },          -- a V8's: cross-plane burble or flat-plane scream
    { "displacement", default = 5, min = 0.5, max = 10 },          -- litres
    { "aspiration", default = "na", oneOf = engine.ASPIRATIONS },  -- na, turbo, supercharged, or both
    { "turbos", default = 1, oneOf = { 1, 2, 4 } },
    { "turboSize", default = 0.5, min = 0, max = 1 },              -- 0 small and quick, 1 big and laggy
    { "sequential", default = false, bool = true },                -- two turbos, the small one alone low down
    { "boostBar", min = 0.1, max = 4 },                             -- the real car's peak boost, for the gauge only
    { "race", default = false, bool = true },                      -- a race engine: idles high, wails
    { "speaker", default = false, bool = true },                   -- electric only: plays and drives as a made-up four
    -- Its character: what makes it sound and rev like itself. Left out, each is
    -- what any engine of its build does.
    { "headers", oneOf = engine.HEADERS },                          -- unequal: the pulses pair up and rumble
    { "note", default = "plain", oneOf = engine.NOTES },            -- muffled, plain, or a strident howl
    { "lope", default = 0, min = 0, max = 1 },                      -- a big cam's lumpy idle
    { "crackle", default = 0, min = 0, max = 1 },                   -- pops and bangs off the throttle
    { "cam", default = "fixed", oneOf = engine.CAMS },              -- switch: a second cam kicks in high up
    { "flywheel", default = "stock", oneOf = engine.FLYWHEELS },    -- how quickly it revs free
    { "whistle", default = 0.5, min = 0, max = 1 },                 -- turbo only: how loud it spools
    { "blowoff", oneOf = engine.BLOWOFFS },                         -- turbo only: valve, flutter or none
    { "antilag", default = false, bool = true },                    -- turbo only: holds boost off the throttle
    { "peakTorque", default = 400, min = 30, max = 4000 },         -- Nm
    { "redline", default = 7000, min = 1500, max = 25000 },        -- rpm
  } },
  { name = "drivetrain", fields = {
    { "drive", default = "RWD", oneOf = schema.DRIVES },
    { "awdFront", default = 0.4, min = 0.05, max = 0.95 },         -- AWD: share of the drive to the front
    { "wheelInertia", default = 1.2, min = 0.3, max = 8 },        -- kg m² per wheel
    { "centreTorque", default = 0, min = 0, max = 5000 },          -- Nm, zero for a fixed split
    { "centreMin", default = 0.05, min = 0.05, max = 0.95 },
    { "centreMax", default = 0.95, min = 0.05, max = 0.95 },
    { "centreRate", default = 2, min = 0.1, max = 10 },            -- front share per second
    { "vectorTorque", default = 0, min = 0, max = 2000 },          -- Nm of rear transfer
    { "vectorStrength", default = 0, min = 0, max = 1 },
    { "gears", default = { 3.6, 2.3, 1.7, 1.3, 1.03, 0.84 }, list = true, min = 0.2, max = 8 },
    { "finalDrive", default = 3.6, min = 1, max = 10 },
    { "reverseGear", default = 3.4, min = 0.5, max = 8 },
    { "diff", default = "even", oneOf = schema.DIFFS },            -- how an axle shares its drive between its wheels
    { "lsdLock", default = 0.3, min = 0, max = 1 },                -- how hard a limited-slip diff locks
    { "efficiency", spec = "drivelineEfficiency", default = 0.88, min = 0.5, max = 1 },
    { "wheelRadius", default = 0.33, min = 0.2, max = 0.7 },       -- m
    { "shiftTime", default = 0.11, min = 0, max = 1 },             -- s
  } },
  { name = "aero", fields = {
    { "dragArea", default = 0.68, min = 0.1, max = 3 },            -- Cd * A
    { "liftArea", default = 0.15, min = 0, max = 5 },              -- downforce coefficient * A
    { "front", spec = "aeroFront", optional = true, min = 0, max = 1 },  -- share of the downforce on the front axle
  } },
  { name = "brakes", fields = {
    { "brakeG", default = 1.35, min = 0.5, max = 3 },              -- peak brake force as a multiple of the weight
    { "bias", spec = "brakeBias", default = 0.64, min = 0.3, max = 0.9 },
    { "handbrake", default = 0.65, min = 0, max = 1.5 },           -- handbrake force on the rear wheels, times the weight
  } },
  { name = "steering", fields = {
    { "lock", spec = "steerLock", default = 34, min = 10, max = 60, deg = true },     -- degrees
    { "speed", spec = "steerSpeed", default = 420, min = 90, max = 1200, deg = true }, -- degrees per second
  } },
  { name = "boost", fields = {
    { "push", spec = "boostPush", default = 0.5, min = 0, max = 1.5 },          -- g it pushes the car with
    { "time", spec = "boostTime", default = 3, min = 0.5, max = 10 },           -- s of boost in a full tank
    { "cooldown", spec = "boostCooldown", default = 10, min = 1, max = 60 },    -- s to fill it when not sliding
  } },
  { name = "handling", fields = {
    { "driftHold", default = 2, min = 0.2, max = 8 },              -- s the gas holds a drift after the handbrake (ARCADE)
    { "driftAngle", default = 1, min = 0.5, max = 1.5 },           -- how wide a held drift runs
  } },
  { name = "looks", fields = {
    { "body", spec = "bodyStyle", default = "4wd_monster", oneOf = schema.BODIES },
    { "color", default = { 0.8, 0.1, 0.1 }, color = true },
    { "exhaust", optional = true, oneOf = schema.EXHAUSTS },        -- the tailpipes; none for electric, split otherwise
  } },
}
schema.SECTIONS = SECTIONS

local TOP = { id = true, name = true, class = true, blurb = true, ecu = true }

-- The car's electronics on each mode (src/sim/modes.lua): a preset, and any
-- values of its own on top, mode by mode:
--   ecu = { preset = "road", sport = { escSlide = 9 }, sim = { blip = true } }
local ECU_MODES = { arcade = true, sport = true, sim = true }

local function contains(list, v)
  for _, x in ipairs(list) do
    if x == v then return true end
  end
  return false
end

local function show(v)
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for i, x in ipairs(v) do out[i] = x end
  return out
end

-- The problem with one value, or nil.
local function problem(f, v)
  if f.bool then
    if type(v) ~= "boolean" then return "must be true or false, got " .. show(v) end
  elseif f.oneOf then
    if not contains(f.oneOf, v) then
      local names = {}
      for i, x in ipairs(f.oneOf) do names[i] = show(x) end
      return "must be one of " .. table.concat(names, ", ") .. ", got " .. show(v)
    end
  elseif f.color then
    if type(v) ~= "table" or #v ~= 3 then return "must be { red, green, blue }" end
    for _, x in ipairs(v) do
      if type(x) ~= "number" or x < 0 or x > 1 then return "colours run from 0 to 1" end
    end
  elseif f.list then
    if type(v) ~= "table" or #v < 1 or #v > 10 then return "must list 1 to 10 gear ratios" end
    for i, x in ipairs(v) do
      if type(x) ~= "number" or x < f.min or x > f.max then
        return string.format("gear %d must be a number from %s to %s, got %s", i, f.min, f.max, show(x))
      end
      if i > 1 and x >= v[i - 1] then return string.format("gear %d must be taller (smaller) than gear %d", i, i - 1) end
    end
  else
    if type(v) ~= "number" or v ~= v then return "must be a number, got " .. show(v) end
    if v < f.min or v > f.max then return string.format("must be from %s to %s, got %s", f.min, f.max, show(v)) end
    if f.integer and v % 1 ~= 0 then return "must be a whole number, got " .. show(v) end
  end
end

-- Every problem with a car file, as a list of messages; empty when it's fine.
function schema.check(data)
  local errors = {}
  local function bad(where, msg) errors[#errors + 1] = where .. " " .. msg end
  if type(data) ~= "table" then return { "a car file must return a table" } end
  if type(data.id) ~= "string" or not data.id:match("^[%w_]+$") or #data.id > 32 then
    bad("id", "must be letters, digits and _ (32 at most), got " .. show(data.id))
  end
  if type(data.name) ~= "string" or #data.name == 0 or #data.name > 20 then
    bad("name", "must be 1 to 20 characters, got " .. show(data.name))
  end
  if not contains(schema.CLASSES, data.class) then
    local names = {}
    for i, x in ipairs(schema.CLASSES) do names[i] = show(x) end
    bad("class", "must be one of " .. table.concat(names, ", ") .. ", got " .. show(data.class))
  end
  if data.blurb ~= nil and type(data.blurb) ~= "string" then bad("blurb", "must be text") end

  if data.ecu ~= nil then
    local modes = require("src.sim.modes")
    if type(data.ecu) ~= "table" then
      bad("ecu", "must be a table")
    else
      for k, v in pairs(data.ecu) do
        if k == "preset" then
          if not contains(modes.PRESET_NAMES, v) then
            bad("ecu.preset", "must be one of \"" .. table.concat(modes.PRESET_NAMES, "\", \"") .. "\", got " .. show(v))
          end
        elseif not ECU_MODES[k] then
          bad("ecu." .. tostring(k), "isn't a mode: arcade, sport or sim")
        elseif type(v) ~= "table" then
          bad("ecu." .. k, "must be a table")
        else
          for field, x in pairs(v) do
            local f = modes.ECU_FIELDS[field]
            if not f then
              bad("ecu." .. k .. "." .. tostring(field), "isn't an ECU setting")
            else
              local why = problem(f, x)
              if why then bad("ecu." .. k .. "." .. field, why) end
            end
          end
        end
      end
    end
  end

  local known = {}
  for _, section in ipairs(SECTIONS) do
    known[section.name] = true
    local given = data[section.name]
    if given ~= nil and type(given) ~= "table" then
      bad(section.name, "must be a table")
    elseif given then
      local fields = {}
      for _, f in ipairs(section.fields) do
        fields[f[1]] = true
        local v = given[f[1]]
        if v ~= nil then
          local why = problem(f, v)
          if why then bad(section.name .. "." .. f[1], why) end
        end
      end
      for k in pairs(given) do
        if not fields[k] then bad(section.name .. "." .. tostring(k), "isn't a field this section has") end
      end
    end
  end
  for k in pairs(data) do
    if not known[k] and not TOP[k] then bad(tostring(k), "isn't a section a car file has") end
  end

  -- Fields that only make sense together.
  if #errors == 0 and data.drivetrain then
    local d = data.drivetrain
    if (d.centreTorque or 0) > 0 then
      if d.drive ~= "AWD" then bad("drivetrain.centreTorque", "needs AWD") end
      local front = d.awdFront or 0.4
      if front < (d.centreMin or 0.05) or front > (d.centreMax or 0.95) then
        bad("drivetrain.awdFront", "must lie between centreMin and centreMax")
      end
    end
    if (d.vectorTorque or 0) > 0 and (d.drive ~= "AWD" or d.diff == "locked") then
      bad("drivetrain.vectorTorque", "needs AWD with independent rear shafts")
    end
    if (d.vectorStrength or 0) > 0 and (d.vectorTorque or 0) == 0 then
      bad("drivetrain.vectorStrength", "needs a rear vectoring unit")
    end
  end
  if #errors == 0 and data.engine then
    local e = data.engine
    local kind, aspiration = e.type or "v", e.aspiration or "na"
    local turbo = aspiration == "turbo" or aspiration == "twincharged"
    if kind == "electric" then
      for _, k in ipairs({ "cylinders", "crank", "displacement", "aspiration", "turbos", "turboSize", "sequential", "boostBar", "race",
        "headers", "note", "lope", "cam" }) do
        if e[k] ~= nil then bad("engine." .. k, "isn't for an electric motor") end
      end
      if not e.speaker then
        for _, k in ipairs({ "crackle", "flywheel" }) do
          if e[k] ~= nil then bad("engine." .. k, "needs an engine to play: speaker = true") end
        end
      end
    else
      if e.speaker then bad("engine.speaker", "is for an electric motor") end
      local n = e.cylinders or 8
      local most = { inline = 6, v = 16, flat = 12, rotary = 4 }
      if kind ~= "rotary" and n < 3 then bad("engine.cylinders", "a piston engine has at least 3, got " .. n) end
      if n > most[kind] then bad("engine.cylinders", "a " .. kind .. " engine has at most " .. most[kind] .. ", got " .. n) end
      if (kind == "v" or kind == "flat") and n % 2 == 1 then bad("engine.cylinders", "a " .. kind .. " engine has an even number") end
      if e.crank ~= nil and not (kind == "v" and n == 8) then bad("engine.crank", "is for a V8 only") end
      if kind == "rotary" then
        for _, k in ipairs({ "headers", "cam" }) do
          if e[k] ~= nil then bad("engine." .. k, "is for a piston engine") end
        end
      end
    end
    if e.boostBar ~= nil and aspiration == "na" then bad("engine.boostBar", "needs a turbo or a blower") end
    if e.cam == "switch" and aspiration ~= "na" then bad("engine.cam", "switch is for an engine without a turbo or blower") end
    if not turbo then
      for _, k in ipairs({ "turbos", "turboSize", "sequential", "whistle", "blowoff", "antilag" }) do
        if e[k] ~= nil then bad("engine." .. k, "needs a turbo: aspiration \"turbo\" or \"twincharged\"") end
      end
    elseif e.sequential and (e.turbos or 1) ~= 2 then
      bad("engine.sequential", "needs turbos = 2")
    end
  end
  return errors
end

-- Numbers the spec works out from the rest.
local function derive(spec)
  engine.build(spec)
  local weight = spec.mass * config.GRAVITY
  spec.brakeForce = weight * spec.brakeG
  spec.handbrakeForce = weight * spec.handbrake
  spec.boostForce = weight * spec.boostPush
  local scale = spec.inertiaScale or schema.LAYOUT_INERTIA[spec.layout]
  spec.inertia = spec.inertia or spec.mass * (spec.length ^ 2 + spec.width ^ 2) / 12 * schema.INERTIA_BOX * scale
  spec.aeroFront = spec.aeroFront or spec.weightFront
  spec.exhaust = spec.exhaust or (spec.cylinders == 0 and "none" or "split")
  -- Each axle's tyres, and the grip of the car as a whole, weighed by the load
  -- each axle carries, for the steering limit, stability control and the AI.
  local tyre = schema.TYRES[spec.compound]
  for _, k in ipairs({ "grip", "peakSlip", "looseGrip", "looseDrag" }) do
    if spec[k] == nil then spec[k] = tyre[k] end
  end
  spec.frontGrip = spec.frontGrip or spec.grip
  spec.rearGrip = spec.rearGrip or spec.grip
  spec.frontPeakSlip = spec.frontPeakSlip or spec.peakSlip
  spec.rearPeakSlip = spec.rearPeakSlip or spec.peakSlip
  if spec.frontGrip ~= spec.grip or spec.rearGrip ~= spec.grip then
    spec.grip = spec.frontGrip * spec.weightFront + spec.rearGrip * (1 - spec.weightFront)
  end
  return spec
end

-- What a player may tune on a car, by section: the same fields and ranges as the
-- car file. A tune changes the car the way the file would; everything worked out
-- from those fields follows, the engine's curve and lag included. Swapping
-- the tyre compound keeps the car's own trim: its grips scale with the compounds'.
schema.TUNABLE = {
  drivetrain = { "gears", "finalDrive", "lsdLock", "awdFront", "vectorStrength" },
  suspension = { "rollBalance" },
  brakes = { "bias" },
  aero = { "liftArea", "front" },
  tyres = { "compound" },
  engine = { "turboSize" },
}

local function shallow(t)
  local out = {}
  for k, v in pairs(t or {}) do out[k] = v end
  return out
end

-- The car file with a tune applied, or the problems with the tune.
local function applyTune(data, tune)
  local errors = {}
  if type(tune) ~= "table" then return nil, { "a tune must be a table" } end
  -- Stock equipment is resolved before any player field can change the spec.
  local fitted = data.drivetrain or {}
  local out = shallow(data)
  for section, fields in pairs(tune) do
    local allowed = schema.TUNABLE[section]
    if not allowed or type(fields) ~= "table" then
      errors[#errors + 1] = "tune." .. tostring(section) .. " can't be tuned"
    else
      local can = {}
      for _, k in ipairs(allowed) do can[k] = true end
      if section == "drivetrain" then
        can.awdFront = (fitted.centreTorque or 0) > 0
        can.vectorStrength = (fitted.vectorTorque or 0) > 0
        if type(fields.vectorStrength) == "number" and fields.vectorStrength > (fitted.vectorStrength or 0) then
          errors[#errors + 1] = "tune.drivetrain.vectorStrength exceeds the fitted setting"
        end
      end
      local merged = shallow(data[section])
      for k, v in pairs(fields) do
        if can[k] then merged[k] = v else errors[#errors + 1] = "tune." .. section .. "." .. tostring(k) .. " can't be tuned" end
      end
      out[section] = merged
    end
  end
  -- Another compound: the car's own trims move with it.
  local stockTyres = data.tyres or {}
  local from = stockTyres.compound or "street"
  local to = out.tyres and out.tyres.compound or from
  if to ~= from and schema.TYRES[to] then
    local a, b = schema.TYRES[from], schema.TYRES[to]
    local tyres = out.tyres
    for _, k in ipairs({ "grip", "frontGrip", "rearGrip" }) do
      if stockTyres[k] then tyres[k] = math.max(0.5, math.min(2, stockTyres[k] * b.grip / a.grip)) end
    end
    for _, k in ipairs({ "peakSlip", "frontPeakSlip", "rearPeakSlip" }) do
      if stockTyres[k] then tyres[k] = math.max(0.05, math.min(0.35, stockTyres[k] * b.peakSlip / a.peakSlip)) end
    end
    -- Off the road it's the new tyres that count.
    tyres.looseGrip, tyres.looseDrag = nil, nil
  end
  return out, errors
end

-- The spec for a car file, with a player's tune on top if one is given. Fails,
-- naming the car and every bad field, if the file or the tune has mistakes.
function schema.define(data, tune)
  if tune then
    local tuned, problems = applyTune(data, tune)
    if #problems > 0 then
      local who = type(data) == "table" and type(data.id) == "string" and data.id or "?"
      error("car " .. show(who) .. ": " .. table.concat(problems, "; "), 2)
    end
    local spec = schema.define(tuned)
    spec.tune = {}
    for section, fields in pairs(tune) do
      spec.tune[section] = {}
      for k, value in pairs(fields) do spec.tune[section][k] = copy(value) end
    end
    return spec
  end
  local errors = schema.check(data)
  if #errors > 0 then
    local who = type(data) == "table" and type(data.id) == "string" and data.id or "?"
    error("car " .. show(who) .. ": " .. table.concat(errors, "; "), 2)
  end
  local spec = { id = data.id, name = data.name, class = data.class, blurb = data.blurb }
  if data.ecu then
    spec.ecuPreset = data.ecu.preset
    spec.ecu = {}
    for mode, map in pairs(data.ecu) do
      if mode ~= "preset" then
        spec.ecu[mode] = {}
        for k, v in pairs(map) do spec.ecu[mode][k] = v end
      end
    end
  end
  for _, section in ipairs(SECTIONS) do
    local given = data[section.name] or {}
    for _, f in ipairs(section.fields) do
      local v = given[f[1]]
      if v == nil then v = f.default end
      if v ~= nil then
        v = copy(v)
        if f.deg then v = v * RAD end
        if f.convert then v = f.convert(v) end
        spec[f.spec or f[1]] = v
      end
    end
  end
  return derive(spec)
end

return schema
