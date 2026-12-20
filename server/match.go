package main

// Quick match: rooms the relay makes itself, for drivers who don't share a code.
// The relay picks the race and seats whoever is looking, and the leader's game
// starts it when the room stops filling. Drivers in one can vote another out.

import (
	"crypto/rand"
	"fmt"
	mrand "math/rand/v2"
	"net"
	"sort"
	"strconv"
	"strings"
	"time"
)

const (
	quickKind     = "quick"
	matchCodeLen  = 8 // the game makes 6, so the two never clash
	codeAlphabet  = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	fullFill      = 3 * time.Second  // a full grid still sees itself before the lights
	unstartedLife = 60 * time.Second // past FillBy, a room that hasn't started is closed
	votesNeeded   = 2
	voteCooldown  = 2 * time.Minute
	maxCooldown   = time.Hour
	keptApart     = 30 * time.Minute
	notStarted    = "The race didn't start"
	// Track picks close this long before the room stops filling, so every game
	// has the same track when the leader's starts it.
	pickClose = 3 * time.Second
	votedOut  = "The other drivers voted you out"
)

// MatchRace is the race the relay picked for a room it made.
type MatchRace struct {
	Track string
	Laps  int
	Time  string
}

// builtinTrack is a built-in track a relay-made room can race on.
type builtinTrack struct {
	ID   string
	Laps int
	// Metres is the length for the ranked referee where lapdata.json's is another
	// road's: on the old tracks that 5.0 redrew. 0 takes lapdata.json's.
	Metres float64
}

// newTracks is FEATURES 3, the game from 5.0 on, which redrew HIGHLANDS, HARBOUR,
// BOAT, RIVIERA and TOUGE under the same names and added MARATHON.
const newTracks = 3

// The built-in tracks, in the game's order, with laps for about three minutes
// of racing. Measured from the AI's lap times on ARCADE.
var matchTracks = []builtinTrack{
	{"mirage", 3, 0}, {"highlands", 2, 0}, {"harbour", 2, 0}, {"boat", 2, 0}, {"speedway", 5, 0},
	{"temple", 3, 0}, {"riviera", 2, 0}, {"ardennes", 2, 0}, {"touge", 2, 0}, {"oasis", 2, 0},
	{"marathon", 1, 0},
}

// oldTracks are the built-ins as a game from before 5.0 has them. Five are another
// road under the same name, so old and new games never share a relay-made room.
var oldTracks = []builtinTrack{
	{"mirage", 3, 0}, {"highlands", 3, 2072.7}, {"harbour", 4, 1203.7}, {"boat", 5, 786.8}, {"speedway", 5, 0},
	{"temple", 3, 0}, {"riviera", 4, 1089.3}, {"ardennes", 2, 0}, {"touge", 2, 2267.7}, {"oasis", 2, 0},
}

// tracksFor is the list of tracks a game at that FEATURES level has.
func tracksFor(old bool) []builtinTrack {
	if old {
		return oldTracks
	}
	return matchTracks
}

// metres is a room's track length for the ranked referee.
func (room *Room) metres() float64 {
	for _, track := range tracksFor(room.Old) {
		if track.ID == room.Race.Track && track.Metres > 0 {
			return track.Metres
		}
	}
	return trackMetres[room.Race.Track]
}

var matchTimes = []string{"day", "dusk", "night", "midnight"}

// coolDown keeps someone voted out from queueing again for a while. It doubles
// with each vote-out in a UTC day.
type coolDown struct {
	Until time.Time
	Day   string
	Count int
}

// pairKey is two IPs kept apart, the lower first.
type pairKey struct{ A, B string }

func pairOf(a, b string) pairKey {
	if b < a {
		a, b = b, a
	}
	return pairKey{a, b}
}

// field is one field of a request, or "" when it's missing or only padding. Games
// pad requests with dots, so an older game's padding lands where a newer one's
// fields go.
func field(parts []string, i int) string {
	if i >= len(parts) || strings.Trim(parts[i], ".") == "" {
		return ""
	}
	return parts[i]
}

// featuresOf reads FEATURES, the seventh field of a request from protocol 5 on.
func featuresOf(parts []string) int {
	n, err := strconv.Atoi(field(parts, 6))
	if err != nil || n < 0 {
		return 0
	}
	return min(n, 999)
}

// features is the lowest FEATURES of the drivers in a room.
func (room *Room) features() int {
	level := -1
	for _, member := range room.members() {
		if level < 0 || member.Features < level {
			level = member.Features
		}
	}
	return max(level, 0)
}

