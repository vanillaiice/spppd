-- TEMPORARY: the handling takes, swapped with F7 in a race to drive each in
-- turn (only with a full race log on: make run-log). NEW is dynamics' own
-- numbers; this goes once a take is picked.
--
--   NEW     torque vectoring that acts, and ARCADE keeping each car's character:
--           turn help on turn-in only, stability control leaving understeer to
--           the car, traction control letting a rear-drive tail out a little
--   VECTOR  the new vectoring only; ARCADE as it was
--   OLD     both as they were (the old vectoring moved next to nothing)
local dynamics = require("src.sim.dynamics")

local takes = {}

local ARCADE_OLD = { turnHold = 1, escUnder = 1, escChar = 0, tcSlide = 0 }

takes.ORDER = { "NEW", "VECTOR", "OLD" }
takes.VALUES = {
  NEW = { K = { VECTOR_ON = 1 }, arcade = { turnHold = 0.35, escUnder = 0, escChar = 1, tcSlide = 0.6 } },
  VECTOR = { K = { VECTOR_ON = 1 }, arcade = ARCADE_OLD },
  OLD = { K = { VECTOR_ON = 0 }, arcade = ARCADE_OLD },
}
takes.current = "NEW"

function takes.set(name)
  local take = takes.VALUES[name]
  for k, v in pairs(take.K) do dynamics.K[k] = v end
  for k, v in pairs(take.arcade) do dynamics.ASSISTS.arcade[k] = v end
  takes.current = name
  return name
end

function takes.cycle()
  local at = 1
  for i, name in ipairs(takes.ORDER) do if name == takes.current then at = i end end
  return takes.set(takes.ORDER[at % #takes.ORDER + 1])
end

return takes
