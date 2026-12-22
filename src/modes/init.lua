-- The ways to play offline, each in a file of its own here. A mode says what it
-- needs as plain fields, and the race, the HUD and the menus read those rather
-- than its name, so a new mode is a new file and a line in ORDER.
--
--   id                its id (settings.mode, Race.mode)
--   name, sub         its title, and the line under it on PLAY: not in the file
--                     but in the text, as mode.<id>.name and mode.<id>.sub
--   opponents         the AI field and a grid; OPPONENTS and DIFFICULTY in setup
--   laps              "choose": LAPS in setup; "field": one fewer than the cars;
--                     nil: the laps don't end it
--   standings         places matter: the timing tower, a place in each tag
--   lapTimes          a toast for each lap
--   records           best laps, ghosts, the lap board and RULES: time trial's
--   clock             the seconds a run can last, for setup's CLOCK row
--   drift             a drift score at the top middle, in place of pace notes
--   anyWay            no WRONG WAY: drive either way round
--   lot               the playground, and city maps, as well as circuits
--   radio             the freestyle radio and its music folder
--   carSwap           CAR, PAINT, HANDLING and TIME from the pause menu
--   split             two at one screen
--   results           ends on the results screen, as a race does
--   knockout          cars are knocked out (Race:knockOut): last place in danger
--
-- Hooks, all optional, for what fields can't say:
--   setup(race, opts) once the cars are on the grid
--   step(race, dt)    every simulation step while racing
--   onLap(race, car)  after a car's lap is counted
local t = require("src.text")

local modes = {}

modes.ORDER = { "race", "elimination", "trial", "drift", "freestyle" }

local WORDS = { __index = function(mode, k)
  if k == "name" or k == "sub" then return t("mode." .. rawget(mode, "id") .. "." .. k) end
end }

local list = {}
for _, id in ipairs(modes.ORDER) do
  local mode = require("src.modes." .. id)
  mode.id = id
  list[id] = setmetatable(mode, WORDS)
end

-- A mode by id. Anything unknown is a race, so an old or broken setting still plays.
function modes.get(id)
  return list[id] or list.race
end

function modes.all()
  local out = {}
  for i, id in ipairs(modes.ORDER) do out[i] = list[id] end
  return out
end

-- Whether a mode has a field: modes.has("trial", "records").
function modes.has(id, field)
  return modes.get(id)[field] and true or false
end

return modes