func (r *Relay) pickRace(old bool) MatchRace {
	tracks := tracksFor(old)
	var choices []int
	for i, track := range tracks {
		recent := false
		for _, id := range r.recent {
			recent = recent || id == track.ID
		}
		if !recent {
			choices = append(choices, i)
		}
	}
	track := tracks[choices[mrand.IntN(len(choices))]]
	r.recent = append(r.recent, track.ID)
	if len(r.recent) > 2 {
		r.recent = r.recent[1:]
	}
	return MatchRace{Track: track.ID, Laps: track.Laps, Time: matchTimes[mrand.IntN(len(matchTimes))]}
}

// matchTrack is the built-in with that ID, or false, from the list a room's games have.
func matchTrack(id string, old bool) (MatchRace, bool) {
	for _, track := range tracksFor(old) {
		if track.ID == id {
			return MatchRace{Track: track.ID, Laps: track.Laps}, true
		}
	}
	return MatchRace{}, false
}

// picksOpen says whether the drivers in a relay-made room can still change its track.
func (r *Relay) picksOpen(room *Room) bool {
	return !room.Locked && (room.FillBy.IsZero() || r.now().Before(room.FillBy.Add(-pickClose)))
}

// pick is a driver choosing the track they want, or "any". Callers hold the lock.
func (r *Relay) pick(client *Client, parts []string) {
	room := client.Room
	if room.Kind == "" || len(parts) < 3 || !r.picksOpen(room) {
		return
	}
	id := parts[2]
	if id == "any" {
		id = ""
	} else if _, found := matchTrack(id, room.Old); !found {
		return
	}
	if room.Picks[client.Slot] == id {
		r.announce(room) // the answer may have been lost
		return
	}
	if room.Picks == nil {
		room.Picks = make(map[int]string)
	}
	if id == "" {
		delete(room.Picks, client.Slot)
	} else {
		room.Picks[client.Slot] = id
	}
	r.settleTrack(room)
	r.announce(room)
}

// ready is a driver saying they want to start now ("1") or not ("0"). Once
// everyone in the room does, the race starts as soon as picks have closed.
// Callers hold the lock.
func (r *Relay) ready(client *Client, parts []string) {
	room := client.Room
	if room.Kind == "" || len(parts) < 3 || !r.picksOpen(room) {
		return
	}
	want := parts[2] == "1"
	if room.Ready[client.Slot] != want {
		if room.Ready == nil {
			room.Ready = make(map[int]bool)
		}
		if want {
			room.Ready[client.Slot] = true
		} else {
			delete(room.Ready, client.Slot)
		}
		r.startIfReady(room)
	}
	r.announce(room) // also when nothing changed: the answer may have been lost
}

// startIfReady brings the start forward to when picks close, if two or more
// are in the room and all of them want to start.
func (r *Relay) startIfReady(room *Room) {
	if room.Kind == "" || room.Locked || !r.picksOpen(room) {
		return
	}
	members := room.members()
	if len(members) < 2 {
		return
	}
	for _, member := range members {
		if !room.Ready[member.Slot] {
			return
		}
	}
	room.FillBy = r.now().Add(pickClose)
	r.event("[QUICK] room %q starts early: everyone is ready", room.Code)
}

// readyField is the seats that want to start now, in seat order.
func (room *Room) readyField() string {
	seats := make([]string, 0, len(room.Ready))
	for seat := range maxRoomPlayers + 1 {
		if room.Ready[seat] {
			seats = append(seats, strconv.Itoa(seat))
		}
	}
	return strings.Join(seats, ",")
}

// settleTrack races the most-picked track. A tie keeps the track if it's one of
// those tied, so a pick never moves the race to a track nobody chose over it;
// otherwise one of them at random. With no picks the relay's own choice stands.
func (r *Relay) settleTrack(room *Room) {
	counts := make(map[string]int)
	best := 0
	for _, id := range room.Picks {
		counts[id]++
		best = max(best, counts[id])
	}
	if best == 0 || counts[room.Race.Track] == best {
		return
	}
	var tied []string
	for _, track := range tracksFor(room.Old) {
		if counts[track.ID] == best {
			tied = append(tied, track.ID)
		}
	}
	race, _ := matchTrack(tied[mrand.IntN(len(tied))], room.Old)
	race.Time = room.Race.Time
	room.Race = race
}

// picksField is seat:track for each driver who picked, in seat order.
func (room *Room) picksField() string {
	seats := make([]int, 0, len(room.Picks))
	for seat := range room.Picks {
		seats = append(seats, seat)
	}
	sort.Ints(seats)
	out := make([]string, len(seats))
	for i, seat := range seats {
		out[i] = fmt.Sprintf("%d:%s", seat, room.Picks[seat])
	}
	return strings.Join(out, ",")
}

func newMatchCode() string {
	raw := make([]byte, matchCodeLen)
	if _, err := rand.Read(raw); err != nil {
		panic(err)
	}
	for i, b := range raw {
		raw[i] = codeAlphabet[int(b)%len(codeAlphabet)]
	}
	return string(raw)
}

