-- A new car: copy this file to <id>.lua, then delete every line you don't change.
-- A field you leave out takes the value shown here. CARS.md says what each does.
-- Plain data only: no require, no math, no functions. Angles are in degrees.
return {
  id = "template",
  name = "TEMPLATE",
  class = "exotic",         -- see CARS.md for the classes
  blurb = "One line about how it drives.",
  chassis = {
    mass = 1400,            -- kg
    weightFront = 0.52,     -- share of the weight on the front axle
    cgHeight = 0.52,        -- m
    wheelbase = 2.65,       -- m
    track = 1.6,            -- m, between the wheels across
    length = 4.5,           -- m
    width = 1.85,           -- m
    layout = "front",       -- front, mid or rear: where the engine sits
    -- inertia = 3000,      -- kg m^2; worked out from the size and layout if left out
    -- inertiaScale = 1,    -- overrides what the layout does to the inertia
  },
  suspension = {
    rollBalance = 0.55,     -- share of the sideways load transfer on the front axle
  },
  tyres = {
    compound = "street",    -- street, sport, semi, slick, allterrain or offroad: sets the rest
    -- grip = 1.1,          -- friction coefficient, to trim the compound's
    -- peakSlip = 0.15,     -- slip angle at peak grip (rad)
    -- frontGrip = 1.1,     -- each axle's own grip, for staggered tyres
    -- rearGrip = 1.1,
    -- frontPeakSlip = 0.15,
    -- rearPeakSlip = 0.15,
    -- looseGrip = 1,       -- grip multiplier on grass and gravel
    -- looseDrag = 1,       -- share of the off-road speed penalty it pays
  },
  engine = {                -- the engine as it's built; the rest is worked out from it
    type = "v",             -- inline, v, flat (a boxer), rotary or electric
    cylinders = 8,          -- rotors on a rotary; left out for electric
    crank = "cross",        -- V8s only: cross (the burble) or flat (the scream)
    displacement = 5,       -- litres
    aspiration = "na",      -- na, turbo, supercharged or twincharged (both)
    -- turbos = 1,          -- turbo only: 1, 2 or 4
    -- turboSize = 0.5,     -- turbo only: 0 small and quick, 1 big and laggy
    -- sequential = false,  -- turbo only: two turbos, the small one alone low down
    -- boostBar = 1,        -- turbo or blower: the real car's peak boost in bar, for the gauge only
    race = false,           -- a race engine: idles high, wails, spins freely
    -- speaker = false,     -- electric only: plays and drives as a made-up four
    -- headers = "equal",   -- equal, or unequal: the pulses pair up and rumble
    note = "plain",         -- muffled, plain, or howl: strident, metallic
    lope = 0,               -- 0-1: a big cam's lumpy idle
    crackle = 0,            -- 0-1: pops and bangs off the throttle
    cam = "fixed",          -- fixed, or switch: a wild second cam high up (no turbo)
    flywheel = "stock",     -- light, stock or heavy: how quickly it revs free
    -- whistle = 0.5,       -- turbo only: how loud it spools, 0.5 is stock
    -- blowoff = "valve",   -- turbo only: valve, flutter or none
    -- antilag = false,     -- turbo only: holds boost off the throttle, and bangs
    peakTorque = 400,       -- Nm
    redline = 7000,         -- rpm
  },
  drivetrain = {
    drive = "RWD",          -- RWD, FWD or AWD
    awdFront = 0.4,         -- AWD: share of the drive to the front
    wheelInertia = 1.2,     -- kg m² per wheel
    centreTorque = 0,       -- Nm, positive enables active AWD
    centreMin = 0.05, centreMax = 0.95, centreRate = 2,
    vectorTorque = 0,       -- Nm, positive fits a rear vectoring unit
    vectorStrength = 0,     -- 0..1
    gears = { 3.6, 2.3, 1.7, 1.3, 1.03, 0.84 },
    finalDrive = 3.6,
    reverseGear = 3.4,
    diff = "even",          -- even, open, lsd or locked
    lsdLock = 0.3,          -- how hard a limited-slip diff locks
    efficiency = 0.88,      -- share of the torque that reaches the wheels
    wheelRadius = 0.33,     -- m
    shiftTime = 0.11,       -- s
  },
  aero = {
    dragArea = 0.68,        -- Cd * A
    liftArea = 0.15,        -- downforce coefficient * A
    -- front = 0.52,        -- share of the downforce on the front axle; weightFront if left out
  },
  brakes = {
    brakeG = 1.35,          -- peak brake force as a multiple of the weight
    bias = 0.64,            -- share of the braking on the front axle
    handbrake = 0.65,       -- force on the rear wheels, times the weight
  },
  steering = {
    lock = 34,              -- degrees at full lock
    speed = 420,            -- degrees per second at a standstill
  },
  boost = {
    push = 0.5,             -- g it pushes the car with
    time = 3,               -- s of boost in a full tank
    cooldown = 10,          -- s to fill it when not sliding
  },
  handling = {
    driftHold = 2,          -- s the gas holds a drift after the handbrake (ARCADE)
    driftAngle = 1,         -- how wide a held drift runs
  },
  -- The car's electronics on each mode: a preset, and any of its values
  -- changed mode by mode (see CARS.md). Left out, the preset goes by the drive,
  -- the engine's place and the power.
  ecu = {
    preset = "road",        -- nanny, road, sharp or race
    sport = { escSlide = 8 },  -- tc, tcSlide, esc, escSlide, escUnder, abs, blip, throttle, steering
  },
  looks = {
    body = "4wd_monster",   -- which car's drawing it wears; see CARS.md
    color = { 0.8, 0.1, 0.1 },
    exhaust = "split",      -- none, center, corner, split or quad; none if left out on an electric car
  },
}
