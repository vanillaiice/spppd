return {
  id = "cyber",
  name = "CYBER",
  class = "electric",
  blurb = "Tri-motor EV. Brutal off the line, silent at 320 km/h.",
  chassis = {
    mass = 2160, weightFront = 0.48, cgHeight = 0.46, wheelbase = 2.96, track = 1.68,
    length = 4.97, width = 1.96, inertiaScale = 0.92,
  },
  suspension = { rollBalance = 0.52 },
  tyres = { compound = "sport", grip = 1.2 },
  engine = {
    type = "electric", peakTorque = 1510, redline = 16000,
  },
  drivetrain = {
    wheelInertia = 1.7,
    drive = "AWD", awdFront = 0.45, gears = { 1 }, finalDrive = 6.2, diff = "open",
  },
  aero = { dragArea = 0.49 },
  brakes = { brakeG = 1.4, bias = 0.66, handbrake = 0.52 },
  boost = { push = 0.32 },
  handling = { driftHold = 1.6 },
  ecu = { preset = "nanny" },
  looks = { body = "cyber", color = { 0.72, 0.74, 0.77 }, exhaust = "none" },
}
