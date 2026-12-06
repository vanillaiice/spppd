-- Global tuning constants. Everything here is shared by the simulation,
-- the renderer and the tests, so it must stay free of LÖVE calls.
local config = {
  VERSION = "4.3.0",
  -- The Android version code: major * 10000 + minor * 100 + patch. Stores like
  -- F-Droid only offer an update when it goes up, so bump it with VERSION.
  VERSION_CODE = 40300,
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
  LAPS_URL = "https://spppd.xyz/laps/",
  RANKINGS_API_PATH = "/api/rankings",
  DRIVERS_API_PATH = "/api/drivers/",
  RANKINGS_URL = "https://spppd.xyz/rankings/",
  DRIVER_URL = "https://spppd.xyz/driver/",

  -- World units are pixels; the vehicle model works in SI units.
  METER = 12,          -- world px per metre
  TRACK_SCALE = 3.0,   -- track-file units -> world px
  PHYSICS_DT = 1 / 120,
  MAX_STEPS_PER_FRAME = 8,

  GRAVITY = 9.81,

  -- Track layout (metres)
  KERB_WIDTH = 1.6,
  RUNOFF_WIDTH = 12,
  BARRIER_THICKNESS = 0.9,
  SAMPLE_SPACING = 2.5,

  START_DELAY = 3.6,   -- seconds of red lights

  LAPS_MIN = 1,
  LAPS_MAX = 20,
  OPPONENTS_MAX = 5,
}

return config
