-- A front-engined grand tourer built up into a street racer: a long straight
-- six with one big turbo, so the boost comes late and all at once.
return {
  id = "six_shooter",
  name = "SIX SHOOTER",
  class = "rwd",
  blurb = "Big turbo six. Nothing, nothing, then everything.",
  chassis = {
    mass = 1510, weightFront = 0.53, cgHeight = 0.48, wheelbase = 2.55, track = 1.52,
    length = 4.35, width = 1.76,
  },
  suspension = { rollBalance = 0.54 },
  tyres = { compound = "sport", frontGrip = 1.2, rearGrip = 1.23 },
  engine = {
    type = "inline", cylinders = 6, displacement = 3, aspiration = "turbo", boostBar = 1.5, turbos = 1,
    turboSize = 1, peakTorque = 640, redline = 7200,
    whistle = 1, crackle = 0.15,
  },
  drivetrain = {
    wheelInertia = 1.25,
    gears = { 3.83, 2.36, 1.69, 1.31, 1, 0.79 }, finalDrive = 3.27, diff = "lsd",
    lsdLock = 0.35,
  },
  aero = { dragArea = 0.62, liftArea = 0.2 },
  brakes = { brakeG = 1.35, bias = 0.72, handbrake = 0.66 },
  steering = { speed = 440 },
  boost = { push = 0.48 },
  handling = { driftHold = 3.4, driftAngle = 1.05 },
  ecu = { preset = "road" },
  looks = { body = "six_shooter", color = { 0.96, 0.42, 0.06 }, exhaust = "corner" },
}
