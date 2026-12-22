-- A grown-up front-drive hatch: a small quick turbo with torque low down, a
-- seven-speed box that shifts in a blink, and a red line across its grille.
return {
  id = "tartan",
  name = "TARTAN",
  class = "hot_hatch",
  blurb = "Grown-up hot hatch. Torquey, quick, calm at the limit.",
  chassis = {
    mass = 1350, weightFront = 0.61, cgHeight = 0.52, wheelbase = 2.63, track = 1.54,
    length = 4.27, width = 1.79,
  },
  suspension = { rollBalance = 0.6 },
  tyres = { compound = "sport", frontGrip = 1.25, rearGrip = 1.25, looseDrag = 0.95 },
  engine = {
    type = "inline", cylinders = 4, displacement = 2, aspiration = "turbo", boostBar = 1.4, turboSize = 0.25,
    peakTorque = 420, redline = 6800,
    crackle = 0.3, whistle = 0.35, blowoff = "none",
  },
  drivetrain = {
    wheelInertia = 1.05,
    drive = "FWD", gears = { 3.5, 2.3, 1.6, 1.21, 0.97, 0.8, 0.68 }, finalDrive = 4,
    diff = "lsd", lsdLock = 0.3, shiftTime = 0.06,
  },
  aero = { dragArea = 0.64 },
  brakes = { brakeG = 1.32, bias = 0.8, handbrake = 0.66 },
  boost = { push = 0.38 },
  handling = { driftHold = 1.2, driftAngle = 0.9 },
  ecu = { preset = "nanny" },
  looks = { body = "tartan", color = { 0.85, 0.1, 0.07 }, exhaust = "split" },
}
