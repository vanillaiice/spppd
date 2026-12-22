-- A mid-engined American: a big flat-plane V8 behind the seats that revs like
-- a race engine, an eight-speed twin-clutch box and wide sticky tyres.
return {
  id = "screamer",
  name = "SCREAMER",
  class = "american",
  blurb = "Flat-plane V8 behind you. Howls all the way to 8600.",
  chassis = {
    mass = 1560, weightFront = 0.4, cgHeight = 0.44, wheelbase = 2.72, track = 1.68,
    length = 4.68, width = 2.02, layout = "mid",
  },
  suspension = { rollBalance = 0.5 },
  tyres = { compound = "semi", peakSlip = 0.135, frontGrip = 1.18, rearGrip = 1.22 },
  engine = {
    type = "v", cylinders = 8, crank = "flat", displacement = 5.5, peakTorque = 623,
    redline = 8600,
    note = "howl", flywheel = "light", crackle = 0.25,
  },
  drivetrain = {
    wheelInertia = 1.28,
    gears = { 2.91, 1.76, 1.22, 0.97, 0.81, 0.68, 0.57, 0.48 }, finalDrive = 5.56, diff = "lsd",
    lsdLock = 0.32, wheelRadius = 0.34, shiftTime = 0.08,
  },
  aero = { dragArea = 0.72, liftArea = 0.36, front = 0.4 },
  brakes = { brakeG = 1.45, bias = 0.62, handbrake = 0.62 },
  steering = { speed = 460 },
  boost = { push = 0.5 },
  handling = { driftHold = 2.8 },
  ecu = { preset = "sharp", sport = { blip = true }, sim = { blip = true } },
  looks = { body = "screamer", color = { 0.07, 0.45, 0.55 }, exhaust = "quad" },
}
