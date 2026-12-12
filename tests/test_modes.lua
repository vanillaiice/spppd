local h = require("tests.harness")
local modes = require("src.modes")
local menu = require("src.menu")
local settings = require("src.settings")

h.describe("modes", function()
  h.it("each has a name and a line for PLAY, and PLAY offers them all in order", function()
    local rows = menu.rows("play")
    h.assertEq(#rows, #modes.ORDER)
    for i, id in ipairs(modes.ORDER) do
      local mode = modes.get(id)
      h.assertEq(mode.id, id)
      h.assertTrue(type(mode.name) == "string" and type(mode.sub) == "string", id)
      h.assertEq(rows[i].label, mode.name)
    end
  end)

  h.it("anything unknown plays as a race", function()
    h.assertEq(modes.get("nonsense").id, "race")
    h.assertEq(modes.get(nil).id, "race")
  end)

  h.it("the three there were keep what they did", function()
    h.assertTrue(modes.has("race", "opponents") and modes.has("race", "standings") and modes.has("race", "split"))
    h.assertEq(modes.get("race").laps, "choose")
    h.assertTrue(modes.has("trial", "records") and not modes.has("trial", "split") and not modes.has("trial", "laps"))
    h.assertTrue(modes.has("freestyle", "anyWay") and modes.has("freestyle", "lot") and modes.has("freestyle", "drift"))
    h.assertTrue(not modes.has("freestyle", "opponents") and not modes.has("trial", "opponents"))
  end)

  h.it("picking a mode on PLAY opens its setup, with its rows", function()
    local saved = settings.mode
    local function labels()
      local out = {}
      for _, row in ipairs(menu.rows("setup")) do out[row.label] = true end
      return out
    end
    for _, row in ipairs(menu.rows("play")) do
      row.activate()
      h.assertEq(menu.screen, "setup")
      h.assertEq(settings.mode, row.mode)
      local kind, got = modes.get(row.mode), labels()
      h.assertEq(got.OPPONENTS == true, kind.opponents == true, row.mode .. " opponents")
      h.assertEq(got.LAPS == true, kind.laps == "choose", row.mode .. " laps")
      h.assertEq(got.RULES == true, kind.records == true, row.mode .. " rules")
    end
    settings.mode = saved
    menu.go("main")
  end)
end)
