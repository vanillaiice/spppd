-- AI driver. Follows the track's racing line through the same input channel
-- as a human, so it obeys exactly the same physics as the player.
local config = require("src.config")
local dynamics = require("src.sim.dynamics")

local AI = {}
AI.__index = AI

local M = config.METER
local abs, min, max, atan, cos, sin = math.abs, math.min, math.max, math.atan, math.cos, math.sin
local REV_AIM = 0.68  -- throttle that settles the revs in the middle of the launch window
local MAX_PLAN_ACCEL = 9  -- m/s^2; past this the tyres can't deliver it out of a corner

-- How a driver races, apart from how good it is: the numbers the tuner
-- (tests/ai_arena.lua) may change. A driver takes these unless its
-- `opts.tactics` says otherwise. Distances in metres, times in seconds.
AI.TACTICS = {
  gripShare = 0.985,  -- of the grip a car really holds in a steady corner
  brakeG = 0.72,      -- of the tyres' grip, braking in a straight line
  trailBrake = 0.35,  -- the most brake with the wheel wound on
  lookGain = 0.62,    -- the steering point: this many metres per m/s ahead
  lookBase = 5,       -- plus this
  throttleGain = 0.45, brakeGain = 0.3,  -- pedal per m/s off the target speed
  offLineSlow = 0.97, -- of the target speed in a bend, off the racing line
  -- Traffic (see traffic).
  startHold = 70,     -- each driver keeps its grid lane this far
  startFade = 110,    -- and eases onto the line over this much more
  sideMargin = 0.7,   -- of air kept beside a car alongside
  followGap = 1.5,    -- bumper to bumper, stopped
  headway = 0.15,     -- more following gap for each m/s
  defendAfter = 0.9,  -- on the bumper this long before moving over
  defendStep = 2.4,   -- how far over
  defendHold = 2.5,   -- held this long
  defendRest = 3,     -- then left alone this long
  squeezeLift = 3,    -- m/s under a car that leaves no room, to drop in behind it
  -- How much of a tier's extra grip at speed (arcade, sport) the plan counts
  -- on: 0 plans every bend on the grip at 108 km/h, as the game's AI does.
  speedGrip = 0,
}
AI.TACTIC_NAMES = {}
for name in pairs(AI.TACTICS) do AI.TACTIC_NAMES[#AI.TACTIC_NAMES + 1] = name end
table.sort(AI.TACTIC_NAMES)

local EDGE_MARGIN = 1.2   -- from a car's middle to the edge of the road
local SIDE_LOOK = 0.4     -- how far ahead a neighbour's drift across is read
local BUMPER_RANGE = 6    -- a car this close behind is on the bumper
local DEFEND_SCAN = 160   -- how far ahead the bend to cover is looked for
local SQUEEZE_LOOK = 1    -- how far ahead the room running out is seen

function AI.new(track, car, opts)
  opts = opts or {}
  local self = setmetatable({}, AI)
  self.track = track
  self.skill = opts.skill or 1.0
  self.digital = opts.digital or false  -- behave like a keyboard player
  self.reaction = opts.reaction or 0
  -- A slow wander of the hands, as a share of full lock: how far a person's
  -- steering strays from where they mean it. Needs `opts.rng`.
  self.wobble = opts.wobble or 0
  self.wobbleNow, self.wobbleT = 0, 0
  local t = {}
  for name, v in pairs(AI.TACTICS) do t[name] = v end
  for name, v in pairs(opts.tactics or {}) do
    if t[name] == nil then error("unknown AI tactic " .. tostring(name)) end
    t[name] = v
  end
  self.t = t
  self.offset = 0
  self.speedCap = math.huge
  self.pressure, self.defendT, self.coolT = 0, 0, 0
  self.stuckTime = 0
  self.reverseTime = 0
  self.rng = opts.rng
  self.pending = nil
  self.pendingT = 0
  -- Every driver hunts around the launch window. Better ones wander less.
  self.revClock = (opts.revPhase or 0) * math.pi * 2
  self.revSwing = 0.2 + max(0, 1 - self.skill) * 2.2

  local spec = car.spec
  local top = min(95, dynamics.gearingTopSpeed(spec))
  self.top = top
  local accel = min(MAX_PLAN_ACCEL, dynamics.peakPower(spec) / (spec.mass * 28))
  local handling = car.model.assist
  -- A car's corners depend on more than its tyres (axle balance, diff, aero),
  -- so plan from what it really holds.
  local mu = dynamics.cornerGrip(spec, car.assist) * t.gripShare * self.skill
  self.profile = track:speedProfile({
    mu = mu,
    vmax = top,
    brake = (opts.brakeG or t.brakeG) * spec.grip * handling.grip * config.GRAVITY,
    accel = accel,
    -- What the AI brakes with at full lock (see update).
    trail = t.trailBrake,
    muAt = t.speedGrip > 0 and handling.speedGrip ~= 0 and function(v)
      local at = dynamics.tierGrip(handling, v) / dynamics.tierGrip(handling, 30)
      return mu * (1 + t.speedGrip * (at - 1))
    end or nil,
  })
  return self
end

function AI:revs(dt)
  self.revClock = self.revClock + dt * 2.6
  return REV_AIM + sin(self.revClock) * self.revSwing
end

-- Where the racing line runs across the road at each sample, in metres right of
-- the middle. Worked out once per track.
local lineLats = setmetatable({}, { __mode = "k" })
local function lineLat(track)
  local out = lineLats[track]
  if out then return out end
  out = {}
  for i, s in ipairs(track.samples) do
    out[i] = ((s.lineX - s.x) * s.nx + (s.lineY - s.y) * s.ny) / M
  end
  lineLats[track] = out
  return out
end

-- A car in road terms, in metres: how far round the lap, how far right of the
-- middle, and its speed along and across the road.
local function onRoad(track, car)
  local s = track.samples[car.trackIndex or 1]
  local vx, vy = car.body:getLinearVelocity()
  return (car.trackS or 0) / M, (car.lateral or 0) / M,
    (vx * s.tx + vy * s.ty) / M, (vx * s.nx + vy * s.ny) / M
end

-- Half the road a car takes up, across it: more when it's turned or sideways.
local function halfAcross(track, car)
  local s = track.samples[car.trackIndex or 1]
  local a = car.body:getAngle()
  local along = abs(cos(a) * s.tx + sin(a) * s.ty)
  local across = abs(-sin(a) * s.tx + cos(a) * s.ty)
  return (car.spec.width * along + car.spec.length * across) / 2
end

-- Which side the next real bend turns to, by where its line runs: -1 left,
-- 1 right, 0 when the road ahead is flat out.
function AI:insideAhead(index)
  local n = self.track.count
  local steps = math.floor(DEFEND_SCAN / config.SAMPLE_SPACING)
  local slowest, at = math.huge, nil
  for k = 1, steps do
    local i = (index + k - 1) % n + 1
    local v = self.profile[i]
    if v < slowest then slowest, at = v, i end
  end
  if not at or slowest > self.top * 0.85 then return 0 end
  return lineLat(self.track)[at] >= 0 and 1 or -1
end

-- Where across the road to aim, and how fast traffic lets the car go. Off the
-- grid each driver keeps the lane it started in until the field strings out.
-- Beside another car it keeps a car's width of air from where that car is
-- heading, so one coming across gets room. A car ahead in its way is passed on
-- the side with room, or followed at a gap until there is room. With someone
-- on its bumper it moves over once, to cover the inside of the next bend.
function AI:traffic(car, race, aim, dt)
  local track, t = self.track, self.t
  local lats = lineLat(track)
  local length = track.length / M
  local half = track.samples[car.trackIndex or 1].w / 2 / M
  local edge = max(0.3, half - EDGE_MARGIN)
  local myS, myLat, myV, myVl = onRoad(track, car)
  local myHalf = halfAcross(track, car)
  local lineAim = lats[aim]

  if not self.startLat then self.startLat, self.startS = myLat, (car.distance or 0) / M end
  local gone = (car.distance or 0) / M - self.startS
  local hold = max(0, min(1, 1 - (gone - t.startHold) / t.startFade))
  local want = lineAim + (self.startLat - lineAim) * hold

  self.defendT = max(0, self.defendT - dt)
  self.coolT = max(0, self.coolT - dt)
  if self.defendT > 0 then want = self.defendLat end

  local lo, hi = -edge, edge
  local loBy, hiBy  -- the cars that set them, if a car did
  local soonLo, soonHi, soonLoBy, soonHiBy = -edge, edge, nil, nil  -- the same, SQUEEZE_LOOK on
  local cap = math.huge
  local block, blockGap, blockLat, blockWide, blockSoon
  local pressed = false
  for _, other in ipairs(race.cars) do
    if other ~= car and other.ghostTimer <= 0 and other.body:isActive() then
      local oS, oLat, oV, oVl = onRoad(track, other)
      local ds = oS - myS
      if ds > length / 2 then ds = ds - length elseif ds < -length / 2 then ds = ds + length end
      local reach = (car.spec.length + other.spec.length) / 2
      local wide = myHalf + halfAcross(track, other) + t.sideMargin
      local dLat = oLat - myLat
      -- Beside: overlapping, or near it and off to one side rather than in line.
      local beside = ds > -reach - 1 and ds < reach + 1
        or ds > -reach - 2 and ds < reach + 4 and abs(dLat) > wide * 0.75
      if beside then
        -- Alongside: leave room from where they're heading.
        local their = oLat + oVl * SIDE_LOOK
        local later = oLat + oVl * SQUEEZE_LOOK
        local by = { other, ds, oV, reach }
        if dLat >= 0 then
          if their - wide < hi then hi, hiBy = their - wide, by end
          if later - wide < soonHi then soonHi, soonHiBy = later - wide, by end
        else
          if their + wide > lo then lo, loBy = their + wide, by end
          if later + wide > soonLo then soonLo, soonLoBy = later + wide, by end
        end
      elseif ds > 0 then
        local gap = ds - reach
        local closing = myV - oV
        local within = closing > 0.1 and min(1.2, gap / closing) or 1.2
        if closing > -2 and gap < 6 + myV * 0.9 + max(0, closing) * 1.5 then
          local their = oLat + oVl * within
          local mine = myLat + myVl * min(within, 0.5)
          -- In the way where the car is going: a side to pass on is wanted.
          if abs(their - want) < wide and (not block or gap < blockGap) then
            block, blockGap, blockLat, blockWide, blockSoon = other, gap, their, wide, within < 1.5
          end
          -- In the way where the car is now: hold back until it isn't.
          if abs(their - mine) < wide - t.sideMargin * 0.5 then
            cap = min(cap, max(0, oV + (gap - t.followGap - oV * t.headway) * 0.8))
          end
        end
      elseif ds > -reach - BUMPER_RANGE and abs(dLat) < wide and oV - myV > -1.5 then
        pressed = true
      end
    end
  end

  if pressed then self.pressure = self.pressure + dt else self.pressure = max(0, self.pressure - dt * 2) end
  if self.pressure > t.defendAfter and self.defendT <= 0 and self.coolT <= 0 then
    local side = self:insideAhead(car.trackIndex or 1)
    if side == 0 then side = myLat > 0 and -1 or 1 end
    self.defendLat = max(-edge, min(edge, myLat + side * t.defendStep))
    self.defendT, self.coolT, self.pressure = t.defendHold, t.defendHold + t.defendRest, 0
    want = self.defendLat
  end

  if block then
    local left, right = blockLat - blockWide - 0.3, blockLat + blockWide + 0.3
    local okL, okR = left >= lo and left <= hi, right >= lo and right <= hi
    local side = self.passCar == block and self.passSide or nil
    if side == -1 and not okL or side == 1 and not okR then side = nil end
    if not side and (okL or okR) then
      if okL and okR then side = abs(left - want) <= abs(right - want) and -1 or 1
      else side = okL and -1 or 1 end
    end
    self.passCar, self.passSide = block, side
    if side then want = side < 0 and left or right end
  else
    self.passCar, self.passSide = nil, nil
  end

  local squeezed = want < lo or want > hi or block and blockSoon and self.passSide ~= nil
  -- No room, or none soon: between a car and the edge, or two cars. Stay on the
  -- road and lift to drop in behind whoever is level or ahead. Between two AI
  -- drivers the one behind gives way, so they don't both back off.
  if soonLo > soonHi then
    for _, by in ipairs({ soonLoBy or false, soonHiBy or false }) do
      if by then
        local other, ds, oV, reach = by[1], by[2], by[3], by[4]
        local yields = getmetatable(other.driver) == AI and ds > 0 or ds > -reach * 0.6
        if yields then cap = min(cap, max(0, oV - t.squeezeLift)) end
      end
    end
  end
  local fenceLo, fenceHi = lo, hi
  if lo > hi then
    -- Squeezed: the best there is, and that's where the car's sides are.
    want = max(-edge, min(edge, (lo + hi) / 2))
    fenceLo, fenceHi = loBy and want or -edge, hiBy and want or edge
  else
    want = max(lo, min(hi, want))
  end
  -- Already drifting into someone: aim as far past the room as the car is into
  -- it, since the point it steers for is well up the road. Out to the white line
  -- at most: a car's wheels stay on the road to make room.
  local drift = myLat + myVl * SIDE_LOOK
  if drift > fenceHi then want, squeezed = min(want, fenceHi - (drift - fenceHi)), true
  elseif drift < fenceLo then want, squeezed = max(want, fenceLo + (fenceLo - drift)), true end
  local verge = max(edge, half - myHalf - 0.15)
  want = max(-verge, min(verge, want))
  local target = want - lineAim
  local rate = squeezed and 8 or 2.5
  self.offset = self.offset + (target - self.offset) * (1 - math.exp(-dt * rate))
  self.speedCap = cap
end

function AI:recover(car, dt)
  local speed = car:getSpeed()
  local input = car.input
  if self.reverseTime > 0 then
    self.reverseTime = self.reverseTime - dt
    input.throttle, input.brake = 0, 1
    input.steer = -self.lastSteer
    return true
  end
  if speed < 1.0 and car.input.throttle > 0.3 then
    self.stuckTime = self.stuckTime + dt
  else
    self.stuckTime = max(0, self.stuckTime - dt * 2)
  end
  if self.stuckTime > 1.2 then
    self.stuckTime = 0
    self.reverseTime = 1.4
    self.retries = (self.retries or 0) + 1
  end
  return false
end

function AI:update(car, race, dt)
  local input = car.input
  local track, t = self.track, self.t
  local samples, n = track.samples, track.count
  local index = car.trackIndex or 1

  input.handbrake, input.boost = false, false
  input.ai = true  -- the dynamics leave kicks to people's hands
  input.shiftUp, input.shiftDown = false, false
  if self:recover(car, dt) then return end
  if (self.retries or 0) >= 3 then
    self.retries = 0
    race:respawn(car)
    return
  end
  if self.reverseTime <= 0 and car:getSpeed() > 6 then self.retries = 0 end

  local speed = car:getSpeed()
  local look = max(9, min(46, speed * t.lookGain + t.lookBase))
  local steps = math.floor(look / config.SAMPLE_SPACING + 0.5)
  local aim = (index + steps - 1) % n + 1
  local target = samples[aim]
  self:traffic(car, race, aim, dt)
  local tx = target.lineX + target.nx * self.offset * M
  local ty = target.lineY + target.ny * self.offset * M

  local x, y = car.body:getPosition()
  local a = car.body:getAngle()
  local ca, sa = cos(a), sin(a)
  local dx, dy = (tx - x) / M, (ty - y) / M
  local fx = dx * ca + dy * sa
  local fy = -dx * sa + dy * ca
  local d2 = max(1, fx * fx + fy * fy)

  local model = car.model
  local wanted = atan(2 * car.spec.wheelbase * fy / d2)
  local vf, vr = car:getVelocity()
  local yaw = car.body:getAngularVelocity()
  local travel = 0
  if speed > 2 then
    travel = math.atan2(vr + yaw * model.a, max(abs(vf), 2)) * (vf >= 0 and 1 or -1)
  end
  local correction = wanted - travel * model.assist.caster
  local steerRange = max(0.05, dynamics.steerLimit(model, speed))
  local steer = max(-1, min(1, correction / steerRange))
  self.lastSteer = steer

  -- Target speed comes from a little further up the road.
  local vt = self.profile[index] or 30
  local lookSteps = math.floor((speed * 0.25) / config.SAMPLE_SPACING)
  for k = 1, lookSteps do
    local v = self.profile[(index + k - 1) % n + 1]
    if v < vt then vt = v end
  end
  vt = vt * self.skill
  -- Off the line a bend is tighter; a straight is the same anywhere.
  if abs(self.offset) > 0.5 and vt < self.top * 0.9 then vt = vt * t.offLineSlow end
  vt = min(vt, self.speedCap)

  local err = vt - speed
  local throttle = max(0, min(1, err * t.throttleGain + 0.1))
  local brake = max(0, min(1, -err * t.brakeGain))
  if brake > 0.05 then throttle = 0 end

  -- Back off on loose ground and when the car is already sliding.
  local onLoose = model.wheels[1].surface == "grass" or model.wheels[1].surface == "gravel"
  if onLoose then throttle = min(throttle, 0.6) end
  if model.slip > 0.5 then throttle = throttle * 0.6 end
  -- With the tail stepping out, more gas only swings it further.
  if model.slideAngle > 0.14 then throttle = min(throttle, 0.2) end
  -- With the wheel wound on, hard braking takes the grip the corner needs and
  -- swings the tail out: brake gently there, as a driver trail-braking would.
  if abs(steer) > 0.9 then brake = min(brake, t.trailBrake) end

  -- Being pointed the wrong way needs more than the racing line can offer. Off
  -- the brake, or gas and brake together would hold it in a burnout.
  if fx < 0 and speed < 8 then
    steer = fy >= 0 and 1 or -1
    throttle, brake = 0.5, 0
  end

  if self.wobble > 0 and self.rng then
    -- A new stray every 0.4 s or so, eased into.
    self.wobbleT = self.wobbleT - dt
    if self.wobbleT <= 0 then
      self.wobbleT = 0.25 + self.rng:random() * 0.3
      self.wobbleAim = (self.rng:random() * 2 - 1) * self.wobble
    end
    self.wobbleNow = self.wobbleNow + ((self.wobbleAim or 0) - self.wobbleNow) * min(1, dt * 6)
    steer = max(-1, min(1, steer + self.wobbleNow))
  end

  if self.digital then
    input.keyboard = true
    steer = abs(steer) > 0.16 and (steer > 0 and 1 or -1) or 0
    throttle = throttle > 0.35 and 1 or 0
    brake = brake > 0.2 and 1 or 0
  end

  if self.reaction > 0 then
    -- Hold each decision briefly, like a human reaction time.
    self.pendingT = self.pendingT - dt
    if self.pendingT <= 0 or not self.pending then
      self.pending = { steer = steer, throttle = throttle, brake = brake }
      self.pendingT = self.reaction
    end
    steer, throttle, brake = self.pending.steer, self.pending.throttle, self.pending.brake
  end

  input.steer, input.throttle, input.brake = steer, throttle, brake
end

return AI
