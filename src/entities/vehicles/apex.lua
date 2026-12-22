-- A low front-mid-engined coupe with a twin-rotor engine and two turbos that come
-- in one after the other. The rotors and the turbos' order set the sound only.
return {
  id = "apex",
  name = "APEX",
  class = "exotic",
  blurb = "Two rotors, two turbos in sequence. Revs like a siren.",
  chassis = {
    mass = 1280, weightFront = 0.5, cgHeight = 0.46, wheelbase = 2.43, track = 1.46,
    length = 4.29, width = 1.76, inertiaScale = 0.94,
  },
  suspension = { rollBalance = 0.52 },
  tyres = { compound = "sport", frontGrip = 1.23, rearGrip = 1.25, looseDrag = 0.9 },
  engine = {
    type = "rotary", cylinders = 2, displacement = 1.3, aspiration = "turbo", boostBar = 0.7, turbos = 2,
    sequential = true, turboSize = 0.8, peakTorque = 400, redline = 8500,
    flywheel = "light", crackle = 0.5,
  },
  drivetrain = {
    wheelInertia = 1,
    gears = { 3.48, 2.02, 1.39, 1, 0.75 }, finalDrive = 4.1, diff = "lsd", lsdLock = 0.3,
  },
  aero = { dragArea = 0.66, liftArea = 0.26 },
  brakes = { brakeG = 1.4, bias = 0.7, handbrake = 0.72 },
  steering = { speed = 450 },
  boost = { push = 0.51 },
  handling = { driftHold = 3.1 },
  ecu = { preset = "road" },
  looks = { body = "apex", color = { 0.94, 0.94, 0.92 }, exhaust = "split" },
}
