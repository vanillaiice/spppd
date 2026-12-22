-- A big front-engined coupe with a twin-turbo straight six and all-wheel drive
-- that sends nearly everything to the back: an active centre diff only moves
-- drive to the front once the rear starts to spin. It slides like a rear-drive
-- car, then the front pulls it straight.
return {
  id = "kaiju",
  name = "KAIJU",
  class = "gt",
  blurb = "Twin-turbo six, all wheel drive. Can you even keep up?!",
  chassis = {
    mass = 1560, weightFront = 0.55, cgHeight = 0.5, wheelbase = 2.665, track = 1.48,
    length = 4.6, width = 1.785,
  },
  suspension = { rollBalance = 0.55 },
  tyres = { compound = "sport", frontGrip = 1.22, rearGrip = 1.25 },
  engine = {
    type = "inline", cylinders = 6, displacement = 2.6, aspiration = "turbo", boostBar = 1.2, turbos = 2,
    turboSize = 0.4, peakTorque = 610, redline = 8000,
    note = "howl", flywheel = "light", whistle = 1, blowoff = "flutter", crackle = 0.45,
  },
  drivetrain = {
    wheelInertia = 1.22,
    drive = "AWD", awdFront = 0.05, gears = { 3.83, 2.36, 1.69, 1.31, 1, 0.79 }, finalDrive = 3.9,
    diff = "lsd", lsdLock = 0.4,
    centreTorque = 600, centreMin = 0.05, centreMax = 0.5, centreRate = 1,
  },
  aero = { dragArea = 0.66, liftArea = 0.26 },
  brakes = { brakeG = 1.38, bias = 0.74, handbrake = 0.64 },
  boost = { push = 0.44 },
  handling = { driftHold = 2.8 },
  ecu = { preset = "road" },
  looks = { body = "kaiju", color = { 0.27, 0.14, 0.42 }, exhaust = "corner" },
}
