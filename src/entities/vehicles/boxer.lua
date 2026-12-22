-- A four-door rally saloon with a turbo flat four slung low up front, so it
-- rumbles. Road tyres and a big wing: more at home on tarmac than its classmate.
-- A rear-biased centre diff and a stiff rear one, with nothing steering the
-- rear axle: it stays planted and you rotate it yourself, on a lift or the
-- handbrake. Its classmate is the one whose rear diff turns it in.
return {
  id = "boxer",
  name = "BOXER",
  class = "awd",
  blurb = "Flat-four rally saloon. It rumbles, it grips, it never quits.",
  chassis = {
    mass = 1500, weightFront = 0.58, cgHeight = 0.52, wheelbase = 2.63, track = 1.53,
    length = 4.58, width = 1.8,
  },
  suspension = { rollBalance = 0.57 },
  tyres = { compound = "sport", frontGrip = 1.25, rearGrip = 1.28, looseDrag = 0.75 },
  engine = {
    type = "flat", cylinders = 4, displacement = 2.5, aspiration = "turbo", boostBar = 1.0, turboSize = 0.6,
    peakTorque = 500, redline = 6800,
    headers = "unequal", whistle = 0.6, crackle = 0.2,
  },
  drivetrain = {
    wheelInertia = 1.2,
    drive = "AWD", awdFront = 0.41, gears = { 3.64, 2.24, 1.6, 1.24, 1, 0.82 }, finalDrive = 3.9,
    diff = "lsd", lsdLock = 0.5,
    centreTorque = 1200, centreMin = 0.24, centreMax = 0.68, centreRate = 1.6,
  },
  aero = { dragArea = 0.72, liftArea = 0.26 },
  brakes = { brakeG = 1.35, bias = 0.78, handbrake = 0.62 },
  boost = { push = 0.4 },
  handling = { driftHold = 2.3 },
  ecu = { preset = "road" },
  looks = { body = "boxer", color = { 0.08, 0.34, 0.8 }, exhaust = "quad" },
}
