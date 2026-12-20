-- TEMPORARY: the drift retune's takes, swapped with F7 in a race to drive each
-- in turn. E is picked and is dynamics.K's numbers; this goes once it's settled.
local dynamics = require("src.sim.dynamics")

local takes = {}

-- What every take sets: the old numbers, and each take's changes on top.
local BASE = {
  DRIFT_CARRY = 0, HOLD_INTO = 0, BOOST_BITE_DRIFT = 2.0, DRIFT_HANDBRAKE = 0.15, DRIFT_HANDBRAKE_GAS = 0,
  FEINT_CALM = 0.4, FEINT_HOLD = 0.35, FEINT_GAP = 0.3, HOLD_GRADE = 0, DRIFT_CARRY_HOLD = 0,
  DRIFT_CARRY_SPREAD = 1,
}
local function take(changes)
  local out = {}
  for k, v in pairs(BASE) do out[k] = v end
  for k, v in pairs(changes) do out[k] = v end
  return out
end

takes.ORDER = { "E", "D", "C", "B+", "B", "A", "OLD" }
takes.VALUES = {
  OLD = take({}),
  A = take({ DRIFT_CARRY = 3, BOOST_BITE_DRIFT = 0.5 }),
  B = take({ DRIFT_CARRY = 3, BOOST_BITE_DRIFT = 0.5, HOLD_INTO = 1 }),
  -- B, but centring the stick or countersteering lets the drift go; the
  -- handbrake drifts without braking, on at least half gas; looser flicks.
  ["B+"] = take({ DRIFT_CARRY = 3, BOOST_BITE_DRIFT = 0.5, HOLD_INTO = 2, DRIFT_HANDBRAKE = 0, DRIFT_HANDBRAKE_GAS = 0.5,
    FEINT_CALM = 0.1, FEINT_GAP = 0.45 }),
  -- B+, but the hold is earned: an entry thrown short of the car's drift angle
  -- holds for less of its driftHold.
  C = take({ DRIFT_CARRY = 3, BOOST_BITE_DRIFT = 0.5, HOLD_INTO = 2, DRIFT_HANDBRAKE = 0, DRIFT_HANDBRAKE_GAS = 0.5,
    FEINT_CALM = 0.1, FEINT_GAP = 0.45, HOLD_GRADE = 0.95 }),
  -- C, but each car carries by its driftHold: TOFU most, HOT HATCH least.
  D = take({ DRIFT_CARRY = 3, BOOST_BITE_DRIFT = 0.5, HOLD_INTO = 2, DRIFT_HANDBRAKE = 0, DRIFT_HANDBRAKE_GAS = 0.5,
    FEINT_CALM = 0.1, FEINT_GAP = 0.45, HOLD_GRADE = 0.95, DRIFT_CARRY_HOLD = 3.1 }),
  -- D with less carry and the cars closer together: APEX and TOFU move less
  -- easily, MONSTER about the same, HOT HATCH more than in D.
  E = take({ DRIFT_CARRY = 2.6, BOOST_BITE_DRIFT = 0.5, HOLD_INTO = 2, DRIFT_HANDBRAKE = 0, DRIFT_HANDBRAKE_GAS = 0.5,
    FEINT_CALM = 0.1, FEINT_GAP = 0.45, HOLD_GRADE = 0.95, DRIFT_CARRY_HOLD = 3.1, DRIFT_CARRY_SPREAD = 0.5 }),
}
takes.current = "E" -- dynamics.K starts with its numbers

function takes.set(name)
  for k, v in pairs(takes.VALUES[name]) do dynamics.K[k] = v end
  takes.current = name
  return name
end

function takes.cycle()
  local at = 1
  for i, name in ipairs(takes.ORDER) do if name == takes.current then at = i end end
  return takes.set(takes.ORDER[at % #takes.ORDER + 1])
end

return takes