// fill puts a room on the list of those taking drivers, and unfill takes it off.
func (r *Relay) fill(room *Room) {
	for _, other := range r.filling[room.Kind] {
		if other == room {
			return
		}
	}
	r.filling[room.Kind] = append(r.filling[room.Kind], room)
}

func (r *Relay) unfill(room *Room) {
	list := r.filling[room.Kind]
	for i, other := range list {
		if other == room {
			r.filling[room.Kind] = append(list[:i:i], list[i+1:]...)
			return
		}
	}
}

// avoids says whether two IPs are being kept apart after a vote.
func (r *Relay) avoids(a, b string) bool {
	until, found := r.avoid[pairOf(a, b)]
	return found && r.now().Before(until)
}

// findRoom is the oldest room of a kind that has a seat for ip. A room with
// someone gone quiet is passed over: a game looking for a race talks four times
// a second, so they've most likely gone.
func (r *Relay) findRoom(kind, proto, ip string, rating float64, old bool) *Room {
	now := r.now()
	for _, room := range r.filling[kind] {
		if room.Locked || room.Proto != proto || room.Old != old || (!room.FillBy.IsZero() && !now.Before(room.FillBy)) {
			continue
		}
		members := room.members()
		fits := len(members) < maxRoomPlayers
		for _, member := range members {
			if now.Sub(member.LastSeen) > announceWindow || r.avoids(ip, member.Addr.IP.String()) {
				fits = false
			}
		}
		if fits && (kind != rankedKind || r.fitsRanked(room, rating, 0)) {
			return room
		}
	}
	return nil
}

// coolingDown is how long ip must wait before it may queue again.
func (r *Relay) coolingDown(ip string) time.Duration {
	c, found := r.cooldown[ip]
	if !found {
		return 0
	}
	return max(c.Until.Sub(r.now()), 0)
}

// queue seats a driver looking for a race, in a room that's filling or a new one.
// The checks every seat goes through have already passed. Callers hold the lock.
func (r *Relay) queue(mode string, features int, proto string, addr *net.UDPAddr, token string, account *Account) {
	if mode != quickKind && (mode != rankedKind || !r.ranked) {
		r.refuse("This server doesn't have that kind of race", addr)
		return
	}
	if features < 1 || mode == rankedKind && features < 2 {
		r.refuse(outOfDate, addr)
		return
	}
	if mode == rankedKind && account == nil {
		r.refuse(rankedNeedsName, addr)
		return
	}
	ip := addr.IP.String()
	if wait := r.coolingDown(ip); wait > 0 {
		minutes := int((wait + time.Minute - 1) / time.Minute)
		unit := "minutes"
		if minutes == 1 {
			unit = "minute"
		}
		r.refuse(fmt.Sprintf("You can look for a race again in %d %s", minutes, unit), addr)
		return
	}
	rating := rankedStart
	if account != nil {
		rating = account.Rating
	}
	old := features < newTracks
	room := r.findRoom(mode, proto, ip, rating, old)
	if room == nil {
		if r.maxRooms > 0 && len(r.rooms) >= r.maxRooms {
			r.refuse("The server has no free rooms. Try again soon", addr)
			return
		}
		code := newMatchCode()
		for r.rooms[code] != nil {
			code = newMatchCode()
		}
		room = &Room{Code: code, Proto: proto, Since: r.now(), Kind: mode, Race: r.pickRace(old), Old: old}
		r.rooms[code] = room
		r.fill(room)
	}
	made := len(room.members()) == 0
	slot := 1
	for room.Seats[slot-1] != nil {
		slot++
	}
	client := r.seat(room, slot, addr, token)
	client.Features, client.Account = features, account
	r.countSeat(client, func(t *Tally) {
		if made {
			t.Rooms++
		} else {
			t.Joins++
		}
	})
	r.filled(room)
	r.event("[%s] %v joined room %q in seat %d", strings.ToUpper(mode), addr, room.Code, slot)
	r.announce(room)
}

// matchEvent is what a driver in a relay-made room hears after each room event:
// the race, the seconds until it stops filling (-1 while alone), how many are on
// the relay, the votes against each seat, each seat's track pick, and whether
// picks are still open, and the seats ready to start now.
func (r *Relay) matchEvent(room *Room) string {
	startIn := -1
	if !room.FillBy.IsZero() {
		startIn = max(int((room.FillBy.Sub(r.now())+time.Second-1)/time.Second), 0)
	}
	seats := make([]int, 0, len(room.Votes))
	for seat, voters := range room.Votes {
		if len(voters) > 0 {
			seats = append(seats, seat)
		}
	}
	sort.Ints(seats)
	votes := make([]string, len(seats))
	for i, seat := range seats {
		votes[i] = fmt.Sprintf("%d:%d", seat, len(room.Votes[seat]))
	}
	// PICKS is last, so a game from before picks reads the rest as it did. OPEN
	// is 1 while picks can still change the track.
	open := 0
	if r.picksOpen(room) {
		open = 1
	}
	// READY, the seats that want to start now, came after.
	return fmt.Sprintf("event|match|%s|%s|%d|%s|%d|%d|%s|%s|%d|%s", room.Kind, room.Race.Track, room.Race.Laps,
		room.Race.Time, startIn, len(r.clients), strings.Join(votes, ","), room.picksField(), open, room.readyField())
}

