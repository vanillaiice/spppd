-- How near a rival online is to where they really are, over connections like
-- people's: real packets through the real code, late, uneven and some lost.
local h = require("tests.harness")
local line = require("tests.line")
local arena = require("src.sim.arena")
local catalog = require("src.tracks.catalog")
local config = require("src.config")
local garage = require("src.entities.garage")
local hud = require("src.hud")
local Race = require("src.sim.race")
local RemoteDriver = require("src.sim.remote_driver")
local world = require("src.world")

local M, DT = config.METER, config.PHYSICS_DT
local FRAME = 2  -- steps a frame, as at 60 fps
local SEND = 6   -- steps a packet, 20 a second

-- What a driver really did, every step of a lap.
local truth
local function lap()
  if truth then return truth end
  truth = {}
  arena.race({ track = "mirage", seed = 1, laps = 1, bots = { arena.bot({ name = "a" }), arena.bot({ name = "b" }) },
    onStep = function(race, cars)
      local c = cars[1]
      if race.phase == "countdown" or c.finished then return end
      local vx, vy = c.body:getLinearVelocity()
      truth[#truth + 1] = { x = c.curX, y = c.curY, a = c.curA, vx = vx, vy = vy, distance = c.distance }
    end })
  return truth
end

-- A car as network.sendCar reads it.
local function sending(p)
  local wheels = { { slide = 0 }, { slide = 0 }, { slide = 0 }, { slide = 0 } }
  return { curX = p.x, curY = p.y, curA = p.a, ghostTimer = 0, distance = p.distance or 0, lapsDone = 0, lapStart = 0,
    body = { getLinearVelocity = function() return p.vx, p.vy end },
    model = { steer = 0, rpm = 4000, throttle = 1, brake = 0, gear = 3, wheels = wheels, boostState = "ready" } }
end

-- A car for RemoteDriver to drive, in an empty world.
local function shadow(p)
  local body = { x = p.x, y = p.y, a = p.a, vx = p.vx, vy = p.vy, w = 0 }
  function body:getPosition() return self.x, self.y end
  function body:getAngle() return self.a end
  function body:setPosition(x, y) self.x, self.y = x, y end
  function body:setAngle(a) self.a = a end
  function body:setLinearVelocity(x, y) self.vx, self.vy = x, y end
  function body:setAngularVelocity(w) self.w = w end
  local wheels = { { slide = 0 }, { slide = 0 }, { slide = 0 }, { slide = 0 } }
  return { body = body, model = { wheels = wheels }, ghost = function() end, lapsDone = 0, crossed = {}, width = 2 * M }
end

-- Mean and 95th percentile of how far the rival is from the truth, in metres, the
-- mean miss in the distance their place and gap go by, and the worst lurch: the most
-- its speed changes in a thirtieth of a second, in m/s. `stall` freezes the sender's
-- own game that many seconds every 3, as a busy server does the bots': it sends
-- nothing, then drives what it missed at six times the speed, while its clock is right.
local function follow(opts)
  local rows, errs, sum, gap, lurch = lap(), {}, 0, 0, 0
  local stall, at, sent, speeds = math.floor((opts.stall or 0) / DT), 1, 0, {}
  line.race(opts, function(pair)
    local driver, car = RemoteDriver.new(pair.state), nil
    local race = { track = { length = 1e9 }, time = 0 }
    for i = 1, #rows - FRAME, FRAME do
      if i % 360 >= stall then
        at = math.min(i, at + 6 * FRAME)
        sent = sent + FRAME
        if sent >= SEND then
          sent = 0
          pair.sender.sendCar(sending(rows[at]), (i - 1) * DT)
        end
      end
      pair.hearer.update(FRAME * DT)
      if pair.state() then
        car = car or shadow(rows[i])
        for _ = 1, FRAME do
          driver:update(car, race, DT)
          local b = car.body
          b.x, b.y, b.a = b.x + b.vx * DT, b.y + b.vy * DT, b.a + b.w * DT
        end
        local p = rows[i + FRAME]
        if i > 2 / DT then
          errs[#errs + 1] = math.sqrt((car.body.x - p.x) ^ 2 + (car.body.y - p.y) ^ 2) / M
          sum, gap = sum + errs[#errs], gap + math.abs(car.distance - p.distance) / M
          speeds[#speeds + 1] = math.sqrt(car.body.vx ^ 2 + car.body.vy ^ 2) / M
          if speeds[#speeds - 2] then lurch = math.max(lurch, math.abs(speeds[#speeds] - speeds[#speeds - 2])) end
        end
      end
      pair.advance(FRAME * DT)
    end
  end)
  table.sort(errs)
  return sum / #errs, errs[math.floor(#errs * 0.95)], gap / #errs, lurch
end

-- Side by side down a straight, the rival leaning in as rubbing does: their game
-- has them 15 cm into us. How hard our own car is jerked about says how rough the
-- contact feels: m/s of shove a second, the worst step's, and the hits.
local function rub(opts, seconds)
  local jerk, peak, hits, out = 0, 0, 0, 0
  line.race(opts, function(pair)
    local race = Race.new({ mode = "race", track = arena.track(catalog.builtin()[1].name), laps = 2, seed = 1, startDelay = 0.01,
      online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = pair.state } } } })
    local me, rival = race.player, race.cars[2]
    me.driver = { update = function(_, c) c.input.throttle, c.input.brake, c.input.steer = 0.5, 0, 0 end }
    for _ = 1, 30 do race:step(DT) end
    local a = me.body:getAngle()
    local lx, ly = -math.sin(a), math.cos(a)
    local gap = (me.width + rival.width) / 2 - 0.15 * M
    rival.body:setPosition(me.body:getX() + lx * (gap + 0.3 * M), me.body:getY() + ly * (gap + 0.3 * M))
    rival.body:setAngle(a)
    local last, n = nil, 0
    for i = 1, seconds / DT do
      if (i - 1) % SEND == 0 then
        local x, y = me.body:getPosition()
        local vx, vy = me.body:getLinearVelocity()
        pair.sender.sendCar(sending({ x = x + lx * gap, y = y + ly * gap, a = me.body:getAngle(),
          vx = vx - lx * 0.5 * M, vy = vy - ly * 0.5 * M }), i * DT)
      end
      pair.hearer.update(DT)
      world.events = {}
      race:step(DT)
      pair.advance(DT)
      local vx, vy = me.body:getLinearVelocity()
      local across = (vx * lx + vy * ly) / M
      if i * DT > 0.5 then
        for _, e in ipairs(world.events) do if e.carA and e.carB then hits = hits + 1 end end
        local step = math.abs(across - last)
        jerk, peak = jerk + step, math.max(peak, step)
        local dx, dy = rival.body:getX() - me.body:getX() - lx * gap, rival.body:getY() - me.body:getY() - ly * gap
        out, n = out + math.sqrt(dx * dx + dy * dy) / M, n + 1
      end
      last = across
    end
    out = out / n
    race:destroy()
  end)
  return jerk / (seconds - 0.5), peak, hits, out
end

local LINES = {
  { name = "good, 40 ms", delay = 0.04, jitter = 0.005 },
  { name = "usual, 80 ms", delay = 0.08, jitter = 0.015, loss = 0.02 },
  { name = "phone, 120 ms", delay = 0.12, jitter = 0.04, loss = 0.05 },
  { name = "far, 200 ms", delay = 0.2, jitter = 0.03, loss = 0.03 },
}

h.describe("rivals over a slow line", function()
  for _, opts in ipairs(LINES) do
    h.it("a rival is drawn where they are, not where they were: " .. opts.name, function()
      local mean, most, gap = follow(opts)
      print(string.format("        %.2f m out on average, 95%% within %.2f m, distance %.2f m out", mean, most, gap))
      -- Going by when packets arrived put them 1.7, 3.1, 4.3 and 7.5 m behind.
      h.assertTrue(mean < 0.5, "too far from the truth")
      h.assertTrue(most < 1, "now and then too far from it")
      h.assertTrue(gap < 1, "and their place goes by the same moment")
    end)
  end

  h.it("two clocks a little apart cost a little", function()
    for _, clockError in ipairs({ -0.02, 0.02 }) do
      local mean = follow({ delay = 0.08, jitter = 0.015, loss = 0.02, clockError = clockError })
      h.assertTrue(mean < 1.2, string.format("%.2f m out with %.0f ms between the clocks", mean, clockError * 1000))
    end
  end)

  for _, opts in ipairs({
    { name = "the line, 0.2 s", delay = 0.04, jitter = 0.01, freeze = 0.2 },
    { name = "the line, 0.4 s", delay = 0.04, jitter = 0.01, freeze = 0.4 },
    { name = "their game, 0.2 s", delay = 0.04, jitter = 0.01, stall = 0.2 },
    { name = "their game, 0.4 s", delay = 0.04, jitter = 0.01, stall = 0.4 },
  }) do
    h.it("a freeze doesn't stop a rival dead, or fling it after: " .. opts.name, function()
      local mean, most, _, lurch = follow(opts)
      print(string.format("        %.2f m out on average, 95%% within %.2f m, worst lurch %.1f m/s", mean, most, lurch))
      h.assertTrue(mean < 1, "too far from the truth")
      h.assertTrue(lurch < 12, "lurched")
    end)
  end

  h.it("a rival catching up doesn't ram whoever is in the way", function()
    local M30, worst, touched, last = 30 * M, 0, false, nil
    line.race({ delay = 0.04 }, function(pair)
      local race = Race.new({ mode = "race", track = arena.track(catalog.builtin()[1].name), laps = 2, seed = 1, startDelay = 0.01,
        online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = pair.state } } } })
      local me, rival = race.player, race.cars[2]
      me.driver = { update = function(_, c) c.input.throttle, c.input.brake, c.input.steer = 0.3, 0, 0 end }
      race:step(DT)
      race:step(DT)
      local a = me.body:getAngle()
      local fx, fy = math.cos(a), math.sin(a)
      -- Shown just behind us, and really 9 m ahead.
      me.body:setLinearVelocity(fx * M30, fy * M30)
      rival.body:setPosition(me.body:getX() - fx * 6 * M, me.body:getY() - fy * 6 * M)
      rival.body:setAngle(a)
      local x0, y0 = me.body:getX() + fx * 9 * M, me.body:getY() + fy * 9 * M
      for i = 1, 3 / DT do
        local d = M30 * i * DT
        if (i - 1) % SEND == 0 then
          pair.sender.sendCar(sending({ x = x0 + fx * d, y = y0 + fy * d, a = a, vx = fx * M30, vy = fy * M30 }), i * DT)
        end
        pair.hearer.update(DT)
        race:step(DT)
        pair.advance(DT)
        touched = touched or me.touchedCar or (me.shunted or 0) > 0
        local vx, vy = me.body:getLinearVelocity()
        if last then worst = math.max(worst, math.sqrt((vx - last[1]) ^ 2 + (vy - last[2]) ^ 2) / M) end
        last = { vx, vy }
      end
      race:destroy()
    end)
    print(string.format("        hardest shove %.1f m/s", worst))
    h.assertTrue(touched, "it should reach us")
    h.assertTrue(worst < 2, string.format("rammed at %.1f m/s", worst))
  end)

  h.it("on a rival's bumper when their game freezes, nobody hits a wall", function()
    for _, silent in ipairs({ 0.4, 0.7, 0.85, 1, 1.2 }) do
      local worst, last = 0, nil
      line.race({ delay = 0.04 }, function(pair)
        local race = Race.new({ mode = "race", track = arena.track(catalog.builtin()[1].name), laps = 2, seed = 1, startDelay = 0.01,
          online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = pair.state } } } })
        local me, rival = race.player, race.cars[2]
        me.driver = { update = function(_, c) c.input.throttle, c.input.brake, c.input.steer = 0.3, 0, 0 end }
        race:step(DT)
        race:step(DT)
        local a = me.body:getAngle()
        local fx, fy, v = math.cos(a), math.sin(a), 40 * M
        me.body:setLinearVelocity(fx * v, fy * v)
        local x0, y0 = me.body:getX() + fx * 4.7 * M, me.body:getY() + fy * 4.7 * M
        rival.body:setPosition(x0, y0)
        rival.body:setAngle(a)
        rival.body:setLinearVelocity(fx * v, fy * v)
        for i = 1, 3 / DT do
          local t = i * DT
          if (i - 1) % SEND == 0 and (t < 0.5 or t > 0.5 + silent) then
            pair.sender.sendCar(sending({ x = x0 + fx * v * t, y = y0 + fy * v * t, a = a, vx = fx * v, vy = fy * v }), t)
          end
          pair.hearer.update(DT)
          race:step(DT)
          pair.advance(DT)
          local vx, vy = me.body:getLinearVelocity()
          if last then worst = math.max(worst, math.sqrt((vx - last[1]) ^ 2 + (vy - last[2]) ^ 2) / M) end
          last = { vx, vy }
        end
        race:destroy()
      end)
      print(string.format("        silent %.1f s: hardest shove %.1f m/s", silent, worst))
      h.assertTrue(worst < 2, string.format("hit at %.1f m/s", worst))
    end
  end)

  for _, opts in ipairs(LINES) do
    h.it("a rival leaning on us rubs rather than hammers: " .. opts.name, function()
      local jerk, peak, hits = rub(opts, 2)
      print(string.format("        %.2f m/s of shove a second, worst step %.3f m/s, %d hits", jerk, peak, hits))
      h.assertTrue(jerk < 7, "shoved about")
      h.assertTrue(peak < 0.5, "jolted")
      h.assertTrue(hits < 60, "hammered")
    end)
  end

  h.it("a rival who runs into the back of us is still felt", function()
    for _, opts in ipairs(LINES) do
      local gained
      line.race(opts, function(pair)
        local race = Race.new({ mode = "race", track = arena.track(catalog.builtin()[1].name), laps = 2, seed = 1, startDelay = 0.01,
          online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = pair.state } } } })
        local me, rival = race.player, race.cars[2]
        me.driver = { update = function(_, c) c.input.throttle, c.input.brake, c.input.steer = 0, 0, 0 end }
        race:step(DT)
        race:step(DT)
        local a = me.body:getAngle()
        local fx, fy = math.cos(a), math.sin(a)
        local x0, y0 = me.body:getX() - fx * 12 * M, me.body:getY() - fy * 12 * M
        local function put(body, x, y, v)
          body:setPosition(x, y)
          body:setLinearVelocity(fx * v * M, fy * v * M)
        end
        put(rival.body, x0, y0, 20)
        put(me.body, me.body:getX(), me.body:getY(), 12)
        local was
        for i = 1, 2 / DT do
          local d = 20 * M * i * DT
          if (i - 1) % SEND == 0 then
            pair.sender.sendCar(sending({ x = x0 + fx * d, y = y0 + fy * d, a = a, vx = fx * 20 * M, vy = fy * 20 * M }), i * DT)
          end
          pair.hearer.update(DT)
          local before = me:getSpeed()
          race:step(DT)
          pair.advance(DT)
          if me.touchedCar or (me.shunted or 0) > 0 then was = was or before end
          if was then gained = math.max(gained or 0, me:getSpeed() - was) end
        end
        race:destroy()
      end)
      h.assertTrue(gained and gained > 2, string.format("%s: only %.1f m/s", opts.name, gained or 0))
    end
  end)

  h.it("braking is followed to a standstill and no further", function()
    local state = { x = 0, y = 0, a = 0, vx = 2 * M, vy = 0, ax = -20 * M, ay = 0, turn = 0, travel = 0.25,
      steer = 0, rpm = 1000, throttle = 0, brake = 1, gear = 1 }
    local car = shadow({ x = 0, y = 0, a = 0, vx = 0, vy = 0 })
    local driver = RemoteDriver.new(function() return state, 0.05 end)
    for _ = 1, 240 do
      driver:update(car, { track = { length = 1e9 }, time = 0 }, DT)
      car.body.x = car.body.x + car.body.vx * DT
    end
    h.assertNear(car.body.x / M, 0.1, 0.02, "2 m/s at 20 m/s² is 10 cm")
  end)

  h.it("a packet held up on the way is counted as late, within reason", function()
    line.race({ delay = 0.1 }, function(pair)
      local at = { x = 0, y = 0, a = 0, vx = 0, vy = 0 }
      local function hear()
        pair.sender.sendCar(sending(at), 0)
        for _ = 1, 20 do
          pair.hearer.update(0.01)
          pair.advance(0.01)
        end
        return (pair.state())
      end
      h.assertEq(hear().travel, 0, "no race clock yet, so nothing to go by")
      pair.advance(1)
      h.assertNear(hear().travel, 0.1, 0.011)
      -- A clock that's wrong, by accident or not, can only move a car so far.
      pair.sender.startLocal = pair.sender.startLocal + 60
      h.assertEq(hear().travel, 0.5)
      pair.sender.startLocal = pair.sender.startLocal - 120
      h.assertEq(hear().travel, 0, "and never back in time")
    end)
  end)

  h.it("nobody has won until every rival is known to be behind", function()
    local race = Race.new({ mode = "race", track = arena.track("mirage"), laps = 1, seed = 1,
      online = { slot = 1, peers = { { slot = 2, spec = garage[2], state = function() end }, { slot = 3, spec = garage[3], state = function() end } } } })
    local me, near, far = race.player, race.cars[2], race.cars[3]
    near.seen, far.seen = 59.9, 60.2
    h.assertTrue(race:placeSettled(me), "nothing to settle before the line")
    me.finished, me.finishTime = true, 60
    h.assertTrue(not race:placeSettled(me), "one was last heard of before we finished")
    h.assertEq((hud.finishHeading(1, false, nil, true)), "FINISHED")
    near.seen = 60
    h.assertTrue(race:placeSettled(me), "both were still out there when we finished")
    h.assertEq((hud.finishHeading(1, false, nil, false)), "YOU WIN")
    near.seen = 59.9
    near.finished, near.finishTime = true, 59.95
    h.assertTrue(race:placeSettled(me), "beaten, and known to be")
    near.finished, near.finishTime, near.seen = false, nil, nil
    h.assertTrue(race:placeSettled(me), "a game too old to say isn't waited for")
    race:destroy()
  end)
end)

return { follow = follow, rub = rub, LINES = LINES }
