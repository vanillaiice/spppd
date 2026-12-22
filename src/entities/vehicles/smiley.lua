-- A small open two-seater: lighter than TOFU RUNNER and a little down on power,
-- but balanced and quick to turn, so it gives the straights back in the corners.
return {
  id = "smiley",
  name = "SMILEY",
  class = "lightweight",
  blurb = "Tiny open two-seater. Light, balanced, always grinning.",
  chassis = {
    mass = 960, weightFront = 0.5, cgHeight = 0.46, wheelbase = 2.27, track = 1.41,
    length = 3.97, width = 1.68,
  },
  suspension = { rollBalance = 0.56 },
  tyres = { compound = "sport", grip = 1.3, rearGrip = 1.33, peakSlip = 0.14 },
  engine = {
    type = "inline", cylinders = 4, displacement = 1.8, peakTorque = 234, redline = 7500,
    flywheel = "light",
  },
  drivetrain = {
    wheelInertia = 0.78,
    gears = { 3.6, 2.2, 1.6, 1.25, 1, 0.82 }, finalDrive = 4.1, diff = "lsd", lsdLock = 0.3,
  },
  aero = { dragArea = 0.58 },
  brakes = { brakeG = 1.32, bias = 0.74, handbrake = 0.72 },
  boost = { push = 0.43 },
  handling = { driftHold = 3.4, driftAngle = 1.05 },
  ecu = { preset = "road", arcade = { escSlide = 7 } },
  looks = { body = "smiley", color = { 0.78, 0.07, 0.1 }, exhaust = "corner" },
}
