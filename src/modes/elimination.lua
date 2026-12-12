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

-- When a car crossed the line on lap n, or nil if it hasn't as far as this screen
-- knows. A rival whose crossing of n never arrived but who is on a later lap is
-- across, and far from last.
local function crossedAt(car, n)
  if car.crossed and car.crossed[n] then return car.crossed[n] end
  if car.lapsDone >= n then return -math.huge end
  return nil
end

-- How late in the race this screen knows the car hadn't crossed: now for a car
-- driven here, the last word from its own game for one driven elsewhere.
local function seenTo(race, car)
  return car.remote and (car.seen or 0) or race.time
end

-- Who is out after lap n, or nil while that can't be known yet. Online, crossings
-- arrive late and in any order, so it goes by when each car crossed on the clock
-- everyone shares: the last across is out, and the one not yet heard across is
-- only last once its game has said so from after the others' crossings. Every
-- screen comes to the same car, whatever order the packets came in.
local function lastAcross(race, n)
  local waiting, latest, latestAt = nil, nil, -math.huge
  for _, c in ipairs(race.cars) do
    if stillIn(c) then
      local at = crossedAt(c, n)
      if not at then
        if waiting then return nil end
        waiting = c
      elseif at > latestAt or (at == latestAt and (c.slot or 0) > (latest.slot or 0)) then
        latest, latestAt = c, at
      end
    end
  end
  if waiting then
    -- Alone, nobody else has crossed yet.
    if not latest or seenTo(race, waiting) < latestAt then return nil end
    return waiting
  end
  return latest
end

-- Knocks out whoever is known to be last on each lap so far. One fewer laps than
-- cars, so the last lap is a straight race between two.
local function settle(race)
  while true do
    local n = (race.outLaps or 0) + 1
    if n >= race.laps then return end
    local out = lastAcross(race, n)
    if not out then return end
    race.outLaps = n
    race:knockOut(out)
  end
end

function M.onLap(race)
  settle(race)
end

-- Online, a rival's crossing comes in a packet rather than a lap counted here.
function M.step(race)
  if race.online then settle(race) end
end

return M
