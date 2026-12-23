-- Drives a car backwards round the track, behind the results of a race won tail
-- first (Race:tookFlag). It works the pedals and the wheel as a person would. A
-- car that gets turned round or stuck is handed to the ordinary AI.
local config = require("src.config")
local dynamics = require("src.sim.dynamics")
local AI = require("src.ai_controller")

local ReverseDriver = {}
ReverseDriver.__index = ReverseDriver

local M = config.METER
local abs, min, max = math.abs, math.min, math.max

local CRUISE = 9        -- m/s, under the reverse gear's top speed
local TOO_FAST = 11     -- m/s; past this it slows down first
local SLOW_GAS = 0.15   -- more spins a strong car's tyres and brings it round
local YAW_GAIN = 0.3    -- radians of wheel per rad/s the car turns wrong
local KERB_GAP = 2.2    -- metres from the edge of the road, out of the others' way
local MOVE_OVER = 1.5   -- m/s across the road, getting there
local TURNED_FOR = 0.5  -- seconds nose first before the AI has it
local STUCK_FOR = 3     -- seconds at a standstill before it does

function ReverseDriver.new(track, car, opts)
  return setmetatable({
    track = track, opts = opts,
    offset = (car.lateral or 0) / M,
    side = (car.lateral or 0) < 0 and -1 or 1,
    turned = 0, stuck = 0,
  }, ReverseDriver)
end

function ReverseDriver:update(car, race, dt)
  local input, track = car.input, self.track
  local samples, n = track.samples, track.count
  local index = car.trackIndex or 1
  local a = car.body:getAngle()
  local ca, sa = math.cos(a), math.sin(a)
  local speed = car:getSpeed()

  local here = samples[index]
  self.turned = ca * here.tx + sa * here.ty > 0 and self.turned + dt or 0
  self.stuck = speed < 1 and self.stuck + dt or 0
  if self.turned > TURNED_FOR or self.stuck > STUCK_FOR then
    input.handbrake = false
    car.driver = AI.new(track, car, self.opts)
    car.driver:update(car, race, dt)
    return
  end

  input.ai, input.keyboard, input.autoGas = true, false, false
  input.manual, input.shiftUp, input.shiftDown, input.boost = false, false, false, false

  local look = max(7, min(30, speed * 0.7 + 4))
  local target = samples[(index + math.floor(look / config.SAMPLE_SPACING + 0.5) - 1) % n + 1]
  local lane = self.side * max(0, target.w / 2 / M - KERB_GAP)
  self.offset = self.offset + max(-MOVE_OVER * dt, min(MOVE_OVER * dt, lane - self.offset))
  local x, y = car.body:getPosition()
  local dx = (target.x + target.nx * self.offset * M - x) / M
  local dy = (target.y + target.ny * self.offset * M - y) / M
  local fx, fy = dx * ca + dy * sa, -dx * sa + dy * ca

  -- The curve through the target, which is behind the car. A car going backwards
  -- wants to swing round, so the wheel answers its turning as well.
  local curve = 2 * fy / max(1, fx * fx + fy * fy)
  local vf, vr = car:getVelocity()
  local yaw = car.body:getAngularVelocity()
  local wheel = math.atan(car.spec.wheelbase * curve) - YAW_GAIN * (vf * curve - yaw) * min(1, speed / 5)
  local travel = 0
  if speed > 2 then
    travel = math.atan2(vr + yaw * car.model.a, max(abs(vf), 2)) * (vf >= 0 and 1 or -1)
  end
  local range = max(0.05, dynamics.steerLimit(car.model, speed))
  input.steer = max(-1, min(1, (wheel - travel * car.model.assist.caster) / range))

  -- The brake pedal is the gas in reverse. Too fast for the gear, a forward gear
  -- slows it, and the handbrake holds it straight: the rear wheels lead.
  if vf < -TOO_FAST then
    input.throttle, input.brake, input.handbrake = SLOW_GAS, 0, true
  else
    input.throttle, input.brake, input.handbrake = 0, speed < CRUISE and 1 or 0.06, false
  end
end

return ReverseDriver
