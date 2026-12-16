-- A bench for tuning the cars' physics, for developers: `make physics`, or
-- `love . --visual physics`. The AI drives a car round a track, alone and on the
-- clock, while a panel changes everything a car file says about it (the sound
-- too: `make listen` judges that), the handling tier's numbers and the model's
-- own constants (dynamics.K, engine.K), on the car as it drives. SPPPD_CAR and
-- SPPPD_TRACK pick what it opens with.
--
-- F3 swaps between the car as stored (A) and as tuned (B), so the two can be
-- lapped in turn, and each side keeps its own best lap. F6 writes the car's
-- changes into its file, and the tier's and the constants' to a text file.
local state = require("src.state")
local rm = require("src.race_manager")
local catalog = require("src.tracks.catalog")
local trackStore = require("src.sim.track_store")
local garage = require("src.entities.garage")
local schema = require("src.entities.vehicles.schema")
local dynamics = require("src.sim.dynamics")
local engine = require("src.sim.engine")
local car_stats = require("src.sim.car_stats")
local AI = require("src.ai_controller")
local input = require("src.input")
local touch = require("src.touch")
local hud = require("src.hud")
local config = require("src.config")
local carfile = require("tests.physics_file")

local bench = {}

local PANEL_W, ROW, PAD = 440, 19, 10
local LABEL_W, VALUE_W = 186, 70
local INFO_W = 300
local INK = { 0.92, 0.94, 0.97 }
local DIM = { 0.62, 0.66, 0.72 }
local LIT = { 1, 0.62, 0.2 }
local GOOD = { 0.35, 0.9, 0.55 }
local BAD = { 1, 0.4, 0.35 }
local BAR = { 0.22, 0.25, 0.3 }
local TIERS = { "arcade", "sport", "full", "sim" }
local INPUTS = { "pad", "keys", "buttons" }
local INPUT_NAMES = { pad = "PAD (analogue)", keys = "KEYS", buttons = "TOUCH BUTTONS" }
local SPEEDS = { 1, 2, 4, 8 }
local LINE_MODES = { "on", "off" }  -- the AI's line painted on the road
local LINE_NAMES = { on = "line on", off = "line off" }
-- The engine fields only the sound reads.
local SOUND = { crank = true, headers = true, note = true, lope = true, crackle = true, whistle = true, blowoff = true }
local AUTO = {}  -- an optional field left out, for the work-it-out-yourself choice
local G = config.GRAVITY

local setup = {
  track = 1, car = 1, tier = "arcade", input = "pad", autoGas = false, aiFlag = true, skill = 1,
  gearbox = "auto",
}
local side = "B"        -- A drives the stored car, B the tuned one
local human = false     -- the wheel taken
local speedIndex = 1
local lineMode = 1
local shown = true
local pageIndex = 1
local message, messageColour = "", DIM
local tracks            -- the built-in tracks
local font
local rows = {}         -- on screen this frame: { x, y, w, h, row }
local tabs = {}         -- the page names on screen: { x, y, w, h, index }
local dragging
local applyDue, statsDue -- seconds until the changes go on the car, and the stats are measured
local stats = {}        -- { A = raw, B = raw }

-- Copies, all the way down.
local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

-- Each car's file as stored and as tuned so far, by id.
local cars = {}
local function carEdit(id)
  if not cars[id] then
    local data = require("src.entities.vehicles." .. id)
    cars[id] = { stored = copy(data), edited = copy(data) }
  end
  return cars[id]
end

-- The tiers and the constants as they started, and as tuned.
local tierStored, tierEdited = {}, {}
for name, t in pairs(dynamics.ASSISTS) do
  tierStored[name], tierEdited[name] = copy(t), copy(t)
end
local coreTables = { dynamics = dynamics.K, engine = engine.K }
local coreStored, coreEdited = {}, {}
for name, K in pairs(coreTables) do
  coreStored[name], coreEdited[name] = {}, {}
  for k, v in pairs(K) do
    if type(v) == "number" then
      coreStored[name][k], coreEdited[name][k] = v, v
    elseif type(v) == "table" then
      local numbers = true
      for _, x in pairs(v) do numbers = numbers and type(x) == "number" end
      if numbers then coreStored[name][k], coreEdited[name][k] = copy(v), copy(v) end
    end
  end
end

local function player()
  local race = rm.race()
  return race and race.player
end

local function spec()
  return garage[setup.car]
end

-- Puts one side's tier and constants into the live tables, in place: the model
-- holds on to them.
local function writeLive(which)
  for name, live in pairs(dynamics.ASSISTS) do
    local from = which == "A" and tierStored[name] or tierEdited[name]
    for k, v in pairs(from) do live[k] = v end
  end
  for name, K in pairs(coreTables) do
    local from = which == "A" and coreStored[name] or coreEdited[name]
    for k, v in pairs(from) do
      if type(v) == "table" then
        for sub, x in pairs(v) do K[k][sub] = x end
      else
        K[k] = v
      end
    end
  end
