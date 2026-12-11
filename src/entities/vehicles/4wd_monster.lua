return {
  id = "4wd_monster",
  name = "4WD MONSTER",
  class = "awd",
  blurb = "Rally bred. Huge grip out of corners, short on top speed.",
  chassis = { mass = 1540, weightFront = 0.55, cgHeight = 0.54 },
  tyres = { frontGrip = 1.28, rearGrip = 1.3, looseGrip = 1.2, looseDrag = 0.65 },
  engine = { curve = "turbo", peakTorque = 520, redline = 7000, spool = 0.3 },
  drivetrain = {
    drive = "AWD", awdFront = 0.42, gears = { 3.3, 2.15, 1.6, 1.25, 1, 0.84 }, finalDrive = 4.1,
    diff = "lsd", lsdLock = 0.35,
  },
  aero = { dragArea = 0.74, liftArea = 0.28 },
  boost = { power = 130000 },
  handling = { driftHold = 2.1 },
  sound = { cylinders = 4, turbos = 1 },
  looks = { body = "4wd_monster", color = { 0.1, 0.25, 0.62 }, exhaust = "corner" },
}
