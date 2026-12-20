-- What a driver sees, as a fixed list of numbers: the input of a learned
-- driver, and a row of its training data (docs/ai-training.md). Pure: it reads
-- a plain view of the car and the track, so the same numbers come from a race
-- running now (observe.car) or from a race log (tests/ai_dataset.lua).
--
-- Everything is from the car's own seat: forward is +x, right is +y, so one
-- model drives every track either way round. Scaled to roughly -1..1.
-- Bump VERSION whenever the layout changes: data of another version doesn't fit.
local config = require("src.config")

local observe = {}

observe.VERSION = 1

local M = config.METER
local sin, cos, atan2, sqrt, max, min, floor = math.sin, math.cos, math.atan2, math.sqrt, math.max, math.min, math.floor

-- The road ahead is read at these distances along it, in metres.
observe.AHEAD = { 10, 20, 35, 50, 75, 100, 150, 200 }
observe.CARS = 3        -- the nearest this many other cars
observe.CAR_RANGE = 60  -- metres; further off they're left out

-- The names of the numbers, in order.
observe.NAMES = {
  "speed", "vf", "vr", "yaw", "headSin", "headCos", "across", "off", "gear", "rpm", "tank", "boostOn", "wreck",
}
for _, d in ipairs(observe.AHEAD) do
  for _, part in ipairs({ "fx", "fy", "half", "line" }) do observe.NAMES[#observe.NAMES + 1] = part .. d end
end
for k = 1, observe.CARS do
  for _, part in ipairs({ "near", "dx", "dy", "dvx", "dvy" }) do observe.NAMES[#observe.NAMES + 1] = "car" .. k .. part end
end
observe.SIZE = #observe.NAMES

-- What a driver does: the hands.
observe.ACTIONS = { "steer", "throttle", "brake", "handbrake", "boost" }

local function wrap(i, n) return (i - 1) % n + 1 end

-- `view`: x, y (metres), a (radians), vf, vr (m/s, forward and to the right),
-- yaw (rad/s), gear, rpm, redline, off (true off the road), tank (share left, 0..1),
-- boostOn (0 ready, 1 on, 2 cooling), wreck, and index (the nearest track
-- sample, or nil to look it up). `others`: { x, y, a, speed } in metres.
-- Fills `out` (or a new list) and returns it, and the track sample it used.
function observe.view(track, view, others, out)
  out = out or {}
  local samples, n = track.samples, track.count
  local px, py = view.x * M, view.y * M
  local index, _, lateral = track:locate(px, py, view.index)
  local s = samples[index]
  local a = view.a
  local ca, sa = cos(a), sin(a)
  local speed = sqrt(view.vf * view.vf + view.vr * view.vr)
  local head = a - atan2(s.ty, s.tx)
  local half = s.w / 2

  local k = 0
  local function put(v) k = k + 1; out[k] = v end
  put(speed / 100)
  put(view.vf / 100)
  put(view.vr / 30)
  put((view.yaw or 0) / 3)
  put(sin(head))
  put(cos(head))
  put(max(-2, min(2, lateral / max(1, half))))
  put(view.off and 1 or 0)
  put((view.gear or 0) / 8)
  put(view.redline and view.redline > 0 and (view.rpm or 0) / view.redline or 0)
  put(view.tank or 0)
  put((view.boostOn or 0) / 2)
  put(view.wreck and 1 or 0)

  -- The road ahead, where its middle is from the seat, how wide, and where
  -- the racing line crosses it.
  for _, d in ipairs(observe.AHEAD) do
    local q = samples[wrap(index + floor(d / config.SAMPLE_SPACING + 0.5), n)]
    local dx, dy = (q.x - px) / M, (q.y - py) / M
    put((dx * ca + dy * sa) / 100)
    put((-dx * sa + dy * ca) / 100)
    put(q.w / 2 / M / 10)
    local lat = ((q.lineX - q.x) * q.nx + (q.lineY - q.y) * q.ny) / max(1, q.w / 2)
    put(lat)
  end

  -- The nearest cars, nearest first; an empty place is all zeros.
  local near = {}
  local range2 = observe.CAR_RANGE ^ 2
  for _, o in ipairs(others or {}) do
    local dx, dy = o.x - view.x, o.y - view.y
    local d2 = dx * dx + dy * dy
    if d2 < range2 then near[#near + 1] = { d2 = d2, dx = dx, dy = dy, o = o } end
  end
  table.sort(near, function(p, q) return p.d2 < q.d2 end)
  local vx, vy = view.vf * ca - view.vr * sa, view.vf * sa + view.vr * ca
  for c = 1, observe.CARS do
    local e = near[c]
    if e then
      local o = e.o
      local ovx, ovy = o.speed * cos(o.a), o.speed * sin(o.a)
      local rvx, rvy = ovx - vx, ovy - vy
      put(1)
      put((e.dx * ca + e.dy * sa) / observe.CAR_RANGE)
      put((-e.dx * sa + e.dy * ca) / observe.CAR_RANGE)
      put((rvx * ca + rvy * sa) / 30)
      put((-rvx * sa + rvy * ca) / 30)
    else
      put(0); put(0); put(0); put(0); put(0)
    end
  end
  return out, index
end

local BOOST = { ready = 0, active = 1, cooldown = 2 }

-- A car in a running race, as observe.view wants it.
function observe.carView(car)
  local model = car.model
  local x, y = car.body:getPosition()
  local a = car.body:getAngle()
  local vf, vr = car:getVelocity()
  return {
    x = x / M, y = y / M, a = a, vf = vf, vr = vr, yaw = car.body:getAngularVelocity(),
    gear = model.reverse and -1 or model.gear, rpm = model.rpm, redline = car.spec.redline,
    off = car.offTrack, tank = (model.boostTank or 0) / max(0.01, car.spec.boostTime or 1), boostOn = BOOST[model.boostState] or 0,
    wreck = car.wreck ~= nil, index = car.trackIndex,
  }
end

-- What `car` sees in `race` now.
function observe.car(race, car, out)
  local others = {}
  for _, other in ipairs(race.cars) do
    if other ~= car and other.body and other.body:isActive() then
      local x, y = other.body:getPosition()
      others[#others + 1] = { x = x / M, y = y / M, a = other.body:getAngle(), speed = other:getSpeed() }
    end
  end
  return observe.view(race.track, observe.carView(car), others, out)
end

-- The hands a car took this step, in observe.ACTIONS order.
function observe.actions(car, out)
  out = out or {}
  local input = car.input
  out[1] = input.steer or 0
  out[2] = input.throttle or 0
  out[3] = input.brake or 0
  out[4] = input.handbrake and 1 or 0
  out[5] = input.boost and 1 or 0
  return out
end

return observe
