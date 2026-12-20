return {
  id = "wedge",
  name = "WEDGE",
  class = "supercar",
  blurb = "Mid-engined V12. Sharp on turn-in, huge on the poster.",
  chassis = {
    mass = 1520, weightFront = 0.42, cgHeight = 0.45, wheelbase = 2.5, track = 1.64,
    length = 4.2, width = 2, layout = "mid",
  },
  suspension = { rollBalance = 0.5 },
  tyres = { compound = "semi", peakSlip = 0.135, frontGrip = 1.16, rearGrip = 1.195 },
  engine = {
    type = "v", cylinders = 12, displacement = 6.5, peakTorque = 600, redline = 8500,
    note = "howl", flywheel = "light", crackle = 0.2,
  },
  drivetrain = {
    wheelInertia = 1.22,
    gears = { 3.5, 2.3, 1.72, 1.33, 1.07, 0.88 }, finalDrive = 3.5, diff = "lsd", lsdLock = 0.3,
  },
  aero = { dragArea = 0.76, liftArea = 0.3 },
  brakes = { brakeG = 1.42, handbrake = 0.6 },
  steering = { speed = 460 },
  boost = { push = 0.52 },
  handling = { driftHold = 3.1 },
  ecu = { preset = "sharp" },
  looks = { body = "wedge", color = { 0.86, 0.12, 0.1 }, exhaust = "quad" },
}
