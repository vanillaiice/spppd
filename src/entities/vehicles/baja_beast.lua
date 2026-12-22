return {
  id = "baja_beast",
  name = "BAJA BEAST",
  class = "offroad",
  blurb = "Supercharged desert truck. Three tonnes, flat out.",
  chassis = {
    mass = 2900, weightFront = 0.56, cgHeight = 0.7, wheelbase = 3.7, track = 1.8, length = 5.9,
    width = 2.2, inertia = 8600,
  },
  suspension = { rollBalance = 0.58 },
  tyres = { compound = "offroad" },
  engine = {
    type = "v", cylinders = 8, displacement = 6.2, aspiration = "supercharged", boostBar = 0.8,
    peakTorque = 880, redline = 6200,
    lope = 0.6, flywheel = "heavy", crackle = 0.2,
  },
  drivetrain = {
    wheelInertia = 3.6,
    drive = "AWD", awdFront = 0.48, gears = { 4.7, 3.1, 2.1, 1.7, 1.3, 1, 0.84, 0.67 },
    finalDrive = 3.7, diff = "locked", wheelRadius = 0.44,
  },
  aero = { dragArea = 1.35 },
  brakes = { brakeG = 1.3, bias = 0.74, handbrake = 0.6 },
  steering = { lock = 36 },
  boost = { push = 0.34 },
  handling = { driftHold = 1.6, driftAngle = 0.95 },
  ecu = { preset = "nanny" },
  looks = { body = "baja_beast", color = { 0.85, 0.36, 0.07 }, exhaust = "split" },
}
