local harness = require("tests.harness")

local SUITES = { "tests/test_track", "tests/test_dynamics", "tests/test_slipstream", "tests/test_feel", "tests/test_race", "tests/test_support", "tests/test_touch", "tests/test_tilt_wheel", "tests/test_modes", "tests/test_tune_looks", "tests/test_ui", "tests/test_text", "tests/test_kit", "tests/test_editor", "tests/test_network", "tests/test_rivals", "tests/test_cheats", "tests/test_damage", "tests/test_light", "tests/test_split", "tests/test_controls", "tests/test_account", "tests/test_sponsors", "tests/test_cars", "tests/test_schema", "tests/test_ecu", "tests/test_tracks_online", "tests/test_quick", "tests/test_changelog", "tests/test_prebaked", "tests/test_assets", "tests/test_sound_files", "tests/test_map", "tests/test_laps", "tests/test_physics_bench", "tests/test_wheels", "tests/test_race_log", "tests/test_ai", "tests/test_backwards" }

return function(filter)
  io.stdout:setvbuf("no")
  harness.setShard(os.getenv("SPPPD_TEST_SHARD"))
  harness.TIME_LIMIT = tonumber(os.getenv("SPPPD_TEST_LIMIT")) or harness.TIME_LIMIT
  harness.filter = filter
  for _, name in ipairs(SUITES) do
    if love.filesystem.getInfo(name .. ".lua") then require((name:gsub("/", "."))) end
  end
  return harness.report()
end
