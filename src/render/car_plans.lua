-- Top views of the cars, drawn by hand: one table per car, under the car's id.
-- A car file names its drawing in `looks.body`, so a new car can wear another's.
--
-- x runs -1..1 from tail to nose and y 0..1 from the centre line to the widest
-- point, in fractions of the car's own size, so a plan fits whatever length and
-- width its car has.
--
-- outline    half the body, tail to nose; a third number on a point is its own
--            corner radius in metres, otherwise `corner` applies
-- axleShift  metres to move the drawn wheels, because physics measures axles
--            from the centre of mass, and that isn't the middle of a rear-engined
--            or mid-engined body
-- headlamp, taillamp  where the night glow sits
-- parts      painted in order on top of the body. `across` is a half shape closed
--            over the centre line, `pair` is drawn on both sides, `solo` once as
--            written and `trace` is a line on both sides. `soft` rounds it off.
local GLASS = { 0.06, 0.09, 0.12, 1 }
local SHEEN = { 0.13, 0.18, 0.23, 1, sheen = true }  -- how strong is car_look's `glass`
local BLACK = { 0.045, 0.045, 0.055, 1 }
local TRIM = { 0.13, 0.13, 0.15, 1 }
local LAMP = { 0.93, 0.95, 0.9, 1 }
local TAIL = { 0.62, 0.05, 0.06, 1 }
-- Faceted lenses use the same outlines as the original flat lamps.
local FRONT_LENS = { 0.86, 0.95, 1, 1 }
local REAR_LENS = { 1, 0.12, 0.055, 1 }
local AMBER = { 0.95, 0.56, 0.1, 1 }
local SEAM = { 0, 0, 0, 0.32 }
local SHADE = { 0, 0, 0, 0.16 }
local DIP = { 0, 0, 0, 0.06 }
local LIGHT = { 1, 1, 1, 0.13, light = true }  -- a `solo` one is a reflection: car_look's `patches`
local SEAT_TUB = { 0.2, 0.19, 0.18, 1 }
local SEAT = { 0.07, 0.07, 0.08, 1 }
local STRIPE = { 0.96, 0.96, 0.95, 0.92 }
local CHROME = { 0.72, 0.73, 0.76, 1 }
local HELMET = { 0.96, 0.84, 0.16, 1 }
local NAVY = { 0.06, 0.13, 0.36, 1 }
local SKY = { 0.26, 0.6, 0.86, 1 }
local RED = { 0.82, 0.1, 0.1, 1 }
local CARBON = { 0.17, 0.17, 0.19, 1 }  -- greyer than the glass, so the two part
local WEAVE = { 1, 1, 1, 0.07 }  -- the twill catching the light

local plans = {}

-- A flat-nosed mid-engined poster car: a dart of straight lines, with the cabin
-- pushed right forward and a chevron wing over wide hips.
plans.wedge = {
  corner = 0.05, axleShift = -0.32,
  headlamp = { 0.76, 0.52 }, taillamp = { 1, 0.66 },
  outline = {
    { -1, 0.84 }, { -0.93, 1, 0.1 }, { -0.4, 1, 0.08 }, { -0.3, 0.9, 0.12 }, { 0.2, 0.9, 0.12 },
    { 0.3, 0.95, 0.08 }, { 0.66, 0.95 }, { 0.975, 0.64 }, { 1, 0.56 }, { 1, 0 },
  },
  parts = {
    -- Flanks fall away from the door crease.
    { SHADE, pair = { 0.6, 0.72, 0.2, 0.74, -0.3, 0.74, -0.3, 0.9, 0.2, 0.9, 0.3, 0.95, 0.66, 0.95 } },
    -- Bonnet creases, from the nose corners to the foot of the screen.
    { SEAM, trace = { 0.96, 0.5, 0.46, 0.7 } },
    { SEAM, trace = { 0.97, 0.18, 0.48, 0.2 } },
    -- Flat pop-up covers.
    { SEAM, trace = { 0.82, 0.36, 0.84, 0.58, 0.66, 0.68, 0.62, 0.42, 0.82, 0.36 }, width = 0.7 },
    { SHADE, pair = { 0.82, 0.36, 0.84, 0.58, 0.66, 0.68, 0.62, 0.42 } },
    -- Lights along the nose.
    { AMBER, pair = { 1, 0.3, 1, 0.54, 0.96, 0.58, 0.965, 0.3 } },
    -- Windscreen, side glass and the slot of rear window.
    { GLASS, across = { 0.44, 0.64, 0.06, 0.48 } },
    { SHEEN, solo = { 0.36, 0.46, 0.38, 0.14, 0.12, 0.08, 0.1, 0.34 } },
    { GLASS, pair = { 0.28, 0.67, 0.05, 0.53, -0.3, 0.5, -0.36, 0.64 } },
    { GLASS, across = { -0.34, 0.42, -0.42, 0.42 } },
    -- Roof seam and the door shut line.
    { SEAM, trace = { 0.08, 0.5, -0.32, 0.46 } },
    { SEAM, trace = { -0.08, 0.72, -0.08, 0.9 } },
    -- The duct cut into the door.
    { BLACK, pair = { 0.1, 0.76, -0.2, 0.86, -0.24, 0.78 } },
    -- Air boxes on the shoulders.
    { BLACK, pair = { -0.38, 0.54, -0.38, 0.84, -0.56, 0.84, -0.56, 0.5 } },
    { TRIM, pair = { -0.46, 0.56, -0.46, 0.82, -0.5, 0.82, -0.5, 0.54 } },
    -- Engine cover louvres.
    { BLACK, across = { -0.6, 0.34, -0.64, 0.34 } },
    { BLACK, across = { -0.68, 0.34, -0.72, 0.34 } },
    { BLACK, across = { -0.76, 0.34, -0.8, 0.34 } },
    -- Tail lamps, then the wing over them.
    { TAIL, pair = { -0.985, 0.42, -0.985, 0.8, -1, 0.8, -1, 0.42 } },
    { BLACK, across = { -0.76, 0, -0.86, 0.96, -0.95, 0.96, -0.86, 0 } },
    { FRONT_LENS, pair = { .99,.09, .99,.28, .96,.28, .96,.09 } },
  },
}

-- A rear-engined coupe: a teardrop cabin between round front wings and wide
-- hips, with its lamps on the tips of the wings and a tail that overhangs.
plans.rocket = {
  corner = 0.5, axleShift = -0.19,
  headlamp = { 0.84, 0.68 }, taillamp = { 0.97, 0.66 },
  outline = {
    { -1, 0.54 }, { -0.95, 0.82 }, { -0.78, 0.97 }, { -0.52, 1 }, { -0.28, 0.98 }, { -0.04, 0.94 }, { 0.2, 0.94 },
    { 0.42, 0.98 }, { 0.62, 0.99 }, { 0.82, 0.92 }, { 0.95, 0.74 }, { 1, 0.46 }, { 1, 0 },
  },
  parts = {
    -- Hips and front wings stand proud of the waist.
    { SHADE, pair = { 0.1, 0.84, -0.3, 0.86, -0.28, 0.98, -0.04, 0.94, 0.2, 0.94 } },
    { LIGHT, pair = { -0.36, 0.8, -0.74, 0.82, -0.76, 0.91, -0.52, 0.96 } },
    { LIGHT, pair = { 0.66, 0.86, 0.34, 0.8, 0.42, 0.92, 0.62, 0.94 } },
    -- Bonnet lid between the wings.
    { SEAM, trace = { 0.94, 0.4, 0.74, 0.46, 0.34, 0.66 } },
    { DIP, across = { 0.92, 0.38, 0.34, 0.6, 0.34, 0.1 } },
    -- Round lamps standing on the wing tips, leaning back along them.
    { TRIM, pair = { 0.92, 0.62, 0.84, 0.84, 0.7, 0.8, 0.77, 0.56 }, soft = 3 },
    { FRONT_LENS, pair = { 0.9, 0.63, 0.83, 0.8, 0.72, 0.77, 0.78, 0.59 }, soft = 3 },
    { BLACK, pair = { 0.995, 0.08, 0.99, 0.36, 0.97, 0.36, 0.975, 0.08 } },
    -- Curved screen, then the side glass round a long oval roof.
    { GLASS, across = { 0.31, 0.14, 0.29, 0.5, 0.24, 0.68, 0, 0.56, 0.03, 0.14 } },
    { SHEEN, solo = { 0.26, 0.44, 0.28, 0.2, 0.05, 0.1, 0.03, 0.26 } },
    { GLASS, pair = { 0.19, 0.74, -0.01, 0.61, -0.16, 0.6, -0.16, 0.78 } },
    { GLASS, pair = { -0.2, 0.78, -0.2, 0.6, -0.44, 0.54, -0.5, 0.66 } },
    { SEAM, trace = { -0.01, 0.59, -0.42, 0.52 } },
    { LIGHT, solo = { -0.06, -0.1, -0.06, -0.46, -0.36, -0.4, -0.36, -0.1 } },
    -- A long rear screen falling to the engine lid.
    { GLASS, across = { -0.44, 0.1, -0.44, 0.44, -0.66, 0.34, -0.68, 0.1 } },
    -- Louvres, then the lip of the tail spoiler on its shadow.
    { BLACK, across = { -0.72, 0.3, -0.74, 0.3 } },
    { BLACK, across = { -0.76, 0.3, -0.78, 0.3 } },
    { BLACK, across = { -0.81, 0.1, -0.81, 0.74, -0.83, 0.76, -0.835, 0.1 } },
    { LIGHT, across = { -0.84, 0.1, -0.84, 0.74, -0.93, 0.66, -0.955, 0.1 } },
    -- Lamps joined across the tail.
    { REAR_LENS, across = { -0.992, 0.1, -0.985, 0.48, -0.945, 0.76, -0.935, 0.7, -0.965, 0.44, -0.97, 0.1 } },
    { BLACK, pair = { 0.3, 0.94, 0.3, 1.05, 0.25, 1.05, 0.25, 0.94 } },
  },
}

-- A rally saloon: three boxes, flared square arches, a bonnet full of vents and
-- a tall wing on the boot.
plans["4wd_monster"] = {
  corner = 0.1, axleShift = 0.13,
  headlamp = { 0.96, 0.72 }, taillamp = { 1, 0.68 },
  outline = {
    { -1, 0.78 }, { -0.97, 0.9, 0.2 }, { -0.84, 0.95 }, { -0.8, 1 }, { -0.4, 1 }, { -0.34, 0.95 }, { 0.36, 0.95 },
    { 0.42, 1 }, { 0.76, 1 }, { 0.84, 0.97 }, { 0.97, 0.84 }, { 1, 0.6 }, { 1, 0 },
  },
  parts = {
    -- Arches pumped out past the doors.
    { LIGHT, pair = { 0.74, 0.9, 0.44, 0.9, 0.42, 0.98, 0.74, 0.98 } },
    { LIGHT, pair = { -0.42, 0.9, -0.78, 0.9, -0.78, 0.98, -0.42, 0.98 } },
    { SEAM, trace = { 0.92, 0.56, 0.4, 0.72 } },
    -- Bonnet scoop and the vents behind it.
    { BLACK, across = { 0.84, 0.32, 0.72, 0.26 } },
    { SEAM, across = { 0.87, 0.34, 0.84, 0.32 } },
    { BLACK, pair = { 0.6, 0.3, 0.56, 0.58, 0.5, 0.58, 0.54, 0.3 } },
    -- Swept lamps and the mouth below the bumper.
    { FRONT_LENS, pair = { 0.975, 0.5, 0.96, 0.82, 0.84, 0.92, 0.84, 0.72, 0.93, 0.62 } },
    { BLACK, across = { 0.995, 0.4, 0.97, 0.36 } },
    -- Saloon glass: screen, two side windows each side, rear screen.
    { GLASS, across = { 0.4, 0.14, 0.37, 0.7, 0.12, 0.58, 0.15, 0.14 } },
    { SHEEN, solo = { 0.33, 0.5, 0.35, 0.16, 0.18, 0.1, 0.16, 0.38 } },
    { GLASS, pair = { 0.32, 0.76, 0.11, 0.63, -0.12, 0.62, -0.12, 0.78 } },
    { GLASS, pair = { -0.17, 0.78, -0.17, 0.62, -0.4, 0.6, -0.46, 0.74 } },
    { GLASS, across = { -0.43, 0.56, -0.64, 0.64 } },
    { SEAM, trace = { -0.145, 0.8, -0.145, 0.95 } },
    { SEAM, trace = { 0.3, 0.8, 0.3, 0.95 } },
    { LIGHT, solo = { 0.1, -0.1, 0.1, -0.44, -0.34, -0.42, -0.34, -0.1 } },
    -- The row of fins at the back of the roof.
    { BLACK, pair = { -0.355, 0.06, -0.355, 0.1, -0.41, 0.1, -0.41, 0.06 } },
    { BLACK, pair = { -0.355, 0.2, -0.355, 0.24, -0.41, 0.24, -0.41, 0.2 } },
    { BLACK, pair = { -0.355, 0.34, -0.355, 0.38, -0.41, 0.38, -0.41, 0.34 } },
    { BLACK, pair = { -0.355, 0.48, -0.355, 0.52, -0.41, 0.52, -0.41, 0.48 } },
    { REAR_LENS, pair = { -0.975, 0.5, -0.975, 0.86, -1, 0.86, -1, 0.5 } },
    -- The wing, with end plates, and its shadow on the boot lid.
    { SHADE, across = { -0.74, 0.3, -0.74, 0.92, -0.84, 0.92, -0.84, 0.3 } },
    { BLACK, across = { -0.82, 0.92, -0.92, 0.92 } },
    { TRIM, pair = { -0.8, 0.9, -0.8, 0.98, -0.94, 0.98, -0.94, 0.9 } },
    { BLACK, pair = { 0.3, 0.96, 0.3, 1.08, 0.24, 1.08, 0.24, 0.96 } },
  },
}

