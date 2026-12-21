-- A learned driver: a small network that reads what the car sees
-- (src/sim/observe.lua) and sets its hands, a driver like AI
-- (src/ai_controller.lua). Plain Lua, no library: it runs in the game, the
-- arena and the bots alike, and the same numbers always drive the same way.
--
-- The model is plain data, kept in a bot file's `model` (docs/ai-training.md):
--
--   { observe = 1,                       -- observe.VERSION it was trained on
--     mean = { ... }, std = { ... },     -- observe.SIZE each: inputs are (x - mean) / std
--     layers = { { inputs = 60, outputs = 64, w = { ... }, b = { ... } }, ... },
--     ai = true }                        -- optional: taught by the AI, so it
--                                        -- drives the car as the AI does
--
-- `w` is row by row, an output's weights after another's. Hidden layers are
-- tanh. The last has one output a hand, in observe.ACTIONS order: steer
-- through tanh, the rest through a sigmoid; handbrake and boost are held when
-- theirs is over a half.
local observe = require("src.sim.observe")

local NetDriver = {}
NetDriver.__index = NetDriver

local exp, tanh, min, max = math.exp, math.tanh, math.min, math.max

local STUCK_SPEED = 1   -- m/s; slower than this for
local STUCK_FOR = 3     -- seconds, racing, and it's put back on the road

local function sigmoid(x) return 1 / (1 + exp(-x)) end

-- Whether `model` can drive: nil, or why not.
function NetDriver.check(model)
  if type(model) ~= "table" then return "a model is a table" end
  if model.observe ~= observe.VERSION then
    return string.format("model sees observe %s, the game observe %d", tostring(model.observe), observe.VERSION)
  end
  if type(model.mean) ~= "table" or #model.mean ~= observe.SIZE or type(model.std) ~= "table" or #model.std ~= observe.SIZE then
    return "mean and std need " .. observe.SIZE .. " numbers each"
  end
  local layers = model.layers
  if type(layers) ~= "table" or #layers == 0 then return "no layers" end
  local width = observe.SIZE
  for i, layer in ipairs(layers) do
    if layer.inputs ~= width then return string.format("layer %d takes %s inputs, not %d", i, tostring(layer.inputs), width) end
    local outputs = tonumber(layer.outputs) or 0
    if outputs < 1 or type(layer.w) ~= "table" or #layer.w ~= width * outputs or type(layer.b) ~= "table" or #layer.b ~= outputs then
      return string.format("layer %d's weights don't fit its size", i)
    end
    width = outputs
  end
  if width ~= #observe.ACTIONS then return "the last layer needs " .. #observe.ACTIONS .. " outputs, one a hand" end
  if model.ai ~= nil and type(model.ai) ~= "boolean" then return "ai is true or false" end
  return nil
end

-- The raw outputs for `obs`, before tanh and the sigmoids: what training compares.
function NetDriver.forward(model, obs, scratch)
  scratch = scratch or {}
  local x = scratch[0] or {}
  scratch[0] = x
  local mean, std = model.mean, model.std
  for i = 1, #mean do
    local s = std[i]
    x[i] = (obs[i] - mean[i]) / (s > 0 and s or 1)
  end
  local last = #model.layers
  for l, layer in ipairs(model.layers) do
    local y = scratch[l] or {}
    scratch[l] = y
    local w, b, inputs = layer.w, layer.b, layer.inputs
    for o = 1, layer.outputs do
      local sum, base = b[o], (o - 1) * inputs
      for i = 1, inputs do sum = sum + w[base + i] * x[i] end
      y[o] = l < last and tanh(sum) or sum
    end
    x = y
  end
  return x
end

-- The hands for raw outputs: steer, throttle, brake, handbrake, boost.
function NetDriver.hands(out)
  return tanh(out[1]), sigmoid(out[2]), sigmoid(out[3]), sigmoid(out[4]) > 0.5, sigmoid(out[5]) > 0.5
end

function NetDriver.new(model, track, _, opts)
  local why = NetDriver.check(model)
  if why then error("model: " .. why) end
  local self = setmetatable({}, NetDriver)
  self.model = model
  self.track = track
  self.obs = {}
  self.scratch = {}
  self.stuck = 0
  self.opts = opts or {}
  return self
end

function NetDriver:update(car, race, dt)
  local input = car.input
  input.shiftUp, input.shiftDown = false, false
  -- Learned from people's hands, the dynamics treat it as a person; learned
  -- from the AI's (`ai`), as the AI, on the car the AI's hands were for.
  input.ai = self.model.ai == true
  local obs = observe.car(race, car, self.obs)
  local steer, throttle, brake, handbrake, boost = NetDriver.hands(NetDriver.forward(self.model, obs, self.scratch))
  input.steer = max(-1, min(1, steer))
  input.throttle, input.brake = throttle, brake
  input.handbrake, input.boost = handbrake, boost
  -- A net that drove itself into a corner of the map it never saw doesn't
  -- know the way out: back on the road, as the AI does after its retries.
  if race.phase == "racing" and not car.finished and not car.wreck and car:getSpeed() < STUCK_SPEED then
    self.stuck = self.stuck + dt
    if self.stuck > STUCK_FOR then
      self.stuck = 0
      race:respawn(car)
    end
  else
    self.stuck = 0
  end
end

return NetDriver
