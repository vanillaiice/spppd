-- ELIMINATION: a knockout. Each lap, the last car to cross the line is out, until
-- one car is left. Laps: one fewer than the cars, so the last lap is a straight
-- fight between two.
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

local function stillIn(car)
  return not car.outAt and not car.retired and not car.finished
end

-- Once every car still in but one has crossed the line on lap n, that one is out:
-- the last across, out at the moment the one ahead of it crosses.
function M.onLap(race)
  while true do
    local n = (race.outLaps or 0) + 1
    if n >= race.laps then return end
    local behind, count = nil, 0
    for _, c in ipairs(race.cars) do
      if stillIn(c) and c.lapsDone < n then behind, count = c, count + 1 end
    end
    if count > 1 then return end
    race.outLaps = n
    if behind then race:knockOut(behind) end
  end
end

return M
