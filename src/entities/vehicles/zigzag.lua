-- A short two-seat coupe with a big non-turbo V6 up front: torque everywhere,
-- no lag, a raspy note to the redline, and a tail that's easy to hang out.
return {
  id = "zigzag",
  name = "ZIGZAG",
  class = "gt",
  blurb = "Big V6, no turbo. No lag, all rasp, easy to hang out.",
  chassis = {
    mass = 1450, weightFront = 0.53, cgHeight = 0.48, wheelbase = 2.65, track = 1.53,
    length = 4.31, width = 1.815,
  },
  suspension = { rollBalance = 0.55 },
  tyres = { compound = "sport", frontGrip = 1.22, rearGrip = 1.22 },
  engine = {
    type = "v", cylinders = 6, displacement = 3.5, peakTorque = 400, redline = 7500,
    headers = "unequal", crackle = 0.15,
  },
  drivetrain = {
    wheelInertia = 1.2,
    gears = { 3.79, 2.32, 1.62, 1.27, 1, 0.79 }, finalDrive = 3.7, diff = "lsd", lsdLock = 0.4,
  },
  aero = { dragArea = 0.72, liftArea = 0.16 },
  brakes = { brakeG = 1.35, bias = 0.72, handbrake = 0.68 },
  boost = { push = 0.46 },
  handling = { driftHold = 3.2, driftAngle = 1.05 },
  ecu = { preset = "road" },
  looks = { body = "zigzag", color = { 0.74, 0.04, 0.06 }, exhaust = "split" },
}
