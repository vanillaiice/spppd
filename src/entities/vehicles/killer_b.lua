-- A rally monster from the years with no rules: a small hatch body on a
-- mid-engined frame, a 1.8 litre four with a supercharger for the low revs and
-- a turbo for the top, and all-wheel drive leaning to the rear.
return {
  id = "killer_b",
  name = "KILLER B",
  class = "exotic",
  blurb = "Banned rally car. Twin-charged and light as a feather.",
  chassis = {
    mass = 1050, weightFront = 0.4, cgHeight = 0.5, wheelbase = 2.44, track = 1.5,
    length = 3.85, width = 1.74, layout = "mid", inertia = 1644,
  },
  suspension = { rollBalance = 0.5 },
  tyres = { compound = "allterrain", frontGrip = 1.26, rearGrip = 1.3, looseDrag = 0.5 },
  engine = {
    type = "inline", cylinders = 4, displacement = 1.8, aspiration = "twincharged", boostBar = 1.5,
    turboSize = 0.7, race = true, peakTorque = 450, redline = 8400,
    antilag = true, flywheel = "light", crackle = 0.5,
  },
  drivetrain = {
    wheelInertia = 0.98,
    drive = "AWD", awdFront = 0.33, gears = { 2.9, 1.95, 1.45, 1.15, 0.93 }, finalDrive = 4.6,
    diff = "lsd", lsdLock = 0.4,
  },
  aero = { dragArea = 0.74, liftArea = 0.22 },
  brakes = { brakeG = 1.35, bias = 0.62, handbrake = 0.7 },
  steering = { lock = 36, speed = 480 },
  boost = { push = 0.5 },
  handling = { driftHold = 2.6 },
  ecu = { preset = "sharp" },
  looks = { body = "killer_b", color = { 0.95, 0.95, 0.93 }, exhaust = "center" },
}
