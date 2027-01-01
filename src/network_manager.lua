-- Online racing through the UDP relay in server/. A host opens a room and up to
-- three others join with its code, or the relay makes a room for whoever is
-- looking (quick match) and picks its race. The seat numbers come from the relay,
-- and the lowest seat in the room is the leader: it sets the race and calls the
-- start, which in a quick match is when the relay's countdown runs out.
--
-- Nothing here waits for an answer. Everyone repeats their state four times a
-- second until it stops mattering, so a lost packet costs a quarter of a second
-- and there are no acknowledgements to track.
--
-- Packets only ever grow at the end. Every reader takes the fields it knows and
-- ignores any after them, and ignores packets it doesn't know, so a later 3.x game
-- can add to the protocol without leaving earlier ones behind. See FEATURES.
-- The browser build has no sockets, and no online play.
local hasSocket, socket = pcall(require, "socket")
if not hasSocket then socket = nil end
local config = require("src.config")
local t = require("src.text")
local compat = require("src.compat")
local catalog = require("src.tracks.catalog")
local wire = require("src.tracks.wire")
local account = require("src.account")
local net = require("src.net_http")

local network = {
  status = "idle",  -- idle | connecting | lobby | loading | racing | error
  message = "",
  roomCode = "",
  slot = nil,       -- my seat
  leader = nil,     -- the lowest seat in the room
  peers = {},       -- everyone else in the room, by seat
  setup = nil,      -- the race as the leader has set it
  round = 0,        -- which race this is. 0 until the first one starts
  ready = false,    -- true when the game should build the race
  lost = nil,       -- why the connection went, if it went during a race
  vote = 0,         -- the round this player asked for from the results
  match = nil,      -- the relay's race, in a room it made
  rated = nil,      -- a ranked race's result, once the relay has decided it
}

-- Changes only for a break, which the relay refuses to mix in one room. All of
-- 3.x is protocol 5.
network.PROTOCOL = 5
-- What this game can do on top of protocol 5. A 3.x release that adds something
-- older 3.x games can't follow raises it, and a race that needs it says so in
-- the setup's `needs`, so the host only starts it when everyone can. 2 adds the
-- race clock to sync, which ranked races need. 3 is the built-in tracks 5.0
-- redrew and added: the relay makes rooms for 3 apart from older games, which
-- would build another road from the same track name. 4 is ELIMINATION in a
-- hosted room: the mode in the setup, and each car's lap line crossings in sync.
network.FEATURES = 4
-- The modes a hosted room can race, and the FEATURES level each needs.
network.MODES = { race = 0, elimination = 4 }
network.MAX_PLAYERS = 4

local RESEND = 0.25
local TIMEOUT = 6
local CHUNK_BYTES = 1000
local MAX_CHUNKS = math.ceil(wire.MAX_BYTES / CHUNK_BYTES)
local CHUNKS_PER_ASK = 8
local CLOCK_SAMPLES = 8
local CLOCK_NEEDED = 3      -- pings answered before a clock is trusted
local START_LEAD = 1        -- from calling the start to the first light
local LOAD_LIMIT = 20       -- nobody waits longer than this for a slow loader
local REGISTER_BYTES = 64   -- what the relay asks for before it answers at all
local RETRY_AFTER = 2.5     -- silence in a room before trying to get back in
local RESOCKET = 2          -- a fresh socket this often while trying, in case the network changed
local BACK_LIMIT = 35       -- the relay keeps a seat for 5 + 30 s
local KICK_LIMIT = 3        -- seconds to keep asking for a vote to count
local MAX_TRAVEL = 0.5      -- the longest a packet is taken to have been on its way
local BEND_GAP = 0.3        -- two packets further apart than this say nothing about a bend
local BEND_LIMIT = 40 * config.METER  -- m/s²; past this it was a crash, not a corner

-- What the relay says when its countdown ran out and nobody started. The game
-- looks for another race by itself.
network.NOT_STARTED = "The race didn't start"

-- What a real car can send. Anything past these is someone's own client, and it
-- mustn't reach Box2D or a sound's pitch.
local STATE_LIMITS = {
  x = 1e7, y = 1e7, a = 100, vx = 1e5, vy = 1e5, steer = 2, rpm = 30000, distance = 1e9, finish = 1e6,
  lap = 1e4, lapAt = 1e6, seen = 1e6, clock = 1e6,
}

local function now()
  return love.timer.getTime()
end

