return {
  id = "big_bull",
  name = "BIG BULL",
  class = "suv",
  blurb = "Super SUV. Huge power, huge weight, late braking.",
  chassis = {
    mass = 2250, weightFront = 0.53, cgHeight = 0.6, wheelbase = 3, track = 1.72, length = 5.1,
    width = 2.02,
  },
  suspension = { rollBalance = 0.58 },
  tyres = { compound = "allterrain", frontGrip = 1.2, rearGrip = 1.22, looseDrag = 0.75 },
  engine = {
    type = "v", cylinders = 8, displacement = 4, aspiration = "turbo", turbos = 2, turboSize = 0.6,
    peakTorque = 780, redline = 6800,
    crackle = 0.6, whistle = 0.3, blowoff = "none", flywheel = "heavy",
  },
  drivetrain = {
    wheelInertia = 1.85,
    drive = "AWD", awdFront = 0.45, gears = { 3.6, 2.3, 1.7, 1.3, 1.03, 0.82 },
    finalDrive = 3.4, diff = "lsd", lsdLock = 0.3,
  },
  aero = { dragArea = 0.95 },
  brakes = { brakeG = 1.35, handbrake = 0.63 },
  boost = { push = 0.31 },
  handling = { driftHold = 1.6 },
  looks = { body = "big_bull", color = { 0.72, 0.84, 0.16 }, exhaust = "quad" },
}
