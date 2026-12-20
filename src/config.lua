-- Global tuning constants. Everything here is shared by the simulation,
-- the renderer and the tests, so it must stay free of LÖVE calls.
local config = {
  VERSION = "5.3.2",
  -- The Android version code: major * 10000 + minor * 100 + patch. Stores like
  -- F-Droid only offer an update when it goes up, so bump it with VERSION.
  VERSION_CODE = 50302,
  -- Each major version's codename, shown beside the version: 5 is COYOTE, after
  -- the Mustang's 5.0 litre V8. A major without one shows the number alone.
  CODENAMES = { [5] = "COYOTE" },
  -- What the official server keeps, and its rules: PRIVACY.md on the website, which
  -- links to TERMS.md.
  PRIVACY_URL = "https://spppd.xyz/privacy/",
  -- The track server's page: tracks to copy into the editor, and a form to send one.
  TRACKS_URL = "https://spppd.xyz/tracks/",
  -- Where TRACKS ONLINE reads every approved track, as JSON, on the SERVER the
  -- settings name (spppd.xyz unless you run your own): https://<host> plus this.
  TRACKS_API_PATH = "/api/tracks",
  -- The lap boards: best clean time-trial laps on the built-in tracks, as JSON on
  -- the same server (server/laps.go), and their page.
  LAPS_API_PATH = "/api/laps",
  RACELOGS_API_PATH = "/api/racelogs",
  LAPS_URL = "https://spppd.xyz/laps/",
  RANKINGS_API_PATH = "/api/rankings",
  DRIVERS_API_PATH = "/api/drivers/",
  RANKINGS_URL = "https://spppd.xyz/rankings/",
  DRIVER_URL = "https://spppd.xyz/driver/",
  -- What the game asks the official site at start (src/live.lua): the newest
  -- version, and the boards supporters bought (server/boards.go). Always spppd.xyz,
  -- whatever server the settings name: the boards are the game's own.
  VERSION_URL = "https://spppd.xyz/version.json",
  BOARDS_URL = "https://spppd.xyz/api/boards",
  DOWNLOAD_URL = "https://spppd.xyz/#download",
  SUPPORT_URL = "https://spppd.xyz/support/",
  -- Whether the main menu says when a newer version is out. Builds from a store,
  -- which updates the game itself, turn it off (android/fdroid.yml does).
  UPDATE_NOTICE = true,

  -- World units are pixels; the vehicle model works in SI units.
  METER = 12,          -- world px per metre
  TRACK_SCALE = 3.0,   -- track-file units -> world px
  PHYSICS_DT = 1 / 120,
  MAX_STEPS_PER_FRAME = 8,

  GRAVITY = 9.81,

  -- Track layout (metres)
  KERB_WIDTH = 1.0,       -- red and white, out past the road's edge
  GUTTER_WIDTH = 1.6,     -- a gutter's concrete channel, where a track has them
  RUNOFF_WIDTH = 4,      -- road edge to fence, all the way round: two wheels off, not a shortcut
  BARRIER_THICKNESS = 0.9,
  SAMPLE_SPACING = 2.5,

  START_DELAY = 3.6,   -- seconds of red lights

  LAPS_MIN = 1,
  LAPS_MAX = 20,
  OPPONENTS_MAX = 5,
}

-- The codename of a version's major ("5.0.0" gives "COYOTE"), or nil.
function config.codename(version)
  local major = tonumber(tostring(version or config.VERSION):match("^(%d+)"))
  return major and config.CODENAMES[major] or nil
end

-- A version as the game shows it: "5.0.0 COYOTE", or "4.6.0".
function config.versionName(version)
  version = version or config.VERSION
  local name = config.codename(version)
  return name and version .. " " .. name or version
end

return config
