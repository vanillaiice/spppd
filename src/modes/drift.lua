-- DRIFT ATTACK: alone on a circuit against the clock, scored on drifts
-- (src/sim/drift_score.lua). The best score is kept for each track, car and clock.
local driftScore = require("src.sim.drift_score")

local M = {
  name = "DRIFT ATTACK",
  sub = "SCORE DRIFTS AGAINST THE CLOCK",
  drift = true,
  clock = { 60, 90, 120 },
  results = true,
}

function M.setup(race, opts)
  race.clock = opts.clock or 90
end

-- Time's up: what's building counts, and the run is over.
function M.step(race)
  if race.time < race.clock then return end
  for _, car in ipairs(race.players) do
    if not car.finished then
      driftScore.finish(car.drift)
      car.finished, car.finishTime = true, race.clock
      race:onPlayerFinished(car)
    end
  end
end

return M