-- A short three-door hatch: stubby rounded nose, slanted lamps, long doors and
-- nearly all cabin, chopped off square at the back with a spoiler on the hatch,
-- and a carbon bonnet whatever the paint.
plans.hot_hatch = {
  corner = 0.3, axleShift = 0.12,
  headlamp = { 0.95, 0.75 }, taillamp = { 0.97, 0.68 },
  outline = {
    { -1, 0.6 }, { -0.98, 0.84 }, { -0.88, 0.96 }, { -0.66, 1 }, { -0.2, 0.99 }, { 0.2, 0.98 },
    { 0.52, 0.95 }, { 0.78, 0.86 }, { 0.93, 0.72 }, { 1, 0.44 }, { 1, 0 },
  },
  parts = {
    { SHADE, pair = { 0.34, 0.86, -0.7, 0.88, -0.84, 0.86, -0.88, 0.96, -0.66, 1, -0.2, 0.99, 0.2, 0.98, 0.34, 0.97 } },
    -- The carbon bonnet, inside its shut lines, with the weave in diagonal bands.
    { CARBON, across = { 0.96, 0.04, 0.96, 0.37, 0.9, 0.66, 0.8, 0.78, 0.64, 0.79,
      0.41, 0.74, 0.45, 0.14 } },
    { WEAVE, pair = { 0.9, 0.06, 0.92, 0.2, 0.64, 0.72, 0.58, 0.72 } },
    { WEAVE, pair = { 0.76, 0.06, 0.8, 0.14, 0.5, 0.73, 0.45, 0.72 } },
    { WEAVE, pair = { 0.64, 0.06, 0.68, 0.12, 0.43, 0.57, 0.44, 0.42 } },
    { WEAVE, pair = { 0.52, 0.06, 0.56, 0.12, 0.45, 0.31, 0.45, 0.18 } },
    -- Two pressed lines.
    { SEAM, trace = { 0.9, 0.54, 0.42, 0.72 } },
    { SEAM, trace = { 0.86, 0.26, 0.46, 0.34 } },
    { LIGHT, solo = { 0.78, -0.08, 0.78, -0.4, 0.46, -0.52, 0.46, -0.14 } },
    -- Slanted lamps, the slot of a grille and a small red badge.
    { FRONT_LENS, pair = { 0.97, 0.32, 0.93, 0.68, 0.8, 0.84, 0.84, 0.58 }, soft = 1 },
    { BLACK, across = { 0.99, 0.26, 0.955, 0.24 } },
    { TAIL, across = { 0.975, 0.05, 0.95, 0.05 } },
    -- The cabin runs almost to the tail.
    { GLASS, across = { 0.45, 0.14, 0.41, 0.74, 0.14, 0.62, 0.17, 0.14 } },
    { SHEEN, solo = { 0.36, 0.52, 0.38, 0.16, 0.2, 0.1, 0.18, 0.4 } },
    { GLASS, pair = { 0.35, 0.8, 0.13, 0.67, -0.32, 0.65, -0.32, 0.82 } },
    { GLASS, pair = { -0.37, 0.82, -0.37, 0.65, -0.68, 0.6, -0.74, 0.76 } },
    { SEAM, trace = { -0.345, 0.84, -0.345, 0.98 } },
    { SEAM, trace = { 0.36, 0.84, 0.36, 0.96 } },
    { LIGHT, solo = { 0.08, -0.1, 0.08, -0.46, -0.6, -0.42, -0.6, -0.1 } },
    -- Spoiler at the top of the hatch, then the glass below it.
    { BLACK, across = { -0.665, 0.6, -0.7, 0.6 } },
    { GLASS, across = { -0.72, 0.56, -0.91, 0.5 } },
    { SEAM, trace = { -0.95, 0.1, -0.94, 0.62, -0.86, 0.78 } },
    { REAR_LENS, pair = { -0.985, 0.58, -0.955, 0.82, -0.87, 0.93, -0.9, 0.78, -0.95, 0.56 } },
    { BLACK, pair = { 0.36, 0.95, 0.36, 1.08, 0.3, 1.08, 0.3, 0.95 } },
    -- High brake light in the hatch spoiler.
    { REAR_LENS, across = { -.68,.28, -.705,.28 } },
  },
}

-- A big square off-roader: flat bonnet between its wings, upright glass, a roof
-- as long as the car with a rack on it, and steel at both ends.
plans.samurai = {
  corner = 0.09, axleShift = 0.18,
  headlamp = { 0.96, 0.62 }, taillamp = { 1, 0.76 },
  outline = {
    { -1, 0.9 }, { -0.96, 0.95 }, { -0.8, 0.95 }, { -0.78, 1 }, { -0.36, 1 }, { -0.34, 0.95 }, { 0.42, 0.95 },
    { 0.44, 1 }, { 0.82, 1 }, { 0.86, 0.95 }, { 0.98, 0.88 }, { 1, 0.72 }, { 1, 0 },
  },
  parts = {
    -- Square flares and the side steps between them.
    { TRIM, pair = { 0.82, 0.94, 0.44, 0.94, 0.44, 1, 0.82, 1 } },
    { TRIM, pair = { -0.36, 0.94, -0.78, 0.94, -0.78, 1, -0.36, 1 } },
    { BLACK, pair = { 0.4, 0.96, 0.4, 1, -0.33, 1, -0.33, 0.96 } },
    -- Bonnet set down between the wings, with a pressed centre.
    { SEAM, trace = { 0.96, 0.7, 0.48, 0.74 } },
    { SEAM, trace = { 0.9, 0.3, 0.5, 0.32 } },
    { SHADE, pair = { 0.96, 0.7, 0.96, 0.92, 0.48, 0.92, 0.48, 0.74 } },
    { LIGHT, solo = { 0.86, -0.1, 0.86, -0.52, 0.52, -0.54, 0.52, -0.12 } },
    -- Grille and lamps across the nose, with a steel bar in front.
    { BLACK, across = { 0.995, 0.42, 0.955, 0.42 } },
    { FRONT_LENS, pair = { 0.99, 0.48, 0.99, 0.74, 0.955, 0.74, 0.955, 0.48 } },
    { AMBER, pair = { 0.99, 0.77, 0.98, 0.87, 0.955, 0.86, 0.955, 0.77 } },
    { TRIM, across = { 1.03, 0.1, 1.03, 0.8, 1.0, 0.84, 1.0, 0.1 } },
    -- The screen stands up, so it shows as a short band.
    { GLASS, across = { 0.47, 0.14, 0.47, 0.78, 0.33, 0.72, 0.33, 0.14 } },
    { SHEEN, solo = { 0.45, 0.6, 0.45, 0.2, 0.36, 0.16, 0.36, 0.5 } },
    -- Three windows a side, seen edge on.
    { GLASS, pair = { 0.4, 0.86, 0.33, 0.75, 0.02, 0.75, 0.02, 0.87 } },
    { GLASS, pair = { -0.02, 0.87, -0.02, 0.75, -0.42, 0.75, -0.42, 0.87 } },
    { GLASS, pair = { -0.46, 0.87, -0.46, 0.75, -0.84, 0.75, -0.84, 0.87 } },
    { GLASS, across = { -0.88, 0.64, -0.94, 0.68 } },
    -- Rain gutter, and a roof rack with room on it.
    { SEAM, trace = { 0.33, 0.74, -0.87, 0.74, -0.87, 0.1 } },
    { SHADE, across = { 0.16, 0.62, -0.72, 0.62 } },
    { TRIM, pair = { 0.16, 0.56, 0.16, 0.62, -0.72, 0.62, -0.72, 0.56 } },
    { TRIM, across = { 0.16, 0.6, 0.12, 0.6 } },
    { TRIM, across = { -0.05, 0.6, -0.09, 0.6 } },
    { TRIM, across = { -0.26, 0.6, -0.3, 0.6 } },
    { TRIM, across = { -0.47, 0.6, -0.51, 0.6 } },
    { TRIM, across = { -0.68, 0.6, -0.72, 0.6 } },
    -- Snorkel up the right-hand pillar.
    { BLACK, solo = { 0.46, 0.86, 0.46, 0.93, 0.3, 0.88, 0.22, 0.86, 0.22, 0.79, 0.32, 0.81 } },
    -- Tail lamps and the spare on the back door.
    { REAR_LENS, pair = { -0.985, 0.6, -0.985, 0.88, -1, 0.88, -1, 0.6 } },
    { BLACK, across = { -0.98, 0.36, -1.05, 0.34 } },
    { BLACK, pair = { 0.38, 0.97, 0.38, 1.12, 0.31, 1.12, 0.31, 0.97 } },
  },
}

-- A super SUV built like its low-slung cousins: all facets and hexagons, a nose
-- that narrows hard, and a coupe's falling roof over very wide hips.
plans.big_bull = {
  corner = 0.06, axleShift = 0.19,
  headlamp = { 0.95, 0.65 }, taillamp = { 0.98, 0.66 },
  outline = {
    { -1, 0.64 }, { -0.95, 0.86 }, { -0.82, 0.95 }, { -0.76, 1 }, { -0.36, 1 }, { -0.28, 0.93 }, { 0.36, 0.93 },
    { 0.44, 0.99 }, { 0.8, 0.98 }, { 0.92, 0.82 }, { 1, 0.6 }, { 1, 0 },
  },
  parts = {
    -- Black cladding round the arches and along the sills.
    { BLACK, pair = { 0.82, 0.92, 0.8, 0.98, 0.44, 0.99, 0.36, 0.93, 0.36, 0.89, 0.44, 0.94, 0.78, 0.93 } },
    { BLACK, pair = { -0.28, 0.93, -0.36, 1, -0.76, 1, -0.82, 0.95, -0.78, 0.92, -0.72, 0.95, -0.38, 0.95, -0.28, 0.89 } },
    { TRIM, pair = { 0.36, 0.89, 0.36, 0.93, -0.28, 0.93, -0.28, 0.89 } },
    -- Facets: the bonnet folds along two hard creases.
    { SHADE, pair = { 0.96, 0.58, 0.8, 0.9, 0.4, 0.78, 0.46, 0.64 } },
    { SEAM, trace = { 0.96, 0.46, 0.44, 0.66 } },
    { SEAM, trace = { 0.9, 0.2, 0.48, 0.26 } },
    -- Grille and the sharp lamps in their black housings.
    { BLACK, across = { 1, 0.46, 0.95, 0.5, 0.92, 0.3 } },
    { BLACK, pair = { 0.985, 0.6, 0.92, 0.78, 0.8, 0.92, 0.8, 0.72, 0.9, 0.56 } },
    { LAMP, pair = { 0.95, 0.62, 0.9, 0.74, 0.82, 0.86, 0.85, 0.72 } },
    -- Raked screen, and side glass drawn in towards the tail.
    { GLASS, across = { 0.4, 0.14, 0.37, 0.72, 0.09, 0.56, 0.12, 0.14 } },
    { SHEEN, solo = { 0.33, 0.52, 0.35, 0.16, 0.16, 0.1, 0.14, 0.38 } },
    { GLASS, pair = { 0.32, 0.76, 0.07, 0.61, -0.14, 0.6, -0.14, 0.76 } },
    { GLASS, pair = { -0.19, 0.76, -0.19, 0.59, -0.5, 0.48, -0.6, 0.62 } },
    { SEAM, trace = { 0.06, 0.58, -0.48, 0.46 } },
    -- Long glass roof, roof spoiler and a small rear screen.
    { GLASS, across = { 0.0, 0.32, -0.38, 0.27 } },
    { BLACK, across = { -0.47, 0.46, -0.52, 0.45 } },
    { GLASS, across = { -0.55, 0.43, -0.76, 0.34 } },
    -- Crease over the hips, the tail lamps and the bar between them.
    { SEAM, trace = { -0.3, 0.82, -0.7, 0.86, -0.9, 0.6 } },
    { BLACK, across = { -0.985, 0.6, -0.95, 0.62 } },
    { REAR_LENS, pair = { -0.99, 0.5, -0.95, 0.84, -0.86, 0.92, -0.9, 0.76, -0.965, 0.5 } },
    { BLACK, pair = { 0.32, 0.92, 0.32, 1.08, 0.26, 1.08, 0.26, 0.92 } },
  },
}

