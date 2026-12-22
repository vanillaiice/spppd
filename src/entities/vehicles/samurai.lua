return {
  id = "samurai",
  name = "SAMURAI",
  class = "suv",
  blurb = "A rugged off-roader. Barely notices grass and gravel.",
  chassis = {
    mass = 1950, weightFront = 0.54, cgHeight = 0.62, wheelbase = 2.85, track = 1.68,
    length = 4.9, width = 1.98,
  },
  tyres = { compound = "offroad" },
  engine = {
    type = "v", cylinders = 8, displacement = 5.7, peakTorque = 660, redline = 6200,
    note = "muffled", flywheel = "heavy", lope = 0.15,
  },
  drivetrain = {
    wheelInertia = 1.65,
    drive = "AWD", awdFront = 0.5, gears = { 3.5, 2.25, 1.65, 1.27, 1, 0.8 }, finalDrive = 3.5,
    diff = "open",
  },
  aero = { dragArea = 1 },
  brakes = { brakeG = 1.25, bias = 0.76, handbrake = 0.47 },
  boost = { push = 0.31 },
  handling = { driftHold = 2.1 },
  ecu = { preset = "nanny", sport = { blip = true }, sim = { blip = true } },
  looks = { body = "samurai", color = { 0.32, 0.36, 0.26 }, exhaust = "corner" },
}
