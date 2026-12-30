-- Draws a car and spawns what it leaves behind: smoke, dust, marks, backfires.
local config = require("src.config")
local sprites = require("src.render.car_sprites")
local textures = require("src.render.textures")
local vfx = require("src.vfx_manager")
local speedCues = require("src.speed_cues")
local skids = require("src.skid_manager")
local damage = require("src.render.car_damage")
local carPieces = require("src.render.car_pieces")
local wreckage = require("src.render.wreckage")
local carLight = require("src.render.car_light")
local settings = require("src.settings")
local dynamics = require("src.sim.dynamics")

local view = {}

local M = config.METER
local FLAME_RATE = 80      -- particles a second from each pipe at full strength
local FLAME_JET = 260      -- px/s the fire leaves the exhaust, on top of the car's speed
local FLAME_TAPER = 0.4    -- seconds it takes to die away at the end
local FLAME_CRACKLE = 6    -- pops a second, on average
-- Into top gear, or flat out with nowhere left to go, the car's own tailpipes
-- light in three goes: a rough bang, a short spluttering flame, then the full
-- jet of fire, the same one as the flame code's, that dies away. One table, so
-- the effects bench (`make fx`) can tune it live.
local BLAZE = {
  -- Ends of each stage, in seconds from the bang.
  bang = 0.16, small = 0.6, out = 3,
  -- The bang: a ball this many metres across, in ragged lumps, and sparks.
  fireball = 3, lumps = 7, sparks = 12,
  -- The short flame: its jet and rate as shares of the full one's, the share of
  -- the time it chokes, and pops a second.
  midJet = 0.4, midRate = 0.9, choke = 0.45, midCrackle = 12,
  -- The full flame, as shares of the flame code's jet and rate, and its pops a second.
  longJet = 1, longRate = 1, longCrackle = 6,
}
view.BLAZE = BLAZE
local BLAZE_REARM = 5      -- seconds before top speed can light it again
local TOP_HOLD = 0.5       -- seconds of flat-out, not gaining, that is top speed
-- The two pipes the flame cheat puts out the back: how far past the bumper they
-- reach, where they start under it, how far apart and how wide, in metres.
local PIPE_OUT, PIPE_IN, PIPE_SPREAD, PIPE_WIDTH = 0.45, 0.25, 0.32, 0.3
-- The burst cheat: one explosion, then so many rounds of so many bangs, at rate a
-- second. after: the pause behind the explosion; pause: between rounds; jitter: how
-- far each gap is off, as a share of itself, so it doesn't tick like a machine.
-- The explosion's flash is boom times a bang's size and lasts boomTime times as long.
local BURST = {
  rounds = 2, shots = 12, rate = 11, jitter = 0.12, after = 0.6, pause = 0.4,
  boom = 2.2, boomTime = 3, fire = 24, sparks = 30, smoke = 6,
}
BURST.total = 1 + BURST.rounds * BURST.shots  -- a look packet carries up to 30
view.BURST = BURST
local NEON_PULSE = 2.2     -- radians a second
-- A crackling engine (engine.crackle) pops off the throttle: from a lift above
-- CRACKLE_FROM of the redline, for CRACKLE_TIME seconds, up to CRACKLE_RATE pops a
-- second at full crackle, fewer as it goes, until the revs fall below CRACKLE_TO.
-- Anti-lag keeps it banging for as long as the foot's off.
local CRACKLE_FROM, CRACKLE_TO, CRACKLE_TIME, CRACKLE_RATE = 0.55, 0.3, 1.3, 11
-- What a pop or a bang out of a tailpipe looks like: a flash at the pipe that
-- lights the road, a spit of fire, and from a bang sparks and now and then a wisp
-- of smoke. Flash and light in metres across, times in seconds, fire and sparks in
-- particles, smoke the chance of a wisp. One table, so `make fx` can tune it.
local POP = {
  flash = 0.9, bangFlash = 1.7, flashTime = 0.06, bangTime = 0.11, light = 4,
  fire = 5, bangFire = 10, sparks = 0, bangSparks = 7, smoke = 0, bangSmoke = 0.35,
}
view.POP = POP
local POP_FLASHES = 8      -- at most this many lit on a car at once
-- Boost blows air out of the car's own tailpipes: a puff of AIR_BURST from each
-- as it lights, then a jet of AIR_RATE a second split over the pipes, leaving at
-- AIR_JET px/s on top of the car's speed. More pipes each blow less, by the square
-- root of how many, so a quad shows more air without costing four times as much.
local AIR_BURST = 8
local AIR_RATE = 110
local AIR_JET = 420
-- Share of a burning tyre's slip speed its smoke is thrown back with. The smoke
-- keeps a fifth of what it's given and slows fast, so a full burnout's trails
-- about a car length behind.
local BURNOUT_THROW = 1.5
-- Crashes: a wreck smokes this many puffs a second from where it folded in, and
-- throws this many bits of itself. A hit this hard, as impulse / 9000, throws a
-- few bits without wrecking, but at most every DEBRIS_GAP seconds.
local WRECK_SMOKE = 8
local WRECK_DEBRIS = 12
local CHIPS = 0.45         -- the bits' size off a car whose real parts come off: only chips are left to add
local HIT_DEBRIS = 0.35
view.HIT_DEBRIS = HIT_DEBRIS  -- the race log notes hits this hard, for replays
local DEBRIS_GAP = 0.25
local HIT_MEMORY = 0.3     -- seconds a contact is still the one a wreck is put down to
-- How a crash breaks the car up (src/render/car_damage.lua). A wreck tears off
-- the end that hit and the wheel on that side, or both wheels if it was square
-- on; one past SPLIT_HIT m/s lost tears the car in two and throws every wheel.
-- A stagger knocks off a corner, and up to MAX_LOST stay off until the car is
-- wrecked or reset. Remote wrecks don't say how hard: they get REMOTE_HIT.
local SPLIT_HIT = 25
local REMOTE_HIT = 18
local MAX_LOST = 2
local SQUARE_ON = 0.3      -- share of the half width: a hit this near the middle takes both wheels
local BIT_LIFE = 6.5       -- seconds a torn-off bit lies about
local HOP_TIME, HOP_HEIGHT = 0.34, 0.6  -- a wreck throws the car up off the road, metres
local HOP_GROWTH = 0.09    -- bigger by this share per metre up, as wreckage does
-- Lamps: a hard hit (HIT_DEBRIS up) near a corner leaves that corner's lamp
-- flickering, a stagger that knocks the corner off puts it out, and a wreck puts
-- every light out. They come back with the car, whole.
local LAMP_END = 0.4       -- share of half the length from the middle: hits nearer don't reach a lamp

-- Per-frame effects ------------------------------------------------------

-- Lights the exhaust for the flame cheat.
local function fxOf(car)
  car.fx = car.fx or {
    trails = { {}, {}, {}, {} }, gear = 1, popTimer = 0, boost = 0, clock = 0, dents = {}, debrisAt = -1,
    owner = {}, missing = {}, wheelGone = {}, lost = 0, lamps = {}, pops = 0,
  }
  return car.fx
end

function view.flames(car, seconds)
  fxOf(car).flameTime = seconds
end

function view.shotsLeft(car)
  return car.fx and car.fx.shots or 0
end

local function flaming(car)
  return car.fx and car.fx.flameTime and car.fx.flameTime > 0
end

-- The pipe ends, in the car's own frame: side is -1 or 1.
local function pipeTip(car, side)
  return -car.length / 2 - PIPE_OUT * M, side * car.width / 2 * PIPE_SPREAD * 2
