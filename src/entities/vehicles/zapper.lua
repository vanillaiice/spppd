-- An electric hot hatch that pretends: speakers play a four-cylinder that rises
-- and falls with the revs, and the motors drive as that engine would, through
-- eight gears with a shift you feel. Underneath it's a heavy battery.
return {
  id = "zapper",
  name = "ZAPPER",
  class = "electric",
  blurb = "Electric hot hatch. Fakes an engine and gears, for fun.",
  chassis = {
    mass = 2100, weightFront = 0.54, cgHeight = 0.5, wheelbase = 2.85, track = 1.62,
    length = 4.45, width = 1.88,
  },
  suspension = { rollBalance = 0.5 },
  tyres = { compound = "sport", frontGrip = 1.24, rearGrip = 1.23 },
  engine = { type = "electric", speaker = true, crackle = 0.4, peakTorque = 770, redline = 7000 },
  drivetrain = {
    wheelInertia = 1.8,
    drive = "AWD", awdFront = 0.3, gears = { 3.9, 2.7, 2.05, 1.65, 1.38, 1.18, 1.05, 0.95 },
    finalDrive = 3.6, diff = "lsd", lsdLock = 0.45, wheelRadius = 0.35, shiftTime = 0.06,
  },
  aero = { dragArea = 0.8, liftArea = 0.16 },
  brakes = { brakeG = 1.38, bias = 0.72, handbrake = 0.58 },
  boost = { push = 0.36 },
  handling = { driftHold = 3 },
  ecu = { preset = "nanny" },
  looks = { body = "zapper", color = { 0.38, 0.6, 0.82 } },
}