end

-- The car file one side drives.
local function carData(which)
  local e = carEdit(spec().id)
  return which == "A" and e.stored or e.edited
end

-- Whether anything is tuned at all.
local function changed()
  local e = carEdit(spec().id)
  if not carfile.same(e.stored, e.edited) then return true end
  return not carfile.same(tierStored, tierEdited) or not carfile.same(coreStored, coreEdited)
end

-- The spec for one side, or nil and the problem. Puts that side's tier and
-- constants live, since the spec is built with engine.K.
local function build(which)
  writeLive(which)
  local data = carData(which)
  local problems = schema.check(data)
  if #problems > 0 then return nil, problems[1] end
  return schema.define(copy(data))
end

-- The driver: the AI, made to drive through the input a player would have, or
-- the bench's own hands once the wheel's taken.
local driver = {}
local function newAI(car, track)
  driver.ai = AI.new(track, car, { skill = setup.skill, digital = setup.input ~= "pad" })
end

function driver:revs(dt)
  if human then return math.max(input.throttle(), touch.revs()) end
  return driver.ai:revs(dt)
end

function driver:brakes()
  if human then return math.max(input.brake(), touch.brakes()) end
  return 0
end

function driver:boostButton()
  if not human then return false end
  return input.consume("boost") or input.isDown("boost")
end

function driver:update(car, race, dt)
  local i = car.input
  if human then
    input.applyTo(i, setup.gearbox == "manual")
    touch.applyTo(i)
    i.manual = setup.gearbox == "manual"
    return
  end
  local ai = driver.ai
  ai:update(car, race, dt)
  i.manual = false
  if ai.reverseTime > 0 then return end
  -- Its hands, as each control gives them: the AI's digital mode presses keys.
  i.keyboard = setup.input ~= "pad"
  i.steerRate = setup.input == "buttons" and touch.FEEL.medium.arrows or nil
  if setup.autoGas then
    i.autoGas = true
    i.throttle = i.brake > 0 and 0 or 1
  else
    i.autoGas = nil
  end
  i.ai = setup.aiFlag
end

-- The AI's racing line, painted on the road: green where it gains speed or
-- holds it, red where it brakes for what's ahead, by the speed it plans for this
-- car, whether it or you drive. Built again whenever the AI is, since a tuned car plans other speeds.
local lineMesh, lineFor
local LINE_HALF = 0.35 * config.METER

