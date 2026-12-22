-- A junior single-seater: a small turbo four, slicks and short gears. It keeps
-- huge speed through the corners and runs out of puff on the straights.
return {
  id = "formula_kid",
  name = "FORMULA KID",
  class = "formula",
  blurb = "Junior single-seater. Sticky slicks, short gears.",
  chassis = {
    mass = 640, weightFront = 0.42, cgHeight = 0.28, wheelbase = 2.7, track = 1.6,
    length = 4.4, width = 1.7, inertiaScale = 1.1,
  },
  suspension = { rollBalance = 0.5 },
  tyres = { compound = "slick", frontGrip = 1.17, rearGrip = 1.21 },
  engine = {
    type = "inline", cylinders = 4, displacement = 1.6, aspiration = "turbo", boostBar = 1.0, turboSize = 0.4,
    race = true, peakTorque = 200, redline = 7200, crackle = 0.2,
  },
  drivetrain = {
    wheelInertia = 0.52,
    gears = { 3, 2.3, 1.85, 1.55, 1.34, 1.18 }, finalDrive = 3.4, diff = "lsd", lsdLock = 0.45,
  },
  aero = { dragArea = 0.65, liftArea = 0.3 },
  brakes = { brakeG = 1.4, bias = 0.6, handbrake = 0.64 },
  steering = { speed = 380 },
  boost = { push = 0.65 },
  handling = { driftHold = 1.9 },
  ecu = { preset = "race" },
  looks = { body = "formula_kid", color = { 0.08, 0.32, 0.78 }, exhaust = "center" },
}
