return {
  id = "tofu_runner",
  name = "TOFU RUNNER",
  class = "lightweight",
  blurb = "Light old rear-drive coupe. Slow on paper, born to slide.",
  chassis = {
    mass = 1040, weightFront = 0.53, cgHeight = 0.5, wheelbase = 2.4, track = 1.42,
    length = 4.2, width = 1.64,
  },
  suspension = { rollBalance = 0.52 },
  tyres = { compound = "sport", frontGrip = 1.3, rearGrip = 1.27 },
  engine = {
    type = "inline", cylinders = 4, displacement = 1.6, peakTorque = 250, redline = 8200,
    note = "howl", flywheel = "light",
  },
  drivetrain = {
    wheelInertia = 0.85,
    gears = { 3.6, 2.3, 1.7, 1.3, 1.03, 0.84 }, finalDrive = 3.9, diff = "lsd", lsdLock = 0.35,
  },
  aero = { dragArea = 0.62 },
  brakes = { brakeG = 1.3, bias = 0.78, handbrake = 0.69 },
  boost = { push = 0.4 },
  handling = { driftHold = 4, driftAngle = 1.1 },
  ecu = { preset = "road", arcade = { escSlide = 7.5 } },
  looks = { body = "tofu_runner", color = { 0.94, 0.94, 0.92 }, exhaust = "corner" },
}
