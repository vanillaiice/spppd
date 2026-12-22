-- A rally saloon that turns on the throttle: an active centre diff near an
-- even split, and an active rear diff that drives the outside rear wheel
-- harder so the car pivots into the corner (see src/sim/awd.lua).
return {
  id = "4wd_monster",
  name = "4WD MONSTER",
  class = "awd",
  blurb = "Rally bred. Huge grip out of corners, short on top speed.",
  chassis = {
    mass = 1450, weightFront = 0.55, cgHeight = 0.54, wheelbase = 2.63, track = 1.52,
    length = 4.49, width = 1.78,
  },
  tyres = { compound = "allterrain", frontGrip = 1.3, rearGrip = 1.28, looseDrag = 0.65 },
  engine = {
    type = "inline", cylinders = 4, displacement = 2, aspiration = "turbo", boostBar = 1.3, turboSize = 0.8,
    peakTorque = 520, redline = 7000,
    antilag = true, whistle = 0.7, crackle = 0.25,
  },
  drivetrain = {
    wheelInertia = 1.18,
    drive = "AWD", awdFront = 0.5, gears = { 3.3, 2.15, 1.6, 1.25, 1, 0.84 }, finalDrive = 4.1,
    diff = "lsd", lsdLock = 0.35,
    centreTorque = 1000, centreMin = 0.3, centreMax = 0.62, centreRate = 2,
    vectorTorque = 800, vectorStrength = 0.8,
  },
  aero = { dragArea = 0.74, liftArea = 0.28 },
  brakes = { bias = 0.78, handbrake = 0.6 },
  boost = { push = 0.39 },
  handling = { driftHold = 2.1 },
  ecu = { preset = "road" },
  looks = { body = "4wd_monster", color = { 0.1, 0.25, 0.62 }, exhaust = "corner" },
}