local function buildLine(ai)
  local track = ai.track
  local samples, n, profile = track.samples, track.count, ai.profile
  local verts = {}
  for k = 0, n do
    local i = k % n + 1
    local s = samples[i]
    local v, ahead = profile[i] or 30, profile[i % n + 1] or 30
    local r, g, b = 0.3, 1, 0.45
    if ahead < v - 0.02 then r, g, b = 1, 0.25, 0.2 end
    local ox, oy = s.nx * LINE_HALF, s.ny * LINE_HALF
    verts[#verts + 1] = { s.lineX - ox, s.lineY - oy, 0, 0, r, g, b, 0.7 }
    verts[#verts + 1] = { s.lineX + ox, s.lineY + oy, 0, 0, r, g, b, 0.7 }
  end
  lineMesh = love.graphics.newMesh(verts, "strip", "static")
  lineFor = ai
end

local function drawLine()
  local mode = LINE_MODES[lineMode]
  if mode == "off" then return end
  local ai = driver.ai
  if not ai then return end
  if lineFor ~= ai then buildLine(ai) end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(lineMesh)
end

-- Laps: each tagged with the side it was driven on, and whole only when nothing
-- changed during it and the AI drove all of it.
local laps = {}
local lapConfig, lapHuman = 0, false
local configId = 0
local best = {}  -- best whole lap, by side

local function newLap()
  lapConfig, lapHuman = configId, human
end

local function onLap(car, time, clean)
  local race = rm.race()
  if not race or car ~= race.player then return end
  local whole = clean and car.lapsDone > 1 and lapConfig == configId and not lapHuman
  laps[#laps + 1] = { n = car.lapsDone, time = time, side = side, whole = whole, clean = clean,
    human = lapHuman }
  if whole and (not best[side] or time < best[side]) then best[side] = time end
  newLap()
end

local function measure()
  for _, which in ipairs({ "A", "B" }) do
    local s = build(which)
    stats[which] = s and car_stats.measure(s) or nil
  end
  writeLive(side)
end

local function say(text, colour)
  message, messageColour = text, colour or DIM
end

-- The tuned (or stored) car onto the one driving, where it is and as fast as it
-- was going; the AI plans again for it.
local function apply()
  applyDue = nil
  local car = player()
  local race = rm.race()
  if not car or not race then return end
  local s, why = build(side)
  if not s then
    writeLive(side)
    say(why, BAD)
    return
  end
  say("")
  local body = car.body
  local vx, vy = body:getLinearVelocity()
  local w = body:getAngularVelocity()
  local m = car.model
  local gear, rpm, rev, tank = m.gear, m.rpm, m.reverse, m.boostTank / car.spec.boostTime
  local wreck = car.wreck
  car:setSpec(s, car.color)
  car.wreck = wreck
  body:setLinearVelocity(vx, vy)
  body:setAngularVelocity(w)
  m = car.model
  m.gear, m.rpm, m.reverse = math.min(gear, #s.gears), rpm, rev
  m.boostTank = tank * s.boostTime
  newAI(car, race.track)
  configId = configId + 1
  statsDue = 0.5
end

local function changedSoon()
  -- Edits go to B: A drives on as it was, so its lap still counts.
  if side == "A" then
    statsDue = 0.5
    return
  end
  applyDue = applyDue or 0.1
end

-- Back to the grid, with everything as set up.
local function start()
  local entry = tracks[setup.track]
  local track = trackStore.entry(entry)
  local s, why = build(side)
  if not s then
    say(why .. " (driving it as stored)", BAD)
    s = build("A")
  end
  rm.start({
    mode = "trial", track = track, spec = s, assist = setup.tier, laps = 1, opponents = 0,
    time = "day", startDelay = 1, seed = 3,
  })
  local car = player()
  car.driver = driver
  car.input.manual = false
  newAI(car, track)
  state.screen = "race"
  laps, best = {}, {}
  configId = configId + 1
  newLap()
  statsDue = 0
end

-- Rows ----------------------------------------------------------------------

-- A step for a range, 1, 2 or 5 times a power of ten.
local function niceStep(span)
  local raw = span / 400
  local p = 10 ^ math.floor(math.log10(raw))
  for _, m in ipairs({ 1, 2, 5, 10 }) do
    if raw <= m * p then return m * p end
  end
  return 10 * p
end

local function snap(v, step, min, max)
  v = math.floor(v / step + 0.5) * step
  return math.max(min, math.min(max, tonumber(string.format("%.6f", v))))
end

local function show(v)
  if v == nil or v == AUTO then return "auto" end
  if type(v) == "number" then
    if v ~= 0 and math.abs(v) < 0.01 then return string.format("%.4f", v) end
    return carfile.number(math.floor(v * 1000 + 0.5) / 1000)
  end
  return tostring(v)
end

-- A number row over t[key].
local function numberRow(label, min, max, get, set, stored, integer)
  local step = integer and 1 or niceStep(max - min)
  return {
    label = label, min = min, max = max, step = step,
    get = get,
    set = function(v)
      set(snap(v, step, min, max))
      changedSoon()
    end,
    reset = function() set(stored()) changedSoon() end,
    changed = function() return not carfile.same(get(), stored()) end,
  }
end

-- A row that steps through a list.
local function choiceRow(label, options, get, set, stored)
  return {
    label = label, options = options,
    get = get,
    step = function(dir)
      local now = get()
      local at = 1
      for i, o in ipairs(options) do
        if o == now or (now == nil and o == AUTO) then at = i end
      end
      local v = options[(at - 1 + dir) % #options + 1]
      if v == AUTO then v = nil end
      set(v)
      if stored then changedSoon() end
    end,
    reset = stored and function() set(copy(stored())) changedSoon() end,
    changed = stored and function() return not carfile.same(get(), stored()) end,
  }
end

-- What the spec makes of a field the file leaves out, in the file's units.
local function derived(f)
  local car = player()
  local v = car and car.spec[f.spec or f[1]]
  if type(v) == "number" and f.deg then v = math.deg(v) end
  return v
end

-- One page for each section of a car file but its looks.
local function carPages()
  local pages = {}
  for _, section in ipairs(schema.SECTIONS) do
    if section.name ~= "looks" then
      local name = section.name
      local page = { name = name:upper(), rows = {} }
      local function edited() return carEdit(spec().id).edited end
      local function sec()
        local e = edited()
        e[name] = e[name] or {}
        return e[name]
      end
      local function storedSec() return carEdit(spec().id).stored[name] or {} end
      for _, f in ipairs(section.fields) do
        local key = f[1]
        local label = key .. (SOUND[key] and "  (sound)" or "")
        local get = function() return sec()[key] end
        local stored = function() return storedSec()[key] end
        local set = function(v)
          if stored() == nil and v == f.default then v = nil end
          sec()[key] = v
        end
        local changed = function() return not carfile.same(get(), stored()) end
        if f.list then
          local function list() return sec()[key] or copy(f.default) end
          page.rows[#page.rows + 1] = choiceRow("gear count", { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 },
            function() return #list() end,
            function(n)
              local l = list()
              while #l > n do l[#l] = nil end
              while #l < n do l[#l + 1] = math.max(f.min, l[#l] * 0.85) end
              sec()[key] = l
            end,
            function() return #(stored() or f.default) end)
          for g = 1, 10 do
            local row = numberRow("gear " .. g, f.min, f.max,
              function() return list()[g] end,
              function(v)
                local l = list()
                l[g] = v
                sec()[key] = l
              end,
              function() return (stored() or f.default)[g] end)
            row.hidden = function() return list()[g] == nil end
            page.rows[#page.rows + 1] = row
          end
        elseif f.oneOf or f.bool then
          local options = f.bool and { false, true } or copy(f.oneOf)
          if f.default == nil then table.insert(options, 1, AUTO) end
          local row = choiceRow(label, options, function()
            local v = get()
            if v == nil then return f.default end
            return v
          end, set, stored)
          row.auto = function() return get() == nil and f.default == nil end
          row.changed = changed
          page.rows[#page.rows + 1] = row
        else
          local row = numberRow(label, f.min, f.max, function()
            local v = get()
            if v == nil then return f.default or derived(f) end
            return v
          end, set, stored, f.integer)
          row.auto = function() return get() == nil end
          row.changed = changed
          page.rows[#page.rows + 1] = row
        end
      end
      pages[#pages + 1] = page
    end
  end
  return pages
end

-- Rows for a table of numbers (and tables of numbers), sorted by name.
local function tableRows(edited, stored)
  local keys = {}
  for k in pairs(stored) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = {}
  local function add(label, t, s, k)
    local v = s[k]
    local max = v > 0 and math.max(1, v * 3) or 1
    out[#out + 1] = numberRow(label, v < 0 and v * 3 or 0, max,
      function() return t[k] end,
      function(x) t[k] = x end,
      function() return s[k] end)
  end
  for _, k in ipairs(keys) do
    if type(stored[k]) == "table" then
      local subs = {}
      for sub in pairs(stored[k]) do subs[#subs + 1] = sub end
      table.sort(subs)
      for _, sub in ipairs(subs) do add(k .. "." .. sub, edited[k], stored[k], sub) end
    elseif type(stored[k]) == "number" then
      add(k, edited, stored, k)
    end
  end
  return out
end

local tierPage = { name = "TIER", rows = {} }
local function refreshTierRows()
  tierPage.rows = tableRows(tierEdited[setup.tier], tierStored[setup.tier])
end

local function trackNames()
  local out = {}
  for i = 1, #tracks do out[i] = i end
  return out
end

local function carIndexes()
  local out = {}
  for i = 1, #garage do out[i] = i end
  return out
end

local SETUP = { name = "SETUP", rows = {} }
local function replan()
  local car = player()
  if car then newAI(car, rm.race().track) end
end

local function buildSetup()
  local skill = {
    label = "AI skill", min = 0.5, max = 1.1, step = 0.01,
    get = function() return setup.skill end,
    set = function(v)
      setup.skill = snap(v, 0.01, 0.5, 1.1)
      replan()
    end,
  }
  SETUP.rows = {
    choiceRow("Track", trackNames(), function() return setup.track end,
      function(v) setup.track = v start() end),
    choiceRow("Car", carIndexes(), function() return setup.car end,
      function(v) setup.car = v start() end),
    choiceRow("Handling", TIERS, function() return setup.tier end,
      function(v) setup.tier = v refreshTierRows() start() end),
    choiceRow("Input", INPUTS, function() return setup.input end,
      function(v) setup.input = v replan() end),
    choiceRow("Auto gas", { false, true }, function() return setup.autoGas end,
      function(v) setup.autoGas = v end),
    choiceRow("Dynamics see the AI", { true, false }, function() return setup.aiFlag end,
      function(v) setup.aiFlag = v end),
    skill,
    choiceRow("Gearbox (your hands)", { "auto", "manual" }, function() return setup.gearbox end,
      function(v) setup.gearbox = v end),
  }
  SETUP.rows[1].show = function(v) return tracks[v].title end
  SETUP.rows[2].show = function(v) return garage[v].name end
  SETUP.rows[3].show = function(v) return v:upper() end
  SETUP.rows[4].show = function(v) return INPUT_NAMES[v] end
end

local PAGES

local function pages()
  if PAGES then return PAGES end
  tracks = tracks or catalog.builtin()
  buildSetup()
  refreshTierRows()
  PAGES = { SETUP }
  for _, p in ipairs(carPages()) do PAGES[#PAGES + 1] = p end
  PAGES[#PAGES + 1] = tierPage
  PAGES[#PAGES + 1] = { name = "CORE", rows = tableRows(coreEdited.dynamics, coreStored.dynamics) }
  PAGES[#PAGES + 1] = { name = "ENGINE CORE", rows = tableRows(coreEdited.engine, coreStored.engine) }
  for _, p in ipairs(PAGES) do p.scroll = 0 end
  return PAGES
end
bench.pages = pages

-- Saving --------------------------------------------------------------------

local function sourcePath(id)
  return love.filesystem.getSource() .. "/src/entities/vehicles/" .. id .. ".lua"
end

-- The tier's and the constants' changes, as lines to copy into the source.
function bench.coreText()
  local lines = {}
  local function diff(prefix, edited, stored)
    local keys = {}
    for k in pairs(stored) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
      if type(stored[k]) == "table" then
        for sub, v in pairs(stored[k]) do
          if edited[k][sub] ~= v then
            lines[#lines + 1] = string.format("%s%s.%s = %s  -- was %s", prefix, k, sub, show(edited[k][sub]), show(v))
          end
        end
      elseif edited[k] ~= stored[k] then
        lines[#lines + 1] = string.format("%s%s = %s  -- was %s", prefix, k, show(edited[k]), show(stored[k]))
      end
    end
  end
  for _, name in ipairs(TIERS) do
    diff("dynamics.lua " .. name:upper() .. ".", tierEdited[name], tierStored[name])
  end
  diff("dynamics.lua K.", coreEdited.dynamics, coreStored.dynamics)
  diff("engine.lua K.", coreEdited.engine, coreStored.engine)
  return table.concat(lines, "\n")
end

function bench.save()
  local notes = {}
  local e = carEdit(spec().id)
  if not carfile.same(e.stored, e.edited) then
    local path = sourcePath(spec().id)
    local f = io.open(path, "r")
    local text = f and f:read("*a")
    if f then f:close() end
    local out, why = nil, "can't read " .. path
    if text then out, why = carfile.patch(text, e.stored, e.edited) end
    if out then
      local w = io.open(path, "w")
      w:write(out)
      w:close()
      e.stored = copy(e.edited)
      notes[#notes + 1] = "wrote " .. spec().id .. ".lua: run make car-stats"
      print("-- wrote " .. path)
    else
      say("Not saved: " .. why, BAD)
      return
    end
  end
  local core = bench.coreText()
  if core ~= "" then
    love.filesystem.write("physics_tuning.txt", core .. "\n")
    local path = love.filesystem.getSaveDirectory() .. "/physics_tuning.txt"
    notes[#notes + 1] = "tier/constants: " .. path
    print("-- " .. path)
    print(core)
  end
  say(#notes > 0 and table.concat(notes, "; ") or "Nothing changed to save", #notes > 0 and GOOD or DIM)
end

-- Drawing -------------------------------------------------------------------

local function text(s, x, y, colour)
  love.graphics.setColor(colour or INK)
  love.graphics.print(s, math.floor(x), math.floor(y))
end

local function visibleRows(page)
  local out = {}
  for _, row in ipairs(page.rows) do
    if not (row.hidden and row.hidden()) then out[#out + 1] = row end
  end
  return out
end

local function drawTabs(x, y)
  tabs = {}
  local cx = x
  for i, p in ipairs(pages()) do
    local w = font:getWidth(p.name) + 10
    if cx + w > PANEL_W - PAD then
      cx = x
      y = y + ROW
    end
    if i == pageIndex then
      love.graphics.setColor(LIT[1], LIT[2], LIT[3], 0.25)
      love.graphics.rectangle("fill", cx, y, w - 4, ROW - 2)
    end
    text(p.name, cx + 3, y + 1, i == pageIndex and LIT or DIM)
    tabs[#tabs + 1] = { x = cx, y = y, w = w - 4, h = ROW, index = i }
    cx = cx + w
  end
  return y + ROW + 4
end

local function drawPanel()
  local _, sh = love.graphics.getDimensions()
  love.graphics.setColor(0.05, 0.06, 0.08, 0.86)
  love.graphics.rectangle("fill", 0, 0, PANEL_W, sh)
  local x, y = PAD, PAD
  text("PHYSICS BENCH", x, y, LIT)
  text(side == "A" and "A: AS STORED (edits go to B)" or "B: TUNED", x + 130, y, side == "A" and INK or GOOD)
  if human then text("YOU DRIVE", x + 350, y, LIT) end
  y = y + ROW
  text("Tab page  F1 hide  F2 take wheel  F3 A/B  F4 speed x" .. SPEEDS[speedIndex], x, y, DIM)
  y = y + ROW - 3
  text("F5 reset page  F6 save  F7 restart  F8 " .. LINE_NAMES[LINE_MODES[lineMode]] .. "  PgUp/PgDn", x, y, DIM)
  y = y + ROW + 2
  y = drawTabs(x, y)

  rows = {}
  local page = pages()[pageIndex]
  local list = visibleRows(page)
  page.scroll = math.max(0, math.min(page.scroll, #list - 1))
  local barX = x + LABEL_W
  local barW = PANEL_W - LABEL_W - VALUE_W - PAD * 2
  local bottom = sh - ROW * 5
  for i = page.scroll + 1, #list do
    if y > bottom then break end
    local row = list[i]
    local v = row.get()
    local auto = row.auto and row.auto()
    local edited = row.changed and row.changed()
    text(row.label, x, y, edited and LIT or DIM)
    if row.options then
      local shown_ = row.show and row.show(v) or show(auto and AUTO or v)
      text("< " .. shown_ .. " >", barX, y, auto and DIM or INK)
    else
      love.graphics.setColor(BAR)
      love.graphics.rectangle("fill", barX, y + 3, barW, ROW - 8)
      love.graphics.setColor(edited and LIT or (auto and DIM or INK))
      local share = math.max(0, math.min(1, ((v or row.min) - row.min) / (row.max - row.min)))
      love.graphics.rectangle("fill", barX, y + 3, barW * share, ROW - 8)
      text((auto and "~" or "") .. show(v), barX + barW + 6, y, auto and DIM or INK)
    end
    rows[#rows + 1] = { x = barX, y = y, w = barW, h = ROW, row = row }
    y = y + ROW
  end
  if #list - page.scroll > #rows then text(string.format("... %d more (PgDn)", #list - page.scroll - #rows), x, y, DIM) end
  text("Drag a bar, or wheel over it (Shift x10). Right-click resets a row.", x, sh - ROW * 2 - 4, DIM)
  text(message, x, sh - ROW - 4, messageColour)
end

local function statLine(key, unit, fmt, lowerBetter)
  local a, b = stats.A and stats.A[key], stats.B and stats.B[key]
  if not a then return "-" end
  local s = string.format(fmt, a)
  if b and math.abs(b - a) > 1e-6 then
    s = s .. "  ->  " .. string.format(fmt, b)
    local better = (b < a) == lowerBetter
    return s .. " " .. unit, better and GOOD or BAD
  end
  return s .. " " .. unit, INK
end

local function drawInfo()
  local sw, sh = love.graphics.getDimensions()
  local car = player()
  local race = rm.race()
  if not car or not race then return end
  local x0 = sw - INFO_W
  love.graphics.setColor(0.05, 0.06, 0.08, 0.8)
  love.graphics.rectangle("fill", x0, 0, INFO_W, sh)
  local x, y = x0 + PAD, PAD
  local m = car.model
  text(string.format("%s  on %s  %s", car.spec.name, tracks[setup.track].title, setup.tier:upper()), x, y, LIT)
  y = y + ROW
  text(string.format("%s%s, ai flag %s", INPUT_NAMES[setup.input], setup.autoGas and " + AUTO GAS" or "",
    setup.aiFlag and "on" or "off"), x, y, DIM)
  y = y + ROW + 4
  text(string.format("%3.0f km/h   gear %s   %5.0f rpm", car:getSpeed() * 3.6, m.reverse and "R" or m.gear, m.rpm), x, y)
  y = y + ROW
  text(string.format("gas %.2f  brake %.2f  steer %+.2f", m.throttle or car.input.throttle, car.input.brake,
    car.input.steer), x, y)
  y = y + ROW
  text(string.format("lat %+.2f g  long %+.2f g", m.ay / G, m.ax / G), x, y)
  y = y + ROW
  text(string.format("slip %+.1f deg  slide %.1f deg", math.deg(m.beta), math.deg(m.slideAngle)), x, y)
  y = y + ROW
  local spool = m.spool or 1
  text(string.format("spool %.2f  boost %.1f s  %s", spool, m.boostTank, m.boostState or ""), x, y)
  y = y + ROW + 6

  if pages()[pageIndex].name == "DRIVETRAIN" then
    text(string.format("Front %.1f%%   rear transfer %+.0f Nm", m.frontShare * 100, m.vectorTransfer), x, y, LIT)
    y = y + ROW
    text("Wheel    rad/s    slip    drive Nm", x, y, DIM)
    y = y + ROW
    for i, label in ipairs({ "FL", "FR", "RL", "RR" }) do
      local w = m.wheels[i]
      text(string.format("%s      %+.1f    %+.1f%%    %+.0f", label, w.omega, w.slipRatio * 100, w.driveTorque), x, y)
      y = y + ROW
      text(string.format("  Fz %.0f   Fx %+.0f   Fy %+.0f N", w.fz, w.fx, w.fy), x, y, DIM)
      y = y + ROW
    end
    return
  end

  text("LAPS", x, y, LIT)
  local lapNow = race.time - car.lapStart
  text(hud.formatTime(math.max(0, lapNow)), x + 60, y)
  y = y + ROW
  text("best A " .. (best.A and hud.formatTime(best.A) or "-"), x, y, INK)
  local b = best.B and hud.formatTime(best.B) or "-"
  local colour = INK
  if best.A and best.B then
    b = b .. string.format("  %+.3f", best.B - best.A)
    colour = best.B < best.A and GOOD or BAD
  end
  text("best B " .. b, x + 140, y, colour)
  y = y + ROW
  for i = #laps, math.max(1, #laps - 7), -1 do
    local l = laps[i]
    local note = l.whole and "" or (not l.clean and " void" or l.human and " you" or l.n == 1 and " standing" or " mixed")
    text(string.format("%2d  %s  %s%s", l.n, l.side, hud.formatTime(l.time), note), x, y, l.whole and INK or DIM)
    y = y + ROW - 2
  end
  y = y + 8

  text("CAR STATS (SPORT, A -> B)", x, y, LIT)
  y = y + ROW
  for _, s in ipairs({
    { "speed", "km/h", "%.0f", false }, { "accel", "s 0-100", "%.2f", true }, { "brake", "m 100-0", "%.1f", true },
    { "handling", "rad/s", "%.3f", false }, { "tires", "g", "%.2f", false },
  }) do
    local line, c = statLine(s[1], s[2], s[3], s[4])
    text(s[1], x, y, DIM)
    text(line, x + 70, y, c)
    y = y + ROW
  end
  if changed() then text("Tuned. F6 saves.", x, y + 4, LIT) end
end

-- Input ---------------------------------------------------------------------

local function rowAt(mx, my)
  for _, r in ipairs(rows) do
    if my >= r.y and my < r.y + r.h and mx >= PAD and mx <= PANEL_W then return r end
  end
end

local function dragTo(r, mx)
  local share = math.max(0, math.min(1, (mx - r.x) / r.w))
  r.row.set(r.row.min + share * (r.row.max - r.row.min))
end

local function scroll(by)
  local page = pages()[pageIndex]
  page.scroll = math.max(0, page.scroll + by)
end

local KEYS = {
  tab = function()
    local dir = love.keyboard.isDown("lshift", "rshift") and -1 or 1
    pageIndex = (pageIndex - 1 + dir) % #pages() + 1
  end,
  f1 = function() shown = not shown end,
  f2 = function()
    human = not human
    if human then lapHuman = true end
    local car = player()
    if car then car.input.ai = not human end
  end,
  f3 = function()
    side = side == "A" and "B" or "A"
    apply()
  end,
  f4 = function()
    speedIndex = speedIndex % #SPEEDS + 1
  end,
  f5 = function()
    for _, row in ipairs(pages()[pageIndex].rows) do
      if row.reset then row.reset() end
    end
  end,
  f6 = function() bench.save() end,
  f7 = function() start() end,
  f8 = function()
    lineMode = lineMode % #LINE_MODES + 1
    say(LINE_NAMES[LINE_MODES[lineMode]])
  end,
  pageup = function() scroll(-10) end,
  pagedown = function() scroll(10) end,
}

function bench.start()
  tracks = catalog.builtin()
  font = love.graphics.newFont(13)
  local wantCar = os.getenv("SPPPD_CAR") or "hot_hatch"
  setup.car = garage.indexOf(wantCar) or 1
  local wantTrack = os.getenv("SPPPD_TRACK")
  for i, t in ipairs(tracks) do
    if t.name == wantTrack then setup.track = i end
  end
  pages()
  start()

  local onLapBefore = rm.onLap
  rm.onLap = function(car, time, clean)
    onLapBefore(car, time, clean)
    onLap(car, time, clean)
  end

  local update, draw = love.update, love.draw
  rm.drawOnRoad = drawLine
  local keypressed = love.keypressed
  local mousepressed, mousemoved, mousereleased = love.mousepressed, love.mousemoved, love.mousereleased
  local wheelmoved = love.wheelmoved

  -- SPPPD_BENCH_SMOKE=name: drives at x4, tunes the car once mid-run, laps A and
  -- B, saves name-<page>.png of some pages and quits, for checking it hidden.
  local smoke = os.getenv("SPPPD_BENCH_SMOKE")
  local smokeClock, smokeStep = 0, 1
  local SMOKE = {
    { at = 1, run = function() speedIndex = 3 end },
    { at = 8, run = function()
      local e = carEdit(spec().id).edited
      e.chassis.mass = e.chassis.mass + 150
      tierEdited[setup.tier].grip = tierEdited[setup.tier].grip * 1.05
      coreEdited.dynamics.DRIFT_ENTRY = 18
      apply()
    end },
    { at = 19, run = function()
      -- SPPPD_BENCH_SAVE=1 presses F6 too: it writes into the real car file.
      if os.getenv("SPPPD_BENCH_SAVE") then bench.save() print("SMOKE saved: " .. message) end
    end },
    { at = 20, run = function() love.graphics.captureScreenshot(smoke .. "-setup.png") end },
    { at = 21, run = function() pageIndex = 5 end },
    { at = 22, run = function() love.graphics.captureScreenshot(smoke .. "-engine.png") end },
    { at = 22.25, run = function() pageIndex = 6 end },
    { at = 22.75, run = function() love.graphics.captureScreenshot(smoke .. "-drivetrain.png") end },
    { at = 23, run = function() pageIndex = #pages() - 2 end },
    { at = 24, run = function() love.graphics.captureScreenshot(smoke .. "-tier.png") end },
    { at = 25, run = function() KEYS.f3() pageIndex = #pages() - 1 end },
    { at = 40, run = function() love.graphics.captureScreenshot(smoke .. "-core.png") end },
    { at = 41, run = function()
      print("SMOKE laps", #laps, "best A", best.A, "best B", best.B, "dyn K", dynamics.K.DRIFT_ENTRY,
        "spec mass", player().spec.mass)
      print("SMOKE core\n" .. bench.coreText())
      love.event.quit()
    end },
  }

  love.update = function(dt)
    if smoke then
      smokeClock = smokeClock + dt
      local step = SMOKE[smokeStep]
      if step and smokeClock >= step.at then
        smokeStep = smokeStep + 1
        step.run()
      end
    end
    local s = SPEEDS[speedIndex]
    config.MAX_STEPS_PER_FRAME = 8 * s
    update(dt * s)
    if human then lapHuman = true end
    if applyDue and not dragging then
      applyDue = applyDue - dt
      if applyDue <= 0 then apply() end
    elseif applyDue and dragging then
      applyDue = applyDue - dt
      if applyDue <= -0.05 then apply() end
    end
    if statsDue and not dragging then
      statsDue = statsDue - dt
      if statsDue <= 0 then
        statsDue = nil
        measure()
      end
    end
  end
  love.draw = function()
    draw()
    if state.screen ~= "race" then return end
    love.graphics.setFont(font)
    if shown then
      drawPanel()
      drawInfo()
    end
  end
  love.keypressed = function(key, ...)
    if KEYS[key] then
      KEYS[key]()
      return
    end
    if keypressed then keypressed(key, ...) end
  end
  love.mousepressed = function(mx, my, button, ...)
    if shown and mx < PANEL_W then
      for _, t in ipairs(tabs) do
        if mx >= t.x and mx < t.x + t.w and my >= t.y and my < t.y + t.h then
          pageIndex = t.index
          return
        end
      end
      local r = rowAt(mx, my)
      if r then
        if button == 2 then
          if r.row.reset then r.row.reset() end
        elseif r.row.options then
          r.row.step(1)
        elseif button == 1 and mx >= r.x then
          dragging = r
          dragTo(r, mx)
        end
      end
      return
    end
    if mousepressed then mousepressed(mx, my, button, ...) end
  end
  love.mousemoved = function(mx, my, ...)
    if dragging then
      dragTo(dragging, mx)
      return
    end
    if mousemoved then mousemoved(mx, my, ...) end
  end
  love.mousereleased = function(mx, my, ...)
    if dragging then
      dragging = nil
      return
    end
    if mousereleased then mousereleased(mx, my, ...) end
  end
  love.wheelmoved = function(wx, wy)
    local mx, my = love.mouse.getPosition()
    if shown and mx < PANEL_W then
      local r = rowAt(mx, my)
      if r and mx >= r.x then
        if r.row.options then
          r.row.step(wy > 0 and 1 or -1)
        else
          local mult = love.keyboard.isDown("lshift", "rshift") and 10 or 1
          r.row.set((r.row.get() or r.row.min) + wy * r.row.step * mult)
        end
      else
        scroll(wy > 0 and -3 or 3)
      end
      return
    end
    if wheelmoved then wheelmoved(wx, wy) end
  end
end

return bench
