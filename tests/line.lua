-- A bad connection for the tests: packets that take time, arrive unevenly and out
-- of order, and go missing. The same one goes round a real socket, for the tests
-- with a relay, or between two games in this process on a clock of the test's own,
-- which takes no time to run and comes out the same every time.
local line = {}

-- Wraps a socket. `opts`: `delay` seconds each way, `jitter` seconds either side of
-- it, `loss` the share that never arrives, and `rng`. `freeze` holds everything up
-- for that many seconds, every `freezeEvery`, and then lets it through at once.
function line.rough(real, opts)
  local rng = opts.rng or love.math.newRandomGenerator(opts.seed or 1)
  local delay, jitter, loss = opts.delay or 0, opts.jitter or 0, opts.loss or 0
  local out, back = {}, {}
  local freeze, every = opts.freeze or 0, opts.freezeEvery or 3
  local function hold(queue, data)
    if rng:random() < loss then return end
    local at = love.timer.getTime() + math.max(0, delay + (rng:random() * 2 - 1) * jitter)
    local into = at % every
    if into < freeze then at = at - into + freeze end
    queue[#queue + 1] = { at = at, data = data }
  end
  -- The first due, in the order they come due rather than the order they were sent.
  local function due(queue)
    local first
    for i, p in ipairs(queue) do
      if p.at <= love.timer.getTime() and (not first or p.at < queue[first].at) then first = i end
    end
    return first and table.remove(queue, first).data
  end
  local function flush()
    for data in due, out do real:send(data) end
  end
  return {
    send = function(_, data)
      hold(out, data)
      flush()
    end,
    receive = function()
      flush()
      for data in function() return real:receive() end do hold(back, data) end
      return due(back)
    end,
    close = function() real:close() end,
  }
end

-- Runs `test(pair)` with two games mid-race, one sending and one hearing it over
-- `opts`' line, with `clockError` seconds between their idea of the race clock.
-- pair.now is the time, which only pair.advance(dt) moves.
function line.race(opts, test)
  local pair = { now = 1000 }
  local timer = love.timer.getTime
  love.timer.getTime = function() return pair.now end
  function pair.advance(dt) pair.now = pair.now + dt end
  local wire = {}
  local function game(slot, other, udp, started)
    local client = love.filesystem.load("src/network_manager.lua")()
    client.status, client.slot, client.leader, client.round = "racing", slot, 1, 1
    client.peers = { [other] = {} }
    client.startLocal, client.lastHeard, client.udp = started, pair.now, udp
    client.resendTimer = math.huge  -- only the cars' packets are wanted
    return client
  end
  pair.sender = game(2, 1, { send = function(_, data) wire[#wire + 1] = "2|" .. data end, receive = function() end }, pair.now)
  pair.hearer = game(1, 2, line.rough({ send = function() end, receive = function() return table.remove(wire, 1) end }, opts),
    pair.now + (opts.clockError or 0))
  pair.state = pair.hearer.stateOf(2)
  local ok, err = pcall(test, pair)
  love.timer.getTime = timer
  if not ok then error(err, 0) end
end

return line
