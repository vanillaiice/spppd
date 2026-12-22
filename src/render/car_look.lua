-- How a car takes the light: numbers for car_light and car_sprites, tuned by eye
-- with `make shading`, which writes them back here. One `name = number` a line.
return {
  -- The darker band round a body's edge, drawn into its sprite: how bright its
  -- outer line and the fade inside that are (1 is plain paint), and how far in
  -- each one ends, in sprite px, 22 to the metre.
  edgeDark = 0.72,
  edgeWidth = 0.4,
  edgeSoft = 0.9,
  edgeFade = 1.3,
  -- The streaks on the windows, 0 for none.
  glass = 0.45,
  -- The reflections drawn on one side of a roof or bonnet, 0 for none.
  patches = 0,
  -- The paint: how much the side facing the light brightens, how much the far side
  -- darkens, and a highlight on top with its size (bigger is softer).
  lit = 0.16,
  shade = 0.26,
  gloss = 0,
  glossSize = 0.05,
  -- The dark right under a car, whatever the light: how dark, and how far past the
  -- body it reaches, as a share of the car's size.
  contact = 0.14,
  contactSize = 0.1,
  -- A car's shadow next to the scenery's.
  shadow = 1.1,
}
