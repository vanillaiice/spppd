return {
  id = "rocket",
  name = "ROCKET",
  class = "rwd",
  blurb = "Small, light, rear engined. Very fast, and the tail bites.",
  chassis = {
    mass = 1350, weightFront = 0.39, cgHeight = 0.46, wheelbase = 2.27, track = 1.44,
    length = 4.25, width = 1.74, layout = "rear",
  },
  suspension = { rollBalance = 0.47 },
  tyres = { compound = "semi", peakSlip = 0.135, frontGrip = 1.21, rearGrip = 1.245, looseDrag = 1 },
  engine = {
    type = "flat", cylinders = 6, displacement = 3.8, aspiration = "turbo", boostBar = 1.2, turbos = 2,
    turboSize = 0.4, peakTorque = 540, redline = 7800,
    note = "howl", flywheel = "light", whistle = 0.3, blowoff = "none", crackle = 0.3,
  },
  drivetrain = {
    wheelInertia = 1.1,
    gears = { 3.5, 2.3, 1.72, 1.33, 1.07, 0.88 }, finalDrive = 3.45, diff = "lsd",
    lsdLock = 0.3,
  },
  aero = { dragArea = 0.6, liftArea = 0.34, front = 0.3 },
  brakes = { brakeG = 1.45, handbrake = 0.61 },
  steering = { speed = 470 },
  boost = { push = 0.46 },
  handling = { driftHold = 3.1 },
  ecu = { preset = "sharp" },
  looks = { body = "rocket", color = { 0.95, 0.72, 0.1 }, exhaust = "split" },
}
