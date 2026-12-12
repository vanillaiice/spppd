-- The drift score, for FREESTYLE and DRIFT ATTACK. A slide builds a combo by its
-- speed and angle; it banks, times the multiplier, once the car has been straight
-- for a moment. A new slide inside a combo, flicked over to the other side or
-- after a breath, raises the multiplier, up to five. A wall, all four wheels off
-- the road or a wreck loses the combo in progress, and what it was worth.
local dynamics = require("src.sim.dynamics")

local abs, deg, floor, min, max = math.abs, math.deg, math.floor, math.min, math.max

local D = {}

D.MAX_CHAIN = 5
D.LINK = 0.8       -- seconds straight before a combo banks
D.MIN_RUN = 0.4    -- seconds a slide must last for the next one to link to it
D.WALL = 3         -- m/s lost to a fence that ends a combo
D.RATE = 0.12      -- points a second, per unit of speed times degrees of slide

function D.new()
  return {
    total = 0,     -- banked
    combo = 0,     -- building, before the multiplier
    chain = 1,     -- the multiplier
    idle = 0,      -- seconds since the car last slid
    run = 0,       -- seconds of the slide going on, or of the last one
    sliding = false,
    best = 0,      -- the most one combo banked
    top = 1,       -- the highest multiplier reached
    lost = 0,      -- combos lost, counted so the HUD can say so
  }
end

-- What the combo in progress would bank now.
function D.pending(d)
  return floor(d.combo * d.chain)
end

local function bank(d)
  local points = D.pending(d)
  d.total = d.total + points
  d.best = max(d.best, points)
  d.combo, d.chain = 0, 1
end
D.bank = bank

local function lose(d)
  d.combo, d.chain, d.idle = 0, 1, 0
  d.lost = d.lost + 1
end

-- One simulation step for a car with a score (car.drift).
function D.step(car, dt)
  local d = car.drift
  if not d then return end
  -- Into a wall, off the road or wrecked: what's building is lost, and nothing
  -- scores until the car is clear of it.
  if car.fenceHit > D.WALL or car.offTrack or car.wreck then
    if d.combo > 0 then lose(d) end
    d.sliding, d.run = false, 0
    return
  end
  local model = car.model
  local speed = car:getSpeed()
  if dynamics.sliding(model, speed) then
    if not d.sliding then
      if d.combo > 0 and d.run >= D.MIN_RUN then
        d.chain = min(D.MAX_CHAIN, d.chain + 1)
        d.top = max(d.top, d.chain)
      end
      d.sliding, d.run = true, 0
    end
    d.run = d.run + dt
    d.combo = d.combo + speed * deg(abs(model.beta)) * dt * D.RATE
    d.idle = 0
  else
    d.sliding = false
    d.idle = d.idle + dt
    if d.idle > D.LINK and d.combo > 0 then bank(d) end
  end
end

-- Time's up: whatever's building counts.
function D.finish(d)
  if d.combo > 0 then bank(d) end
end

return D