-- A tiny open two-seater: an egg of a nose with the pop-ups shut flat in it, a
-- small upright screen, two seats in the open, and a round tail with its lamps
-- wrapped round the corners.
plans.smiley = {
  corner = 0.3, axleShift = 0,
  headlamp = { 0.82, 0.58 }, taillamp = { 0.97, 0.66 },
  outline = {
    { -1, 0.38 }, { -0.985, 0.62 }, { -0.94, 0.8 }, { -0.86, 0.92 }, { -0.72, 0.98 }, { -0.56, 1 }, { -0.36, 0.98 }, { -0.1, 0.95 },
    { 0.2, 0.95 }, { 0.42, 0.98 }, { 0.62, 0.97 }, { 0.78, 0.9 }, { 0.9, 0.76 }, { 0.97, 0.56 }, { 1, 0.3 }, { 1, 0 },
  },
  parts = {
    -- Round hips and front wings either side of a narrow waist.
    { SHADE, pair = { 0.26, 0.88, -0.14, 0.88, -0.36, 0.91, -0.36, 0.98, -0.1, 0.95, 0.2, 0.95 } },
    { LIGHT, pair = { -0.3, 0.86, -0.6, 0.9, -0.84, 0.84, -0.8, 0.95, -0.58, 0.99, -0.36, 0.97 }, soft = 2 },
    { LIGHT, pair = { 0.3, 0.88, 0.6, 0.88, 0.8, 0.76, 0.78, 0.88, 0.62, 0.96, 0.42, 0.97 }, soft = 2 },
    -- The bonnet runs between the wings down to the bumper.
    { SEAM, trace = { 0.9, 0.0, 0.89, 0.34, 0.84, 0.52, 0.86, 0.72 } },
    { SEAM, trace = { 0.84, 0.52, 0.6, 0.66, 0.28, 0.7 } },
    { LIGHT, solo = { 0.84, -0.06, 0.84, -0.4, 0.4, -0.5, 0.36, -0.1 }, soft = 2 },
    -- Pop-up lids lying shut, just behind the bumper.
    { SHADE, pair = { 0.86, 0.28, 0.83, 0.5, 0.72, 0.53, 0.75, 0.3 }, soft = 1 },
    { SEAM, trace = { 0.86, 0.28, 0.83, 0.5, 0.72, 0.53, 0.75, 0.3, 0.86, 0.28 }, width = 0.7 },
    -- The grin just shows under the tip of the nose, lamps at its corners.
    { BLACK, across = { 1.0, 0.2, 0.992, 0.26, 0.978, 0.2, 0.978, 0.08 }, soft = 1 },
    { AMBER, pair = { 0.97, 0.5, 0.94, 0.66, 0.91, 0.64, 0.945, 0.48 }, soft = 1 },
    -- A small upright screen in its frame, and the mirrors on the doors.
    { TRIM, across = { 0.24, 0.1, 0.23, 0.74, 0.18, 0.82, 0.1, 0.8, 0.12, 0.1 } },
    { GLASS, across = { 0.22, 0.1, 0.21, 0.7, 0.17, 0.76, 0.13, 0.74, 0.14, 0.1 } },
    { SHEEN, solo = { 0.2, 0.5, 0.2, 0.2, 0.16, 0.18, 0.16, 0.46 } },
    { BLACK, pair = { 0.12, 0.94, 0.12, 1.07, 0.06, 1.07, 0.06, 0.94 }, soft = 1 },
    -- The open cockpit: a dark tub, two seats with their headrests.
    { SEAT_TUB, across = { 0.1, 0.8, -0.36, 0.8, -0.42, 0.7, -0.42, 0.1 }, soft = 2 },
    { BLACK, across = { 0.1, 0.07, -0.3, 0.07 } },
    { SEAT, pair = { 0.0, 0.62, 0.02, 0.18, -0.22, 0.18, -0.24, 0.62 }, soft = 2 },
    { SEAT, pair = { -0.26, 0.56, -0.26, 0.24, -0.35, 0.26, -0.35, 0.54 }, soft = 3 },
    -- The hood folded down behind them under its cover.
    { BLACK, across = { -0.42, 0.74, -0.5, 0.72, -0.52, 0.1 }, soft = 1 },
    -- A rounded boot lid, then lamps wrapped round the corners of the tail.
    { SEAM, trace = { -0.6, 0, -0.6, 0.58, -0.64, 0.66, -0.84, 0.66, -0.9, 0.56, -0.93, 0 } },
    { LIGHT, solo = { -0.62, -0.08, -0.62, -0.5, -0.84, -0.5, -0.87, -0.08 }, soft = 2 },
    { TRIM, across = { -0.98, 0.06, -0.975, 0.36, -0.995, 0.36, -1.0, 0.06 } },
    { TAIL, pair = { -0.99, 0.36, -0.97, 0.6, -0.92, 0.78, -0.85, 0.89, -0.83, 0.82, -0.89, 0.7, -0.935, 0.54, -0.95, 0.36 }, soft = 1 },
  },
}

-- A long, low coupe all in curves: wings standing proud of a low bonnet with
-- the pop-ups in their tips, a teardrop of a canopy with a double-bubble roof,
-- a hoop of a wing, and lamps across a round tail.
plans.apex = {
  corner = 0.25, axleShift = 0,
  headlamp = { 0.8, 0.62 }, taillamp = { 0.95, 0.6 },
  outline = {
    { -1, 0.22 }, { -0.985, 0.5 }, { -0.955, 0.7 }, { -0.9, 0.83 }, { -0.8, 0.93 }, { -0.62, 1 },
    { -0.4, 0.98 }, { -0.2, 0.92 }, { 0.12, 0.91 }, { 0.36, 0.96 }, { 0.56, 0.97 }, { 0.7, 0.93 },
    { 0.82, 0.84 }, { 0.92, 0.7 }, { 0.975, 0.5 }, { 1, 0.22 }, { 1, 0 },
  },
  parts = {
    -- The doors sit in between hips and front wings that both stand proud.
    { SHADE, pair = { 0.24, 0.84, -0.22, 0.84, -0.4, 0.9, -0.4, 0.98, -0.2, 0.92, 0.12, 0.91 } },
    { LIGHT, pair = { -0.3, 0.82, -0.6, 0.86, -0.86, 0.78, -0.82, 0.93, -0.6, 0.99, -0.4, 0.97 }, soft = 2 },
    { LIGHT, pair = { 0.3, 0.84, 0.6, 0.84, 0.86, 0.66, 0.84, 0.8, 0.66, 0.94, 0.4, 0.95 }, soft = 2 },
    -- The bonnet sits down between the wings, with a duct at its nose.
    { SHADE, pair = { 0.96, 0.4, 0.86, 0.54, 0.6, 0.64, 0.3, 0.68, 0.3, 0.6, 0.6, 0.56, 0.86, 0.46 }, soft = 2 },
    { SEAM, trace = { 0.97, 0.4, 0.86, 0.54, 0.6, 0.64, 0.3, 0.68 } },
    { LIGHT, solo = { 0.88, -0.06, 0.88, -0.36, 0.4, -0.48, 0.36, -0.1 }, soft = 2 },
    { SEAM, across = { 0.84, 0.04, 0.76, 0.07 } },
    -- Pop-up lids lying shut in the tips of the wings.
    { SHADE, pair = { 0.86, 0.5, 0.8, 0.72, 0.68, 0.77, 0.73, 0.54 }, soft = 1 },
    { SEAM, trace = { 0.86, 0.5, 0.8, 0.72, 0.68, 0.77, 0.73, 0.54, 0.86, 0.5 }, width = 0.7 },
    -- The mouth just shows under the tip of the nose, lamps beside it.
    { BLACK, across = { 1.0, 0.2, 0.99, 0.26, 0.974, 0.2, 0.974, 0.08 }, soft = 1 },
    { AMBER, pair = { 0.975, 0.34, 0.95, 0.5, 0.925, 0.5, 0.952, 0.32 }, soft = 1 },
    -- A canopy like a teardrop: a wide curved screen, side glass that narrows
    -- back, a small roof and a long curved hatch.
    { GLASS, across = { 0.33, 0.08, 0.31, 0.46, 0.24, 0.68, 0.17, 0.74, -0.03, 0.6, -0.01, 0.08 }, soft = 1 },
    { SHEEN, solo = { 0.28, 0.44, 0.29, 0.18, 0.06, 0.1, 0.04, 0.3 } },
    { GLASS, pair = { 0.15, 0.78, -0.03, 0.64, -0.32, 0.56, -0.5, 0.56, -0.4, 0.7 }, soft = 1 },
    { SEAM, trace = { -0.03, 0.62, -0.34, 0.54 } },
    { LIGHT, pair = { -0.04, 0.5, -0.04, 0.16, -0.32, 0.18, -0.32, 0.44 }, soft = 3 },
    { SHADE, across = { -0.02, 0.05, -0.33, 0.05 } },
    { GLASS, across = { -0.35, 0.08, -0.34, 0.5, -0.46, 0.54, -0.6, 0.44, -0.67, 0.28, -0.68, 0.08 }, soft = 1 },
    { SHEEN, solo = { -0.38, 0.38, -0.38, 0.14, -0.56, 0.12, -0.58, 0.28 } },
    -- The wing: a painted hoop from hip to hip, over its own shadow.
    { SEAM, across = { -0.83, 0.06, -0.83, 0.74, -0.75, 0.88, -0.8, 0.91, -0.9, 0.8, -0.92, 0.06 }, soft = 1 },
    { SEAM, across = { -0.85, 0.06, -0.85, 0.74, -0.8, 0.84, -0.88, 0.76, -0.9, 0.06 }, soft = 1 },
    { LIGHT, across = { -0.79, 0.06, -0.79, 0.72, -0.73, 0.86, -0.77, 0.89, -0.85, 0.76, -0.85, 0.06 }, soft = 1 },
    { SEAM, trace = { -0.79, 0, -0.79, 0.72, -0.73, 0.86 }, width = 0.6 },
    -- A dark band across the tail, the lamps at its ends.
    { BLACK, across = { -0.978, 0.06, -0.97, 0.3, -0.99, 0.3, -1.0, 0.06 } },
    { REAR_LENS, pair = { -0.99, 0.26, -0.975, 0.5, -0.94, 0.68, -0.88, 0.8, -0.86, 0.74, -0.91, 0.64, -0.94, 0.48, -0.955, 0.26 }, soft = 1 },
    { BLACK, pair = { 0.18, 0.9, 0.18, 1.04, 0.12, 1.04, 0.12, 0.9 }, soft = 1 },
  },
}

-- A big two-door muscle coupe: a long flat bonnet with a scoop and vents, the
-- cabin set well back, a short deck, twin stripes nose to tail, and one red
-- ring of lamp across the tail.
plans.muscle_monster = {
  corner = 0.12, axleShift = 0,
  headlamp = { 0.95, 0.72 }, taillamp = { 1, 0.7 },
  outline = {
    { -1, 0.8 }, { -0.98, 0.93 }, { -0.9, 0.99 }, { -0.62, 1 }, { -0.3, 0.97 }, { 0.3, 0.97 },
    { 0.62, 1 }, { 0.88, 0.99 }, { 0.97, 0.94 }, { 1, 0.84 }, { 1, 0 },
  },
  parts = {
    -- Hips and front wings over the wheels, the waist between.
    { SHADE, pair = { 0.36, 0.9, -0.32, 0.9, -0.36, 0.97, 0.3, 0.97 } },
    { LIGHT, pair = { -0.36, 0.86, -0.86, 0.88, -0.9, 0.97, -0.62, 0.99 }, soft = 1 },
    { LIGHT, pair = { 0.9, 0.86, 0.4, 0.86, 0.62, 0.99, 0.88, 0.98 }, soft = 1 },
    -- Stripes, under everything else.
    { STRIPE, pair = { 1, 0.08, 1, 0.22, -1, 0.22, -1, 0.08 } },
    -- The bonnet: shut lines, a scoop at the front and vents near the screen.
    { SEAM, trace = { 0.98, 0.66, 0.3, 0.78 } },
    { BLACK, across = { 0.9, 0.1, 0.89, 0.16, 0.8, 0.18, 0.8, 0.1 }, soft = 1 },
    { BLACK, pair = { 0.56, 0.32, 0.54, 0.5, 0.44, 0.5, 0.46, 0.32 } },
    { SHADE, across = { 0.74, 0.3, 0.3, 0.34 } },
    -- A thin grille right across the nose, round lamps at its ends.
    { BLACK, across = { 1.0, 0.8, 0.975, 0.84 } },
    { LAMP, pair = { 0.995, 0.6, 0.995, 0.78, 0.975, 0.78, 0.975, 0.6 }, soft = 2 },
    -- Upright glass, one long side window, a flat roof and a short rear screen.
    { GLASS, across = { 0.31, 0.1, 0.29, 0.72, 0.06, 0.66, 0.08, 0.1 } },
    { SHEEN, solo = { 0.25, 0.5, 0.26, 0.24, 0.1, 0.16, 0.1, 0.42 } },
    { GLASS, pair = { 0.26, 0.78, 0.06, 0.71, -0.36, 0.7, -0.42, 0.79 } },
    { SEAM, trace = { 0.3, 0.82, 0.3, 0.96 } },
    { LIGHT, solo = { 0.04, -0.24, 0.04, -0.6, -0.38, -0.58, -0.38, -0.24 } },
    { GLASS, across = { -0.42, 0.1, -0.42, 0.64, -0.6, 0.58, -0.62, 0.1 } },
    -- Deck lid, a lip of spoiler and the ring of lamp across the tail.
    { SEAM, trace = { -0.66, 0, -0.66, 0.7, -0.95, 0.72 } },
    { BLACK, across = { -0.94, 0.72, -0.96, 0.72 } },
    { TAIL, across = { -0.982, 0.84, -1.0, 0.8 } },
    { BLACK, pair = { 0.3, 0.96, 0.3, 1.08, 0.24, 1.08, 0.24, 0.96 } },
  },
}

