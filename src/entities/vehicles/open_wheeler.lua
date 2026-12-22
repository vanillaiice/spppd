return {
  id = "open_wheeler",
  name = "OPEN WHEELER",
  class = "formula",
  blurb = "Pure Grand Prix. Glued down at speed, hates the grass.",
  chassis = {
    mass = 920, weightFront = 0.45, cgHeight = 0.3, wheelbase = 3.1, track = 1.7, length = 5.3,
    width = 2, layout = "mid",
  },
  suspension = { rollBalance = 0.5 },
  tyres = { compound = "slick", peakSlip = 0.13, frontGrip = 1.175, rearGrip = 1.2 },
  engine = {
    type = "v", cylinders = 6, displacement = 1.6, aspiration = "turbo", boostBar = 3.5, turboSize = 0, race = true,
    peakTorque = 470, redline = 12500, crackle = 0.3,
  },
  drivetrain = {
    wheelInertia = 0.85,
    gears = { 3.2, 2.5, 2.05, 1.72, 1.48, 1.3, 1.16, 1.05 }, finalDrive = 4.4, diff = "lsd",
    lsdLock = 0.5,
  },
  aero = { dragArea = 0.75, liftArea = 1.9, front = 0.4 },
  brakes = { brakeG = 1.6, bias = 0.6, handbrake = 0.55 },
  steering = { speed = 480 },
  boost = { push = 0.6 },
  handling = { driftHold = 1.9, driftAngle = 0.9 },
  ecu = { preset = "race", sport = { tc = 0.8, tcSlide = 0.2 } },
  looks = { body = "open_wheeler", color = { 0.8, 0.05, 0.08 }, exhaust = "center" },
}
