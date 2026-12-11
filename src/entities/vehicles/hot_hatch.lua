return {
  id = "hot_hatch",
  name = "HOT HATCH",
  class = "hot_hatch",
  blurb = "Light, friendly, front driven. The best car to learn in.",
  chassis = {
    mass = 1180, weightFront = 0.6, cgHeight = 0.5, wheelbase = 2.62, track = 1.48,
    length = 4.2, width = 1.72,
  },
  suspension = { rollBalance = 0.62 },
  tyres = { compound = "sport", frontGrip = 1.25, rearGrip = 1.22, looseDrag = 0.95 },
  engine = {
    type = "inline", cylinders = 4, displacement = 2, aspiration = "turbo", turboSize = 0.4,
    peakTorque = 400, redline = 7000,
  },
  drivetrain = {
    drive = "FWD", gears = { 3.5, 2.2, 1.65, 1.28, 1.02, 0.84 }, finalDrive = 3.9, diff = "lsd",
    lsdLock = 0.25,
  },
  aero = { dragArea = 0.66 },
  brakes = { handbrake = 0.67 },
  boost = { push = 0.37 },
  handling = { driftHold = 1, driftAngle = 0.85 },
  looks = { body = "hot_hatch", color = { 0.93, 0.93, 0.95 }, exhaust = "corner" },
}