-- An electric fastback: no grille, a smooth nose with slim lamps, and one sheet
-- of glass from the screen over the roof to the tail.
plans.cyber = {
  corner = 0.3, axleShift = 0,
  headlamp = { 0.9, 0.74 }, taillamp = { 0.98, 0.62 },
  outline = {
    { -1, 0.56 }, { -0.97, 0.78 }, { -0.88, 0.92 }, { -0.64, 1 }, { -0.3, 0.98 }, { 0.2, 0.96 },
    { 0.56, 0.98 }, { 0.78, 0.94 }, { 0.92, 0.82 }, { 0.98, 0.62 }, { 1, 0.3 }, { 1, 0 },
  },
  parts = {
    { SHADE, pair = { 0.34, 0.9, -0.3, 0.9, -0.36, 0.98, 0.2, 0.96 } },
    { LIGHT, pair = { -0.34, 0.86, -0.84, 0.86, -0.86, 0.92, -0.64, 0.99 }, soft = 2 },
    { LIGHT, pair = { 0.84, 0.84, 0.4, 0.86, 0.56, 0.97, 0.78, 0.93 }, soft = 2 },
    -- A plain bonnet, its lid lines curving in to the screen.
    { SEAM, trace = { 0.95, 0.5, 0.7, 0.62, 0.42, 0.72 } },
    { LIGHT, solo = { 0.86, -0.06, 0.86, -0.4, 0.46, -0.5, 0.44, -0.1 }, soft = 2 },
    -- Slim lamps on the corners, and only a slot of intake under the nose.
    { FRONT_LENS, pair = { 0.965, 0.6, 0.93, 0.76, 0.84, 0.86, 0.86, 0.78, 0.92, 0.66 }, soft = 1 },
    { BLACK, across = { 0.998, 0.24, 0.99, 0.28, 0.98, 0.06 }, soft = 1 },
    -- One glass canopy, with the side glass round it and the B pillar.
    { GLASS, across = { 0.44, 0.1, 0.41, 0.62, 0.26, 0.72, -0.3, 0.7, -0.6, 0.58, -0.76, 0.36, -0.78, 0.1 }, soft = 1 },
    { SHEEN, solo = { 0.36, 0.46, 0.37, 0.18, 0.2, 0.12, 0.18, 0.36 } },
    { SHEEN, solo = { 0.08, -0.16, 0.08, -0.5, -0.42, -0.44, -0.44, -0.16 } },
    { GLASS, pair = { 0.36, 0.78, 0.24, 0.76, -0.3, 0.74, -0.56, 0.66, -0.5, 0.76, -0.2, 0.84, 0.28, 0.84 }, soft = 1 },
    { SEAM, trace = { -0.04, 0.74, -0.04, 0.86 } },
    -- A ducktail lip, then lamps wrapped round the tail.
    { SEAM, trace = { -0.82, 0, -0.82, 0.5, -0.9, 0.72 } },
    { LIGHT, across = { -0.83, 0.06, -0.83, 0.5, -0.88, 0.5, -0.88, 0.06 } },
    { REAR_LENS, pair = { -0.985, 0.42, -0.955, 0.7, -0.9, 0.84, -0.88, 0.78, -0.935, 0.64, -0.96, 0.42 }, soft = 1 },
    { REAR_LENS, across = { -0.988, 0.42, -0.994, 0.42 } },
    { BLACK, pair = { 0.36, 0.94, 0.36, 1.06, 0.3, 1.06, 0.3, 0.94 }, soft = 1 },
    { LAMP, trace = { .978,0, .965,.48, .916,.68 }, width = 1 },
    { TAIL, trace = { -.978,0, -.96,.55, -.9,.74 }, width = 1.2 },
  },
}

-- A mid-engined hypercar: a nose that narrows to a horseshoe, a small canopy,
-- a dark C sweeping round each side behind the doors, a spine running back over
-- the engine, and one bar of lamp across the tail under a wide wing.
plans.quad_turbo = {
  corner = 0.28, axleShift = -0.2,
  headlamp = { 0.95, 0.62 }, taillamp = { 0.98, 0.7 },
  outline = {
    { -1, 0.66 }, { -0.97, 0.86 }, { -0.86, 0.97 }, { -0.62, 1 }, { -0.32, 0.98 }, { -0.04, 0.9 },
    { 0.3, 0.9 }, { 0.58, 0.94 }, { 0.8, 0.88 }, { 0.94, 0.7 }, { 1, 0.4 }, { 1, 0 },
  },
  parts = {
    { LIGHT, pair = { -0.3, 0.84, -0.62, 0.9, -0.86, 0.86, -0.84, 0.96, -0.62, 0.99, -0.32, 0.97 }, soft = 2 },
    { LIGHT, pair = { 0.32, 0.84, 0.58, 0.86, 0.82, 0.76, 0.78, 0.88, 0.58, 0.93, 0.32, 0.9 }, soft = 2 },
    -- The C: a dark hoop from the door round the side intake to the hip.
    { BLACK, pair = { 0.08, 0.9, -0.08, 0.74, -0.34, 0.74, -0.48, 0.97, -0.38, 0.98, -0.27, 0.82, -0.1, 0.82, 0.0, 0.9 }, soft = 1 },
    -- Bonnet creases from the lamps, and the horseshoe at the nose.
    { SEAM, trace = { 0.92, 0.46, 0.62, 0.58, 0.38, 0.6 } },
    { SHADE, across = { 0.96, 0.14, 0.94, 0.3, 0.6, 0.24, 0.6, 0.06 }, soft = 1 },
    { CHROME, across = { 1.0, 0.1, 0.995, 0.17, 0.975, 0.17, 0.97, 0.08 }, soft = 1 },
    -- Four lamps a side, two by two.
    { FRONT_LENS, pair = { 0.955, 0.46, 0.94, 0.58, 0.9, 0.58, 0.915, 0.46 }, soft = 1 },
    { FRONT_LENS, pair = { 0.93, 0.62, 0.9, 0.74, 0.86, 0.72, 0.89, 0.6 }, soft = 1 },
    -- A small canopy: screen, side glass, a slot of rear window.
    { GLASS, across = { 0.4, 0.08, 0.38, 0.46, 0.28, 0.64, 0.08, 0.6, 0.1, 0.08 }, soft = 1 },
    { SHEEN, solo = { 0.34, 0.42, 0.35, 0.18, 0.16, 0.12, 0.15, 0.34 } },
    { GLASS, pair = { 0.24, 0.7, 0.06, 0.64, -0.18, 0.58, -0.16, 0.68 }, soft = 1 },
    { LIGHT, solo = { 0.06, -0.1, 0.06, -0.5, -0.18, -0.46, -0.18, -0.1 } },
    { GLASS, across = { -0.22, 0.08, -0.22, 0.4, -0.3, 0.36, -0.3, 0.08 } },
    -- Engine cover vents either side of the spine.
    { BLACK, pair = { -0.36, 0.14, -0.36, 0.46, -0.4, 0.46, -0.4, 0.14 } },
    { BLACK, pair = { -0.46, 0.14, -0.46, 0.5, -0.5, 0.5, -0.5, 0.14 } },
    { BLACK, pair = { -0.56, 0.14, -0.56, 0.52, -0.6, 0.52, -0.6, 0.14 } },
    { TRIM, across = { 0.9, 0.025, 0.42, 0.025 } },
    { TRIM, across = { 0.06, 0.03, -0.76, 0.03 } },
    -- The wing on its shadow, then the bar of lamp right across the tail.
    { SHADE, across = { -0.72, 0.06, -0.72, 0.84, -0.8, 0.84, -0.8, 0.06 } },
    { TRIM, across = { -0.8, 0.86, -0.9, 0.86 } },
    { SEAM, across = { -0.84, 0.86, -0.85, 0.86 } },
    { REAR_LENS, across = { -0.975, 0.8, -0.99, 0.78 } },
    { BLACK, pair = { 0.22, 0.9, 0.22, 1.04, 0.16, 1.04, 0.16, 0.9 }, soft = 1 },
  },
}

-- A crew-cab desert truck: a long square bonnet, black flares over the wheels,
-- amber lamps along the roof, and an open bed ribbed along its floor.
plans.baja_beast = {
  corner = 0.08, axleShift = 0,
  headlamp = { 0.97, 0.78 }, taillamp = { 1, 0.8 },
  outline = {
    { -1, 0.9 }, { -0.98, 0.95 }, { -0.88, 0.95 }, { -0.86, 1 }, { -0.48, 1 }, { -0.46, 0.94 }, { 0.36, 0.94 },
    { 0.38, 1 }, { 0.8, 1 }, { 0.82, 0.95 }, { 0.97, 0.92 }, { 1, 0.8 }, { 1, 0 },
  },
  parts = {
    -- Black flares and the steps between them.
    { BLACK, pair = { 0.82, 0.94, 0.38, 0.94, 0.38, 1, 0.8, 1 } },
    { BLACK, pair = { -0.46, 0.93, -0.88, 0.93, -0.86, 1, -0.48, 1 } },
    { TRIM, pair = { 0.34, 0.95, 0.34, 0.99, -0.44, 0.99, -0.44, 0.95 } },
    -- A bonnet with a raised middle and a vent each side of it.
    { SEAM, trace = { 0.98, 0.76, 0.48, 0.8 } },
    { SHADE, pair = { 0.98, 0.3, 0.98, 0.42, 0.5, 0.42, 0.5, 0.3 } },
    { LIGHT, across = { 0.96, 0.28, 0.5, 0.26 } },
    { BLACK, pair = { 0.62, 0.48, 0.6, 0.62, 0.52, 0.62, 0.54, 0.48 } },
    -- A thin grille across the nose with three amber lamps in it.
    { BLACK, across = { 1.0, 0.76, 0.975, 0.76 } },
    { AMBER, across = { 0.995, 0.04, 0.98, 0.04 } },
    { AMBER, pair = { 0.995, 0.18, 0.995, 0.26, 0.98, 0.26, 0.98, 0.18 } },
    { FRONT_LENS, pair = { 0.998, 0.6, 0.995, 0.8, 0.975, 0.84, 0.975, 0.6 } },
    -- An upright screen, two doors of side glass and a flat roof.
    { GLASS, across = { 0.47, 0.12, 0.46, 0.8, 0.36, 0.76, 0.37, 0.12 } },
    { SHEEN, solo = { 0.45, 0.62, 0.45, 0.2, 0.38, 0.16, 0.38, 0.52 } },
    { GLASS, pair = { 0.42, 0.88, 0.35, 0.79, 0.04, 0.79, 0.04, 0.88 } },
    { GLASS, pair = { 0.0, 0.88, 0.0, 0.79, -0.22, 0.79, -0.24, 0.88 } },
    { SEAM, trace = { 0.35, 0.78, -0.24, 0.78, -0.24, 0 } },
    { LIGHT, solo = { 0.32, -0.12, 0.32, -0.6, -0.18, -0.58, -0.18, -0.12 } },
    { AMBER, across = { 0.335, 0.03, 0.32, 0.03 } },
    { AMBER, pair = { 0.335, 0.16, 0.335, 0.22, 0.32, 0.22, 0.32, 0.16 } },
    { AMBER, pair = { 0.335, 0.34, 0.335, 0.4, 0.32, 0.4, 0.32, 0.34 } },
    -- The bed: a dark floor with ribs, its rails in the paint, and the tailgate.
    { BLACK, across = { -0.29, 0.82, -0.95, 0.82 } },
    { TRIM, across = { -0.31, 0.05, -0.93, 0.05 } },
    { TRIM, pair = { -0.31, 0.24, -0.31, 0.32, -0.93, 0.32, -0.93, 0.24 } },
    { TRIM, pair = { -0.31, 0.5, -0.31, 0.58, -0.93, 0.58, -0.93, 0.5 } },
    { SEAM, across = { -0.965, 0.9, -0.975, 0.9 } },
    { REAR_LENS, pair = { -0.985, 0.72, -0.985, 0.92, -1, 0.92, -1, 0.72 } },
    { BLACK, pair = { 0.36, 0.94, 0.36, 1.1, 0.29, 1.1, 0.29, 0.94 } },
  },
}

