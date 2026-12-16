-- Run with luajit tests/handling_report.lua from the repository root.
local body = require("tests.free_body")
local garage = require("src.entities.garage")
local gas, brake, coast = body.input({ throttle = 1 }), body.input({ brake = 1 }), body.input()
local ids = { "hot_hatch", "rocket", "4wd_monster", "samurai", "cyber", "boxer" }

local function run(spec, speed, ticks, input, loose, surface)
  local s = body.sim(spec, "sport")
  s.vx = speed
  for _, i in ipairs(loose or {}) do s.c.wheels[i].surface = surface end
  local shifts, spin = 0, 0
  for i = 1, ticks do
    local gear = s.c.gear
    s:step(input)
    if gear ~= s.c.gear then shifts = shifts + 1 end
    for _, w in ipairs(s.c.wheels) do spin = math.max(spin, w.spin) end
    if input == brake and s.vx < 0.05 then break end
  end
  return s, shifts, spin
end

local function report(spec)
  local a, shifts, spin = run(spec, 0, 600, gas)
  local b = run(spec, 100 / 3.6, 600, brake)
  local c = run(spec, 30, 360, coast)
  local d = run(spec, 18, 360, body.input({ throttle = 0.25, steer = 0.38 }))
  local corner = math.sqrt(d.vx^2 + d.vy^2)
  for i = 1, 90 do d:step(body.input({ throttle = 0.8, steer = 0.25 })) end
  local g = run(spec, 0, 180, gas, { 1, 3 }, "grass")
  local f = run(spec, 0, 180, gas, { 1, 2 }, "gravel")
  local r = run(spec, 0, 180, gas, { 3, 4 }, "gravel")
  return string.format("%-12s %5.2f %4.1f %5.2f %5.2f %+.3f %5.2f %5d %d %+.3f %5.2f %5.2f",
    spec.id, a.vx, b.x, c.vx, corner, d.r, spin, a.c.rpm, shifts, g.r, f.vx, r.vx)
end

print("SPORT         v5s stop coast  turn  exit  spin   rpm N grass front  rear")
for _, id in ipairs(ids) do
  local spec = garage.byId(id)
  local row = report(spec)
  assert(row == report(spec))
  print(row)
end
local grid = {}
for i = 1, 12 do grid[i] = body.sim(garage.byId(ids[(i - 1) % #ids + 1]), "sport") end
local turn = body.input({ steer = 0.3, throttle = 0.5, ai = true })
local start = os.clock()
for i = 1, 12000 do
  for _, s in ipairs(grid) do s:step(i % 480 < 240 and gas or turn) end
end
print(string.format("12 cars, 12000 ticks: %.3f CPU s", os.clock() - start))
for _, s in ipairs(grid) do
  assert(math.abs(s.vx) < 200 and math.abs(s.vy) < 200 and math.abs(s.r) < 50)
  for _, w in ipairs(s.c.wheels) do
    assert(math.abs(w.omega or 0) < 2000 and math.abs(w.fx) < 1e6 and math.abs(w.fy) < 1e6)
  end
end
