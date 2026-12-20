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
  -- The camera's takes, swapped with F6 (race_manager's syncView reads them):
-- how many seconds of road it shows ahead at speed, how low the car sits in
-- the view (share of its height below the middle), and how far it may pull
-- back for that, as a share of its usual distance: on a phone much less, or
-- the car is a speck. `lean` keeps the lean-in under braking.
--
--   AHEAD   1.2 s of road ahead          AHEAD+  1.5 s          OLD  as it was
takes.CAMERA_ORDER = { "AHEAD", "AHEAD+", "OLD" }
takes.CAMERAS = {
  AHEAD = { seconds = 1.2, drop = 0.3, least = 0.6, leastPhone = 0.75, lean = false },
  ["AHEAD+"] = { seconds = 1.5, drop = 0.33, least = 0.5, leastPhone = 0.65, lean = false },
  OLD = { seconds = 0, drop = 0.25, least = 1, leastPhone = 1, lean = true },
}
takes.camera = os.getenv("SPPPD_CAMERA_TAKE") or "AHEAD"

function takes.cycleCamera()
  local at = 1
  for i, name in ipairs(takes.CAMERA_ORDER) do if name == takes.camera then at = i end end
  takes.camera = takes.CAMERA_ORDER[at % #takes.CAMERA_ORDER + 1]
  return takes.camera
end

function takes.cameraValues()
  return takes.CAMERAS[takes.camera]
end

return takes.set(takes.ORDER[at % #takes.ORDER + 1])
end

-- The camera's takes, swapped with F6 (race_manager's syncView reads them):
-- how many seconds of road it shows ahead at speed, how low the car sits in
-- the view (share of its height below the middle), and how far it may pull
-- back for that, as a share of its usual distance: on a phone much less, or
-- the car is a speck. `lean` keeps the lean-in under braking.
--
--   AHEAD   1.2 s of road ahead          AHEAD+  1.5 s          OLD  as it was
takes.CAMERA_ORDER = { "AHEAD", "AHEAD+", "OLD" }
takes.CAMERAS = {
  AHEAD = { seconds = 1.2, drop = 0.3, least = 0.6, leastPhone = 0.75, lean = false },
  ["AHEAD+"] = { seconds = 1.5, drop = 0.33, least = 0.5, leastPhone = 0.65, lean = false },
  OLD = { seconds = 0, drop = 0.25, least = 1, leastPhone = 1, lean = true },
}
takes.camera = os.getenv("SPPPD_CAMERA_TAKE") or "AHEAD"

function takes.cycleCamera()
  local at = 1
  for i, name in ipairs(takes.CAMERA_ORDER) do if name == takes.camera then at = i end end
  takes.camera = takes.CAMERA_ORDER[at % #takes.CAMERA_ORDER + 1]
  return takes.camera
end

function takes.cameraValues()
  return takes.CAMERAS[takes.camera]
end

return takes
