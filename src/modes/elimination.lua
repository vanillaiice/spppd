-- ELIMINATION: a race where, every time the leader starts a new lap, whoever is
-- last is out, until one car is left. Laps: one fewer than the cars.
local M = {
  name = "ELIMINATION",
  sub = "LAST PLACE OUT EVERY LAP",
  opponents = true,
  laps = "field",
  standings = true,
  lapTimes = true,
  split = true,
  results = true,
  -- Last place running is shown in danger on the tower.
  knockout = true,
}

-- One out a lap: the cars there are, less the winner.
function M.setup(race)
  race.laps = math.max(1, #race.cars - 1)
end

-- The leader is the first to finish each lap; that's when last place goes.
function M.onLap(race, car)
  if car.outAt or car.lapsDone >= race.laps then return end
  if car.lapsDone <= (race.outLaps or 0) then return end
  race.outLaps = car.lapsDone
  local last = race:lastRunning(car)
  if last then race:knockOut(last) end
end

return M
