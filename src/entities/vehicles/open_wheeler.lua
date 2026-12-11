return {
  id = "open_wheeler",
  name = "OPEN WHEELER",
  class = "formula",
  blurb = "Pure Grand Prix. Glued down at speed, and it hates the grass.",
  chassis = {
    mass = 920, weightFront = 0.45, cgHeight = 0.3, wheelbase = 3.1, track = 1.7, length = 5.3,
    width = 2, layout = "mid",
  },
  suspension = { rollBalance = 0.5 },
  tyres = { peakSlip = 0.13, frontGrip = 1.175, rearGrip = 1.2, looseGrip = 1, looseDrag = 1 },
  engine = { curve = "turbo", peakTorque = 470, redline = 12500, engineBrake = 500, spool = 0.1 },
  drivetrain = {
    gears = { 3.2, 2.5, 2.05, 1.72, 1.48, 1.3, 1.16, 1.05 }, finalDrive = 4.4, diff = "lsd",
    lsdLock = 0.5,
  },
  aero = { dragArea = 0.75, liftArea = 1.9, front = 0.4 },
  brakes = { brakeG = 1.6, handbrakeForce = 5000 },
  steering = { speed = 480 },
  boost = { power = 120000 },
  handling = { driftHold = 1.9, driftAngle = 0.9 },
  sound = { cylinders = 6, turbos = 1, raceExhaust = true },
  looks = { body = "open_wheeler", color = { 0.8, 0.05, 0.08 }, exhaust = "center" },
}