function network.generateCode()
  local letters = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
  local out = {}
  for i = 1, 6 do
    local n = love.math.random(1, #letters)
    out[i] = letters:sub(n, n)
  end
  return table.concat(out)
end

-- Packets -----------------------------------------------------------------

-- Splits on |, keeping empty fields.
local function split(str)
  local out = {}
  for field in (str .. "|"):gmatch("([^|]*)|") do out[#out + 1] = field end
  return out
end

-- The first n fields of a packet, or nil if it has fewer. A pattern can be
-- anchored at both ends of this and still let a later game add fields after it.
local function head(str, n)
  local parts = split(str)
  if #parts < n then return nil end
  return table.concat(parts, "|", 1, n)
end

local FLAG_HORN, FLAG_REVERSE, FLAG_BOOST, FLAG_LOW, FLAG_HIGH, FLAG_GHOST, FLAG_WRECK = 1, 2, 4, 8, 16, 32, 64

local function flagged(flags, bit)
  return flags % (bit * 2) >= bit
end

function network.packState(s)
  local flags = (s.horn and FLAG_HORN or 0) + (s.reverse and FLAG_REVERSE or 0) + (s.boost and FLAG_BOOST or 0)
    + (s.lowBeam and FLAG_LOW or 0) + (s.highBeam and FLAG_HIGH or 0) + (s.ghost and FLAG_GHOST or 0)
    + (s.wreck and FLAG_WRECK or 0)
  -- CLOCK, last, came with FEATURES 2: the shared race clock when it was sent, for
  -- a ranked race's referee. Earlier readers stop before it.
  -- LAP|LAPAT|SEEN came with FEATURES 4: the laps done, the race time the last of
  -- them was crossed, and the race time now. ELIMINATION decides who's out from
  -- these, so every screen agrees whatever order the packets come in.
  return string.format("sync|%d|%d|%.1f|%.1f|%.3f|%.1f|%.1f|%.3f|%d|%.2f|%.2f|%d|%d|%.2f|%.0f|%.3f|%.3f|%d|%.3f|%.3f",
    s.round or 0, s.seq or 0, s.x, s.y, s.a, s.vx, s.vy, s.steer, s.rpm, s.throttle, s.brake, s.gear, flags,
    s.slide or 0, s.distance or 0, s.finish or 0, s.clock or 0, s.lap or 0, s.lapAt or 0, s.seen or 0)
end

local STATE_FIELDS = { "round", "seq", "x", "y", "a", "vx", "vy", "steer", "rpm", "throttle", "brake", "gear",
  "flags", "slide", "distance", "finish" }

function network.unpackState(str)
  local parts = split(str)
  if parts[1] ~= "sync" or #parts < #STATE_FIELDS + 1 then return nil end
  local out = {}
  for i, name in ipairs(STATE_FIELDS) do
    local value = tonumber(parts[i + 1])
    -- Written so that NaN fails it too, and tonumber will read "inf" and "nan".
    if value == nil or not (math.abs(value) <= (STATE_LIMITS[name] or 1e15)) then return nil end
    out[name] = value
  end
  -- The shared race clock when it was sent, from a game that says, which puts 0
  -- while it has none.
  local clock = tonumber(parts[18] or "")
  if clock and clock ~= 0 and math.abs(clock) <= STATE_LIMITS.clock then out.clock = clock end
  -- The lap crossings, from a game that sends them.
  local lap, lapAt, seen = tonumber(parts[19] or ""), tonumber(parts[20] or ""), tonumber(parts[21] or "")
  if lap and lapAt and seen and math.abs(lap) <= STATE_LIMITS.lap and math.abs(lapAt) <= STATE_LIMITS.lapAt
    and math.abs(seen) <= STATE_LIMITS.seen then
    out.lap, out.lapAt, out.seen = math.max(0, math.floor(lap)), lapAt, seen
  end
  local function clamp(name, low, high) out[name] = math.max(low, math.min(high, out[name])) end
  out.gear = math.floor(out.gear)
  out.flags = math.floor(out.flags)
  clamp("gear", 0, 12)
  clamp("flags", 0, 127)
  clamp("slide", 0, 1)
  clamp("rpm", 0, 30000)
  clamp("throttle", 0, 1)
  clamp("brake", 0, 1)
  out.horn = flagged(out.flags, FLAG_HORN)
  out.reverse = flagged(out.flags, FLAG_REVERSE)
  out.boost = flagged(out.flags, FLAG_BOOST)
  out.lowBeam = flagged(out.flags, FLAG_LOW)
  out.highBeam = flagged(out.flags, FLAG_HIGH)
  out.ghost = flagged(out.flags, FLAG_GHOST)
  out.wreck = flagged(out.flags, FLAG_WRECK)
  return out
end

-- Cheat codes that change how a car looks or sounds: neon, the tune horn, and the
-- flames, as a count of how many times they've been lit and the seconds left on
-- the last, then the same for the burst of bangs and the shots left in it, which
-- games from before it leave out. A packet of its own, so a game without them ignores it, and sent twice
-- a second, so a lost one costs half a second of fire at most.
function network.packLook(l)
  return string.format("look|%d|%d|%d|%d|%.2f|%d|%d", l.round or 0, l.neon and 1 or 0, l.tune and 1 or 0,
    l.flames or 0, l.flameLeft or 0, l.bursts or 0, l.shotsLeft or 0)
end

function network.unpackLook(str)
  local known = head(str, 6)
  if not known then return nil end
  local round, neon, tune, flames, left = known:match("^look|(%d+)|([01])|([01])|(%d+)|([%d%.]+)$")
  if not round then return nil end
  local parts = split(str)
  local function count(part) return tonumber(part and part:match("^%d+$")) or 0 end
  return { round = tonumber(round), neon = neon == "1", tune = tune == "1", flames = tonumber(flames),
    flameLeft = math.min(5, tonumber(left) or 0),
    bursts = count(parts[7]), shotsLeft = math.min(30, count(parts[8])) }
end

-- Who I am, what I've got and what I want: car, paint, whether I hold the track,
-- the round I'm ready to start, the round I've asked for, what I can do, and the
-- handling and gearbox I drive with. 3.0 games stop before the handling, and
-- drive ARCADE themselves.
local HANDLINGS = { arcade = true, sport = true, sim = true }
local GEARBOXES = { auto = true, manual = true }

function network.packHello(h)
  return string.format("hello|%s|%d|%d|%d|%d|%d|%s|%s|%s", h.car, h.paint, h.have and 1 or 0, h.ready or 0, h.vote or 0,
    h.features or 0, h.handling or "", h.gearbox or "", h.race or "")
end

function network.unpackHello(str)
  local known = head(str, 7)
  if not known then return nil end
  local car, paint, have, ready, vote, features = known:match("^hello|([%w_%-]+)|(%d+)|([01])|(%d+)|(%d+)|(%d+)$")
  if not car then return nil end
  local parts = split(str)
  return { car = car, paint = tonumber(paint), have = have == "1", ready = tonumber(ready), vote = tonumber(vote),
    features = tonumber(features),
    handling = HANDLINGS[parts[8]] and parts[8] or nil, gearbox = GEARBOXES[parts[9]] and parts[9] or nil,
    race = parts[10] and parts[10]:match("^%x+:%d+:%a+$") or nil }
end

-- Which race a hello's rematch vote is for: the track, laps and time of day. A
-- game from before saying so sends none, and its vote counts as it always did.
local function raceKey(setup)
  return setup and string.format("%s:%d:%s", setup.hash, setup.laps, setup.time) or nil
end

-- The relay's race in a room it made: event|match|KIND|TRACK|LAPS|TIME|STARTIN|
-- ONLINE|VOTES, given here without "event|match|". STARTIN is whole seconds until
-- the room stops filling, or -1 while it has one driver. VOTES is seat:count,...
-- A relay with track picks adds PICKS (seat:track,...) and OPEN (1 while they
-- can still change the track).
function network.unpackMatch(rest)
  local f = split(rest)
  if #f < 7 then return nil end
  local kind, track, laps, time = f[1]:match("^%a+$"), f[2]:match("^[%w_]+$"), tonumber(f[3]), f[4]:match("^%a+$")
  local startIn, online = tonumber(f[5]), tonumber(f[6])
  if not kind or not track or not laps or not time or not startIn or not online then return nil end
  local votes = {}
  for seat, count in f[7]:gmatch("(%d+):(%d+)") do votes[tonumber(seat)] = tonumber(count) end
  local picks = {}
  for seat, id in (f[8] or ""):gmatch("(%d+):([%w_]+)") do picks[tonumber(seat)] = id end
  local ready = {}
  for seat in (f[10] or ""):gmatch("%d+") do ready[tonumber(seat)] = true end
  return {
    kind = kind, track = track, laps = math.max(config.LAPS_MIN, math.min(config.LAPS_MAX, math.floor(laps))),
    time = time, startIn = startIn, online = math.max(0, math.floor(online)), votes = votes,
    picks = picks, canPick = f[9] ~= nil, open = f[9] == "1",
    ready = ready, canReady = f[10] ~= nil,
  }
end

-- The race, when it starts, and the FEATURES level it needs from everyone. MODE,
-- last, came with FEATURES 4; a setup without it is a race.
function network.packSetup(s)
  return string.format("setup|%d|%s|%d|%d|%s|%.3f|%s|%d|%s", s.round, s.hash, s.chunks, s.laps, s.time, s.startAt or 0,
    s.title, s.needs or 0, s.mode or "race")
end

function network.unpackSetup(str)
  local known = head(str, 9)
  if not known then return nil end
  local round, hash, chunks, laps, time, startAt, title, needs =
    known:match("^setup|(%d+)|(%x+)|(%d+)|(%d+)|(%a+)|([%d%.]+)|([^|]*)|(%d+)$")
  if not round then return nil end
  local mode = split(str)[10] or ""
  return {
    round = tonumber(round), hash = hash, chunks = tonumber(chunks),
    laps = math.max(config.LAPS_MIN, math.min(config.LAPS_MAX, tonumber(laps))),
    time = time, startAt = tonumber(startAt) or 0, title = wire.cleanTitle(title), needs = tonumber(needs),
    mode = network.MODES[mode] and mode or "race",
  }
end

-- Sending -----------------------------------------------------------------

local function send(data)
  if network.udp then network.udp:send(data) end
end

local function myHello()
  local me = network.me
  return {
    car = me.car, paint = me.paint, have = network.def ~= nil,
    ready = network.loaded and network.clockReady() and network.round or 0,
    vote = network.vote, features = network.FEATURES, handling = me.handling, gearbox = me.gearbox,
    race = raceKey(network.setup),
  }
end

-- Asks the relay for a seat: a new one to host or join, a quick match, or my own
-- one back. The relay answers the first ask with a cookie, and seats whoever
-- repeats it. After the token: FEATURES, then ACCOUNT and PROOF, which sign the
-- seat in as this game's driver if it has one, and for a quick match MODE and DATA.
local function register(intent)
  local id, proof = account.seatFields(intent, network.cookie)
  local text = string.format("event|%s|%d|%s|%s|%s|%d|%s|%s|", intent, network.PROTOCOL,
    intent == "queue" and "" or network.roomCode, network.cookie or "", network.token or "", network.FEATURES, id, proof)
  if intent == "queue" then text = text .. (network.mode or "quick") .. "||" end
  -- Padded, so the relay's answer to someone who isn't listening is never bigger
  -- than what was sent to it.
  send(text .. string.rep(".", REGISTER_BYTES - #text))
end

local function publish()
  local setup = network.setup
  send(network.packSetup({
    round = network.round, hash = setup.hash, chunks = setup.chunks, laps = setup.laps,
    time = setup.time, startAt = network.startLocal, title = setup.title, needs = setup.needs, mode = setup.mode,
  }))
end

-- The clock ---------------------------------------------------------------

-- Everyone counts down on the leader's clock. Half a ping is the best guess at
-- how long a packet took, and the quickest ping is the one least held up.
function network.clockReady()
  return network.isLeader() or #network.clock >= CLOCK_NEEDED
end

local function clockOffset()
  if network.isLeader() then return 0 end
  local best
  for _, sample in ipairs(network.clock) do
    if not best or sample.rtt < best.rtt then best = sample end
  end
  return best and best.offset
end

local function onPong(sentAt, leaderTime)
  local t = now()
  local rtt = t - sentAt
  if rtt < 0 then return end
  local clock = network.clock
  clock[#clock + 1] = { rtt = rtt, offset = leaderTime + rtt / 2 - t }
  if #clock > CLOCK_SAMPLES then table.remove(clock, 1) end
end

-- Seconds until lights out on this machine, or nil before the start is called.
-- Goes negative once the race is under way, which makes it the race clock too.
function network.startIn()
  return network.startLocal and network.startLocal - now()
end

-- Rooms and rounds ---------------------------------------------------------

function network.isLeader()
  return network.slot ~= nil and network.slot == network.leader
end

local function peerList()
  local out = {}
  for slot, peer in pairs(network.peers) do
    peer.slot = slot
    out[#out + 1] = peer
  end
  table.sort(out, function(a, b) return a.slot < b.slot end)
  return out
end
network.peerList = peerList

local function clockText(seconds)
  seconds = math.max(0, math.ceil(seconds))
  return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Whether this room is one the relay made, for a quick match.
function network.isMatch()
  return network.match ~= nil
end

function network.statusText()
  if network.status == "connecting" then
    return network.role == "queue" and t("net.lookingForRace") or t("net.connecting")
  end
  if network.backSince then return t("net.gettingBack") end
  if network.status == "lobby" and network.match then
    local match = network.match
    if network.download then
      return t("net.gettingTrack", { percent = math.floor(100 * network.download.got / network.download.count) })
    end
    if not match.startAt then
      return t("net.lookingForDrivers", { time = clockText(now() - (network.queuedAt or now())),
        online = match.online })
    end
    local left = match.startAt - now()
    if left > 0 then return t("net.startsIn", { time = clockText(left) }) end
    return t("net.startsWithTrack")
  end
  if network.status == "lobby" then
    if network.download then
      return t("net.gettingTrack", { percent = math.floor(100 * network.download.got / network.download.count) })
    end
    if not next(network.peers) then return t("net.waitingForDrivers", { code = network.roomCode }) end
    if network.isLeader() then
      if network.canStart() then return t("net.everyoneHere") end
      if network.roomFeatures() < (network.setup and network.setup.needs or 0) then
        return t("net.tooOld")
      end
      return t("net.driversGettingTrack")
    end
    return t("net.waitingForHost")
  end
  if network.status == "loading" then return t("net.starting") end
  if network.status == "error" then return network.message end
  return ""
end

-- The FEATURES level everyone in the room has, as far as their hellos say.
function network.roomFeatures()
  local level = network.FEATURES
  for _, peer in pairs(network.peers) do level = math.min(level, peer.features or 0) end
  return level
end

-- Everyone needs to be known, here, holding the track and able to run the race
-- before the host can start.
function network.canStart()
  if network.status ~= "lobby" or not network.isLeader() or not next(network.peers) then return false end
  local needs = network.setup and network.setup.needs or 0
  for _, peer in pairs(network.peers) do
    if not peer.have or peer.away or (peer.features or 0) < needs then return false end
  end
  return true
end

-- The countdown to a quick match's start, as a time on this machine.
local function matchDeadline(match, previous)
  if match.startIn < 0 then return nil end
  local deadline = now() + match.startIn
  -- The relay rounds up to whole seconds, so keep the first reading unless the
  -- start moved: a full grid starts sooner.
  if previous and math.abs(deadline - previous) < 1.5 then return previous end
  return deadline
end

-- The built-in track a quick match races on, from this game's own copy.
local function matchEntry(id)
  for _, entry in ipairs(catalog.builtin()) do
    if entry.name == id then return entry end
  end
  return nil
end

-- A quick match's title, before the leader's setup says it.
function network.matchTitle()
  local entry = network.match and matchEntry(network.match.track)
  return entry and entry.title
end

local function beginRound(round)
  network.round = round
  network.startLocal = nil
  network.loaded = false
  network.vote = 0
  network.loadingSince = now()
  network.status = "loading"
  network.pending = true
  -- Whoever left before now isn't on this grid, and their seat may be someone else's.
  network.departures = {}
  for _, peer in pairs(network.peers) do peer.state, peer.look = nil, nil end
end

function network.startRace()
  if not network.canStart() then return end
  send("event|lock|")
  beginRound(1)
  publish()
end

-- Track picks in a quick match. The relay races the track most of the room
-- picked, and stops taking picks a few seconds before the start so every game
-- has the same one. The pick is kept for the next quick match too.
local PICK_CLOSE = 3  -- seconds, as the relay's pickClose

function network.picksOpen()
  local match = network.match
  if not match or not match.canPick or not match.open or network.status ~= "lobby" then return false end
  return not match.startAt or match.startAt - now() > PICK_CLOSE
end

-- `id` is a built-in track's name, or nil for any.
function network.pickTrack(id)
  network.myPick = id
  if network.picksOpen() then send("event|pick|" .. (id or "any") .. "|") end
end

-- How many in the room picked each track, by name.
function network.pickCounts()
  local counts = {}
  for _, id in pairs(network.match and network.match.picks or {}) do counts[id] = (counts[id] or 0) + 1 end
  return counts
end

-- START NOW in a quick match: once everyone in the room wants to, the relay
-- starts as soon as picks close, without waiting out the fill.
function network.canReady()
  return network.picksOpen() and network.match.canReady
end

function network.setReady(want)
  network.myReady = want
  if network.canReady() then send("event|ready|" .. (want and "1" or "0") .. "|") end
end

-- How many in the room want to start now, and how many are in it.
function network.readyCount()
  local ready, total = 0, 1
  for _ in pairs(network.peers) do total = total + 1 end
  for _ in pairs(network.match and network.match.ready or {}) do ready = ready + 1 end
  return ready, total
end

local function readyPending()
  local match = network.match
  return match and network.slot and network.canReady() and (match.ready[network.slot] or false) ~= (network.myReady or false)
end

-- Until the relay says it has this game's pick, it's asked again.
local function pickPending()
  local match = network.match
  return match and network.slot and network.picksOpen() and match.picks[network.slot] ~= network.myPick
end

-- A quick match with three or more drivers can vote one out. Two votes do it.
function network.canVoteOut()
  if not network.match then return false end
  local count = 0
  for _ in pairs(network.peers) do count = count + 1 end
  return count >= 2
end

-- Votes to remove the driver in a seat, repeated until the relay counts it.
function network.voteOut(seat)
  if not network.canVoteOut() or not network.peers[seat] then return end
  network.votedOut[seat] = true
  network.kicking = { seat = seat, from = network.match.votes[seat] or 0, since = now() }
  send(string.format("event|kick|%d|", seat))
end

function network.hasVotedOut(seat)
  return network.votedOut[seat] == true
end

-- The race is built and on the grid.
function network.raceLoaded()
  network.loaded = true
  network.status = "racing"
end

-- What the game needs to build the race.
function network.raceConfig()
  local setup = network.setup
  return {
    def = network.def, title = setup.title, laps = setup.laps, time = setup.time, mode = setup.mode or "race",
    slot = network.slot, peers = peerList(),
  }
end

-- Whether this room is a ranked race.
function network.isRanked()
  return network.match ~= nil and network.match.kind == "ranked"
end

-- The relay's verdict on a ranked race: event|rated|ROUND|seat:place:rating:delta:outcome,…|NOTE.
-- NOTE says why it didn't count, or is empty.
function network.unpackRated(rest)
  local f = split(rest)
  local round = tonumber(f[1] or "")
  if not round or not f[2] then return nil end
  local seats = {}
  for seat, place, rating, delta, outcome in f[2]:gmatch("(%d+):(%d+):(%d+):(%-?%d+):(%a+)") do
    seats[tonumber(seat)] = { place = tonumber(place), rating = tonumber(rating), delta = tonumber(delta), outcome = outcome }
  end
  local note = (f[3] or ""):sub(1, 80)
  return { round = round, seats = seats, note = note ~= "" and note or nil }
end

-- A rematch needs someone to race, and everyone still here to agree to it. A
-- ranked race has none: RACE AGAIN looks for another.
function network.canRematch()
  return network.status == "racing" and next(network.peers) ~= nil and not network.isRanked()
end

function network.voteRematch()
  if network.canRematch() then network.vote = network.round + 1 end
end

function network.hasVoted()
  return network.vote > network.round
end

-- How many of the others have asked for the rematch, out of how many.
function network.rematchCount()
  local voted, total = 0, 0
  for _, peer in pairs(network.peers) do
    total = total + 1
    -- A vote for the race before the host changed it doesn't count.
    local current = not peer.race or peer.race == raceKey(network.setup)
    if peer.vote and peer.vote > network.round and current then voted = voted + 1 end
  end
  return voted, total
end

-- Who has left since this was last asked.
function network.takeDepartures()
  local out = network.departures
  network.departures = {}
  return out
end

-- What the race should tell the player about connections since this was last
-- asked: { kind = "away" | "back" } for this game, and { kind = "peerAway" |
-- "peerBack", slot } for the others.
function network.takeNotices()
  local out = network.notices
  network.notices = {}
  return out
end

local function notice(kind, slot, count)
  network.notices[#network.notices + 1] = { kind = kind, slot = slot, count = count }
end

-- Connecting --------------------------------------------------------------

-- Lets go of the socket without telling the relay, which keeps the seat.
local function dropSocket()
  if network.udp then
    network.udp:close()
    network.udp = nil
  end
end

local function closeSocket()
  if network.udp then network.udp:send("event|leave|") end
  dropSocket()
end

local function reset()
  network.peers = {}
  network.departures = {}
  network.notices = {}
  network.cookie, network.token = nil, nil
  network.backSince, network.resocketAt = nil, nil
  network.slot, network.leader = nil, nil
  network.setup, network.def, network.download = nil, nil, nil
  network.clock = {}
  network.round = 0
  network.startLocal = nil
  network.loaded = false
  network.pending = false
  network.ready = false
  network.vote = 0
  network.lost = nil
  network.match = nil
  network.matchHash = nil
  network.kicking = nil
  network.votedOut = {}
  network.names = {}
  network.locked = false
  network.myReady = false
  network.rated = nil
  network.lookup = nil
end

function network.fail(message)
  closeSocket()
  reset()
  network.status = "error"
  network.message = message
end

-- A host's race as the setup the others get, or nil for a track too big to share.
local function raceSetup(race)
  local text, hash = catalog.fingerprint(race.def)
  if #text > wire.MAX_BYTES or not wire.decode(text) then return nil end
  local mode = network.MODES[race.mode or "race"] and race.mode or "race"
  return {
    hash = hash, chunks = math.ceil(#text / CHUNK_BYTES), laps = race.laps,
    time = race.time, title = wire.cleanTitle(race.title), mode = mode,
    needs = math.max(race.needs or 0, network.MODES[mode]),
  }
end

-- Whether this driver can change car now: in the room before the start, or
-- between races. Hellos carry the car with the rematch vote, so a change drops
-- the vote, and the next race can't start on the car the others last heard of.
function network.canChangeCar()
  return network.status == "lobby" or (network.status == "racing" and network.round > 0)
end

function network.setMe(me)
  if not network.canChangeCar() then return false end
  network.me = me
  network.vote = 0
  return true
end

-- The host of a room they made can change its race in the room, or between
-- races for the rematch. A quick match's race is the relay's.
function network.canChangeRace()
  return network.isLeader() and not network.match and network.role == "host"
    and (network.status == "lobby" or (network.status == "racing" and network.round > 0))
end

-- Asks for the rematch again from everyone: they agreed to another track.
function network.changeRace(race)
  if not network.canChangeRace() then return false end
  local setup = raceSetup(race)
  if not setup then return false, t("net.trackTooBig") end
  network.def, network.setup = race.def, setup
  network.vote = 0
  return true
end

-- `me` is { car, paint, handling, gearbox }. A host also passes `race`: { def,
-- title, laps, time }. A quick match connects with the role "queue" and a `mode`.
function network.connect(host, port, role, code, me, race, mode)
  network.disconnect()
  network.mode = mode
  if race then
    local setup = raceSetup(race)
    if not setup then
      network.fail(t("net.trackTooBig"))
      return
    end
    network.def, network.setup = race.def, setup
  end

  if not socket then
    network.fail(t("net.needsDownload"))
    return
  end
  network.role = role
  network.roomCode = code
  network.me = me
  network.status = "connecting"
  network.queuedAt = now()
  -- The name is looked up on a thread, so the game doesn't stop for DNS. Until the
  -- answer there's no socket, and update waits; disconnect or another connect
  -- drops it.
  local lookup = {}
  network.lookup = lookup
  net.lookup(host, port, function(ip, why)
    if network.lookup ~= lookup then return end
    network.lookup = nil
    local udp = ip and socket.udp()
    local ok, err = false, why
    if udp then
      udp:settimeout(0)
      ok, err = udp:setpeername(ip, port)
    end
    if not ok then
      if udp then udp:close() end
      network.fail(t("net.cantReach", { host = tostring(host), why = tostring(err) }))
      return
    end
    network.udp = udp
    -- Kept as a number, so getting back in never waits on a name lookup.
    network.address = { ip, port }
    network.lastHeard = now()
    network.resendTimer = 0
    register(role)
  end)
end

-- Looks for a race with whoever else is looking. The relay picks the room and
-- the race.
function network.queue(host, port, me, mode)
  network.connect(host, port, "queue", "", me, nil, mode or "quick")
end

-- Leaves this room and looks for another race, with the same car and setup.
function network.findAnother()
  local address, me, mode = network.address, network.me, network.mode
  if not address or not me then return end
  network.queue(address[1], address[2], me, mode)
end

-- A joiner keeps the code they typed, to try again. A host's own code or a quick
-- match's is no use once out: a friend can't get in with either.
local function forgetCode()
  if network.role == "host" or network.role == "queue" then network.roomCode = "" end
  network.role = nil
end

function network.disconnect()
  closeSocket()
  forgetCode()
  reset()
  network.status = "idle"
  network.message = ""
end

local function connectionLost(reason)
  if network.round > 0 then
    -- The race can finish without anyone else, so only the others go.
    network.lost = reason
    for slot in pairs(network.peers) do network.departures[#network.departures + 1] = slot end
    network.peers = {}
    closeSocket()
    network.vote = 0
    -- And there's no getting back in.
    network.backSince, network.token = nil, nil
  else
    network.fail(reason)
  end
end

-- Starts trying to get back into the room from a fresh socket. The race goes on
-- meanwhile, and the others see this car as a ghost until it's back.
local function startBack()
  network.backSince = now()
  network.resocketAt = now()
  notice("away")
end

local function resocket()
  network.resocketAt = now() + RESOCKET
  dropSocket()
  local udp = socket.udp()
  udp:settimeout(0)
  if not udp:setpeername(network.address[1], network.address[2]) then
    udp:close()
    return
  end
  network.udp = udp
  -- A cookie belongs to an address, and this is a new one.
  network.cookie = nil
  register("back")
end

local function onRoom(rest)
  local fields = split(rest)
  local slot, seats = (fields[1] or ""):match("^%d+$"), (fields[3] or ""):match("^[%d,]*$")
  if not slot or not seats or not (fields[4] or ""):match("^[01]$") then return end
  network.slot = tonumber(slot)
  network.locked = fields[4] == "1"
  if fields[5] and fields[5]:match("^[%w_%-]+$") then network.token = fields[5] end
  -- A quick match's code is the relay's, and getting back in needs it.
  if network.role == "queue" and (fields[2] or ""):match("^%w+$") then network.roomCode = fields[2] end
  if network.backSince then
    network.backSince = nil
    notice("back")
  end

  local away = {}
  for seat in (fields[6] or ""):gmatch("%d+") do away[tonumber(seat)] = true end
  -- The seats that signed in as drivers, from a 3.2 relay: "2:BOB,3:AL".
  local names = {}
  for seat, name in (fields[7] or ""):gmatch("(%d+):([%w_%-]+)") do names[tonumber(seat)] = name end
  network.names = names
  if names[network.slot] then account.renamedTo(names[network.slot]) end

  local present, leader = {}, nil
  for seat in seats:gmatch("%d+") do
    seat = tonumber(seat)
    present[seat] = true
    if not leader or seat < leader then leader = seat end
  end
  for seat in pairs(network.peers) do
    if not present[seat] then
      network.peers[seat] = nil
      network.departures[#network.departures + 1] = seat
    end
  end
  for seat in pairs(present) do
    if seat ~= network.slot and not network.peers[seat] then network.peers[seat] = {} end
  end
  for seat, peer in pairs(network.peers) do
    if away[seat] and not peer.away then notice("peerAway", seat) end
    if peer.away and not away[seat] then notice("peerBack", seat) end
    peer.away = away[seat] or nil
  end
  if network.leader and network.leader ~= leader then network.clock = {} end
  network.leader = leader
  for seat in pairs(network.votedOut) do
    if not network.peers[seat] then network.votedOut[seat] = nil end
  end

  if network.status == "connecting" then network.status = "lobby" end
end

-- The leader of a quick match sets its race from the relay's, on the built-in
-- track every game holds, so nobody downloads anything.
local function setUpMatch()
  local match = network.match
  if not network.isLeader() or (network.setup and network.setup.hash == network.matchHash) then return end
  local entry = matchEntry(match.track)
  local text, hash = catalog.fingerprint(entry.def)
  network.def = entry.def
  network.setup = {
    hash = hash, chunks = math.ceil(#text / CHUNK_BYTES), laps = match.laps,
    time = match.time, title = entry.title, needs = 0,
  }
end

local function onMatch(rest)
  local match = network.unpackMatch(rest)
  if not match then return end
  local previous = network.match
  if not previous or previous.track ~= match.track then
    local entry = matchEntry(match.track)
    if not entry then
      network.fail(t("net.updateForTrack"))
      return
    end
    network.matchHash = select(2, catalog.fingerprint(entry.def))
  end
  match.startAt = matchDeadline(match, previous and previous.startAt)
  local before = previous and previous.votes or {}
  for seat, count in pairs(match.votes) do
    if count > (before[seat] or 0) then notice("vote", seat, count) end
  end
  network.match = match
  local kicking = network.kicking
  if kicking and (not network.peers[kicking.seat] or (match.votes[kicking.seat] or 0) > kicking.from) then
    network.kicking = nil
  end
  if network.status == "lobby" then setUpMatch() end
end

local function handleEvent(data)
  local kind, rest = data:match("^event|([^|]+)|?(.*)$")
  if kind == "room" then
    onRoom(rest)
  elseif kind == "match" then
    onMatch(rest)
  elseif kind == "rated" then
    local rated = network.unpackRated(rest)
    if rated and network.isRanked() then network.rated = rated end
  elseif kind == "cookie" then
    local cookie = rest:match("^[%w_%-]+")
    if not cookie then return end
    network.cookie = cookie
    if network.status == "connecting" then
      register(network.role)
    elseif network.backSince then
      register("back")
    end
  elseif kind == "error" then
    -- Refused a seat, or my own seat back. A race goes on alone either way.
    connectionLost(rest ~= "" and t.said(rest) or t("net.refused"))
  elseif kind == "closed" then
    if rest == network.NOT_STARTED and network.match and network.round == 0 then
      network.findAnother()
      return
    end
    connectionLost(rest ~= "" and t.said(rest) or t("net.roomClosed"))
  end
end

-- Sharing the track ---------------------------------------------------------

local function adoptSetup(setup)
  if (setup.needs or 0) > network.FEATURES then
    network.fail(t("net.hostNewer"))
    return false
  end
  local current = network.setup
  if current and (current.hash ~= setup.hash or current.laps ~= setup.laps or current.time ~= setup.time
    or current.mode ~= setup.mode) and network.round > 0 then
    -- The host changed the race after this driver asked for the rematch.
    network.vote = 0
    notice("race")
  end
  if not current or current.hash ~= setup.hash then
    local entry = catalog.findByHash(setup.hash)
    network.def = entry and entry.def or nil
    network.download = nil
    if not entry then
      if setup.chunks < 1 or setup.chunks > MAX_CHUNKS then
        network.fail(t("net.trackTooBig"))
        return false
      end
      network.download = { hash = setup.hash, count = setup.chunks, got = 0, parts = {} }
    end
  end
  network.setup = setup
  return true
end

local function askForChunks()
  local download = network.download
  local missing = {}
  for i = 1, download.count do
    if not download.parts[i] then
      missing[#missing + 1] = i
      if #missing >= CHUNKS_PER_ASK then break end
    end
  end
  send(string.format("need|%s|%s", download.hash, table.concat(missing, ",")))
end

local function onNeed(rest)
  local setup = network.setup
  local hash, list = (head(rest, 2) or ""):match("^(%x+)|([%d,]+)$")
  if not hash or not network.isLeader() or not setup or setup.hash ~= hash or not network.def then return end
  -- From the track itself, because the leader may have inherited the job.
  local text = catalog.fingerprint(network.def)
  local sent = 0
  for index in list:gmatch("%d+") do
    index = tonumber(index)
    if index >= 1 and index <= setup.chunks and sent < CHUNKS_PER_ASK then
      local from = (index - 1) * CHUNK_BYTES + 1
      send(string.format("chunk|%s|%d|%s", hash, index, text:sub(from, from + CHUNK_BYTES - 1)))
      sent = sent + 1
    end
  end
end

local function onChunk(rest)
  local download = network.download
  local hash, index, body = rest:match("^(%x+)|(%d+)|(.*)$")
  if not download or hash ~= download.hash then return end
  index = tonumber(index)
  if index < 1 or index > download.count or download.parts[index] or #body > CHUNK_BYTES then return end
  download.parts[index] = body
  download.got = download.got + 1
  if download.got < download.count then return end

  network.download = nil
  local text = table.concat(download.parts)
  local digest = love.data.encode("string", "hex", compat.hash("md5", text)):sub(1, 16)
  local def = digest == hash and wire.decode(text)
  if not def then
    network.fail(t("net.trackBroken"))
    return
  end
  network.def = def
end

-- Receiving ---------------------------------------------------------------

-- Where a car is by now depends on how long its packet took to get here, which
-- the shared clock says: `travel`, 0 from a game or a moment without that clock.
-- The packet before it says how the car is turning and gathering speed: `ax`, `ay`
-- and `turn`, left out when the two can't say.
local function timeState(s, before)
  local clock = network.startLocal and now() - network.startLocal
  s.travel = clock and s.clock and math.max(0, math.min(MAX_TRAVEL, clock - s.clock)) or 0
  local gap = before and s.clock and before.clock and s.clock - before.clock or 0
  if gap < 0.01 or gap > BEND_GAP then return end
  local ax, ay = (s.vx - before.vx) / gap, (s.vy - before.vy) / gap
  if ax * ax + ay * ay > BEND_LIMIT * BEND_LIMIT then return end
  s.ax, s.ay = ax, ay
  s.turn = ((s.a - before.a + math.pi) % (math.pi * 2) - math.pi) / gap
end

local function handlePeer(from, data)
  local peer = network.peers[from]
  if not peer then return end
  local kind, rest = data:match("^(%a+)|(.*)$")
  if kind == "sync" then
    local s = network.unpackState(data)
    -- A late packet would drag the car backwards, and a stale one is from the last race.
    if s and s.round == network.round and s.seq > (peer.seq or -1) then
      s.at = now()
      timeState(s, peer.seq and peer.state)
      peer.seq = s.seq
      peer.state = s
    end
  elseif kind == "look" then
    local look = network.unpackLook(data)
    if look and look.round == network.round then peer.look = look end
  elseif kind == "hello" then
    local hello = network.unpackHello(data)
    if hello then
      peer.car, peer.paint, peer.have = hello.car, hello.paint, hello.have
      peer.ready, peer.vote, peer.features = hello.ready, hello.vote, hello.features
      peer.race = hello.race
      peer.handling, peer.gearbox = hello.handling, hello.gearbox
    end
  elseif kind == "setup" then
    if from ~= network.leader then return end
    local setup = network.unpackSetup(data)
    -- A quick match's track is the relay's, and no leader can swap it.
    if setup and network.match and setup.hash ~= network.matchHash then return end
    if not setup or not adoptSetup(setup) then return end
    if setup.round > network.round then beginRound(setup.round) end
    if setup.round == network.round and setup.startAt > 0 and not network.startLocal then
      local offset = clockOffset()
      if offset then network.startLocal = setup.startAt - offset end
    end
  elseif kind == "ping" then
    if network.isLeader() then send(string.format("pong|%d|%s|%.4f", from, rest, now())) end
  elseif kind == "pong" then
    local slot, sentAt, leaderTime = (head(rest, 3) or ""):match("^(%d+)|([%d%.]+)|([%d%.]+)$")
    if tonumber(slot) == network.slot and from == network.leader then
      onPong(tonumber(sentAt), tonumber(leaderTime))
    end
  elseif kind == "need" then
    onNeed(rest)
  elseif kind == "chunk" then
    onChunk(rest)
  end
end

local function receive()
  -- An event can close the connection, so check it each time round.
  while network.udp do
    local data = network.udp:receive()
    if not data then break end
    network.lastHeard = now()
    if data:sub(1, 6) == "event|" then
      handleEvent(data)
    else
      local from, rest = data:match("^(%d)|(.*)$")
      if from then handlePeer(tonumber(from), rest) end
    end
  end
end

-- The leader's jobs ---------------------------------------------------------

local function everyoneReady()
  for _, peer in pairs(network.peers) do
    if peer.ready ~= network.round then return false end
  end
  return true
end

local function everyoneVoted()
  if not network.hasVoted() then return false end
  local voted, total = network.rematchCount()
  return total > 0 and voted == total
end

local function lead()
  local match = network.match
  if match and network.status == "lobby" and match.startAt and now() >= match.startAt and network.canStart() then
    network.startRace()
  end
  if network.round > 0 and not network.startLocal and network.loaded
    and (everyoneReady() or now() - network.loadingSince > LOAD_LIMIT) then
    network.startLocal = now() + START_LEAD + config.START_DELAY
  end
  if network.status == "racing" and everyoneVoted() then beginRound(network.round + 1) end
end

-- Update --------------------------------------------------------------------

local function allKnown()
  for _, peer in pairs(network.peers) do
    if not peer.car then return false end
  end
  return true
end

local function tick()
  if network.status == "connecting" then
    register(network.role)
    return
  end
  -- Nothing else reaches the others until the relay knows this address.
  if network.backSince then
    register("back")
    return
  end
  send(network.packHello(myHello()))
  if pickPending() then send("event|pick|" .. (network.myPick or "any") .. "|") end
  if readyPending() then send("event|ready|" .. (network.myReady and "1" or "0") .. "|") end
  local kicking = network.kicking
  if kicking then
    if now() - kicking.since > KICK_LIMIT then
      network.kicking = nil
    else
      send(string.format("event|kick|%d|", kicking.seat))
    end
  end
  if network.isLeader() then
    if network.setup then publish() end
    -- A quick match that never locks is closed by the relay, so a lost lock is
    -- asked for again.
    if network.match and network.round > 0 and not network.locked then send("event|lock|") end
  elseif network.status ~= "racing" or not network.startLocal or network.hasVoted() then
    send(string.format("ping|%.4f", now()))
  end
  if network.download then askForChunks() end
end

function network.update(dt)
  -- Between sockets while getting back in, there may be none for a moment.
  if not network.udp and not network.backSince then return end
  receive()
  if not network.udp and not network.backSince then return end

  if network.isLeader() then lead() end
  if network.pending and network.def and allKnown() then
    network.pending = false
    network.ready = true
  end

  network.resendTimer = network.resendTimer - dt
  if network.resendTimer <= 0 then
    network.resendTimer = RESEND
    tick()
  end

  local silent = now() - network.lastHeard
  if network.status == "connecting" then
    if silent > TIMEOUT then
      network.fail(network.role == "queue" and t("net.noAnswerQuick")
        or t("net.noAnswer"))
    end
  elseif network.token then
    -- The relay keeps the seat a while, so try to get back into it: the phone
    -- may have changed networks, or been in the background.
    if not network.backSince and silent > RETRY_AFTER then startBack() end
    if network.backSince then
      if now() - network.backSince > BACK_LIMIT then
        connectionLost(t("net.lost"))
      elseif now() >= network.resocketAt then
        resocket()
      end
    end
  elseif silent > TIMEOUT then
    connectionLost(t("net.lost"))
  end
end

-- A driver's name, or P and their seat when they didn't sign in.
function network.nameOf(slot)
  return network.names[slot] or ("P" .. slot)
end

-- Whether this game is trying to get back into its room.
function network.reconnecting()
  return network.backSince ~= nil
end

function network.sendLook(look)
  if not network.udp or network.status ~= "racing" then return end
  look.round = network.round
  send(network.packLook(look))
end

-- How one driver's car looks, or nil if their game hasn't said.
function network.lookOf(slot)
  local peer = network.peers[slot]
  return peer and peer.look
end

-- The freshest state from one driver, and how long ago it came, in seconds.
-- `state.travel` is how long it had been on its way by then.
function network.stateOf(slot)
  return function()
    local peer = network.peers[slot]
    local s = peer and peer.state
    if not s then return nil end
    return s, now() - s.at
  end
end

-- `raceTime` is the race clock here, sent with the car's last lap crossing.
function network.sendCar(car, raceTime)
  if not network.udp or network.status ~= "racing" then return end
  network.seq = (network.seq or 0) + 1
  local model = car.model
  local slide = 0
  for i = 1, 4 do slide = math.max(slide, model.wheels[i].slide or 0) end
  local vx, vy = car.body:getLinearVelocity()
  send(network.packState({
    round = network.round, seq = network.seq,
    x = car.curX, y = car.curY, a = car.curA, vx = vx, vy = vy,
    steer = model.steer, rpm = model.rpm, throttle = model.throttle, brake = model.brake, gear = model.gear,
    horn = car.horn, reverse = model.reverse, boost = model.boostState == "active",
    lowBeam = car.lowBeam, highBeam = car.highBeam, ghost = car.ghostTimer > 0, wreck = car.wreck ~= nil,
    slide = slide, distance = car.distance, finish = car.finishTime,
    lap = car.lapsDone, lapAt = car.lapStart, seen = raceTime,
    clock = network.startLocal and now() - network.startLocal or 0,
  }))
end

reset()

return network