-- A light old three-door coupe: square and slim, pop-ups lying flat in the
-- bonnet, thin black bumpers, a black lower half that shows down each flank,
-- and a long hatch glass.
plans.tofu_runner = {
  corner = 0.14, axleShift = 0,
  headlamp = { 0.86, 0.6 }, taillamp = { 1, 0.66 },
  outline = {
    { -1, 0.8 }, { -0.98, 0.93 }, { -0.9, 0.98 }, { -0.5, 1 }, { 0.5, 1 },
    { 0.86, 0.98 }, { 0.97, 0.9 }, { 1, 0.72 }, { 1, 0 },
  },
  parts = {
    -- The black lower half, seen as a band down each side.
    { BLACK, pair = { 0.9, 0.95, 0.9, 1, -0.9, 1, -0.9, 0.95 } },
    -- A black carbon bonnet over the two-tone paint, its lines, and the pop-up
    -- lids lying shut in it.
    { BLACK, across = { 0.36, 0.78, 0.97, 0.66 } },
    { SEAM, trace = { 0.97, 0.66, 0.36, 0.78 } },
    { LIGHT, solo = { 0.9, -0.06, 0.9, -0.42, 0.4, -0.5, 0.4, -0.1 } },
    { TRIM, pair = { 0.86, 0.42, 0.86, 0.72, 0.7, 0.74, 0.7, 0.42 } },
    { SEAM, trace = { 0.86, 0.42, 0.86, 0.72, 0.7, 0.74, 0.7, 0.42, 0.86, 0.42 }, width = 0.7 },
    { CHROME, trace = { 0.84, 0.42, 0.84, 0.72 }, width = 0.5 },
    -- Thin black bumpers, with the indicators at the nose corners.
    { TRIM, across = { 1.0, 0.72, 0.985, 0.76 } },
    { AMBER, pair = { 0.985, 0.74, 0.965, 0.88, 0.945, 0.86, 0.965, 0.72 } },
    -- Screen, door glass and a little quarter window.
    { GLASS, across = { 0.36, 0.12, 0.34, 0.72, 0.12, 0.64, 0.14, 0.12 } },
    { SHEEN, solo = { 0.3, 0.5, 0.31, 0.18, 0.16, 0.12, 0.16, 0.42 } },
    { GLASS, pair = { 0.32, 0.79, 0.12, 0.7, -0.22, 0.7, -0.22, 0.8 } },
    { GLASS, pair = { -0.26, 0.8, -0.26, 0.7, -0.54, 0.66, -0.62, 0.76 } },
    { SEAM, trace = { -0.24, 0.82, -0.24, 0.94 } },
    { LIGHT, solo = { 0.1, -0.12, 0.1, -0.56, -0.44, -0.52, -0.44, -0.12 } },
    -- The long hatch glass, a lip of spoiler, and the black tail panel.
    { GLASS, across = { -0.46, 0.1, -0.46, 0.6, -0.84, 0.54, -0.86, 0.1 } },
    { BLACK, across = { -0.88, 0.58, -0.9, 0.58 } },
    { TRIM, across = { -0.985, 0.8, -1.0, 0.78 } },
    { REAR_LENS, pair = { -0.985, 0.42, -0.985, 0.78, -1.0, 0.76, -1.0, 0.42 } },
    { BLACK, pair = { 0.3, 0.98, 0.3, 1.1, 0.24, 1.1, 0.24, 0.98 } },
  },
}

-- A grand prix car: no bodywork over the wheels, so the real ones show either
-- side of a narrow tub with sidepods, a long nose and a wing at each end.
plans.open_wheeler = {
  corner = 0.04,
  wheelWidth = 0.36,  -- metres, for tyres in full view
  outline = {
    { -1, 0.5 }, { -0.86, 0.5 }, { -0.84, 0.16, 0.02 }, { -0.7, 0.16 }, { -0.5, 0.32, 0.3 }, { -0.28, 0.44, 0.3 },
    { 0.0, 0.44, 0.2 }, { 0.06, 0.28 }, { 0.14, 0.2 }, { 0.4, 0.16 }, { 0.62, 0.1 }, { 0.82, 0.07 },
    { 0.84, 0.96, 0.02 }, { 0.92, 0.98, 0.06 }, { 0.98, 0.9, 0.06 }, { 1, 0.1, 0.1 }, { 1, 0 },
  },
  parts = {
    -- Suspension arms out to the wheels.
    { BLACK, trace = { 0.5, 0.14, 0.64, 0.84, 0.76, 0.1 }, width = 1.2 },
    { BLACK, trace = { -0.4, 0.36, -0.52, 0.84, -0.66, 0.17 }, width = 1.2 },
    -- Sidepod mouths and the shine along their tops.
    { BLACK, pair = { 0.05, 0.3, 0.02, 0.43, -0.02, 0.43, 0.0, 0.3 } },
    { LIGHT, pair = { -0.04, 0.38, -0.04, 0.28, -0.4, 0.24, -0.4, 0.32 }, soft = 1 },
    -- The cockpit, the driver's helmet, the halo over it and the airbox behind.
    { BLACK, across = { 0.32, 0.06, 0.3, 0.14, 0.06, 0.15, 0.0, 0.08 }, soft = 1 },
    { HELMET, across = { 0.11, 0.0, 0.11, 0.08, 0.05, 0.1, 0.02, 0.06, 0.02, 0.0 }, soft = 2 },
    { BLACK, trace = { 0.32, 0.0, 0.28, 0.12, 0.08, 0.14, 0.0, 0.1 }, width = 1 },
    { BLACK, across = { -0.06, 0.06, -0.14, 0.06 }, soft = 1 },
    { SEAM, trace = { -0.16, 0, -0.82, 0 } },
    -- Wing flaps and end plates.
    { SEAM, trace = { 0.9, 0.08, 0.88, 0.94 } },
    { BLACK, pair = { 0.84, 0.94, 0.84, 0.98, 0.98, 0.98, 0.98, 0.94 } },
    { SEAM, across = { -0.92, 0.48, -0.93, 0.48 } },
    { BLACK, pair = { -0.86, 0.46, -0.86, 0.5, -1, 0.5, -1, 0.46 } },
    { TAIL, across = { -0.83, 0.05, -0.845, 0.05 } },
  },
}

-- A junior single-seater: older and plainer than its big brother, with a
-- raised round nose, short sidepods, a one-piece front wing and a small rear one.
plans.formula_kid = {
  corner = 0.05,
  wheelWidth = 0.3,
  outline = {
    { -1, 0.4 }, { -0.88, 0.4 }, { -0.86, 0.14, 0.02 }, { -0.66, 0.16 }, { -0.46, 0.3, 0.3 }, { -0.2, 0.38, 0.3 },
    { 0.02, 0.36, 0.2 }, { 0.08, 0.22 }, { 0.4, 0.17 }, { 0.7, 0.13 }, { 0.84, 0.12, 0.05 },
    { 0.86, 0.86, 0.02 }, { 0.96, 0.86, 0.05 }, { 1, 0.14, 0.1 }, { 1, 0 },
  },
  parts = {
    { BLACK, trace = { 0.48, 0.16, 0.62, 0.84, 0.74, 0.14 }, width = 1.2 },
    { BLACK, trace = { -0.36, 0.3, -0.5, 0.84, -0.64, 0.16 }, width = 1.2 },
    { BLACK, pair = { 0.06, 0.24, 0.03, 0.35, 0.0, 0.35, 0.02, 0.24 } },
    { LIGHT, pair = { 0.0, 0.3, 0.0, 0.24, -0.34, 0.22, -0.34, 0.28 }, soft = 1 },
    -- The nose stands up off the wing, so it catches the light.
    { LIGHT, across = { 0.96, 0.04, 0.96, 0.1, 0.5, 0.12, 0.5, 0.04 }, soft = 1 },
    { BLACK, across = { 0.32, 0.06, 0.3, 0.15, 0.06, 0.16, 0.0, 0.08 }, soft = 1 },
    { HELMET, across = { 0.11, 0.0, 0.11, 0.08, 0.05, 0.1, 0.02, 0.06, 0.02, 0.0 }, soft = 2 },
    { BLACK, across = { -0.04, 0.08, -0.16, 0.08 }, soft = 2 },
    { SEAM, trace = { 0.92, 0.12, 0.92, 0.84 } },
    { BLACK, pair = { 0.86, 0.82, 0.86, 0.86, 0.96, 0.86, 0.96, 0.82 } },
    { BLACK, pair = { -0.88, 0.36, -0.88, 0.4, -1, 0.4, -1, 0.36 } },
    { TAIL, across = { -0.85, 0.05, -0.865, 0.05 } },
  },
}

-- A long-nosed grand tourer: a narrow round nose with long teardrop lamps on
-- the wing tops, a bonnet that runs half the car, a bubble cabin pushed back,
-- round hips and a tall hoop wing over a short tail.
plans.six_shooter = {
  corner = 0.35, axleShift = 0,
  headlamp = { 0.86, 0.66 }, taillamp = { 0.97, 0.64 },
  outline = {
    { -1, 0.3 }, { -0.985, 0.58 }, { -0.95, 0.78 }, { -0.86, 0.93 }, { -0.7, 1 }, { -0.5, 0.99 },
    { -0.3, 0.9 }, { 0.2, 0.88 }, { 0.4, 0.94 }, { 0.58, 0.95 }, { 0.74, 0.89 }, { 0.86, 0.77 },
    { 0.94, 0.61 }, { 0.985, 0.4 }, { 1, 0 },
  },
  parts = {
    -- Doors tucked in between round hips and front wings.
    { SHADE, pair = { 0.22, 0.82, -0.32, 0.82, -0.5, 0.9, -0.5, 0.99, -0.3, 0.9, 0.2, 0.88, 0.4, 0.94 } },
    { LIGHT, pair = { -0.38, 0.84, -0.66, 0.86, -0.86, 0.8, -0.84, 0.93, -0.7, 0.99, -0.5, 0.98 }, soft = 2 },
    { LIGHT, pair = { 0.28, 0.84, 0.54, 0.84, 0.64, 0.76, 0.68, 0.88, 0.56, 0.94, 0.36, 0.93 }, soft = 2 },
    -- The long bonnet, its shut lines running back to the foot of the screen.
    { SEAM, trace = { 0.96, 0.44, 0.7, 0.6, 0.24, 0.66 } },
    { LIGHT, solo = { 0.88, -0.06, 0.88, -0.26, 0.3, -0.36, 0.26, -0.08 }, soft = 2 },
    { SEAM, trace = { 0.84, 0.2, 0.28, 0.26 } },
    -- Long teardrop lamps along the tops of the wings, the mouth a sliver under
    -- the tip of the nose.
    { TRIM, pair = { 0.97, 0.46, 0.945, 0.64, 0.84, 0.81, 0.64, 0.87, 0.62, 0.77, 0.8, 0.6, 0.9, 0.5 }, soft = 2 },
    { FRONT_LENS, pair = { 0.958, 0.48, 0.935, 0.63, 0.84, 0.78, 0.67, 0.84, 0.66, 0.78, 0.81, 0.62, 0.9, 0.52 }, soft = 2 },
    { TRIM, pair = { 0.9, 0.6, 0.87, 0.68, 0.84, 0.66 }, soft = 1 },
    { TRIM, pair = { 0.8, 0.72, 0.76, 0.79, 0.73, 0.76 }, soft = 1 },
    { BLACK, across = { 1.0, 0.24, 0.994, 0.3, 0.98, 0.26, 0.98, 0.06 }, soft = 1 },
    -- A bubble cabin pushed well back: curved screen, side glass round a short
    -- roof, and a rear window sloping to the boot.
    { GLASS, across = { 0.21, 0.08, 0.19, 0.46, 0.13, 0.64, 0.07, 0.7, -0.07, 0.58, -0.05, 0.08 }, soft = 1 },
    { SHEEN, solo = { 0.16, 0.4, 0.17, 0.16, -0.01, 0.1, -0.03, 0.28 } },
    { GLASS, pair = { 0.05, 0.74, -0.07, 0.62, -0.34, 0.56, -0.48, 0.58, -0.42, 0.68 }, soft = 1 },
    { SEAM, trace = { -0.07, 0.6, -0.34, 0.54 } },
    { LIGHT, pair = { -0.08, 0.48, -0.08, 0.16, -0.32, 0.18, -0.32, 0.44 }, soft = 3 },
    { GLASS, across = { -0.35, 0.08, -0.34, 0.5, -0.45, 0.54, -0.55, 0.44, -0.59, 0.28, -0.6, 0.08 }, soft = 1 },
    { SHEEN, solo = { -0.38, 0.38, -0.38, 0.14, -0.52, 0.12, -0.54, 0.28 } },
    -- The boot lid, then the hoop wing standing over it from hip to hip.
    { SEAM, trace = { -0.71, 0.58, -0.95, 0.66 } },
    { SEAM, across = { -0.8, 0.06, -0.8, 0.78, -0.74, 0.9, -0.79, 0.94, -0.9, 0.84, -0.92, 0.06 }, soft = 1 },
    { SEAM, across = { -0.82, 0.06, -0.82, 0.76, -0.78, 0.86, -0.87, 0.8, -0.89, 0.06 }, soft = 1 },
    { LIGHT, across = { -0.76, 0.06, -0.76, 0.76, -0.7, 0.88, -0.75, 0.92, -0.84, 0.8, -0.85, 0.06 }, soft = 1 },
    { SEAM, trace = { -0.76, 0, -0.76, 0.76, -0.7, 0.88 }, width = 0.7 },
    -- A dark tail band with round lamps wrapping the corners.
    { BLACK, across = { -0.98, 0.06, -0.975, 0.34, -0.992, 0.34, -1.0, 0.06 } },
    { REAR_LENS, pair = { -0.99, 0.36, -0.975, 0.56, -0.95, 0.7, -0.92, 0.66, -0.945, 0.54, -0.96, 0.36 }, soft = 2 },
    { REAR_LENS, pair = { -0.94, 0.74, -0.9, 0.84, -0.87, 0.82, -0.9, 0.72 }, soft = 2 },
    { BLACK, pair = { 0.11, 0.87, 0.11, 1.0, 0.05, 1.0, 0.05, 0.87 }, soft = 1 },
  },
}

