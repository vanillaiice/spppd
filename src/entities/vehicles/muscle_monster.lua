return {
  id = "muscle_monster",
  name = "MUSCLE MONSTER",
  class = "american",
  blurb = "Too much engine, not enough tyre. A smoke machine.",
  chassis = {
    mass = 1980, weightFront = 0.52, cgHeight = 0.54, wheelbase = 2.95, track = 1.65,
    length = 5, width = 1.95,
  },
  suspension = { rollBalance = 0.6 },
  tyres = { compound = "sport", frontGrip = 1.15, rearGrip = 1.215, looseDrag = 0.9 },
  engine = {
    type = "v", cylinders = 8, displacement = 6.2, aspiration = "supercharged", boostBar = 1.0,
    peakTorque = 1100, redline = 6400,
    lope = 0.5, crackle = 0.3,
  },
  drivetrain = {
    wheelInertia = 1.5,
    gears = { 3.2, 2.1, 1.55, 1.2, 0.95, 0.76 }, finalDrive = 3.1, diff = "lsd", lsdLock = 0.4,
  },
  aero = { dragArea = 0.88 },
  brakes = { brakeG = 1.25, bias = 0.7, handbrake = 0.62 },
  boost = { push = 0.45 },
  handling = { driftHold = 3.1, driftAngle = 1.05 },
  ecu = { preset = "sharp" },
  looks = { body = "muscle_monster", color = { 0.55, 0.05, 0.08 }, exhaust = "split" },
}
