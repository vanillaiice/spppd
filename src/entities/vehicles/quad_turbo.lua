return {
  id = "quad_turbo",
  name = "QUAD TURBO",
  class = "supercar",
  blurb = "W16, four turbos. Nothing catches it on a straight.",
  chassis = {
    mass = 1950, weightFront = 0.44, cgHeight = 0.46, wheelbase = 2.71, track = 1.72,
    length = 4.46, width = 2, layout = "mid",
  },
  suspension = { rollBalance = 0.5 },
  tyres = { compound = "sport", frontGrip = 1.16, rearGrip = 1.195, looseDrag = 0.75 },
  engine = {
    type = "v", cylinders = 16, displacement = 8, aspiration = "turbo", boostBar = 1.2, turbos = 4, turboSize = 1,
    peakTorque = 1250, redline = 6400,
    whistle = 0.8, flywheel = "heavy", crackle = 0.4,
  },
  drivetrain = {
    wheelInertia = 1.45,
    drive = "AWD", awdFront = 0.42, gears = { 2.7, 2, 1.55, 1.25, 1.02, 0.8, 0.605 },
    finalDrive = 3.52, diff = "lsd", lsdLock = 0.35,
  },
  aero = { dragArea = 0.55, liftArea = 0.3, front = 0.4 },
  brakes = { brakeG = 1.45, handbrake = 0.63 },
  boost = { push = 0.45 },
  handling = { driftHold = 2.1 },
  ecu = { preset = "road", sport = { blip = true }, sim = { blip = true } },
  looks = { body = "quad_turbo", color = { 0.09, 0.13, 0.42 }, exhaust = "quad" },
}