-- A rally saloon on wide flared arches: swept lamps, one big scoop in the
-- middle of the bonnet, and a tall wing on posts over the boot.
plans.boxer = {
  corner = 0.2, axleShift = 0.2,
  headlamp = { 0.96, 0.73 }, taillamp = { 0.99, 0.74 },
  outline = {
    { -1, 0.6 }, { -0.985, 0.8 }, { -0.94, 0.92 }, { -0.84, 0.96 }, { -0.78, 1 }, { -0.4, 1 },
    { -0.32, 0.94 }, { 0.34, 0.94 }, { 0.42, 1 }, { 0.74, 1 }, { 0.82, 0.96 }, { 0.92, 0.88 },
    { 0.98, 0.72 }, { 1, 0.46 }, { 1, 0 },
  },
  parts = {
    -- Arches flared out past the doors.
    { LIGHT, pair = { 0.74, 0.9, 0.44, 0.9, 0.42, 0.99, 0.74, 0.99 }, soft = 2 },
    { LIGHT, pair = { -0.42, 0.9, -0.78, 0.9, -0.78, 0.99, -0.42, 0.99 }, soft = 2 },
    { SHADE, pair = { 0.36, 0.88, -0.34, 0.88, -0.32, 0.94, 0.34, 0.94 } },
    -- Bonnet lines, and the big scoop standing up in the middle.
    { SEAM, trace = { 0.95, 0.58, 0.42, 0.72 } },
    { SEAM, across = { 0.83, 0.28, 0.8, 0.34, 0.54, 0.38, 0.5, 0.3 }, soft = 2 },
    { LIGHT, across = { 0.81, 0.26, 0.78, 0.31, 0.57, 0.34, 0.54, 0.26 }, soft = 2 },
    { BLACK, across = { 0.835, 0.27, 0.81, 0.27 }, soft = 1 },
    -- Lamps swept back like hawk's eyes, the mouth a sliver under the nose.
    { TRIM, pair = { 0.985, 0.46, 0.96, 0.74, 0.86, 0.9, 0.8, 0.84, 0.9, 0.62 }, soft = 1 },
    { FRONT_LENS, pair = { 0.975, 0.48, 0.95, 0.72, 0.86, 0.86, 0.83, 0.82, 0.91, 0.64 }, soft = 1 },
    { BLACK, across = { 0.998, 0.36, 0.982, 0.34 }, soft = 1 },
    -- Saloon glass: screen, two windows a side, rear screen.
    { GLASS, across = { 0.38, 0.12, 0.35, 0.68, 0.1, 0.6, 0.13, 0.12 }, soft = 1 },
    { SHEEN, solo = { 0.31, 0.48, 0.33, 0.16, 0.16, 0.1, 0.14, 0.38 } },
    { GLASS, pair = { 0.31, 0.76, 0.1, 0.65, -0.14, 0.64, -0.14, 0.78 }, soft = 1 },
    { GLASS, pair = { -0.18, 0.78, -0.18, 0.64, -0.38, 0.6, -0.44, 0.72 }, soft = 1 },
    { SEAM, trace = { -0.16, 0.8, -0.16, 0.94 } },
    { SEAM, trace = { 0.3, 0.8, 0.3, 0.94 } },
    { LIGHT, solo = { 0.08, -0.1, 0.08, -0.44, -0.36, -0.42, -0.36, -0.1 } },
    { GLASS, across = { -0.4, 0.12, -0.4, 0.58, -0.58, 0.54, -0.61, 0.12 }, soft = 1 },
    { SHEEN, solo = { -0.43, 0.44, -0.43, 0.14, -0.56, 0.14, -0.57, 0.36 } },
    -- The boot lid, then the wing on its posts, end plates and its shadow.
    { SEAM, trace = { -0.64, 0.66, -0.96, 0.72 } },
    { SEAM, across = { -0.68, 0.14, -0.68, 0.86, -0.78, 0.86, -0.78, 0.14 }, soft = 1 },
    { SEAM, across = { -0.77, 0.06, -0.77, 0.9, -0.91, 0.9, -0.91, 0.06 } },
    { LIGHT, across = { -0.78, 0.06, -0.78, 0.88, -0.89, 0.88, -0.89, 0.06 } },
    { SEAM, trace = { -0.78, 0, -0.78, 0.88 }, width = 0.8 },
    { TRIM, pair = { -0.76, 0.88, -0.76, 0.95, -0.92, 0.95, -0.92, 0.88 } },
    -- Lamps wrapping the tail corners.
    { REAR_LENS, pair = { -0.985, 0.5, -0.97, 0.76, -0.93, 0.9, -0.9, 0.86, -0.945, 0.74, -0.96, 0.5 }, soft = 1 },
    { BLACK, pair = { 0.3, 0.93, 0.3, 1.05, 0.24, 1.05, 0.24, 0.93 }, soft = 1 },
  },
}

-- A squared-off two-box hatch: a short bonnet, slim lamps across the nose
-- joined by a red line through the grille, a long roof and a thick back pillar.
plans.tartan = {
  corner = 0.25, axleShift = 0.23,
  headlamp = { 0.95, 0.68 }, taillamp = { 0.98, 0.72 },
  outline = {
    { -1, 0.7 }, { -0.99, 0.86 }, { -0.95, 0.94 }, { -0.86, 0.98 }, { -0.5, 1 }, { 0.3, 0.99 },
    { 0.6, 0.98 }, { 0.82, 0.94 }, { 0.94, 0.86 }, { 0.99, 0.7 }, { 1, 0.4 }, { 1, 0 },
  },
  parts = {
    { SHADE, pair = { 0.42, 0.9, -0.62, 0.9, -0.62, 0.99, 0.42, 0.99 } },
    -- A short bonnet with two pressed lines.
    { SEAM, trace = { 0.95, 0.6, 0.5, 0.74 } },
    { SEAM, trace = { 0.94, 0.24, 0.52, 0.3 } },
    { LIGHT, solo = { 0.88, -0.06, 0.88, -0.4, 0.52, -0.5, 0.52, -0.1 }, soft = 2 },
    -- Slim lamps across the nose, the grille between them, and the red line
    -- running through it from lamp to lamp.
    { TRIM, pair = { 0.99, 0.46, 0.985, 0.8, 0.95, 0.86, 0.93, 0.8, 0.955, 0.46 }, soft = 1 },
    { FRONT_LENS, pair = { 0.985, 0.5, 0.978, 0.78, 0.95, 0.82, 0.94, 0.78, 0.958, 0.5 }, soft = 1 },
    { BLACK, across = { 0.998, 0.46, 0.97, 0.46 } },
    { TAIL, across = { 0.976, 0.5, 0.966, 0.5 } },
    -- Screen, two windows a side, the thick back pillar, a roof spoiler and the
    -- small hatch glass under it.
    { GLASS, across = { 0.44, 0.12, 0.41, 0.72, 0.2, 0.66, 0.22, 0.12 }, soft = 1 },
    { SHEEN, solo = { 0.37, 0.5, 0.38, 0.16, 0.24, 0.1, 0.22, 0.4 } },
    { GLASS, pair = { 0.38, 0.82, 0.18, 0.72, -0.18, 0.72, -0.18, 0.84 }, soft = 1 },
    { GLASS, pair = { -0.22, 0.84, -0.22, 0.72, -0.46, 0.72, -0.5, 0.8 }, soft = 1 },
    { SEAM, trace = { -0.2, 0.86, -0.2, 0.99 } },
    { SEAM, trace = { 0.4, 0.86, 0.4, 0.99 } },
    { SEAM, trace = { 0.2, 0.7, -0.66, 0.7 } },
    { LIGHT, solo = { 0.14, -0.1, 0.14, -0.52, -0.6, -0.5, -0.6, -0.1 } },
    { BLACK, across = { -0.66, 0.66, -0.71, 0.66 } },
    { GLASS, across = { -0.72, 0.1, -0.72, 0.6, -0.9, 0.54, -0.91, 0.1 }, soft = 1 },
    -- Lamps wrapping the tail corners.
    { REAR_LENS, pair = { -0.992, 0.52, -0.982, 0.84, -0.93, 0.95, -0.92, 0.86, -0.955, 0.52 }, soft = 1 },
    { BLACK, pair = { 0.42, 0.97, 0.42, 1.09, 0.36, 1.09, 0.36, 0.97 }, soft = 1 },
  },
}

-- A mid-engined coupe all in sharp creases: the cabin pushed forward, big
-- intakes cut in ahead of the hips, the engine under glass, and a wide tail.
plans.screamer = {
  corner = 0.08, axleShift = -0.3,
  headlamp = { 0.88, 0.72 }, taillamp = { 0.98, 0.7 },
  outline = {
    { -1, 0.62 }, { -0.98, 0.84 }, { -0.9, 0.96 }, { -0.78, 1 }, { -0.42, 1 }, { -0.3, 0.94 },
    { 0.2, 0.9 }, { 0.36, 0.94 }, { 0.72, 0.95 }, { 0.9, 0.84 }, { 0.97, 0.68 }, { 1, 0.44 }, { 1, 0 },
  },
  parts = {
    -- Flanks that fall in to the intakes, and the hips standing out behind.
    { SHADE, pair = { 0.34, 0.86, -0.1, 0.82, -0.3, 0.94, 0.2, 0.9 } },
    { LIGHT, pair = { -0.42, 0.86, -0.82, 0.88, -0.84, 0.97, -0.42, 0.99 }, soft = 1 },
    { BLACK, pair = { -0.08, 0.86, -0.36, 0.98, -0.4, 0.88, -0.12, 0.82 }, soft = 1 },
    { TRIM, pair = { -0.14, 0.86, -0.34, 0.95, -0.36, 0.9, -0.16, 0.84 } },
    -- A short sharp nose: creased lid, a vent, and lamps swept back like blades.
    { SEAM, trace = { 0.97, 0.56, 0.72, 0.66, 0.44, 0.7 } },
    { SEAM, trace = { 0.96, 0.22, 0.46, 0.3 } },
    { BLACK, across = { 0.8, 0.26, 0.76, 0.3, 0.68, 0.3, 0.7, 0.22 } },
    { TRIM, pair = { 0.985, 0.5, 0.95, 0.72, 0.84, 0.9, 0.8, 0.84, 0.9, 0.62 } },
    { FRONT_LENS, pair = { 0.975, 0.52, 0.94, 0.7, 0.85, 0.86, 0.83, 0.83, 0.91, 0.64 } },
    { BLACK, across = { 0.998, 0.4, 0.985, 0.4 } },
    -- The cabin sits forward: screen, a short roof, side glass, and a slot of
    -- rear window before the engine.
    { GLASS, across = { 0.42, 0.08, 0.39, 0.56, 0.3, 0.68, 0.16, 0.72, 0.14, 0.08 }, soft = 1 },
    { SHEEN, solo = { 0.36, 0.42, 0.37, 0.16, 0.2, 0.1, 0.18, 0.32 } },
    { GLASS, pair = { 0.28, 0.76, 0.14, 0.74, -0.14, 0.68, -0.22, 0.74, -0.06, 0.8 }, soft = 1 },
    { SEAM, trace = { 0.14, 0.72, -0.16, 0.64 } },
    { LIGHT, solo = { 0.12, -0.08, 0.12, -0.5, -0.14, -0.48, -0.14, -0.08 } },
    { GLASS, across = { -0.17, 0.08, -0.17, 0.44, -0.23, 0.44, -0.23, 0.08 } },
    -- Buttresses each side of the engine glass, the V8 under it.
    { SHADE, pair = { -0.24, 0.5, -0.24, 0.66, -0.7, 0.6, -0.68, 0.46 } },
    { GLASS, across = { -0.28, 0.08, -0.28, 0.44, -0.62, 0.4, -0.64, 0.08 }, soft = 1 },
    { TRIM, across = { -0.34, 0.2, -0.58, 0.2 }, soft = 1 },
    { TRIM, pair = { -0.34, 0.26, -0.34, 0.36, -0.58, 0.34, -0.58, 0.26 } },
    { SHEEN, solo = { -0.3, 0.4, -0.3, 0.3, -0.6, 0.28, -0.6, 0.36 } },
    -- The deck lid, a lip of spoiler, and blade lamps across the tail corners.
    { SEAM, trace = { -0.7, 0, -0.7, 0.7, -0.96, 0.8 } },
    { SEAM, across = { -0.88, 0.06, -0.88, 0.84, -0.92, 0.84, -0.92, 0.06 } },
    { LIGHT, across = { -0.885, 0.06, -0.885, 0.82, -0.915, 0.82, -0.915, 0.06 } },
    { REAR_LENS, pair = { -0.995, 0.5, -0.985, 0.8, -0.92, 0.95, -0.9, 0.9, -0.955, 0.76, -0.975, 0.5 } },
    { BLACK, across = { -0.985, 0.06, -0.985, 0.2, -1, 0.2, -1, 0.06 } },
    { BLACK, pair = { 0.32, 0.92, 0.32, 1.04, 0.26, 1.04, 0.26, 0.92 }, soft = 1 },
  },
}

