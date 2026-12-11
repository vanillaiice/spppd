return {
  id = "tofu_runner",
  name = "TOFU RUNNER",
  class = "lightweight",
  blurb = "A light old rear-drive coupe. Slow on paper, born to slide.",
  chassis = {
    mass = 1040, weightFront = 0.53, cgHeight = 0.5, wheelbase = 2.4, track = 1.42,
    length = 4.2, width = 1.64,
  },
  suspension = { rollBalance = 0.52 },
  tyres = { grip = 1.3, looseDrag = 0.85 },
  engine = {
    type = "inline", cylinders = 4, displacement = 1.6, peakTorque = 250, redline = 8200,
  },
  drivetrain = {
    gears = { 3.6, 2.3, 1.7, 1.3, 1.03, 0.84 }, finalDrive = 3.9, diff = "lsd", lsdLock = 0.35,
  },
  aero = { dragArea = 0.62 },
  brakes = { brakeG = 1.3, handbrakeForce = 7000 },
  boost = { power = 90000 },
  handling = { driftHold = 4, driftAngle = 1.1 },
  looks = { body = "tofu_runner", color = { 0.94, 0.94, 0.92 }, exhaust = "corner" },
}
