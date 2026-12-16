local dynamics = require("src.sim.dynamics")
local DT = require("src.config").PHYSICS_DT

-- Simple free-body integrator so the tyre model can be tested alone.
local function sim(spec, assist)
  return {
    c = dynamics.new(spec, assist), vx = 0, vy = 0, r = 0, x = 0, y = 0, a = 0,
    step = function(self, input)
      local fx, fy, mz = dynamics.step(self.c, input, self.vx, self.vy, self.r, DT)
      local ax, ay = fx / spec.mass, fy / spec.mass
      -- velocity is held in the rotating body frame
      self.vx = self.vx + (ax + self.r * self.vy) * DT
      self.vy = self.vy + (ay - self.r * self.vx) * DT
      self.r = self.r + mz / spec.inertia * DT
      self.a = self.a + self.r * DT
      local ca, sa = math.cos(self.a), math.sin(self.a)
      self.x = self.x + (self.vx * ca - self.vy * sa) * DT
      self.y = self.y + (self.vx * sa + self.vy * ca) * DT
    end,
  }
end

local function input(t)
  t = t or {}
  return {
    throttle = t.throttle or 0, brake = t.brake or 0, steer = t.steer or 0,
    handbrake = t.handbrake or false, boost = t.boost or false,
    keyboard = t.keyboard or false, rev = t.rev,
    ai = t.ai, autoGas = t.autoGas, manual = t.manual, shiftUp = t.shiftUp, shiftDown = t.shiftDown,
  }
end

return { sim = sim, input = input }