-- A boxy little hatch blown out over a mid-engined rally frame: square flares,
-- square lamps, a scoop on the roof, louvres where the back window was, and
-- racing stripes in three colours down both sides.
plans.killer_b = {
  corner = 0.12, axleShift = -0.24,
  headlamp = { 0.97, 0.66 }, taillamp = { 0.99, 0.72 },
  outline = {
    { -1, 0.72 }, { -0.98, 0.88 }, { -0.92, 0.92 }, { -0.86, 1 }, { -0.38, 1 }, { -0.32, 0.92 },
    { 0.36, 0.92 }, { 0.42, 1 }, { 0.82, 1 }, { 0.88, 0.92 }, { 0.98, 0.86 }, { 1, 0.6 }, { 1, 0 },
  },
  parts = {
    -- Flares bolted on past the doors.
    { LIGHT, pair = { 0.82, 0.92, 0.42, 0.92, 0.42, 0.99, 0.82, 0.99 } },
    { LIGHT, pair = { -0.38, 0.92, -0.86, 0.92, -0.86, 0.99, -0.38, 0.99 } },
    { SHADE, pair = { 0.36, 0.86, -0.32, 0.86, -0.32, 0.92, 0.36, 0.92 } },
    -- The stripes, nose to tail; the glass goes over them.
    { RED, pair = { 0.99, 0.5, 0.99, 0.56, -0.99, 0.56, -0.99, 0.5 } },
    { SKY, pair = { 0.99, 0.56, 0.99, 0.63, -0.99, 0.63, -0.99, 0.56 } },
    { NAVY, pair = { 0.99, 0.63, 0.99, 0.7, -0.99, 0.7, -0.99, 0.63 } },
    -- Vents in the bonnet, square lamps and a grille across the nose.
    { BLACK, pair = { 0.78, 0.14, 0.76, 0.42, 0.72, 0.42, 0.74, 0.14 } },
    { BLACK, pair = { 0.7, 0.14, 0.68, 0.42, 0.64, 0.42, 0.66, 0.14 } },
    { BLACK, across = { 1.0, 0.46, 0.975, 0.46 } },
    { LAMP, pair = { 1.0, 0.5, 1.0, 0.84, 0.975, 0.84, 0.975, 0.5 } },
    { TRIM, pair = { 1.0, 0.66, 1.0, 0.68, 0.975, 0.68, 0.975, 0.66 } },
    -- Upright screen, side glass and a roof scoop feeding the engine.
    { GLASS, across = { 0.42, 0.12, 0.4, 0.76, 0.2, 0.72, 0.22, 0.12 }, soft = 1 },
    { SHEEN, solo = { 0.38, 0.56, 0.39, 0.16, 0.25, 0.1, 0.24, 0.44 } },
    { GLASS, pair = { 0.38, 0.84, 0.2, 0.78, -0.12, 0.78, -0.12, 0.86 } },
    { GLASS, pair = { -0.16, 0.86, -0.16, 0.78, -0.36, 0.76, -0.4, 0.84 } },
    { SEAM, trace = { -0.14, 0.88, -0.14, 0.92 } },
    { SEAM, across = { 0.08, 0.26, -0.24, 0.3 }, soft = 1 },
    { LIGHT, across = { 0.06, 0.22, -0.22, 0.26 }, soft = 1 },
    { BLACK, across = { 0.08, 0.2, 0.04, 0.2 } },
    -- A spoiler off the end of the roof, then louvres over the engine.
    { BLACK, across = { -0.4, 0.74, -0.45, 0.74 } },
    { BLACK, across = { -0.52, 0.46, -0.55, 0.46 } },
    { BLACK, across = { -0.6, 0.46, -0.63, 0.46 } },
    { BLACK, across = { -0.68, 0.46, -0.71, 0.46 } },
    { BLACK, across = { -0.76, 0.46, -0.79, 0.46 } },
    -- Square lamps at the tail corners.
    { TAIL, pair = { -0.985, 0.54, -0.985, 0.86, -1, 0.86, -1, 0.54 } },
    { BLACK, pair = { 0.38, 0.9, 0.38, 1.02, 0.32, 1.02, 0.32, 0.9 } },
  },
}

-- A short off-roader with its corners rounded off: a bonnet set down between
-- raised wings with a sight on each, round lamps ringed in the grille, black
-- flares, a hardtop in panels with rounded edges and the spare on the back door.
plans.buckaroo = {
  corner = 0.22, axleShift = 0.2,
  headlamp = { 0.97, 0.68 }, taillamp = { 0.99, 0.78 },
  outline = {
    { -1, 0.74 }, { -0.99, 0.86 }, { -0.95, 0.91 }, { -0.86, 0.92 }, { -0.82, 0.99, 0.12 }, { -0.32, 0.99, 0.12 },
    { -0.28, 0.92 }, { 0.36, 0.92 }, { 0.4, 0.99, 0.12 }, { 0.84, 0.99, 0.12 }, { 0.88, 0.93 }, { 0.95, 0.9 },
    { 0.99, 0.82 }, { 1, 0.62 }, { 1, 0 },
  },
  parts = {
    -- Black flares round the wheels, rounded at their ends.
    { BLACK, pair = { 0.86, 0.92, 0.84, 0.99, 0.4, 0.99, 0.38, 0.92, 0.42, 0.9, 0.82, 0.9 }, soft = 2 },
    { BLACK, pair = { -0.3, 0.92, -0.32, 0.99, -0.82, 0.99, -0.84, 0.92, -0.8, 0.9, -0.34, 0.9 }, soft = 2 },
    { SHADE, pair = { 0.36, 0.88, -0.28, 0.88, -0.28, 0.92, 0.36, 0.92 } },
    -- The bonnet sits down between raised wings, with a ridge each side of its
    -- middle, and a sight on each wing top.
    { LIGHT, pair = { 0.97, 0.76, 0.97, 0.9, 0.5, 0.9, 0.5, 0.78 }, soft = 1 },
    { SEAM, trace = { 0.97, 0.74, 0.5, 0.77 } },
    { SEAM, trace = { 0.96, 0.32, 0.52, 0.36 } },
    { LIGHT, pair = { 0.96, 0.36, 0.96, 0.42, 0.52, 0.42, 0.52, 0.36 }, soft = 1 },
    { TRIM, pair = { 0.92, 0.8, 0.91, 0.86, 0.85, 0.86, 0.85, 0.8 }, soft = 2 },
    -- The grille across the nose, a round lamp ringed at each end.
    { BLACK, across = { 0.998, 0.6, 0.99, 0.74, 0.972, 0.74, 0.975, 0.6 }, soft = 1 },
    { TRIM, pair = { 1.0, 0.54, 0.996, 0.84, 0.95, 0.84, 0.955, 0.54 }, soft = 4 },
    { FRONT_LENS, pair = { 0.995, 0.58, 0.992, 0.8, 0.958, 0.8, 0.962, 0.58 }, soft = 4 },
    { TRIM, across = { 0.994, 0.12, 0.982, 0.12 } },
    -- An upright screen, then the hardtop, its edges rounded, with a door's
    -- glass and a long window behind it each side.
    { GLASS, across = { 0.47, 0.12, 0.47, 0.76, 0.38, 0.74, 0.38, 0.12 }, soft = 1 },
    { SHEEN, solo = { 0.45, 0.6, 0.45, 0.2, 0.39, 0.16, 0.39, 0.5 } },
    { SEAM, trace = { 0.36, 0, 0.36, 0.7, 0.3, 0.78, -0.8, 0.78, -0.86, 0.7, -0.86, 0 }, width = 0.8 },
    { SEAM, trace = { 0.06, 0, 0.06, 0.78 } },
    { SEAM, trace = { -0.28, 0, -0.28, 0.78 } },
    { SEAM, trace = { 0.36, 0, -0.86, 0 } },
    { LIGHT, across = { 0.3, 0.1, 0.3, 0.62, -0.8, 0.62, -0.8, 0.1 }, soft = 1 },
    { GLASS, pair = { 0.4, 0.86, 0.34, 0.8, 0.02, 0.8, 0.02, 0.87 }, soft = 1 },
    { GLASS, pair = { -0.02, 0.87, -0.02, 0.8, -0.78, 0.8, -0.82, 0.86 }, soft = 1 },
    -- Lamps up the tail corners and the round spare on the back door.
    { REAR_LENS, pair = { -0.975, 0.6, -0.97, 0.84, -0.99, 0.84, -0.995, 0.6 }, soft = 1 },
    { BLACK, across = { -0.97, 0.44, -1.12, 0.44 }, soft = 5 },
    { TRIM, across = { -1.0, 0.2, -1.09, 0.2 }, soft = 3 },
    { BLACK, pair = { 0.42, 0.94, 0.42, 1.1, 0.35, 1.1, 0.35, 0.94 }, soft = 1 },
  },
}

-- An electric hatch in soft-cornered slabs: a clamshell bonnet wrapping a
-- rounded nose, pixel lamps in a dark band at each end, a crease running down
-- the doors, a glass roof and a spoiler curling off it.
plans.zapper = {
  corner = 0.2, axleShift = 0.07,
  headlamp = { 0.96, 0.66 }, taillamp = { 0.97, 0.6 },
  outline = {
    { -1, 0.58 }, { -0.99, 0.76 }, { -0.96, 0.87 }, { -0.9, 0.94 }, { -0.8, 0.98 }, { -0.62, 1 },
    { -0.44, 0.98 }, { -0.2, 0.95 }, { 0.3, 0.95 }, { 0.5, 0.99 }, { 0.7, 0.99 }, { 0.84, 0.95 },
    { 0.94, 0.88 }, { 0.99, 0.76 }, { 1, 0.5 }, { 1, 0 },
  },
  parts = {
    -- Black arches round the wheels, and the crease falling down the doors.
    { BLACK, pair = { 0.8, 0.96, 0.7, 0.99, 0.5, 0.99, 0.42, 0.96, 0.46, 0.94, 0.52, 0.96, 0.7, 0.96, 0.77, 0.94 }, soft = 2 },
    { BLACK, pair = { -0.44, 0.95, -0.62, 0.99, -0.8, 0.97, -0.86, 0.93, -0.8, 0.94, -0.62, 0.96, -0.47, 0.93 }, soft = 2 },
    { SHADE, pair = { 0.36, 0.92, -0.06, 0.88, -0.44, 0.95, -0.2, 0.95, 0.3, 0.95 } },
    { SEAM, trace = { 0.36, 0.93, -0.06, 0.88, -0.42, 0.94 } },
    -- The clamshell's shut line, over the wing tops and round the nose.
    { SEAM, trace = { 0.97, 0.62, 0.92, 0.78, 0.8, 0.86, 0.52, 0.89 } },
    { LIGHT, solo = { 0.9, -0.06, 0.88, -0.52, 0.56, -0.6, 0.54, -0.08 }, soft = 3 },
    -- Pixel lamps in a dark band along the nose, the red line at the lip.
    { BLACK, pair = { 0.998, 0.46, 0.993, 0.72, 0.975, 0.84, 0.93, 0.84, 0.945, 0.72, 0.95, 0.46 } },
    { LAMP, pair = { 0.99, 0.5, 0.99, 0.6, 0.97, 0.6, 0.97, 0.5 } },
    { LAMP, pair = { 0.986, 0.64, 0.982, 0.74, 0.962, 0.74, 0.966, 0.64 } },
    { LAMP, pair = { 0.962, 0.5, 0.962, 0.6, 0.952, 0.6, 0.952, 0.5 } },
    { LAMP, pair = { 0.958, 0.64, 0.955, 0.74, 0.944, 0.74, 0.946, 0.64 } },
    { RED, across = { 1.0, 0.4, 0.996, 0.4 }, soft = 1 },
    -- A raked, curved screen, the side glass sweeping down at the back, and a
    -- glass roof in two panels.
    { GLASS, across = { 0.5, 0.1, 0.48, 0.6, 0.42, 0.74, 0.28, 0.77, 0.25, 0.1 }, soft = 1 },
    { SHEEN, solo = { 0.44, 0.48, 0.45, 0.16, 0.3, 0.1, 0.29, 0.38 } },
    { GLASS, pair = { 0.42, 0.86, 0.25, 0.81, -0.2, 0.8, -0.2, 0.89 }, soft = 1 },
    { GLASS, pair = { -0.24, 0.89, -0.24, 0.8, -0.58, 0.75, -0.68, 0.8 }, soft = 1 },
    { GLASS, across = { 0.21, 0.1, 0.2, 0.62, -0.58, 0.6, -0.6, 0.1 }, soft = 1 },
    { SEAM, across = { -0.18, 0.6, -0.21, 0.6 } },
    { SHEEN, solo = { 0.14, -0.1, 0.14, -0.46, -0.12, -0.44, -0.12, -0.1 }, soft = 2 },
    -- The spoiler curling off the roof, the tailgate glass under it.
    { TRIM, across = { -0.63, 0.1, -0.63, 0.66, -0.68, 0.74, -0.73, 0.7, -0.72, 0.1 }, soft = 2 },
    { GLASS, across = { -0.75, 0.1, -0.75, 0.54, -0.85, 0.5, -0.88, 0.1 }, soft = 2 },
    -- Pixel lamps in a dark band round the tail.
    { BLACK, across = { -0.975, 0.06, -0.97, 0.6, -0.94, 0.8, -0.95, 0.86, -0.985, 0.7, -0.995, 0.06 }, soft = 1 },
    { TAIL, across = { -0.98, 0.08, -0.99, 0.08 } },
    { TAIL, pair = { -0.98, 0.18, -0.978, 0.32, -0.99, 0.32, -0.992, 0.18 } },
    { TAIL, pair = { -0.976, 0.42, -0.97, 0.56, -0.985, 0.56, -0.99, 0.42 } },
    { TAIL, pair = { -0.962, 0.66, -0.95, 0.78, -0.962, 0.8, -0.976, 0.66 } },
    { BLACK, pair = { 0.44, 0.93, 0.44, 1.05, 0.38, 1.05, 0.38, 0.93 }, soft = 1 },
  },
}