// dropVotes forgets the votes by and against a seat that has gone.
func (room *Room) dropVotes(slot int) {
	delete(room.Votes, slot)
	for target, voters := range room.Votes {
		delete(voters, slot)
		if len(voters) == 0 {
			delete(room.Votes, target)
		}
	}
}

// vote counts one driver's vote to remove another from a relay-made room. Two
// votes remove them, so in a room of two there's no vote: one person can't
// remove another. Callers hold the lock.
func (r *Relay) vote(voter *Client, parts []string) {
	room := voter.Room
	if room.Kind == "" || len(parts) < 3 {
		return
	}
	seat, err := strconv.Atoi(parts[2])
	if err != nil || seat < 1 || seat > maxRoomPlayers || seat == voter.Slot {
		return
	}
	target := room.Seats[seat-1]
	if target == nil || len(room.members()) < votesNeeded+1 {
		return
	}
	if room.Votes == nil {
		room.Votes = make(map[int]map[int]bool)
	}
	if room.Votes[seat] == nil {
		room.Votes[seat] = make(map[int]bool)
	}
	if room.Votes[seat][voter.Slot] {
		return
	}
	room.Votes[seat][voter.Slot] = true
	if len(room.Votes[seat]) < votesNeeded {
		r.announce(room)
		return
	}

	targetIP := target.Addr.IP.String()
	until := r.now().Add(keptApart)
	for slot := range room.Votes[seat] {
		other := room.Seats[slot-1]
		// Two on one address can't be kept apart without keeping that address
		// from every room it's in.
		if other == nil || other.Addr.IP.String() == targetIP {
			continue
		}
		key := pairOf(other.Addr.IP.String(), targetIP)
		if _, found := r.avoid[key]; !found && len(r.avoid) >= maxRateEntries {
			for k := range r.avoid {
				delete(r.avoid, k)
				break
			}
		}
		r.avoid[key] = until
	}
	r.coolDown(targetIP)
	r.event("[VOTED OUT] %v from room %q (%d votes)", target.Addr, room.Code, len(room.Votes[seat]))
	r.send([]byte("event|closed|"+votedOut), target.Addr)
	r.remove(target)
}

// coolDown keeps ip from queueing for 2 minutes, doubled for each time it was
// voted out that day, up to an hour.
func (r *Relay) coolDown(ip string) {
	now := r.now()
	c, found := r.cooldown[ip]
	if !found && len(r.cooldown) >= maxRateEntries {
		for k := range r.cooldown {
			delete(r.cooldown, k)
			break
		}
	}
	if c.Day != dayOf(now) {
		c = coolDown{Day: dayOf(now)}
	}
	c.Count++
	wait := maxCooldown
	if c.Count <= 6 {
		wait = min(voteCooldown<<(c.Count-1), maxCooldown)
	}
	c.Until = now.Add(wait)
	r.cooldown[ip] = c
}

// sweepMatches runs with the sweep. Rooms past their fill time stop taking
// drivers, and one that still hasn't started a minute later is closed: its
// leader isn't going to. Old cooldowns and pairs kept apart are forgotten.
// Callers hold the lock.
func (r *Relay) sweepMatches() {
	now := r.now()
	var filled, stuck []*Room
	for _, list := range r.filling {
		for _, room := range list {
			if !room.FillBy.IsZero() && !now.Before(room.FillBy) {
				filled = append(filled, room)
			}
		}
	}
	for _, room := range filled {
		r.unfill(room)
	}
	for _, room := range r.rooms {
		if room.Kind != "" && !room.Locked && !room.FillBy.IsZero() && now.Sub(room.FillBy) > unstartedLife {
			stuck = append(stuck, room)
		}
	}
	for _, room := range stuck {
		r.event("[CLOSE] room %q never started", room.Code)
		r.closeRoom(room, notStarted)
	}
	r.mergeRanked()
	for key, until := range r.avoid {
		if !now.Before(until) {
			delete(r.avoid, key)
		}
	}
	today := dayOf(now)
	for ip, c := range r.cooldown {
		if c.Day != today && !now.Before(c.Until) {
			delete(r.cooldown, ip)
		}
	}
}
