-- A four-door rally saloon with a turbo flat four slung low up front, so it
-- rumbles. Road tyres and a big wing: more at home on tarmac than its classmate.
return {
  id = "boxer",
  name = "BOXER",
  class = "awd",
  blurb = "A flat-four rally saloon. It rumbles, it grips, it never gives up.",
  chassis = {
    mass = 1500, weightFront = 0.58, cgHeight = 0.52, wheelbase = 2.63, track = 1.53,
    length = 4.58, width = 1.8,
  },
  suspension = { rollBalance = 0.57 },
  tyres = { compound = "sport", frontGrip = 1.25, rearGrip = 1.28, looseDrag = 0.75 },
  engine = {
    type = "flat", cylinders = 4, displacement = 2.5, aspiration = "turbo", turboSize = 0.6,
    peakTorque = 500, redline = 6800,
    headers = "unequal", whistle = 0.6, crackle = 0.2,
  },
  drivetrain = {
    drive = "AWD", awdFront = 0.41, gears = { 3.64, 2.24, 1.6, 1.24, 1, 0.82 }, finalDrive = 3.9,
    diff = "lsd", lsdLock = 0.35,
  },
  aero = { dragArea = 0.72, liftArea = 0.26 },
  brakes = { brakeG = 1.35, handbrake = 0.62 },
  boost = { push = 0.4 },
  handling = { driftHold = 2.3 },
  looks = { body = "boxer", color = { 0.08, 0.34, 0.8 }, exhaust = "quad" },
}
