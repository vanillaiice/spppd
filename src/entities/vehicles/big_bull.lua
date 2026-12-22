-- A super SUV that drives smaller than it is: rear-biased AWD with an active
-- centre and rear differential, a low stance for its size and quick steering
-- (its rear wheels steer too, which the lower yaw inertia stands in for).
return {
  id = "big_bull",
  name = "BIG BULL",
  class = "suv",
  blurb = "Super SUV. Huge power, huge weight, late braking.",
  chassis = {
    mass = 2250, weightFront = 0.53, cgHeight = 0.56, wheelbase = 3, track = 1.72, length = 5.1,
    width = 2.02, inertiaScale = 0.92,
  },
  suspension = { rollBalance = 0.5 },
  steering = { speed = 460 },
  tyres = { compound = "allterrain", frontGrip = 1.22, rearGrip = 1.21, looseDrag = 0.75 },
  engine = {
    type = "v", cylinders = 8, displacement = 4, aspiration = "turbo", boostBar = 1.2, turbos = 2, turboSize = 0.6,
    peakTorque = 780, redline = 6800,
    crackle = 0.6, whistle = 0.3, blowoff = "none", flywheel = "heavy",
  },
  drivetrain = {
    wheelInertia = 1.85,
    drive = "AWD", awdFront = 0.38, gears = { 3.6, 2.3, 1.7, 1.3, 1.03, 0.82 },
    finalDrive = 3.4, diff = "lsd", lsdLock = 0.3,
    centreTorque = 1400, centreMin = 0.25, centreMax = 0.6, centreRate = 2,
    vectorTorque = 600, vectorStrength = 0.8,
  },
  aero = { dragArea = 0.95 },
  brakes = { brakeG = 1.35, bias = 0.72, handbrake = 0.63 },
  boost = { push = 0.31 },
  handling = { driftHold = 1.6 },
  ecu = { preset = "nanny", sport = { blip = true }, sim = { blip = true } },
  looks = { body = "big_bull", color = { 0.72, 0.84, 0.16 }, exhaust = "quad" },
}
