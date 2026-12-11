return {
  id = "cyber",
  name = "CYBER",
  class = "electric",
  blurb = "Tri-motor electric. Brutal off the line, silent at 320 km/h.",
  chassis = {
    mass = 2160, weightFront = 0.48, cgHeight = 0.46, wheelbase = 2.96, track = 1.68,
    length = 4.97, width = 1.96, inertiaScale = 0.92,
  },
  suspension = { rollBalance = 0.52 },
  tyres = { grip = 1.2, looseDrag = 0.85 },
  engine = { curve = "motor", peakTorque = 1510, redline = 16000 },
  drivetrain = { drive = "AWD", awdFront = 0.45, gears = { 1 }, finalDrive = 6.2, diff = "open" },
  aero = { dragArea = 0.49 },
  brakes = { brakeG = 1.4, handbrakeForce = 11000 },
  handling = { driftHold = 1.6 },
  sound = { cylinders = 0 },
  looks = { body = "fastback", color = { 0.72, 0.74, 0.77 }, exhaust = "none" },
}
