-- A car's electronics: what its drive-mode button changes on a real car.
-- Stability control and traction control live here; ABS works wheel by wheel
-- in src/sim/wheels.lua, and torque vectoring in src/sim/awd.lua. How strongly
-- each acts on a car, and how far it lets the car go first, is the car's ECU
-- map for the mode (src/sim/modes.lua).
local K = require("src.sim.constants")
local G = require("src.config").GRAVITY

local ecu = {}
local abs, min, max = math.abs, math.min, math.max

-- Stability control: past the slide the map allows, or yawing well past what
-- the steering asks for, it turns the car back and cuts the gas. Short of the
-- yaw asked for and not sliding is understeer, which the map may leave to the
-- driver (`escUnder`). In an arcade drift it hands over to the drift's catch.
function ecu.stability(c, escMoment, pedal, yawRef, yawErr, beta, drift, loose)
  local spec, assist = c.spec, c.assist
  -- A drift is allowed to run wide of what stability control would accept.
  local allow = c.plainArcade and K.ESC_SLIDE or assist.escSlide or K.ESC_SLIDE
  local slide = max(0, c.slideAngle - (allow + (K.DRIFT_MAX_BETA - allow) * loose)) / 0.3
  local over = max(0, abs(yawErr) - 0.18 - loose * 2)
  if over > 0 or slide > 0 then
    local amount = min(1, over * 1.1 + slide)
    local moment = spec.mass * G * spec.wheelbase * 0.42 * amount * assist.esc
    if drift == 0 then moment = moment * (1 - max(c.handbrakeHold, min(1, c.kick)) * 0.85) end
    -- Short of the yaw the steering asks for, and not sliding: that's
    -- understeer, and on some maps the car is left to it.
    -- A gutter's wall still turns it: that's what the hook is for.
    if yawRef * yawErr < 0 and slide == 0 and not c.plainArcade then
      moment = moment * max(assist.escUnder, min(1, c.hookGrip / (K.GUTTER_HOLD / 4)))
    end
    -- It takes over from the turn help. In a handbrake slide off ARCADE's
    -- drift, though, stability control stands mostly back (above), so the
    -- turn help keeps its share where it pushes the same way and harder:
    -- dropping both left nothing to catch the car, which swung past 70
    -- degrees and back (4WD MONSTER's SPORT hairpin, 2026-12-20).
    local esc = yawErr > 0 and -moment or moment
    if drift == 0 and c.handbrakeHold > 0 and esc * escMoment > 0 and abs(escMoment) > abs(esc) then
      esc = esc + (escMoment - esc) * c.handbrakeHold
    end
    escMoment = esc
    -- Past the drift limit, turn the nose back towards the direction of travel.
    -- It hands back to plain stability control as the drift runs out, rather
    -- than all at once, or the yaw jolts as a released drift ends.
    if drift > 0 and slide > 0 then
      local catch = K.DRIFT_CATCH + (1 - K.DRIFT_CATCH) * c.handbrakeHold
      moment = spec.mass * G * spec.wheelbase * min(1, slide * 3) * catch
      local share = min(1, drift * K.DRIFT_CATCH_FADE)
      escMoment = escMoment * (1 - share) + (beta > 0 and moment or -moment) * share
    end
    pedal = pedal * (1 - min(0.8, slide * 1.4) * assist.esc)
    c.escActive = amount * assist.esc
  end
  return escMoment, pedal
end

-- How much of the wheelspin traction control trims right now. A rear-drive
-- tail gets out a little on the gas before it's caught: `tcSlide` of it stands
-- back until the slide passes TC_SLIDE_FREE, all of it back by TC_SLIDE_FULL,
-- and only in a corner (K.TC_SLIDE_AY): a straight-line launch keeps all of
-- it. Not on boost, whose bite does its own pulling.
function ecu.traction(c)
  local assist = c.assist
  local tc = assist.tc
  if assist.tcSlide > 0 and c.spec.drive == "RWD" and not c.plainArcade and c.boostState ~= "active" then
    local out = max(0, min(1, ((c.slideAngle or 0) - K.TC_SLIDE_FREE) / (K.TC_SLIDE_FULL - K.TC_SLIDE_FREE)))
    local share = assist.tcSlide
    share = share * min(1, abs(c.ay or 0) / (K.TC_SLIDE_AY * G))
    tc = tc * (1 - share * (1 - out))
  end
  return tc
end

-- The throttle map: part pedal gives more (sharp) or less (soft) than its
-- share. A person's pedal only: the AI and AUTO GAS ask for what they mean.
function ecu.throttle(c, input, throttle)
  local map = c.assist.throttleMap
  if map == 1 or input.ai or input.autoGas or throttle <= 0 or throttle >= 1 then return throttle end
  return throttle ^ map
end

return ecu
