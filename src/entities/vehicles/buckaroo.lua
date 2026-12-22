-- A short two-door off-roader: a small twin-turbo V6, big tyres on long-travel
-- springs and a box of a body, light enough to dance where the trucks wallow.
return {
  id = "buckaroo",
  name = "BUCKAROO",
  class = "offroad",
  blurb = "Short two-door, big tyres. Nimble on dirt, wild on road.",
  chassis = {
    mass = 1950, weightFront = 0.55, cgHeight = 0.66, wheelbase = 2.55, track = 1.7,
    length = 4.41, width = 1.93,
  },
  suspension = { rollBalance = 0.56 },
  tyres = { compound = "offroad" },
  engine = {
    type = "v", cylinders = 6, displacement = 2.7, aspiration = "turbo", boostBar = 1.2, turbos = 2,
    turboSize = 0.4, peakTorque = 563, redline = 6000,
    whistle = 0.3, blowoff = "none", flywheel = "heavy", crackle = 0.2,
  },
  drivetrain = {
    wheelInertia = 2.65,
    drive = "AWD", awdFront = 0.45, gears = { 4.6, 3, 2.1, 1.6, 1.25, 1, 0.82 },
    finalDrive = 3.73, diff = "lsd", lsdLock = 0.4, wheelRadius = 0.42,
  },
  aero = { dragArea = 1.15 },
  brakes = { brakeG = 1.3, bias = 0.8, handbrake = 0.62 },
  steering = { lock = 37, speed = 450 },
  boost = { push = 0.36 },
  handling = { driftHold = 1.8, driftAngle = 1 },
  ecu = { preset = "nanny" },
  looks = { body = "buckaroo", color = { 0.42, 0.56, 0.62 }, exhaust = "corner" },
}