-- A big square-shouldered coupe that looks built for a fight: wide angular
-- lamps across the corners of a blunt nose over a deep mouth and a carbon lip,
-- vents behind the front wheels, a long flat bonnet, flared square
-- arches, a tall carbon wing on posts, and four round lamps across the tail.
plans.kaiju = {
  corner = 0.14, axleShift = 0.1,
  headlamp = { 0.96, 0.69 }, taillamp = { 0.99, 0.6 },
  outline = {
    { -1, 0.66 }, { -0.99, 0.84 }, { -0.95, 0.94 }, { -0.86, 0.98 }, { -0.78, 1 }, { -0.42, 1 },
    { -0.36, 0.95 }, { 0.3, 0.95 }, { 0.36, 1 }, { 0.76, 1 }, { 0.86, 0.97 }, { 0.95, 0.9 },
    { 0.99, 0.78 }, { 1, 0.5 }, { 1, 0 },
  },
  parts = {
    -- Square arches flared out past the doors, the sill dark between them.
    { LIGHT, pair = { 0.76, 0.9, 0.38, 0.9, 0.36, 0.99, 0.76, 0.99 } },
    { LIGHT, pair = { -0.44, 0.9, -0.78, 0.9, -0.8, 0.99, -0.44, 0.99 } },
    { SHADE, pair = { 0.3, 0.88, -0.38, 0.88, -0.36, 0.95, 0.3, 0.95 } },
    { SEAM, trace = { 0.3, 0.88, -0.38, 0.88 } },
    -- Vents cut into the front wings behind the wheels.
    { BLACK, pair = { 0.36, 0.84, 0.39, 0.95, 0.35, 0.95, 0.32, 0.84 } },
    { BLACK, pair = { 0.3, 0.84, 0.33, 0.95, 0.29, 0.95, 0.26, 0.84 } },
    -- The long flat bonnet: shut lines to the screen and a power bulge.
    { SEAM, trace = { 0.93, 0.62, 0.44, 0.72 } },
    { LIGHT, solo = { 0.88, -0.06, 0.88, -0.44, 0.46, -0.52, 0.44, -0.08 }, soft = 2 },
    -- A blunt nose: wide angular lamps across its corners, a deep mouth between
    -- them and a carbon lip sticking out under it.
    { CARBON, across = { 1.012, 0.04, 1.012, 0.86, 1.0, 0.9, 0.99, 0.04 } },
    { BLACK, across = { 1.0, 0.04, 1.0, 0.5, 0.982, 0.48, 0.975, 0.04 } },
    -- One long clear lamp across each side of the nose: an oval projector
    -- inboard, a reflector beside it, and amber wrapping round the corner. A
    -- small amber lamp sits low in the bumper below.
    { TRIM, pair = { 0.998, 0.4, 0.99, 0.84, 0.95, 0.94, 0.88, 0.92, 0.9, 0.8, 0.905, 0.4 } },
    { CHROME, pair = { 0.99, 0.43, 0.982, 0.82, 0.945, 0.9, 0.9, 0.88, 0.915, 0.43 } },
    { FRONT_LENS, pair = { 0.982, 0.45, 0.978, 0.6, 0.925, 0.6, 0.928, 0.45 }, soft = 3 },
    { FRONT_LENS, pair = { 0.976, 0.63, 0.97, 0.76, 0.918, 0.76, 0.922, 0.63 } },
    { AMBER, pair = { 0.968, 0.79, 0.945, 0.88, 0.905, 0.86, 0.915, 0.79 }, soft = 1 },
    { AMBER, pair = { 1.006, 0.5, 1.006, 0.62, 0.999, 0.62, 0.999, 0.5 } },
    -- Coupe glass: a wide screen, one long window a side, a steep rear screen.
    { GLASS, across = { 0.36, 0.1, 0.33, 0.66, 0.1, 0.62, 0.12, 0.1 }, soft = 1 },
    { SHEEN, solo = { 0.29, 0.48, 0.31, 0.16, 0.15, 0.1, 0.13, 0.38 } },
    { GLASS, pair = { 0.3, 0.8, 0.1, 0.66, -0.3, 0.6, -0.42, 0.62, -0.38, 0.8 }, soft = 1 },
    { SEAM, trace = { 0.08, 0.64, -0.3, 0.58 } },
    { SEAM, trace = { -0.06, 0.84, -0.06, 0.95 } },
    { LIGHT, solo = { 0.06, -0.1, 0.06, -0.48, -0.34, -0.46, -0.34, -0.1 } },
    { GLASS, across = { -0.37, 0.1, -0.37, 0.58, -0.52, 0.54, -0.55, 0.1 }, soft = 1 },
    { SHEEN, solo = { -0.4, 0.44, -0.4, 0.14, -0.5, 0.14, -0.51, 0.36 } },
    -- The boot lid under a tall carbon wing on posts, end plates and its shadow.
    { SEAM, trace = { -0.6, 0.7, -0.96, 0.76 } },
    { SEAM, across = { -0.7, 0.06, -0.7, 0.9, -0.84, 0.9, -0.84, 0.06 }, soft = 1 },
    { TRIM, pair = { -0.72, 0.3, -0.72, 0.36, -0.8, 0.36, -0.8, 0.3 } },
    { CARBON, across = { -0.76, 0.06, -0.76, 0.92, -0.88, 0.92, -0.88, 0.06 } },
    { WEAVE, across = { -0.77, 0.06, -0.77, 0.9, -0.8, 0.9, -0.8, 0.06 } },
    { LIGHT, across = { -0.76, 0.06, -0.76, 0.92, -0.765, 0.92, -0.765, 0.06 } },
    { BLACK, pair = { -0.74, 0.92, -0.74, 0.97, -0.9, 0.97, -0.9, 0.92 } },
    -- Four round lamps across the tail, over a dark band.
    { BLACK, across = { -0.9, 0.04, -0.9, 0.86, -0.97, 0.94, -0.995, 0.86, -1.0, 0.04 }, soft = 1 },
    { REAR_LENS, pair = { -0.91, 0.24, -0.91, 0.46, -0.985, 0.46, -0.985, 0.24 }, soft = 3 },
    { REAR_LENS, pair = { -0.91, 0.56, -0.91, 0.78, -0.975, 0.78, -0.98, 0.56 }, soft = 3 },
    { BLACK, pair = { 0.26, 0.94, 0.26, 1.06, 0.2, 1.06, 0.2, 0.94 }, soft = 1 },
  },
}

-- A short wide coupe shaped like a wedge from above: a slant nose with a wide
-- mouth and short trapezoid lamps at its corners, a bulge down the bonnet, a
-- triangular glasshouse whose roof arches straight into a long glass hatch, fat
-- hips that make it widest at the back, and a short square-cut tail with long
-- lamps climbing up its corners.
plans.zigzag = {
  corner = 0.3, axleShift = 0.05,
  headlamp = { 0.89, 0.67 }, taillamp = { 0.94, 0.76 },
  outline = {
    { -1, 0.5 }, { -0.985, 0.7 }, { -0.94, 0.84 }, { -0.86, 0.94 }, { -0.74, 0.99 }, { -0.58, 1 },
    { -0.44, 0.97 }, { -0.3, 0.9 }, { 0.12, 0.87 }, { 0.32, 0.92 }, { 0.62, 0.94 }, { 0.82, 0.9 },
    { 0.93, 0.78 }, { 0.98, 0.6 }, { 1, 0.4 }, { 1, 0 },
  },
  parts = {
    -- Fat hips stand out past the doors; the front wings are slimmer.
    { SHADE, pair = { 0.18, 0.8, -0.3, 0.8, -0.46, 0.92, -0.46, 0.98, -0.3, 0.9, 0.12, 0.87, 0.32, 0.9 } },
    { LIGHT, pair = { -0.34, 0.84, -0.66, 0.9, -0.88, 0.86, -0.86, 0.97, -0.66, 0.99, -0.46, 0.97 }, soft = 2 },
    { LIGHT, pair = { 0.3, 0.82, 0.6, 0.84, 0.74, 0.78, 0.78, 0.85, 0.6, 0.9, 0.34, 0.89 }, soft = 2 },
    -- Vertical door handles.
    { BLACK, pair = { 0.06, 0.84, 0.06, 0.87, 0.02, 0.87, 0.02, 0.84 } },
    -- The bonnet: shut lines over the wings and a bulge down the middle.
    { SEAM, trace = { 0.97, 0.46, 0.7, 0.6, 0.3, 0.64 } },
    { LIGHT, across = { 0.9, 0.14, 0.86, 0.22, 0.36, 0.26, 0.32, 0.14 }, soft = 3 },
    { SEAM, trace = { 0.88, 0.22, 0.36, 0.26 } },
    -- Short trapezoid lamps slanting back from the corners of the nose, a wide
    -- mouth between them.
    { TRIM, pair = { 0.995, 0.4, 0.96, 0.7, 0.84, 0.84, 0.8, 0.76, 0.9, 0.4 }, soft = 1 },
    { FRONT_LENS, pair = { 0.985, 0.43, 0.952, 0.68, 0.85, 0.8, 0.82, 0.75, 0.912, 0.43 }, soft = 1 },
    { BLACK, across = { 1.0, 0.36, 0.992, 0.4, 0.97, 0.38, 0.97, 0.04 }, soft = 1 },
    -- A triangular glasshouse: a wide screen, side glass narrowing to a point,
    -- and the roof arching straight into a long glass hatch over a short deck.
    { GLASS, across = { 0.28, 0.08, 0.26, 0.5, 0.18, 0.66, 0.1, 0.7, -0.04, 0.58, -0.02, 0.08 }, soft = 1 },
    { SHEEN, solo = { 0.22, 0.42, 0.23, 0.16, 0.04, 0.1, 0.02, 0.3 } },
    { GLASS, pair = { 0.08, 0.74, -0.04, 0.62, -0.32, 0.54, -0.56, 0.52, -0.42, 0.66 }, soft = 1 },
    { SEAM, trace = { -0.04, 0.6, -0.4, 0.5 } },
    { LIGHT, pair = { -0.05, 0.5, -0.05, 0.14, -0.3, 0.14, -0.3, 0.44 }, soft = 3 },
    { GLASS, across = { -0.33, 0.08, -0.32, 0.48, -0.48, 0.5, -0.66, 0.44, -0.72, 0.36, -0.73, 0.08 }, soft = 1 },
    { SHEEN, solo = { -0.36, 0.36, -0.36, 0.12, -0.62, 0.12, -0.64, 0.26 } },
    -- A lip spoiler on the end of the hatch, then a short rounded deck.
    { SEAM, across = { -0.75, 0.06, -0.75, 0.46, -0.8, 0.5, -0.81, 0.06 }, soft = 1 },
    { LIGHT, across = { -0.74, 0.06, -0.74, 0.44, -0.77, 0.47, -0.78, 0.06 }, soft = 1 },
    { SEAM, trace = { -0.84, 0.56, -0.95, 0.54 } },
    -- Long lamps wrapping each tail corner, a dark band between them.
    { BLACK, across = { -0.985, 0.04, -0.982, 0.46, -0.997, 0.46, -1.0, 0.04 } },
    { REAR_LENS, pair = { -0.995, 0.48, -0.982, 0.68, -0.94, 0.82, -0.86, 0.92, -0.82, 0.88, -0.89, 0.8, -0.93, 0.68, -0.95, 0.48 }, soft = 1 },
    { BLACK, pair = { 0.14, 0.86, 0.14, 0.99, 0.08, 0.99, 0.08, 0.86 }, soft = 1 },
  },
}

for _, plan in pairs(plans) do
  for _, part in ipairs(plan.parts) do
    part.lens = part[1] == FRONT_LENS or part[1] == REAR_LENS
  end
end

return plans
