-- A junior single-seater: a small turbo four, slicks and short gears. It keeps
-- huge speed through the corners and runs out of puff on the straights.
return {
  id = "formula_kid",
  name = "FORMULA KID",
  class = "formula",
  blurb = "A junior single-seater. Sticky slicks, short gears, not much top end.",
  chassis = {
    mass = 640, weightFront = 0.42, cgHeight = 0.28, wheelbase = 2.9, track = 1.65,
    length = 4.9, width = 1.75,
  },
  suspension = { rollBalance = 0.5 },
  tyres = { peakSlip = 0.12, frontGrip = 1.285, rearGrip = 1.31, looseDrag = 1 },
  engine = { curve = "turbo", peakTorque = 250, redline = 7200, engineBrake = 400, spool = 0.2 },
  drivetrain = {
    gears = { 3, 2.3, 1.85, 1.55, 1.34, 1.18 }, finalDrive = 3.4, diff = "lsd", lsdLock = 0.45,
  },
  aero = { dragArea = 0.65, liftArea = 0.3 },
  brakes = { brakeG = 1.4, handbrakeForce = 4000 },
  steering = { speed = 380 },
  boost = { power = 90000 },
  handling = { driftHold = 1.9 },
  sound = { cylinders = 4, turbos = 1, raceExhaust = true },
  looks = { body = "formula_kid", color = { 0.08, 0.32, 0.78 }, exhaust = "center" },
}