end

-- The neon cheat's colour: the paint at full strength, or cyan for a grey car.
local function neonColor(car)
  local c = car.color
  local hi, lo = math.max(c[1], c[2], c[3]), math.min(c[1], c[2], c[3])
  if hi - lo < 0.15 then return 0.1, 0.9, 1 end
  local function push(v) return (v - lo) / (hi - lo) end
  return push(c[1]), push(c[2]), push(c[3])
end

-- sprites.points in px, once for each spec: freestyle swaps a car's.
local pointsFor = setmetatable({}, { __mode = "k" })
local function pointsOf(spec)
  local points = pointsFor[spec]
  if not points then
    local function px(p) return p and { p[1] * M, p[2] * M } end
    local found = sprites.points(spec)
    points = { tips = {}, brake = px(found.brake) }
    for i, tip in ipairs(found.tips) do
      points.tips[i] = px(tip)
      points.tips[i].piece = tip.piece
    end
    for _, name in ipairs({ "head", "tail", "reverse" }) do
      points[name] = { px(found[name][1]), px(found[name][2]) }
    end
    pointsFor[spec] = points
  end
  return points
end

-- The ends of the tailpipes still on the car, in its own frame.
local function exhaustTips(car, fx)
  fx.tips = pointsOf(car.spec).tips
  if fx.gone then
    local left = {}
    for _, tip in ipairs(fx.tips) do if not fx.gone[tip.piece] then left[#left + 1] = tip end end
    fx.tips = left
  end
  return fx.tips
end

-- The burst cheat: bangs in quick succession out of every tailpipe at once. An
-- electric car has none, and nothing to fire.
function view.burst(car, shots)
  local fx = fxOf(car)
  if #exhaustTips(car, fx) == 0 then return end
  fx.shots, fx.shotTimer = shots or BURST.total, 0
end

-- How a car's pops look, from its engine, as shares of POP's: anti-lag burns hot
-- and blue at the heart and throws more sparks, a big engine a fat, slow ball and
-- more smoke, a rotary spits sparks, a small four a quick, sharp flash.
local function popStyle(spec)
  local style = { size = 1, time = 1, sparks = 1, smoke = 1, core = { 1, 0.85, 0.45 } }
  local cylinders = spec.cylinders or 0
  if spec.engineType == "rotary" or spec.rotary then
    style.size, style.sparks = 0.9, 2
  elseif cylinders >= 8 then
    style.size, style.time, style.smoke = 1.3, 1.35, 2
  elseif cylinders <= 4 then
    style.size, style.time = 0.85, 0.8
  end
  if spec.antilag then
    style.size, style.sparks, style.core = style.size * 1.2, style.sparks + 1, { 0.55, 0.7, 1 }
  end
  return style
end

-- One pop (or a bang, big) out of the tailpipe at tip, in the car's frame, with
-- the car at x, y facing ca, sa and moving at vx, vy.
local function popAt(car, fx, tip, big, x, y, ca, sa, vx, vy)
  if fx.popStyleFor ~= car.spec then fx.popStyle, fx.popStyleFor = popStyle(car.spec), car.spec end
  local style = fx.popStyle
  local tx, ty = x + tip[1] * ca - tip[2] * sa, y + tip[1] * sa + tip[2] * ca
  local back = math.atan2(-sa, -ca)
  vfx.backfire(tx, ty, back, math.floor((big and POP.bangFire or POP.fire) * style.size + 0.5), vx, vy)
  local sparks = math.floor((big and POP.bangSparks or POP.sparks) * style.sparks + 0.5)
  if sparks > 0 then vfx.embers(tx, ty, back, sparks) end
  if love.math.random() < (big and POP.bangSmoke or POP.smoke) * style.smoke then
    vfx.smokeBurst(tx, ty, vx * 0.6, vy * 0.6, 1)
  end
  fx.flashes = fx.flashes or {}
  if #fx.flashes >= POP_FLASHES then table.remove(fx.flashes, 1) end
  fx.flashes[#fx.flashes + 1] = {
    x = tip[1], y = tip[2], age = 0, core = style.core,
    life = (big and POP.bangTime or POP.flashTime) * style.time,
    size = (big and POP.bangFlash or POP.flash) * style.size,
  }
end

-- Pops out of every one of a car's tailpipes now, where it is: for the effects bench.
function view.pop(car, big)
  local fx = car.fx
  local tips = fx and exhaustTips(car, fx)
  if not (tips and tips[1]) then return end
  local x, y = car.body:getPosition()
  local a = car.body:getAngle()
  local vx, vy = car.body:getLinearVelocity()
  for _, tip in ipairs(tips) do popAt(car, fx, tip, big, x, y, math.cos(a), math.sin(a), vx, vy) end
  fx.pops, fx.bigPop = (fx.pops or 0) + 1, big
end

-- The burst cheat's explosion: a bang out of every pipe with a far bigger ball of
-- fire, sparks and black smoke behind it.
local function explode(car, fx, tips, x, y, ca, sa, vx, vy)
  local back, share = math.atan2(-sa, -ca), 1 / #tips
  for _, tip in ipairs(tips) do
    popAt(car, fx, tip, true, x, y, ca, sa, vx, vy)
    local flash = fx.flashes[#fx.flashes]
    flash.size, flash.life = flash.size * BURST.boom, flash.life * BURST.boomTime
    local tx, ty = x + tip[1] * ca - tip[2] * sa, y + tip[1] * sa + tip[2] * ca
    vfx.flame(tx, ty, vx - ca * FLAME_JET * 1.4, vy - sa * FLAME_JET * 1.4,
      math.max(2, math.floor(BURST.fire * share * vfx.density)))
    vfx.embers(tx, ty, back, math.ceil(BURST.sparks * share))
    vfx.smokeBurst(tx, ty, vx * 0.6, vy * 0.6, BURST.smoke * share)
  end
end

-- What the burst cheat fired this frame, "boom" or "shot", or nil.
function view.fired(car)
  local fx = car.fx
  return fx and fx.justPopped and fx.shotPop == fx.pops and fx.shotKind or nil
end

-- Boost's air: a puff from every pipe as it lights, then a jet that eases off
-- with fx.boost, so it tapers when boost ends.
local function blowAir(car, fx, lit, dt, x, y, a)
  local tips = exhaustTips(car, fx)
  if #tips == 0 or fx.boost < 0.02 then
    fx.airCarry = 0
    return
  end
  local ca, sa = math.cos(a), math.sin(a)
  local vx, vy = car.body:getLinearVelocity()
  local jx, jy = vx - ca * AIR_JET, vy - sa * AIR_JET
  local per = 1
  if lit then
    per = math.max(1, math.floor(AIR_BURST * vfx.density + 0.5))
  else
    local rate = AIR_RATE / math.sqrt(#tips) * fx.boost * vfx.density * (0.75 + 0.25 * love.math.random())
    fx.airCarry = (fx.airCarry or 0) + rate * dt
    per = math.floor(fx.airCarry)
    fx.airCarry = fx.airCarry - per
    if per == 0 then return end
  end
  for _, tip in ipairs(tips) do
    local px, py = tip[1], tip[2]
    -- Back by a frame of its own travel, which the particles make before they're drawn.
    vfx.exhaustAir(x + px * ca - py * sa - jx * dt, y + px * sa + py * ca - jy * dt, jx, jy, per)
  end
end

-- Wrecked, here or, for a rival online, on their own screen.
local function wrecked(car)
  return car.wreck ~= nil or car.remoteWreck == true
end

-- The lamp corner nearest a point on the car in its own metres, or nil for one
-- along the side, out of reach of either end's lamps.
local function lampCorner(car, lx, ly)
  if math.abs(lx) < car.length / 2 / M * LAMP_END then return nil end
  return (lx >= 0 and "nose" or "tail") .. (ly < 0 and "L" or "R")
end

-- A broken lamp's flicker at time t: mostly lit, cutting out in quick stutters
-- and now and then dead for a moment. The same t gives the same answer, so the
-- scene and the glow pass agree.
local function hash(n)
  local v = math.sin(n * 12.9898) * 43758.5453
  return v - math.floor(v)
end

local function flicker(t, seed)
  if hash(math.floor(t * 2.5) + seed * 31) < 0.22 then return 0 end
  local v = hash(math.floor(t * 22) + seed * 57)
  if v < 0.3 then return 0.05 end
  if v < 0.45 then return 0.5 end
  return 1
end

local LAMP_SEED = { noseL = 1, noseR = 2, tailL = 3, tailR = 4 }

-- How bright the lamp at a corner (noseL, noseR, tailL, tailR) burns, 0..1.
function view.lampLevel(car, corner)
  if wrecked(car) then return 0 end
  local fx = car.fx
  local state = fx and fx.lamps and fx.lamps[corner]
  if state == "out" then return 0 end
  if state == "flicker" then return flicker(fx.clock or 0, LAMP_SEED[corner]) end
  return 1
end

-- The headlights: how bright the left and right burn, 0..1, and whether they're
-- on high beam. A laughing car (src/laugh.lua) flashes them itself.
function view.headlamps(car)
  local left, right = view.lampLevel(car, "noseL"), view.lampLevel(car, "noseR")
  if car.wink then
    return car.wink:find("L") and left or 0, car.wink:find("R") and right or 0, true
  end
  if not (car.lowBeam or car.highBeam) then return 0, 0, false end
  return left, right, car.highBeam
end

-- Bits flying off the car at a point on it, out away from its middle. A wall
-- throws them back the way they came instead, fanned out along it.
local function shatter(car, lx, ly, count, offWall)
  local wx, wy = car:toWorld(lx, ly)
  local x, y = car.body:getPosition()
  local nx, ny = wx - x, wy - y
  local len = math.sqrt(nx * nx + ny * ny)
  if len < 1e-6 then nx, ny, len = 1, 0, 1 end
  local vx, vy = car.body:getLinearVelocity()
  local away = offWall and -1 or 1
  vfx.shatter(wx, wy, away * nx / len, away * ny / len, vx, vy, count, car.color, offWall and 1.4 or 1.1,
    carPieces.of(car.spec) and CHIPS or 1)
end

-- A contact at wx, wy in the world, strength being impulse / 9000, against a
-- wall or another car. While wrecked, a hard one folds the car in further; it's
-- also what a wreck is put down to.
function view.hit(car, wx, wy, strength, wall)
  local fx = fxOf(car)
  local lx, ly = car:toLocal(wx, wy)
  local last = fx.lastHit
  if not last or fx.clock - last.at > HIT_MEMORY or strength >= last.strength then
    fx.lastHit = { x = lx, y = ly, strength = strength, at = fx.clock }
  end
  if strength < HIT_DEBRIS then return end
  local corner = lampCorner(car, lx, ly)
  if corner and fx.lamps[corner] ~= "out" then fx.lamps[corner] = "flicker" end
  if fx.wrecked then
    damage.dent(fx.dents, lx, ly, math.min(0.4, strength * 0.25))
    fx.dentsChanged = true
  end
  if fx.clock - fx.debrisAt >= DEBRIS_GAP then
    fx.debrisAt = fx.clock
    shatter(car, lx, ly, math.min(8, 2 + strength * 3), wall)
  end
end

-- The car's sprite and its damage grid.
local function gridOf(car)
  local sprite = sprites.get(car.spec, nil, car.livery and car.livery.id)
  return damage.grid(sprite, car.spec), sprite
end

-- Whole again: after a wreck, a reset, or another car swapped in.
function view.mend(car)
  local fx = fxOf(car)
  fx.gone, fx.opened = nil, nil
  fx.owner, fx.missing, fx.wheelGone, fx.lost, fx.lamps = {}, {}, {}, 0, {}
  fx.dents, fx.dentsChanged, fx.wreckAt = {}, true, nil
end

local function random(a, b)
  return a + love.math.random() * (b - a)
end

-- Out from the car's middle through a point of it in the world, or along it
-- for a point near the middle, towards the end it's on.
local function outFrom(car, x, y, lx)
  local cx, cy = car.body:getPosition()
  local dx, dy = x - cx, y - cy
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 0.6 * M then
    local a = car.body:getAngle()
    local sign = lx < 0 and -1 or 1
    return math.cos(a) * sign, math.sin(a) * sign
  end
  return dx / len, dy / len
end

-- Throws wheel i off the car, as hard as power (1 for a wreck).
local function throwWheel(car, fx, i, power)
  if fx.wheelGone[i] then return end
  fx.wheelGone[i] = true
  local w = car.model.wheels[i]
  local lx, ly = w.x + sprites.layout(car.spec), w.y
  local x, y = car:toWorld(lx, ly)
  local nx, ny = outFrom(car, x, y, lx)
  local vx, vy = car.body:getLinearVelocity()
  local kick = random(3, 7) * power * M
  wreckage.add({
    wheel = true, x = x, y = y, a = car.body:getAngle() + random(-0.4, 0.4),
    vx = vx * random(0.7, 0.95) + nx * kick, vy = vy * random(0.7, 0.95) + ny * kick,
    va = random(-8, 8), z = 0.3, vz = random(3.5, 6.5) * power, spinOver = random(6, 13),
    life = BIT_LIFE, loud = car.isPlayer,
  })
end

local function hasLost(fx, name)
  for _, n in ipairs(fx.missing) do if n == name then return true end end
  return false
end

-- Tears the piece called name off the car and throws it, as hard as power.
-- Returns whether anything of it was left to come off.
local function tearOff(car, fx, name, power)
  -- With no screen (the headless tests) only what's gone is kept.
  if not love.graphics then
    if hasLost(fx, name) then return false end
    fx.missing[#fx.missing + 1] = name
    return true
  end
  local grid, sprite = gridOf(car)
  local cells = damage.claim(grid, fx.owner, name)
  if not cells then return false end
  fx.missing[#fx.missing + 1] = name
  fx.dentsChanged = true
  sprite = fx.opened or sprite
  local mesh, cx, cy = damage.pieceMesh(grid, fx.dents, fx.owner, cells)
  local lx, ly = (cx - sprite.ox) / sprite.ppm, (cy - sprite.oy) / sprite.ppm
  local x, y = car:toWorld(lx, ly)
  local nx, ny = outFrom(car, x, y, lx)
  local vx, vy = car.body:getLinearVelocity()
  local kick = random(2, 5) * power * M
  wreckage.add({
    x = x, y = y, a = car.body:getAngle(), mesh = mesh, sprite = sprite,
    color = car.color, livery = car.livery and (car.livery.color or { 1, 1, 1 }),
    vx = vx * random(0.75, 0.95) + nx * kick, vy = vy * random(0.75, 0.95) + ny * kick,
    va = random(-7, 7) * power, z = 0.35, vz = random(2, 4.5) * power,
    life = BIT_LIFE, loud = car.isPlayer,
  })
  return true
end

-- Knocks real parts off the car (src/render/car_pieces.lua), a list of names, and throws
-- them as hard as power. Returns whether any came off.
local function knockOff(car, fx, names, power)
  if not names[1] then return false end
  fx.gone = fx.gone or {}
  for _, name in ipairs(names) do
    fx.gone[name] = true
    if name:find("^headlight") then fx.lamps[name:find("left") and "noseL" or "noseR"] = "out" end
  end
  if not love.graphics or not carPieces.ready(car.spec) then return true end
  local whole = sprites.get(car.spec, nil, car.livery and car.livery.id)
  fx.opened = carPieces.opened(whole, car.spec, fx.gone)
  local vx, vy = car.body:getLinearVelocity()
  for _, name in ipairs(names) do
    local part, lx, ly = carPieces.bit(whole, car.spec, name)
    local x, y = car:toWorld(lx, ly)
    local nx, ny = outFrom(car, x, y, lx)
    local kick = random(2, 5.5) * power * M
    wreckage.add({
      x = x, y = y, a = car.body:getAngle(), part = part, color = car.color,
      vx = vx * random(0.7, 0.95) + nx * kick, vy = vy * random(0.7, 0.95) + ny * kick,
      va = random(-6, 6) * power, z = 0.4, vz = random(2.5, 5) * power,
      -- A door starts edge on, as it sat, and falls open; a bonnet starts flat.
      tumble = part.turns and 1.25 or 0, spinOver = random(5, 11) * (part.turns and -1 or love.math.random() < 0.5 and -1 or 1),
      life = BIT_LIFE, loud = car.isPlayer,
    })
  end
  return true
end

-- Where a crash is put down to, in car metres: the last hard contact, or the nose.
local function hitPoint(car, fx)
  local last = fx.lastHit
  if last and fx.clock - last.at <= HIT_MEMORY then return last.x, last.y end
  return car.length / 2 / M, 0
end

-- A hit short of a wreck: a corner of the car is knocked off.
function view.stagger(car, hit)
  local fx = fxOf(car)
  local lx, ly = hitPoint(car, fx)
  local name = (lx >= 0 and "nose" or "tail") .. (ly < 0 and "L" or "R")
  local power = 0.6 + 0.4 * math.min(1, (hit or 8) / 15)
  if carPieces.of(car.spec) then
    if fx.lost < MAX_LOST and knockOff(car, fx, { carPieces.next(car.spec, fx.gone or {}, lx, ly) }, power) then
      fx.lost = fx.lost + 1
    end
  elseif fx.lost < MAX_LOST and not hasLost(fx, name) and tearOff(car, fx, name, power) then
    fx.lost = fx.lost + 1
  end
  -- The lamp went with the corner, or took the knock if it's still on.
  local corner = lampCorner(car, lx, ly)
  if corner and fx.lamps[corner] ~= "out" then fx.lamps[corner] = hasLost(fx, name) and "out" or "flicker" end
  damage.dent(fx.dents, lx, ly, 0.2)
  fx.dentsChanged = true
  shatter(car, lx, ly, 6, true)
  fx.debrisAt = fx.clock
end

-- The wreck begins: the car breaks up at the hit, is thrown up off the road,
-- steams and throws bits.
local function startWreck(car, fx)
  local lx, ly = hitPoint(car, fx)
  local hit = car.remoteWreck and not car.wreck and REMOTE_HIT or car.wreckHit or REMOTE_HIT
  local nose = lx >= 0
  damage.dent(fx.dents, lx, ly, damage.wreckDepth(hit))
  fx.dentsChanged = true
  fx.wreckAt = { x = lx * 0.6, y = ly * 0.6 }
  fx.hop = 0
  local wx, wy = car:toWorld(lx * 0.6, ly * 0.6)
  local vx, vy = car.body:getLinearVelocity()
  local square = math.abs(ly) < car.width / 2 / M * SQUARE_ON
  local real = carPieces.of(car.spec)
  if real then
    local names = carPieces.wreck(car.spec, fx.gone or {}, lx, ly, square)
    if hit >= SPLIT_HIT then
      names = {}
      for _, p in ipairs(real.list) do if not (fx.gone and fx.gone[p.name]) then names[#names + 1] = p.name end end
    end
    knockOff(car, fx, names, hit >= SPLIT_HIT and 1.3 or 1)
  end
  if hit >= SPLIT_HIT then
    tearOff(car, fx, nose and "frontHalf" or "rearHalf", 1.3)
    for i = 1, 4 do throwWheel(car, fx, i, 1.2) end
    -- The fuel goes up where it tore.
    local mx, my = car:toWorld(0, 0)
    vfx.flame(mx, my, vx * 0.4, vy * 0.4, 26)
    vfx.smokeBurst(mx, my, vx * 0.3, vy * 0.3, 4)
  else
    -- A single-seater has no bumper to take the end off with.
    if not real or not real.byName[nose and "bumper_front" or "bumper_rear"] and carPieces.zone(car.spec, lx) ~= "side" then
      tearOff(car, fx, nose and "front" or "rear", 1)
    end
    for i, w in ipairs(car.model.wheels) do
      if w.front == nose and (square or (w.y < 0) == (ly < 0)) then throwWheel(car, fx, i, 1) end
    end
  end
  vfx.steamBurst(wx, wy, vx * 0.3, vy * 0.3, 6)
  for _ = 1, 4 do vfx.dust(wx, wy, vx * 0.5, vy * 0.5, 1) end
  shatter(car, lx, ly, WRECK_DEBRIS, true)
  fx.debrisAt = fx.clock
end

-- How high a wreck has thrown the car, in metres.
local function hopHeight(fx)
  local t = fx.hop
  if not t or t >= HOP_TIME then return 0 end
  return HOP_HEIGHT * math.sin(math.pi * t / HOP_TIME)
end

local function wheelFx(car, wheel, trail, speed)
  local x, y = car:wheelWorldPosition(wheel)
  local a = car.body:getAngle()
  local shift = sprites.layout(car.spec) * M
  x, y = x + math.cos(a) * shift, y + math.sin(a) * shift
  local nx, ny = -math.sin(a), math.cos(a)
  local surface = wheel.surface
  local loose = surface == "grass" or surface == "gravel"
  local vx, vy = car.body:getLinearVelocity()
  local spinning = math.max(0, wheel.spin) / 16
  local grip = math.max(wheel.slide, spinning)
  -- A burnout smokes on the spot. It only lays rubber where the tyre moves over
  -- the road, as a tail swinging round does, or the marks pile up in one place.
  local burning = spinning > 1
  local moving = speed > 1.5 or (wheel.vx or 0) ^ 2 + (wheel.vy or 0) ^ 2 > 0.25

  if loose then
    -- A wheel digging in as it runs off throws up turf; one sliding or
    -- spinning on it keeps kicking some up.
    local dig = wheel.dig or 0
    if dig > (trail.dig or 0) + 0.05 then vfx.clods(x, y, vx, vy, 3 + 7 * dig) end
    trail.dig = dig
    if speed > 6 and grip > 0.3 and love.math.random() < 0.2 * math.min(1, grip) then vfx.clods(x, y, vx, vy, 1) end
    if speed > 3 then
      skids.add(trail, x, y, nx, ny, 0.5, 0.13, 0.11, 0.07)
      vfx.dust(x, y, -vx * 0.6, -vy * 0.6, math.min(1, speed / 30) * 0.8)
    else
      skids.lift(trail)
      if burning then vfx.dust(x, y, vx, vy, 0.6) end
    end
  elseif grip > 0.32 and surface == "asphalt" and (speed > 1.5 or burning) then
    if moving then
      skids.add(trail, x, y, nx, ny, math.min(0.62, 0.18 + grip * 0.5), 0.03, 0.03, 0.035)
    else
      skids.lift(trail)
    end
    local sx, sy = vx, vy
    if burning then
      -- Thrown back off the spinning tyre, so it billows out behind it.
      local throw = wheel.spin * M * BURNOUT_THROW
      sx, sy = vx - math.cos(a) * throw, vy - math.sin(a) * throw
    end
    vfx.tyreSmoke(x, y, sx, sy, math.min(1, (grip - 0.25) * 1.1))
    -- Half again as thick in a burnout. Four tyres of it stay inside the smoke's
    -- 700 particles.
    if burning then vfx.tyreSmoke(x, y, sx, sy, 0.5) end
  else
    local scrub = surface == "asphalt" and speedCues.brakeScrub(speed, car.model.brake, wheel.spin) or 0
    if scrub > 0 then
      skids.add(trail, x, y, nx, ny, scrub * 0.33, 0.03, 0.03, 0.035)
    else
      skids.lift(trail)
    end
  end
end

-- alpha is how far the drawing is between the last two physics steps: fire
-- comes out where the car is drawn, not where the physics has it, or at speed it
-- starts a metre or two inside the body.
function view.updateFx(car, dt, alpha)
  local fx = fxOf(car)
  local previousPops = fx.pops
  fx.bang = false
  fx.clock = fx.clock + dt
  local speed = car:getSpeed()
  local model = car.model
  for i = 1, 4 do wheelFx(car, model.wheels[i], fx.trails[i], speed) end

  -- Boost eases in and out, so a quick tap of it never flashes.
  local boosting = model.boostState == "active"
  local boostTarget = boosting and 1 or 0
  fx.boost = fx.boost + (boostTarget - fx.boost) * math.min(1, dt * (boosting and 9 or 5))
  local x, y, a
  if alpha and car.interpolated then
    x, y, a = car:interpolated(alpha)
  else
    x, y = car.body:getPosition()
    a = car.body:getAngle()
  end
  blowAir(car, fx, boosting and not fx.boosting, dt, x, y, a)
  fx.boosting = boosting
  if fx.partsFor ~= car.spec then
    fx.partsFor = car.spec
    if love.graphics then carPieces.ready(car.spec) end
  end
  local back = a + math.pi

  local ca, sa = math.cos(a), math.sin(a)
  local vx, vy = car.body:getLinearVelocity()
  local tips = exhaustTips(car, fx)
  local function pop(big)
    for _, tip in ipairs(tips) do popAt(car, fx, tip, big, x, y, ca, sa, vx, vy) end
  end
  local topGear = model.gear == #car.spec.gears
  -- A wrecked engine is dead: no pops, no bangs, no fire until it's back on the road.
  local dead = wrecked(car)
  if dead then fx.crackleTime, fx.blaze, fx.topHeld = nil, nil, 0 end

  -- The flashes at the pipes burn out.
  if fx.flashes then
    for i = #fx.flashes, 1, -1 do
      local f = fx.flashes[i]
      f.age = f.age + dt
      if f.age >= f.life then table.remove(fx.flashes, i) end
    end
  end

  -- An upshift at high revs pops out of every tailpipe, where boost's air comes
  -- from. A car with none, the electric one, doesn't pop. Into top gear, fire follows.
  fx.popTimer = fx.popTimer - dt
  fx.burstRearm = math.max(0, (fx.burstRearm or 0) - dt)
  if model.gear ~= fx.gear then
    local crackles = (car.spec.crackle or 0) > 0
    if not dead and model.gear > fx.gear and model.rpm > car.spec.redline * 0.75 and fx.popTimer <= 0
      and (#tips > 0 or crackles and car.spec.speaker) then
      -- A crackling engine's upshift bangs, heard as well as seen (heard only, from
      -- speakers).
      pop(crackles)
      if crackles then fx.pops, fx.bigPop = (fx.pops or 0) + 1, true end
      fx.popTimer = 0.3
      if topGear and #tips > 0 then
        fx.blaze, fx.burstRearm, fx.bang = 0, BLAZE_REARM, true
      end
    end
    fx.gear = model.gear
  end

  -- An electric car with speakers (ZAPPER) crackles through them: heard, with no
  -- pipes to flash at.
  local crackle = car.spec.crackle or 0
  local speaker = car.spec.speaker and #tips == 0
  if crackle > 0 and (#tips > 0 or speaker) and not dead then
    local redline = car.spec.redline
    local lifted = (model.throttle or 0) < 0.15 and model.shiftTimer == 0
    if not lifted then
      fx.crackleTime = nil
    elseif not fx.crackleTime and model.rpm > redline * CRACKLE_FROM then
      fx.crackleTime = 0
    end
    if fx.crackleTime then
      fx.crackleTime = fx.crackleTime + dt
      local left = car.spec.antilag and 1 or math.max(0, 1 - fx.crackleTime / CRACKLE_TIME)
      if model.rpm > redline * CRACKLE_TO and love.math.random() < dt * CRACKLE_RATE * crackle * left then
        local big = car.spec.antilag or love.math.random() < crackle * 0.25
        if not speaker then popAt(car, fx, tips[love.math.random(#tips)], big, x, y, ca, sa, vx, vy) end
        fx.pops, fx.bigPop = (fx.pops or 0) + 1, big
      end
    end
  end

  -- Top speed: top gear, foot down, and not gaining any more. Lights once, then
  -- again only after the foot comes up or the speed falls away.
  local flatOut = topGear and (car.input.throttle or 0) > 0.9 and speed > 20 and not model.reverse
  if flatOut and model.ax < 0.4 then
    fx.topHeld = (fx.topHeld or 0) + dt
  else
    fx.topHeld = 0
  end
  if not flatOut or speed < (fx.topSpeed or 0) * 0.9 then fx.topSpeed = nil end
  if not dead and fx.topHeld >= TOP_HOLD and not fx.topSpeed and fx.burstRearm <= 0 and #tips > 0 then
    pop(true)
    fx.blaze, fx.burstRearm, fx.topSpeed, fx.bang = 0, BLAZE_REARM, speed, true
  end

  -- The burst cheat. A swap to a car with none ends it.
  if dead or #tips == 0 then fx.shots = 0 end
  if (fx.shots or 0) > 0 then
    fx.shotTimer = fx.shotTimer - dt
    if fx.shotTimer <= 0 then
      -- How many went before this one: none, and it's the explosion.
      local fired = BURST.total - fx.shots
      if fired == 0 then
        explode(car, fx, tips, x, y, ca, sa, vx, vy)
      else
        pop(true)
      end
      fx.pops, fx.bigPop = (fx.pops or 0) + 1, true
      fx.shotPop, fx.shotKind = fx.pops, fired == 0 and "boom" or "shot"
      fx.shots = fx.shots - 1
      local gap = (1 + BURST.jitter * (2 * love.math.random() - 1)) / BURST.rate
      if fired % BURST.shots == 0 then gap = fired == 0 and BURST.after or BURST.pause end
      -- What the frame ran over comes off the next gap, so the rate holds at any fps.
      fx.shotTimer = math.max(0, fx.shotTimer + gap)
    end
  end
  fx.justPopped = fx.pops ~= previousPops

  -- A jet of fire out of each of points (in the car's frame), strongest at first
  -- and dying off at the end, crackling as it goes.
  -- jetK and rateK scale the jet and how much of it there is, crackle is pops a
  -- second; the flame code's own fire leaves them out.
  local function fire(left, points, jetK, rateK, crackle)
    local strength = math.min(1, left / FLAME_TAPER) * (0.75 + 0.25 * love.math.random())
    local jet = FLAME_JET * (jetK or 1) * (0.6 + 0.4 * strength)
    -- The code's two pipes each get the full rate; a car's own share it, so a quad
    -- isn't four times the fire.
    local share = rateK and math.sqrt(2 / #points) or 1
    fx.flameCarry = (fx.flameCarry or 0) + FLAME_RATE * (rateK or 1) * share * strength * vfx.density * dt
    local count = math.floor(fx.flameCarry)
    fx.flameCarry = fx.flameCarry - count
    for _, p in ipairs(points) do
      local tx, ty = x + p[1] * ca - p[2] * sa, y + p[1] * sa + p[2] * ca
      if count > 0 then
        local jx, jy = vx + math.cos(back) * jet, vy + math.sin(back) * jet
        vfx.flame(tx - jx * dt, ty - jy * dt, jx, jy, count)
      end
      if love.math.random() < dt * (crackle or FLAME_CRACKLE) / #points then vfx.backfire(tx, ty, back, nil, vx, vy) end
    end
  end

  -- The flame cheat, out of its own pipes.
  if fx.flameTime and fx.flameTime > 0 then
    fx.flameTime = math.max(0, fx.flameTime - dt)
    local lx, ly = pipeTip(car, -1)
    local rx, ry = pipeTip(car, 1)
    if not dead then fire(fx.flameTime, { { lx, ly }, { rx, ry } }) end
  end
  fx.roar = 0
  if fx.blaze then
    local B = BLAZE
    local age = fx.blaze
    fx.blaze = age + dt
    if fx.blaze >= B.out then fx.blaze = nil end
    if age == 0 then
      -- The bang: fire and sparks thrown out of every pipe at once.
      for _, p in ipairs(tips) do
        local tx, ty = x + p[1] * ca - p[2] * sa, y + p[1] * sa + p[2] * ca
        local jx, jy = vx + math.cos(back) * FLAME_JET * 1.4, vy + math.sin(back) * FLAME_JET * 1.4
        vfx.flame(tx - jx * dt, ty - jy * dt, jx, jy, math.max(2, math.floor(10 * vfx.density / math.sqrt(#tips))))
        vfx.backfire(tx, ty, back, 6, vx, vy)
        vfx.embers(tx, ty, back, math.floor(B.sparks / math.sqrt(#tips) + 0.5))
      end
    end
    if age >= B.bang and age < B.small then
      -- The short flame splutters: it chokes off and catches again in jerks.
      fx.chokeTimer = (fx.chokeTimer or 0) - dt
      if fx.chokeTimer <= 0 then
        fx.chokeTimer = 0.03 + 0.05 * love.math.random()
        fx.choked = love.math.random() < B.choke
      end
      if not fx.choked then fire(1, tips, B.midJet, B.midRate, B.midCrackle) end
    elseif age >= B.small and fx.blaze then
      fire(B.out - age, tips, B.longJet, B.longRate, B.longCrackle)
    end
    fx.roar = view.blazeShape(age)
  end

  -- A wreck pours smoke from where it folded in until it's put back on the road,
  -- and goes back whole.
  if wrecked(car) and not fx.wrecked then
    fx.wrecked = true
    startWreck(car, fx)
  elseif not wrecked(car) and fx.wrecked then
    fx.wrecked = false
    view.mend(car)
  end
  if fx.hop then
    fx.hop = fx.hop + dt
    if fx.hop >= HOP_TIME then fx.hop = nil end
  end
  if fx.wrecked and fx.wreckAt then
    fx.sootCarry = (fx.sootCarry or 0) + WRECK_SMOKE * dt
    local count = math.floor(fx.sootCarry)
    fx.sootCarry = fx.sootCarry - count
    if count > 0 then
      local wx, wy = car:toWorld(fx.wreckAt.x, fx.wreckAt.y)
      local vx, vy = car.body:getLinearVelocity()
      vfx.steamBurst(wx, wy, vx * 0.3 + (love.math.random() - 0.5) * 30, vy * 0.3 + (love.math.random() - 0.5) * 30, count)
    end
  end
end

-- The body bent by its dents and short of what's torn off it: nil for a car in
-- one piece, false for one with nothing left on it to draw.
local function bentMesh(car, sprite)
  local fx = car.fx
  if not fx then return nil end
  -- Another car swapped in mends it: the old one's damage doesn't fit it.
  if fx.meshFor and fx.meshFor ~= sprite then
    view.mend(car)
    fx.mesh = nil
  end
  fx.meshFor = sprite
  if not fx.dents[1] and not fx.missing[1] then return nil end
  if fx.dentsChanged or fx.mesh == nil then
    fx.mesh = damage.mesh(damage.grid(sprite, car.spec), fx.dents, fx.owner, fx.mesh or nil) or false
    fx.dentsChanged = false
  end
  return fx.mesh
end

-- Drawing ----------------------------------------------------------------

local function drawWheel(wheel, steer, shift, wide)
  love.graphics.push()
  love.graphics.translate((wheel.x + shift) * M, wheel.y * M)
  if wheel.front then love.graphics.rotate(steer) end
  love.graphics.setColor(0.03, 0.03, 0.035)
  love.graphics.rectangle("fill", -0.34 * M, -wide / 2 * M, 0.68 * M, wide * M, 2)
  love.graphics.pop()
end

-- The car's own clock, which stands still while the race is paused.
local function fxTime(car)
  return fxOf(car).clock
end

local function boostAmount(car)
  return car.fx and car.fx.boost or 0
end

-- A thin pointed wisp of air running along the car, fading in and out as it
-- passes. Plain white and faint: it should read as moving air, not as an effect.
local function drawWisp(front, y, len, width, a)
  love.graphics.setColor(1, 1, 1, a)
  love.graphics.polygon("fill", front, y, front - len * 0.3, y - width, front - len, y, front - len * 0.3, y + width)
end

function view.drawShadow(car, x, y, angle, env, alpha)
  local sprite = sprites.get(car.spec, nil, car.livery and car.livery.id)
  local len = env.shadowLength
  -- Thrown up off the road, its shadow falls further away.
  local up = car.fx and hopHeight(car.fx) * M or 0
  local sx, sy = x + env.sun[1] * (len * 0.55 + up), y + env.sun[2] * (len * 0.55 + up)
  local bent = bentMesh(car, sprite)
  if bent == false then return end
  if env.sunReach and settings.quality ~= "low" then
    carLight.drawShadow(car, sprite, bent, x, y, angle, env, up, alpha or 1)
    return
  end
  love.graphics.setColor(0, 0, 0, env.shadowAlpha * (alpha or 1))
  if bent then
    bent:setTexture(sprite.shadow)
    love.graphics.draw(bent, sx, sy, angle, sprite.scale * 1.04, sprite.scale * 1.04, sprite.ox, sprite.oy)
  else
    love.graphics.draw(sprite.shadow, sx, sy, angle, sprite.scale * 1.04, sprite.scale * 1.04, sprite.ox, sprite.oy)
  end
end

-- Air sliding down both sides of a car that is being towed.
local function drawSlipstream(car, alpha)
  -- They give way while boost is on.
  local amount = car.model.slipstream * (1 - boostAmount(car))
  if amount < 0.05 then return end
  local hl, hw = car.length / 2, car.width / 2
  local time = fxTime(car)
  for i = 1, 6 do
    local phase = (time * 1.6 + i * 0.37) % 1
    local side = (i % 2 == 0 and 1 or -1) * (hw + (0.2 + (i % 3) * 0.3) * M)
    local front = hl * 0.9 - phase * car.length * 2.2
    local len = (1.6 + (i % 3) * 0.6) * M
    drawWisp(front, side, len, 0.06 * M, 0.4 * amount * alpha * math.sin(phase * math.pi))
  end
end

-- The flame cheat's two pipes, poking out from under the back bumper.
local function drawPipes(car, alpha)
  local w = PIPE_WIDTH * M
  for side = -1, 1, 2 do
    local tipX, py = pipeTip(car, side)
    local fromX = -car.length / 2 + PIPE_IN * M
    love.graphics.setColor(0.32, 0.32, 0.35, alpha)
    love.graphics.rectangle("fill", tipX, py - w / 2, fromX - tipX, w, w / 3)
    love.graphics.setColor(0.08, 0.06, 0.06, alpha)
    love.graphics.rectangle("fill", tipX, py - w / 3, w / 3, w * 2 / 3)
  end
end

-- A car to draw and nothing else, with no body in the world: a ghost off the
-- lap board, in the car it was driven in and that car's own paint.
function view.standIn(spec)
  return {
    spec = spec, color = spec.color, ghostTimer = 0,
    length = spec.length * M, width = spec.width * M,
    model = dynamics.new(spec),
  }
end

-- env, where given, is the light the car sits in (car_light).
function view.draw(car, x, y, angle, alpha, env)
  alpha = alpha or 1
  if car.ghostTimer > 0 then alpha = alpha * (0.4 + 0.25 * math.sin(car.ghostTimer * 22)) end
  local sprite = sprites.get(car.spec, nil, car.livery and car.livery.id)
  local model = car.model

  love.graphics.push()
  love.graphics.translate(x, y)
  love.graphics.rotate(angle)

  drawSlipstream(car, alpha)
  if car.neon then
    local blob = textures.blob
    local r, g, b = neonColor(car)
    local pulse = 0.85 + 0.15 * math.sin(fxTime(car) * NEON_PULSE)
    love.graphics.setBlendMode("add")
    love.graphics.setColor(r, g, b, pulse * alpha)
    love.graphics.draw(blob, 0, 0, 0, car.length * 2.3 / blob:getWidth(), car.width * 4.6 / blob:getHeight(),
      blob:getWidth() / 2, blob:getHeight() / 2)
    love.graphics.setBlendMode("alpha")
  end
  local fx = car.fx
  if fx and fx.hop then
    local grow = 1 + hopHeight(fx) * HOP_GROWTH
    love.graphics.scale(grow, grow)
  end
  local shift, wide = sprites.layout(car.spec)
  for i = 1, 4 do
    if not (fx and fx.wheelGone[i]) then drawWheel(model.wheels[i], model.steer, shift, wide) end
  end
  if flaming(car) then drawPipes(car, alpha) end
  -- The chassis, where bodywork has come off.
  if fx and fx.missing[1] then
    damage.drawFrame(fx.missing, car.length / 2, car.width / 2, M)
  end

  -- The body leans a pixel or two against the suspension.
  local roll = math.max(-1, math.min(1, model.ay / 12)) * 1.4
  local pitch = math.max(-1, math.min(1, -model.ax / 12)) * 1.4
  local c = car.color
  local bent = bentMesh(car, sprite)
  if bent == false then
    love.graphics.pop()
    return
  end
  sprite = fx and fx.opened or sprite
  love.graphics.setColor(c[1], c[2], c[3], alpha)
  if bent then
    bent:setTexture(sprite.paint)
    love.graphics.draw(bent, pitch, roll, 0, sprite.scale, sprite.scale, sprite.ox, sprite.oy)
  else
    love.graphics.draw(sprite.paint, pitch, roll, 0, sprite.scale, sprite.scale, sprite.ox, sprite.oy)
  end
  if sprite.livery then
    local lc = car.livery.color or { 1, 1, 1 }
    love.graphics.setColor(lc[1], lc[2], lc[3], alpha)
    if bent then
      bent:setTexture(sprite.livery)
      love.graphics.draw(bent, pitch, roll, 0, sprite.scale, sprite.scale, sprite.ox, sprite.oy)
    else
      love.graphics.draw(sprite.livery, pitch, roll, 0, sprite.scale, sprite.scale, sprite.ox, sprite.oy)
    end
  end
  love.graphics.setColor(1, 1, 1, alpha)
  if bent then
    bent:setTexture(sprite.detail)
    love.graphics.draw(bent, pitch, roll, 0, sprite.scale, sprite.scale, sprite.ox, sprite.oy)
  else
    love.graphics.draw(sprite.detail, pitch, roll, 0, sprite.scale, sprite.scale, sprite.ox, sprite.oy)
  end
  if env and settings.quality ~= "low" then
    carLight.drawPaint(car, sprite, bent, angle, env, pitch, roll, alpha)
  end
  love.graphics.pop()
end

local function lamp(x, y, angle, ox, oy, r, g, b, a, size)
  local ca, sa = math.cos(angle), math.sin(angle)
  local blob = textures.blob
  local s = size / blob:getWidth()
  love.graphics.setColor(r, g, b, a)
  love.graphics.draw(blob, x + ox * ca - oy * sa, y + ox * sa + oy * ca, 0, s, s, 32, 32)
end

-- The top-gear fire at age seconds from the bang: how strong it is (0..1), about
-- how far back it reaches in metres, and the fireball's size in metres.
function view.blazeShape(age)
  local B = BLAZE
  if not age or age >= B.out then return 0, 0, 0 end
  if age < B.bang then
    local k = age / B.bang
    return 1, 0.6, B.fireball * (0.45 + 0.55 * k)
  end
  -- How far a jet reaches: its speed over the car's for the particles' life.
  local reach = FLAME_JET * 0.15 / M
  if age < B.small then return 0.8, reach * B.midJet, 0 end
  local strength = math.min(1, (B.out - age) / FLAME_TAPER)
  return strength, reach * B.longJet, 0
end

-- The bang's fireball, in ragged lumps that jump about a few times a frame's
-- worth, so it reads as a blast and not a soft glow.
local function drawFireball(car, tips, ball, age, clock)
  local B = BLAZE
  local blob = textures.blob
  local bw = blob:getWidth()
  local fade = math.sqrt(math.max(0, 1 - age / B.bang))
  local step = math.floor(clock * 30)
  for i, tip in ipairs(tips) do
    local rng = love.math.newRandomGenerator(step * 7 + i)
    local r = ball * M * 0.5 / math.sqrt(#tips)
    for _ = 1, math.max(1, math.floor(B.lumps + 0.5)) do
      local d = r * rng:random() * 0.9
      local a = math.pi + (rng:random() - 0.5) * 2.4
      local size = r * (0.45 + 0.6 * rng:random()) * 2 / bw
      local hot = rng:random()
      love.graphics.setColor(1, 0.45 + 0.45 * hot, 0.1 + 0.4 * hot * hot, fade * (0.55 + 0.45 * rng:random()))
      love.graphics.draw(blob, tip[1] + math.cos(a) * d - r * 0.3, tip[2] + math.sin(a) * d, rng:random() * 6.28,
        size * (0.7 + 0.5 * rng:random()), size, bw / 2, bw / 2)
    end
  end
end

-- The top-gear fire's own drawing, on the car's tailpipes: the bang's fireball and
-- the light the fire throws on the road. The flames are particles, as the code's are.
local function drawBlaze(car, x, y, angle)
  local fx = car.fx
  if not (fx and fx.blaze and fx.tips and fx.tips[1]) then return end
  local strength, len, ball = view.blazeShape(fx.blaze)
  if strength <= 0 then return end
  local share = 1 / math.sqrt(#fx.tips)
  if ball > 0 then
    love.graphics.push()
    love.graphics.translate(x, y)
    love.graphics.rotate(angle)
    drawFireball(car, fx.tips, ball, fx.blaze, fx.clock)
    love.graphics.pop()
  end
  for _, tip in ipairs(fx.tips) do
    local flicker = 0.6 + 0.4 * love.math.random()
    if len > 0 then
      local reach = len * M * (.28 + .14 * flicker)
      love.graphics.push()
      love.graphics.translate(x, y)
      love.graphics.rotate(angle)
      love.graphics.translate(tip[1], tip[2])
      love.graphics.setColor(.44, .68, 1, .8 * strength * share)
      love.graphics.polygon("fill", 0, -1.3, -reach, 0, 0, 1.3)
      love.graphics.pop()
    end
    lamp(x, y, angle, tip[1] - len * M * 0.3, tip[2], 1, 0.45, 0.1, flicker * 0.6 * strength * share,
      (2.2 + len * 0.6) * M)
  end
  love.graphics.setColor(1, 1, 1, 1)
end

-- The flashes of pops at the pipes: a tongue of orange fire out of the pipe with a
-- hot heart at its root, shrinking as it dies.
local function drawPops(car, x, y, angle)
  local flashes = car.fx and car.fx.flashes
  if not (flashes and flashes[1]) then return end
  local blob = textures.blob
  local bw = blob:getWidth()
  local ca, sa = math.cos(angle), math.sin(angle)
  local function tongue(fx_, fy, long, wide, r, g, b, a)
    love.graphics.setColor(r, g, b, a)
    love.graphics.draw(blob, x + fx_ * ca - fy * sa, y + fx_ * sa + fy * ca, angle, long / bw, wide / bw, bw / 2, bw / 2)
  end
  for _, f in ipairs(flashes) do
    local k = 1 - f.age / f.life
    local size = f.size * M * (0.55 + 0.45 * k)
    local c = f.core
    tongue(f.x - size * 0.7, f.y, size * 1.9, size * 0.55, 1, 0.3, 0.03, k * 0.6)
    tongue(f.x - size * 0.4, f.y, size * 1, size * 0.32, 1, 0.55, 0.1, k * 0.7)
    tongue(f.x - size * 0.12, f.y, size * 0.4, size * 0.2, c[1], c[2], c[3], k * 0.8)
  end
end

-- Lamps as emissive light, for the scene and the glow pass.
function view.drawLamps(car, x, y, angle)
  -- A wreck's lights are out.
  if wrecked(car) then return end
  local model = car.model
  local braking = model.brake > 0.05
  local reversing = model.reverse
  local beams = car.lowBeam or car.highBeam
  local points = pointsOf(car.spec)
  local left, right, high = view.headlamps(car)
  for i = 1, 2 do
    local s = i == 1 and "L" or "R"
    local tx, ty = points.tail[i][1], points.tail[i][2]
    local back = view.lampLevel(car, "tail" .. s)
    if back > 0 then
      if braking then
        -- A tight hot centre inside each diffuse red pool.
        lamp(x, y, angle, tx, ty, 1, .32, .16, .95 * back, .88 * M)
        lamp(x, y, angle, tx, ty, 1, 0.08, 0.05, back, 3.4 * M)
      elseif beams then
        lamp(x, y, angle, tx, ty, 0.7, 0.05, 0.04, 0.7 * back, 2.2 * M)
      end
      if reversing then lamp(x, y, angle, points.reverse[i][1], points.reverse[i][2], 1, 1, 1, 0.8 * back, 1.8 * M) end
    end
    local front = i == 1 and left or right
    if front > 0 then
      local b = high and 1 or 0.7
      lamp(x, y, angle, points.head[i][1], points.head[i][2], 1, 0.96, 0.82, b * front, 2.6 * M)
    end
  end
  if braking and points.brake then
    local back = math.max(view.lampLevel(car, "tailL"), view.lampLevel(car, "tailR"))
    lamp(x, y, angle, points.brake[1], points.brake[2], 1, .15, .08, .8 * back, 1.2 * M)
  end
  if flaming(car) then
    for side = -1, 1, 2 do
      local px, py = pipeTip(car, side)
      local flicker = 0.6 + 0.4 * love.math.random()
      lamp(x, y, angle, px, py, 1, 0.45, 0.1, flicker * 0.5, 2.2 * M)
    end
  end
  drawBlaze(car, x, y, angle)
  drawPops(car, x, y, angle)
end

-- Pools of light on the road, for the night lightmap. cars are the ones that can
-- stand in this one's headlights.
function view.drawBeams(car, x, y, angle, beams, cars)
  local hl = car.length / 2
  local ca, sa = math.cos(angle), math.sin(angle)
  -- Each lamp is half the beam, so one out or flickering dims it.
  local left, right, high = view.headlamps(car)
  local front = (left + right) / 2
  local back = (view.lampLevel(car, "tailL") + view.lampLevel(car, "tailR")) / 2
  if front > 0 then
    local on = high and beams.high or beams.low
    local beam = textures.beam
    local bw, bh = beam:getDimensions()
    local p = on.power * front
    love.graphics.setColor(p, p * 0.96, p * 0.86, 1)
    local nx, ny = x + ca * hl, y + sa * hl
    -- One of a laugh's flashes comes from its own side.
    if car.wink then
      local off = (right - left) * car.width * 0.35
      nx, ny = nx - sa * off, ny + ca * off
    end
    if settings.quality ~= "low" then carLight.beginBeam(car, cars, nx, ny, angle, on.length, on.width) end
    love.graphics.draw(beam, nx, ny, angle, on.length * M / bw, on.width * M / bh, 0, bh / 2)
    love.graphics.setShader()
  end
  local glow = textures.blob
  local s = 14 * M / glow:getWidth()
  love.graphics.setColor(0.3, 0.3, 0.32, 1)
  love.graphics.draw(glow, x, y, 0, s, s, 32, 32)
  -- Tail lights are how a rival shows up in the dark.
  local braking = car.model.brake > 0.05
  if (braking or car.lowBeam or car.highBeam) and back > 0 then
    local red = (braking and 0.7 or 0.3) * back
    love.graphics.setColor(red, red * 0.09, red * 0.06, 1)
    love.graphics.draw(glow, x - ca * hl * 1.5, y - sa * hl * 1.5, 0, s * 0.8, s * 0.8, 32, 32)
  end
  if flaming(car) then
    local f = 0.7 + 0.3 * love.math.random()
    love.graphics.setColor(f, f * 0.5, f * 0.15, 1)
    love.graphics.draw(glow, x - ca * hl * 1.8, y - sa * hl * 1.8, 0, s, s, 32, 32)
  end
  -- A pop lights the road behind it.
  local flashes = car.fx and car.fx.flashes
  if flashes then
    for _, f in ipairs(flashes) do
      local k = (1 - f.age / f.life) * math.min(1.5, f.size)
      local ls = POP.light * M / glow:getWidth() * (0.6 + 0.4 * f.size)
      love.graphics.setColor(k, k * 0.5, k * 0.15, 1)
      love.graphics.draw(glow, x + (f.x * ca - f.y * sa), y + (f.x * sa + f.y * ca), 0, ls, ls, 32, 32)
    end
  end
  if car.neon then
    local r, g, b = neonColor(car)
    love.graphics.setColor(r * 0.6, g * 0.6, b * 0.6, 1)
    love.graphics.draw(glow, x, y, angle, s * 1.1, s * 0.7, 32, 32)
  end
end

return view
