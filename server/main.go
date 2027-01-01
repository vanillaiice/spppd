// Relay server for SPPPD online races. A host opens a room, up to three others
// join with its code, and from then on every packet goes to the rest of the
// room, stamped with the seat it came from. The relay reads nothing it forwards.
// It also makes rooms of its own for quick match, in match.go.
package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"runtime"
	"slices"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

const (
	maxCodeLength  = 16
	maxPacketBytes = 2048
	maxEvents      = 200
	maxRoomPlayers = 4
	maxPerIP       = 16 // a whole LAN party can share one address
	// A game sends about 30 packets a second in a race: its car 20 times, its look
	// twice, a hello and a ping four times each. An address may send enough for as
	// many drivers as it may have, with room for a track being shared.
	defaultRate    = maxPerIP * 40
	maxRateEntries = 1 << 16
	// A client that has said nothing for this long isn't listening, so the sweep
	// stops repeating its room to it. Games send four times a second at least.
	announceWindow = 2 * time.Second
	sweepRooms     = 8 // rooms the sweep repeats in one go

	// From protocol 5 a client earns its seat. Its first host, join or back gets a
	// cookie, a keyed hash of its address that only that address sees, and only a
	// request that repeats it is seated. So a forged source can't hold a seat, and
	// gets one answer no bigger than what it sent.
	cookieProto      = 5
	minRegisterBytes = 64 // games pad their requests to this, so the cookie is never bigger
	cookieWindow     = 30 // seconds; a cookie works for one to two windows
	cookieBytes      = 16
	tokenBytes       = 16
)

const outOfDate = "This game is out of date. Update it to play online"

var eventPrefix = []byte("event|")

// Sender delivers a packet to an address. Tests replace the real socket.
type Sender func(data []byte, to *net.UDPAddr)

type Client struct {
	Addr     *net.UDPAddr
	LastSeen time.Time
	Room     *Room
	Slot     int // 1 to maxRoomPlayers
	// Token lets the seat be taken back from a new address. Only this client is
	// told it. Clients from before protocol 5 have none, and can't come back.
	Token string
	// Away is a driver gone quiet in a shared room. The seat waits for them, and
	// nothing is forwarded to them, until they come back or run out of time.
	Away bool
	// Features is the FEATURES level the game said it has. 0 before 3.1.
	Features int
	// Account is the driver this seat signed in as, or nil.
	Account *Account
	// Since is when the seat was taken, for ranked's widening window.
	Since time.Time
	// The car and setup the game said in its hello, read only in a ranked room.
	Car, Handling, Gearbox string
}

// Room is a group of up to four drivers. Seat 1 is the host. A locked room has
// started racing and takes nobody new. Its code stays taken until it empties.
// The relay makes rooms of its own for quick match, and picks their race.
type Room struct {
	Code   string
	Proto  string
	Since  time.Time
	Locked bool
	Raced  time.Time // when it locked
	Racers int       // seats people took when it locked; bots aren't counted
	Seats  [maxRoomPlayers]*Client

	Kind   string               // "" for a room someone hosted, "quick" for one the relay made
	FillBy time.Time            // when a relay-made room stops taking drivers; zero while it has one
	Race   MatchRace            // the race the relay picked
	Votes  map[int]map[int]bool // target seat -> the seats voting it out
	Picks  map[int]string       // seat -> the track that driver wants, in a relay-made room
	Ready  map[int]bool         // seats that want to start now, in a relay-made room
	Ranked *rankedRace          // a ranked room's race, from its lock
	Old    bool                 // a relay-made room for games from before 5.0, with the old tracks
}

func (room *Room) members() []*Client {
	out := make([]*Client, 0, maxRoomPlayers)
	for _, client := range room.Seats {
		if client != nil {
			out = append(out, client)
		}
	}
	return out
}

// rateBucket is a token bucket for one IP.
type rateBucket struct {
	tokens float64
	last   time.Time
}

// Traffic counts packets and bytes in each direction.
type Traffic struct {
	PacketsIn, PacketsOut uint64
	BytesIn, BytesOut     uint64
}

func (t Traffic) minus(other Traffic) Traffic {
	return Traffic{
		PacketsIn:  t.PacketsIn - other.PacketsIn,
		PacketsOut: t.PacketsOut - other.PacketsOut,
		BytesIn:    t.BytesIn - other.BytesIn,
		BytesOut:   t.BytesOut - other.BytesOut,
	}
}

// refusalCount gathers refusals between sweeps, so a flood of them makes one
// dashboard line a second rather than pushing everything else off the list.
type refusalCount struct {
	total   int
	last    string         // the latest address refused
	reasons map[string]int // how often each reason was given
}

// Event is one line of the dashboard's recent activity.
type Event struct {
	Seq  uint64 // counts up, so the page can tell which lines are new
	At   time.Time
	Text string
}

type Relay struct {
	mu         sync.Mutex
	clients    map[string]*Client
	rooms      map[string]*Room
	banned     map[string]Ban
	perIP      map[string]int
	buckets    map[string]*rateBucket
	rate       float64       // packets a second per IP, 0 for no limit
	minProto   int           // older games are told to update
	away       time.Duration // how long a seat waits for its driver, past the race timeout
	cookieKey  []byte
	maxPlayers int
	maxRooms   int            // 0 for no limit beyond maxPlayers
	web        string         // what event|web answers, see web.go; "" for no track server
	raceLogs   *RaceLogServer // shared race logs (racelogs.go), nil without -racelogs
	events     []Event
	eventSeq   uint64
	total      Traffic
	sampled    Traffic
	perSecond  Traffic
	dropped    uint64
	refusals   refusalCount // since the last sweep
	started    time.Time
	send       Sender // counted, and called under the lock
	raw        Sender // for what Handle sends after it
	now        func() time.Time

	store        *Store   // nil in tests that don't need one
	tally        *Tally   // today's analytics, nil when they're off
	finished     []*Tally // earlier days not yet written
	analyticsKey []byte
	flushMu      sync.Mutex

	tempEvents chan<- Event // to the temporary file's writer, nil when there's none
	tempLost   uint64       // events left unwritten because it was behind

	filling  map[string][]*Room    // by kind, oldest first: relay-made rooms still taking drivers
	cooldown map[string]coolDown   // IP -> when it may queue again, after a vote-out
	avoid    map[pairKey]time.Time // two IPs kept apart after a vote, until then
	recent   []string              // the last two tracks quick match picked
	fillTime time.Duration         // how long a relay-made room fills from its second driver

	accounts         map[int]*Account // drivers, all of them, by number
	names            map[string]int   // driver numbers by name
	nextDriver       int
	nextKey          int
	driverWrites     chan func(*Store) error // to the drivers' writer, nil without a store
	signups          map[string]*hourCount   // by IP
	recoversByIP     map[string]*hourCount
	recoversByDriver map[string]*hourCount

	ranked bool // ranked races on (-ranked)
	// Driver names nobody may take without the reserve key (-reserve-names,
	// SPPPD_RESERVE_KEY): BOT- names for the server's own bots, so a person can't
	// pass for one. Nil reserves nothing.
	reserved   *regexp.Regexp
	reserveKey []byte
	pairs      map[[2]int][]time.Time // counted ranked races between two drivers, in the last day
}

func NewRelay(send Sender) *Relay {
	key := make([]byte, 32)
	if _, err := rand.Read(key); err != nil {
		panic(err)
	}
	r := &Relay{
		cookieKey:  key,
		away:       30 * time.Second,
		clients:    make(map[string]*Client),
		pairs:      make(map[[2]int][]time.Time),
		rooms:      make(map[string]*Room),
		banned:     make(map[string]Ban),
		perIP:      make(map[string]int),
		buckets:    make(map[string]*rateBucket),
		filling:    make(map[string][]*Room),
		cooldown:   make(map[string]coolDown),
		avoid:      make(map[pairKey]time.Time),
		fillTime:   15 * time.Second,
		reserved:   regexp.MustCompile(defaultReservedNames),
		accounts:   make(map[int]*Account),
		names:      make(map[string]int),
		nextDriver: firstDriverID,
		nextKey:    1,
		signups:    make(map[string]*hourCount),

		recoversByIP:     make(map[string]*hourCount),
		recoversByDriver: make(map[string]*hourCount),
		rate:             defaultRate,
		raw:              send,
		maxPlayers:       2000,
		started:          time.Now(),
		now:              time.Now,
	}
	r.send = func(data []byte, to *net.UDPAddr) {
		r.total.PacketsOut++
		r.total.BytesOut += uint64(len(data))
		send(data, to)
	}
	return r
}

// AttachStore keeps bans in the store from now on, starting with the ones it holds.
func (r *Relay) AttachStore(store *Store) error {
	bans, err := store.Bans()
	if err != nil {
		return err
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	r.store = store
	for _, ban := range bans {
		r.banned[ban.IP] = ban
	}
	return nil
}

// record keeps a line for the dashboard. Callers hold the lock.
func (r *Relay) record(text string) {
	r.eventSeq++
	r.events = append(r.events, Event{Seq: r.eventSeq, At: r.now(), Text: text})
	if len(r.events) > maxEvents {
		r.events = r.events[1:]
	}
	if r.tempEvents != nil {
		// Never wait for the disk: a line it's too busy for is only lost from
		// what a restart brings back.
		select {
		case r.tempEvents <- r.events[len(r.events)-1]:
		default:
			r.tempLost++
		}
	}
}

// event records a line and writes it to the log. Callers hold the lock.
func (r *Relay) event(format string, args ...any) {
	text := fmt.Sprintf(format, args...)
	log.Print(text)
	r.record(text)
}

// refuse turns a player away. It stays out of the log, because anyone can
// send these as fast as they like, and the sweep sums them up for the dashboard.
func (r *Relay) refuse(reason string, addr *net.UDPAddr) {
	r.send([]byte("event|error|"+reason), addr)
	if r.tally != nil {
		r.tally.Refused++
	}
	if r.refusals.reasons == nil {
		r.refusals.reasons = make(map[string]int)
	}
	r.refusals.total++
	r.refusals.last = addr.String()
	r.refusals.reasons[reason]++
}

// reportRefusals writes the refusals since the last sweep as one line. A lone one
// reads as it always did. Callers hold the lock.
func (r *Relay) reportRefusals() {
	count := r.refusals
	r.refusals = refusalCount{}
	if count.total == 0 {
		return
	}
	reasons := make([]string, 0, len(count.reasons))
	for reason := range count.reasons {
		reasons = append(reasons, reason)
	}
	sort.Strings(reasons)
	if count.total == 1 {
		r.record(fmt.Sprintf("[REFUSED] %s: %s", count.last, reasons[0]))
		return
	}
	for i, reason := range reasons {
		reasons[i] = fmt.Sprintf("%s (%d)", reason, count.reasons[reason])
	}
	r.record(fmt.Sprintf("[REFUSED] %d times, last %s: %s", count.total, count.last, strings.Join(reasons, ", ")))
}

// allow spends one token from an IP's bucket. Callers hold the lock.
func (r *Relay) allow(ip string) bool {
	if r.rate <= 0 {
		return true
	}
	now := r.now()
	burst := r.rate * 2
	bucket := r.buckets[ip]
	if bucket == nil {
		// Forged sources can't grow this without limit. Nor can they fill it to
		// shut everyone new out: a full table makes room by forgetting an entry at
		// random, which is most likely one of theirs. A forgotten bucket starts
		// full, so the worst it does is give that address a fresh burst.
		if len(r.buckets) >= maxRateEntries {
			for other := range r.buckets {
				delete(r.buckets, other)
				break
			}
		}
		bucket = &rateBucket{tokens: burst, last: now}
		r.buckets[ip] = bucket
	}
	bucket.tokens = min(burst, bucket.tokens+now.Sub(bucket.last).Seconds()*r.rate)
	bucket.last = now
	if bucket.tokens < 1 {
		return false
	}
	bucket.tokens--
	return true
}

// Handle processes one packet from addr.
func (r *Relay) Handle(data []byte, addr *net.UDPAddr) {
	var out outbox
	r.handle(data, addr, &out)
	out.flush(r.raw)
}

// handle answers one packet from addr, except that one for the rest of the room
// is left in out, for the caller to send without holding up the relay.
func (r *Relay) handle(data []byte, addr *net.UDPAddr, out *outbox) {
	r.mu.Lock()
	defer r.mu.Unlock()

	r.total.PacketsIn++
	r.total.BytesIn += uint64(len(data))
	ip := addr.IP.String()
	if _, banned := r.banned[ip]; banned {
		return
	}
	if len(data) > maxPacketBytes || !r.allow(ip) {
		r.dropped++
		return
	}

	client := r.clients[addr.String()]
	if client != nil {
		client.LastSeen = r.now()
		if client.Away {
			client.Away = false
			r.event("[BACK] %v in room %q", client.Addr, client.Room.Code)
			r.announce(client.Room)
		}
	}
	if !bytes.HasPrefix(data, eventPrefix) {
		if client != nil {
			r.forward(client, data, out)
		}
		return
	}

	parts := strings.SplitN(string(data), "|", 12)
	if len(parts) > 1 && parts[1] == "web" {
		r.answerWeb(len(data), addr)
		return
	}
	if len(parts) > 1 && driverIntents[parts[1]] {
		r.driverRequest(parts, len(data), addr)
		return
	}
	if client == nil {
		r.register(parts, len(data), addr)
		return
	}
	switch parts[1] {
	case "leave":
		r.event("[LEAVE] %v", client.Addr)
		r.remove(client)
	case "lock":
		r.lock(client.Room)
	case "kick":
		r.vote(client, parts)
	case "pick":
		r.pick(client, parts)
	case "ready":
		r.ready(client, parts)
	case "host", "join", "back", "queue":
		// The answer may have been lost, so repeat it.
		r.tell(client)
	}
}

// lock starts a room racing. The game may say so more than once.
func (r *Relay) lock(room *Room) {
	if room.Locked {
		return
	}
	room.Locked = true
	room.Raced = r.now()
	room.Racers = 0
	for _, member := range room.members() {
		if !r.isBot(member.Account) {
			room.Racers++
		}
	}
	r.unfill(room)
	if room.Kind == rankedKind {
		r.startRanked(room)
	}
	// A race of bots alone isn't one anybody played.
	if r.tally != nil && room.Racers > 0 {
		r.tally.Races++
		r.tally.Racers += room.Racers
		if room.Kind == quickKind {
			r.tally.QuickRaces++
		}
	}
}

// dropRoom forgets an empty or closed room, and counts it if it raced.
func (r *Relay) dropRoom(room *Room) {
	r.decide(room)
	delete(r.rooms, room.Code)
	r.unfill(room)
	if room.Locked && room.Racers > 0 && r.tally != nil {
		r.tally.Finished = append(r.tally.Finished, RaceRecord{
			Started: room.Raced, Ended: r.now(), Players: room.Racers, Proto: room.Proto, Kind: room.Kind,
		})
	}
}

// forward passes a packet to the rest of the room, stamped with its sender's
// seat so nobody can pose as someone else. It goes in out, to be sent once the
// lock is free. Callers hold the lock.
func (r *Relay) forward(from *Client, data []byte, out *outbox) {
	if from.Room.Kind == rankedKind {
		r.referee(from, data)
	}
	out.packet = strconv.AppendInt(out.packet[:0], int64(from.Slot), 10)
	out.packet = append(out.packet, '|')
	out.packet = append(out.packet, data...)
	for _, client := range from.Room.Seats {
		if client != nil && client != from && !client.Away {
			out.to = append(out.to, client.Addr)
			r.total.PacketsOut++
			r.total.BytesOut += uint64(len(out.packet))
		}
	}
}

// tell sends one client the room as it stands: its own seat, the room's code,
// the seats taken, and whether it has locked. From protocol 5 it adds the
// client's own token, the seats that are away, and from 3.2 the names of the
// seats that signed in as drivers. Fields are only ever added
// at the end, and games ignore any they don't know. A relay-made room's race
// follows in a match event.
func (r *Relay) tell(client *Client) {
	room := client.Room
	seats := make([]string, 0, maxRoomPlayers)
	away := make([]string, 0, maxRoomPlayers)
	for _, member := range room.members() {
		seats = append(seats, strconv.Itoa(member.Slot))
		if member.Away {
			away = append(away, strconv.Itoa(member.Slot))
		}
	}
	locked := 0
	if room.Locked {
		locked = 1
	}
	text := fmt.Sprintf("event|room|%d|%s|%s|%d", client.Slot, room.Code, strings.Join(seats, ","), locked)
	if client.Token != "" {
		text += "|" + client.Token + "|" + strings.Join(away, ",") + "|" + room.names()
	}
	r.send([]byte(text), client.Addr)
	if room.Kind != "" {
		r.send([]byte(r.matchEvent(room)), client.Addr)
	}
	if room.Ranked != nil && room.Ranked.Decided {
		r.send([]byte(room.Ranked.ratedEvent()), client.Addr)
	}
}

func (r *Relay) announce(room *Room) {
	for _, member := range room.members() {
		r.tell(member)
	}
}

func validCode(code string) bool {
	if code == "" || len(code) > maxCodeLength {
		return false
	}
	for _, c := range []byte(code) {
		if !(c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9') {
			return false
		}
	}
	return true
}

func validProto(proto string) bool {
	if proto == "" || len(proto) > 4 {
		return false
	}
	_, err := strconv.Atoi(proto)
	return err == nil
}

// bind files a client under its address. unbind takes it out again, leaving its seat.
func (r *Relay) bind(client *Client) {
	r.clients[client.Addr.String()] = client
	r.perIP[client.Addr.IP.String()]++
	// A new seat's driver isn't known yet here: countSeat updates the peak.
	if r.tally != nil && client.Account != nil && !r.isBot(client.Account) {
		r.tally.Peak = max(r.tally.Peak, r.people())
	}
}

func (r *Relay) unbind(client *Client) bool {
	key := client.Addr.String()
	if r.clients[key] != client {
		return false
	}
	delete(r.clients, key)
	ip := client.Addr.IP.String()
	if r.perIP[ip]--; r.perIP[ip] <= 0 {
		delete(r.perIP, ip)
	}
	return true
}

// seat adds a client to a room. Callers have checked there's a free seat.
func (r *Relay) seat(room *Room, slot int, addr *net.UDPAddr, token string) *Client {
	client := &Client{Addr: addr, LastSeen: r.now(), Room: room, Slot: slot, Token: token, Since: r.now()}
	room.Seats[slot-1] = client
	r.bind(client)
	return client
}

func newToken() string {
	raw := make([]byte, tokenBytes)
	if _, err := rand.Read(raw); err != nil {
		panic(err)
	}
	return base64.RawURLEncoding.EncodeToString(raw)
}

func (r *Relay) cookieAt(addr *net.UDPAddr, window int64) string {
	mac := hmac.New(sha256.New, r.cookieKey)
	fmt.Fprintf(mac, "%s|%d", addr.String(), window)
	return base64.RawURLEncoding.EncodeToString(mac.Sum(nil)[:cookieBytes])
}

func (r *Relay) cookie(addr *net.UDPAddr) string {
	return r.cookieAt(addr, r.now().Unix()/cookieWindow)
}

func (r *Relay) validCookie(cookie string, addr *net.UDPAddr) bool {
	if cookie == "" {
		return false
	}
	window := r.now().Unix() / cookieWindow
	return hmac.Equal([]byte(cookie), []byte(r.cookieAt(addr, window))) ||
		hmac.Equal([]byte(cookie), []byte(r.cookieAt(addr, window-1)))
}

// register handles a host, join, back or queue from an unknown address.
// Stragglers from a race that just ended aren't asking for a room, and get no
// answer.
//
// From protocol 5 the request is event|INTENT|PROTO|CODE|COOKIE|TOKEN|padding.
// From 3.1 FEATURES|ACCOUNT|PROOF| follow TOKEN, and a queue adds MODE|DATA|.
// ACCOUNT and PROOF sign the seat in as a driver from 3.2: a wrong proof only
// leaves it without a name.
// Anything after what's known is ignored, so later games can add to it, and a
// field of only dots is an older game's padding, read as empty.
func (r *Relay) register(parts []string, size int, addr *net.UDPAddr) {
	if len(parts) < 3 {
		return
	}
	intent := parts[1]
	if intent != "host" && intent != "join" && intent != "back" && intent != "queue" {
		return
	}
	// Clients from before protocol 2 send event|host|CODE, and show this.
	if len(parts) == 3 {
		if intent == "host" || intent == "join" {
			r.visit(addr.IP.String())
			r.refuse(outOfDate, addr)
		}
		return
	}
	proto := parts[2]
	if !validProto(proto) {
		return
	}
	version, _ := strconv.Atoi(proto)
	given := "" // the token of a seat being taken back
	if version >= cookieProto {
		if size < minRegisterBytes || len(parts) < 6 {
			return
		}
		if !r.validCookie(parts[4], addr) {
			r.send([]byte("event|cookie|"+r.cookie(addr)), addr)
			return
		}
		given = parts[5]
	} else if intent == "back" || intent == "queue" {
		return
	}
	// Past here the address has shown it's real, from protocol 5 on.
	r.visit(addr.IP.String())
	if version < r.minProto {
		r.refuse(outOfDate, addr)
		return
	}
	code := parts[3]
	if version < cookieProto {
		// Older games end the request with the code, so a | is part of it.
		code = strings.Join(parts[3:], "|")
	}
	if intent == "queue" {
		code = "" // the relay picks the room
	} else if !validCode(code) {
		r.refuse("Room codes are 1 to 16 letters or numbers", addr)
		return
	}
	if r.perIP[addr.IP.String()] >= maxPerIP {
		r.refuse("Too many connections from your address", addr)
		return
	}
	// Coming back takes nobody's place, so a full server still lets it in.
	if intent == "back" {
		r.rejoin(code, given, addr)
		return
	}
	if len(r.clients) >= r.maxPlayers {
		r.refuse("The server is full", addr)
		return
	}
	token := ""
	var account *Account
	if version >= cookieProto {
		token = newToken()
		account, _ = r.signedIn(field(parts, 7), field(parts, 8), intent, parts[4])
	}
	if account != nil && account.Banned {
		r.refuse(bannedDriver, addr)
		return
	}
	features := featuresOf(parts)

	switch intent {
	case "queue":
		r.queue(field(parts, 9), features, proto, addr, token, account)
	case "host":
		if _, taken := r.rooms[code]; taken {
			r.refuse("That room code is taken", addr)
			return
		}
		if r.maxRooms > 0 && len(r.rooms) >= r.maxRooms {
			r.refuse("The server has no free rooms. Try again soon", addr)
			return
		}
		room := &Room{Code: code, Proto: proto, Since: r.now()}
		r.rooms[code] = room
		client := r.seat(room, 1, addr, token)
		client.Features, client.Account = features, account
		r.tell(client)
		r.countSeat(client, func(t *Tally) { t.Rooms++ })
		r.event("[HOST] %v created room %q", addr, code)
	case "join":
		room, found := r.rooms[code]
		if !found {
			r.refuse("No room with that code", addr)
			return
		}
		// Sharing a quick match's code doesn't let anyone in.
		if room.Kind != "" {
			r.refuse("That room is for quick match", addr)
			return
		}
		if room.Proto != proto {
			r.refuse("That room is on a different version of the game", addr)
			return
		}
		if room.Locked {
			r.refuse("That race has already started", addr)
			return
		}
		for slot := 1; slot <= maxRoomPlayers; slot++ {
			if room.Seats[slot-1] == nil {
				client := r.seat(room, slot, addr, token)
				client.Features, client.Account = features, account
				r.countSeat(client, func(t *Tally) { t.Joins++ })
				r.event("[JOIN] %v joined room %q in seat %d", addr, code, slot)
				r.announce(room)
				return
			}
		}
		r.refuse("That room is full", addr)
	}
}

// countSeat counts a seat taken in today's analytics, under the count given,
// unless a bot took it: then its address is left out of today's visitors.
// Callers hold the lock.
func (r *Relay) countSeat(client *Client, count func(*Tally)) {
	if r.tally == nil {
		return
	}
	if r.isBot(client.Account) {
		r.botVisit(client.Addr.IP.String())
		return
	}
	count(r.tally)
	r.tally.Peak = max(r.tally.Peak, r.people())
}

// rejoin gives a seat back to its driver at a new address: a phone that changed
// networks, or came back from the background. The token proves whose seat it is.
// A locked room takes them back too, because it's their own seat.
func (r *Relay) rejoin(code, token string, addr *net.UDPAddr) {
	var client *Client
	if room := r.rooms[code]; room != nil && token != "" {
		for _, member := range room.members() {
			if member.Token != "" && subtle.ConstantTimeCompare([]byte(member.Token), []byte(token)) == 1 {
				client = member
			}
		}
	}
	if client == nil {
		r.refuse("Your place in that room has gone", addr)
		return
	}
	old := client.Addr
	r.unbind(client)
	client.Addr, client.LastSeen, client.Away = addr, r.now(), false
	r.bind(client)
	if r.tally != nil && !r.isBot(client.Account) {
		r.tally.Backs++
	}
	r.event("[BACK] %v took seat %d in room %q back from %v", addr, client.Slot, code, old)
	r.announce(client.Room)
}

func (r *Relay) forget(client *Client) {
	if r.unbind(client) {
		client.Room.Seats[client.Slot-1] = nil
	}
}

// closeRoom empties a room, telling everyone in it why.
func (r *Relay) closeRoom(room *Room, reason string) {
	for _, member := range room.members() {
		r.send([]byte("event|closed|"+reason), member.Addr)
		r.forget(member)
	}
	r.dropRoom(room)
}

// remove takes one client out. A lobby can't go on without its host, because
// the race is the host's to set. A locked room can: everything needed to race
// again is already with the others. So can a relay-made one, whose race is the
// relay's: the next seat leads. Left alone before the start, a driver in one
// waits for others again.
func (r *Relay) remove(client *Client) {
	room := client.Room
	r.leftRanked(client)
	r.forget(client)
	room.dropVotes(client.Slot)
	if room.Picks[client.Slot] != "" {
		delete(room.Picks, client.Slot)
		r.settleTrack(room)
	}
	if client.Slot == 1 && !room.Locked && room.Kind == "" {
		r.closeRoom(room, "The host left the room")
		return
	}
	members := room.members()
	if len(members) == 0 {
		r.dropRoom(room)
		return
	}
	delete(room.Ready, client.Slot)
	if room.Kind != "" && !room.Locked && len(members) == 1 {
		room.FillBy = time.Time{}
		r.fill(room)
	}
	r.startIfReady(room)
	r.announce(room)
}

// Sweep runs once a second. It drops clients that have gone quiet, giving
// someone alone in a room longer, works out the traffic rates, repeats each
// room's state to everyone still sending, so a lost update heals and clients
// know the relay is alive, and sums up the refusals.
//
// On a full relay the repeats are thousands of packets, and the races would wait
// for all of them. So it lets go of the lock between rooms, and stops for a moment
// every few rooms, which spreads them over up to half a second.
func (r *Relay) Sweep(racing, waiting time.Duration) {
	rooms := r.sweepClients(racing, waiting)
	pause := min(5*time.Millisecond, 500*time.Millisecond/time.Duration(len(rooms)/sweepRooms+1))
	for i, room := range rooms {
		if i > 0 && i%sweepRooms == 0 {
			time.Sleep(pause)
		}
		r.repeat(room)
	}

	r.mu.Lock()
	defer r.mu.Unlock()
	now := r.now()
	r.sweepMatches()
	r.sweepRanked()
	r.sweepDrivers()
	r.reportRefusals()
	for ip, bucket := range r.buckets {
		if now.Sub(bucket.last) > 10*time.Second {
			delete(r.buckets, ip)
		}
	}
}

// sweepClients is the sweep's first part, up to the repeats. It gives the rooms
// still open.
func (r *Relay) sweepClients(racing, waiting time.Duration) []*Room {
	r.mu.Lock()
	defer r.mu.Unlock()

	r.perSecond = r.total.minus(r.sampled)
	r.sampled = r.total
	r.rollTally()
	if r.tally != nil {
		r.tally.BytesIn += r.perSecond.BytesIn
		r.tally.BytesOut += r.perSecond.BytesOut
	}

	now := r.now()
	for _, client := range r.clients {
		silent := now.Sub(client.LastSeen)
		switch {
		case len(client.Room.members()) == 1:
			if silent > waiting {
				r.event("[TIMEOUT] %v", client.Addr)
				r.remove(client)
			}
		case client.Token == "" && silent > racing, silent > racing+r.away:
			r.event("[TIMEOUT] %v", client.Addr)
			r.remove(client)
		case client.Token != "" && silent > racing && !client.Away:
			// The others hear it from the repeat below.
			client.Away = true
			r.event("[AWAY] %v in room %q", client.Addr, client.Room.Code)
		}
	}
	if r.tally != nil {
		r.tally.Peak = max(r.tally.Peak, r.people())
	}
	rooms := make([]*Room, 0, len(r.rooms))
	for _, room := range r.rooms {
		rooms = append(rooms, room)
	}
	return rooms
}

// repeat tells a room its state again, if it's still open. Only to those still
// talking: an address that sent one packet and went quiet may never have been
// listening, and mustn't get a stream of answers.
func (r *Relay) repeat(room *Room) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.rooms[room.Code] != room {
		return
	}
	now := r.now()
	for _, client := range room.members() {
		if now.Sub(client.LastSeen) <= announceWindow {
			r.tell(client)
		}
	}
}

// Close removes the room the client at addr is in, with everyone in it.
func (r *Relay) Close(addr string) bool {
	r.mu.Lock()
	defer r.mu.Unlock()

	client := r.clients[addr]
	if client == nil {
		return false
	}
	r.event("[CLOSE] room %q", client.Room.Code)
	r.closeRoom(client.Room, "Room closed by the server")
	return true
}

// Ban ignores an IP until Unban, and removes its clients now. Anyone else in
// their rooms carries on without them. With a store, the ban outlives a restart.
func (r *Relay) Ban(ip, by string) bool {
	parsed := net.ParseIP(ip)
	if parsed == nil {
		return false
	}
	ban := Ban{IP: parsed.String(), At: r.now(), By: by}
	store := r.ban(ban)
	// The disk is slow next to the relay, so it's kept out of the lock.
	if store != nil {
		if err := store.SaveBan(ban); err != nil {
			log.Printf("[BAN] saving %s: %v", ban.IP, err)
		}
	}
	return true
}

func (r *Relay) ban(ban Ban) *Store {
	r.mu.Lock()
	defer r.mu.Unlock()

	r.banned[ban.IP] = ban
	r.event("[BAN] %s", ban.IP)
	for _, client := range r.clients {
		if client.Addr.IP.String() == ban.IP {
			r.send([]byte("event|closed|Removed by the server"), client.Addr)
			r.remove(client)
		}
	}
	return r.store
}

func (r *Relay) Unban(ip string) {
	r.mu.Lock()
	_, banned := r.banned[ip]
	if banned {
		delete(r.banned, ip)
		r.event("[UNBAN] %s", ip)
	}
	store := r.store
	r.mu.Unlock()

	if banned && store != nil {
		if err := store.DeleteBan(ip); err != nil {
			log.Printf("[UNBAN] saving %s: %v", ip, err)
		}
	}
}

// Shutdown tells everyone the relay is going away. With keep, rooms from protocol
// 5 on are told nothing: they're saved, and their games get back in when the relay
// is up again, as they would after losing the connection.
func (r *Relay) Shutdown(keep bool) {
	r.mu.Lock()
	defer r.mu.Unlock()

	for _, room := range r.rooms {
		if !keep || !comesBack(room) {
			r.closeRoom(room, "The server is restarting")
		}
	}
}

// Driver is one seat in a room, for the dashboard.
type Driver struct {
	Slot int
	Addr string
	IP   string
	Away bool
	Name string // the driver it signed in as, if it did
}

// RoomView is a room as the dashboard shows it.
type RoomView struct {
	Code    string
	Drivers []Driver
	First   string // any address in the room, which is what /close takes
	Age     time.Duration
	Kind    string        // "" for a hosted room, "quick" for one the relay made
	Filling bool          // a relay-made room counting down to its start
	FillIn  time.Duration // how long until it stops filling
}

// Snapshot is a copy of the relay's state, safe to read without the lock.
type Snapshot struct {
	Uptime     time.Duration
	Players    int
	OpenRooms  int // waiting and racing
	MaxPlayers int
	MaxRooms   int
	Rooms      []RoomView // still open to join
	Races      []RoomView // locked and racing
	Banned     []Ban
	Events     []Event // newest first
	Total      Traffic
	Rate       Traffic
	Dropped    uint64
}

func (r *Relay) Snapshot() Snapshot {
	r.mu.Lock()
	defer r.mu.Unlock()

	now := r.now()
	snap := Snapshot{
		Uptime:     now.Sub(r.started),
		Players:    len(r.clients),
		OpenRooms:  len(r.rooms),
		MaxPlayers: r.maxPlayers,
		MaxRooms:   r.maxRooms,
		Total:      r.total,
		Rate:       r.perSecond,
		Dropped:    r.dropped,
	}
	for code, room := range r.rooms {
		view := RoomView{Code: code, Age: now.Sub(room.Since), Kind: room.Kind}
		if room.Kind != "" && !room.Locked && !room.FillBy.IsZero() {
			view.Filling, view.FillIn = true, max(room.FillBy.Sub(now), 0)
		}
		for _, member := range room.members() {
			seat := Driver{Slot: member.Slot, Addr: member.Addr.String(), IP: member.Addr.IP.String(), Away: member.Away}
			if member.Account != nil {
				seat.Name = member.Account.Name
			}
			view.Drivers = append(view.Drivers, seat)
		}
		if len(view.Drivers) > 0 {
			view.First = view.Drivers[0].Addr
		}
		if room.Locked {
			snap.Races = append(snap.Races, view)
		} else {
			snap.Rooms = append(snap.Rooms, view)
		}
	}
	for _, ban := range r.banned {
		snap.Banned = append(snap.Banned, ban)
	}
	sort.Slice(snap.Rooms, func(i, j int) bool { return snap.Rooms[i].Code < snap.Rooms[j].Code })
	sort.Slice(snap.Races, func(i, j int) bool { return snap.Races[i].Code < snap.Races[j].Code })
	sort.Slice(snap.Banned, func(i, j int) bool { return snap.Banned[i].IP < snap.Banned[j].IP })
	for _, event := range slices.Backward(r.events) {
		snap.Events = append(snap.Events, event)
	}
	return snap
}

func main() {
	listen := flag.String("addr", ":8080", "UDP address to listen on")
	racing := flag.Duration("race-timeout", 5*time.Second, "drop a driver in a shared room after this long without packets")
	waiting := flag.Duration("wait-timeout", 60*time.Second, "drop someone alone in a room after this long without packets")
	rate := flag.Float64("rate", defaultRate, "packets a second allowed from one IP, 0 for no limit")
	away := flag.Duration("away-timeout", 30*time.Second, "past -race-timeout, how long a seat waits for its driver to come back (protocol 5 on)")
	minProto := flag.Int("min-proto", 2, "tell games older than this protocol to update; 5 turns away everything without cookies")
	players := flag.Int("max-players", 2000, "players the relay takes at once")
	rooms := flag.Int("max-rooms", 0, "rooms open at once, waiting or racing; 0 for no limit beyond -max-players")
	quickFill := flag.Duration("quick-fill", 15*time.Second, "how long a quick match takes drivers once a second has joined")
	dashboard := flag.String("dashboard", "", "HTTP address for the dashboard (off if empty)")
	statusAddr := flag.String("status", "", "HTTP address for the public status at /api/status, and the track server with -tracks (off if empty)")
	dbPath := flag.String("db", "spppd-relay.db", "SQLite file for bans, drivers, dashboard users and analytics; empty keeps them in memory")
	tempPath := flag.String("temp-db", "spppd-relay-temp.db", "SQLite file for rooms and recent activity, so a restart doesn't end races; empty for none")
	rankedOn := flag.Bool("ranked", false, "ranked races for drivers, rated by the relay; with -status, the rankings at /api/rankings and /api/drivers")
	lapsOn := flag.Bool("laps", false, "with -status, keep the lap boards: /api/laps takes drivers' best time-trial laps and serves the boards")
	boardsOn := flag.Bool("boards", false, "with -status, supporters' sponsor boards: added on the dashboard, served to the game at /api/boards")
	tracksOn := flag.Bool("tracks", false, "with -status, run the track server: /api/tracks takes tracks players send in, which wait on the dashboard for approval")
	webFlag := flag.String("web", "", "where games find /api/tracks, like https://spppd.xyz behind a proxy; empty with -tracks: plain http on the -status port, at the relay's host")
	raceLogsDir := flag.String("racelogs", "", "with -status, keep the race logs players share at /api/racelogs in this folder, for training bots; empty for none")
	raceLogsKeep := flag.Float64("racelogs-keep-gb", 5, "the shared race logs' cap in GB: past it, the oldest go")
	analytics := flag.Bool("analytics", false, "count unique IPs (as keyed hashes), rooms, races and traffic")
	analyticsDays := flag.Int("analytics-days", 30, "days to keep the hashed IPs behind the unique counts; daily totals are kept")
	reserveNames := flag.String("reserve-names", defaultReservedNames, "a regular expression of driver names kept for whoever holds SPPPD_RESERVE_KEY, like the bots; empty reserves none")
	adminUser := flag.String("admin-user", envOr("SPPPD_ADMIN_USER", "admin"), "dashboard user made from SPPPD_ADMIN_PASSWORD when there are no users yet")
	flag.Usage = usage
	flag.Parse()

	// The probe opens no database, so it leaves no file behind.
	if flag.NArg() > 0 && flag.Arg(0) == "probe" {
		os.Exit(probeCommand(flag.Args()))
	}

	store, err := OpenStore(*dbPath)
	if err != nil {
		log.Fatalf("Failed to open the database: %v", err)
	}
	defer store.Close()

	if flag.NArg() > 0 {
		os.Exit(runCommand(store, flag.Args()))
	}
	if *players < 1 || *rooms < 0 {
		log.Fatalf("-max-players must be at least 1, and -max-rooms 0 or more")
	}
	if *analyticsDays < 7 {
		log.Fatalf("-analytics-days must be at least 7")
	}

	// The first user can come from the environment, which is how a container gets
	// one. An existing user is never changed this way, so a password changed on
	// the dashboard stays changed.
	password := envOr("SPPPD_ADMIN_PASSWORD", os.Getenv("SPPPD_DASHBOARD_TOKEN"))
	if password != "" && !store.HasUsers() {
		if err := store.AddUser(*adminUser, password, time.Now()); err != nil {
			log.Fatalf("Failed to add dashboard user %q: %v", *adminUser, err)
		}
		log.Printf("Added dashboard user %q", *adminUser)
	}

	addr, err := net.ResolveUDPAddr("udp", *listen)
	if err != nil {
		log.Fatalf("Failed to resolve UDP address: %v", err)
	}
	conns, err := listenOn(addr, min(runtime.GOMAXPROCS(0), maxSockets))
	if err != nil {
		log.Fatalf("Failed to start UDP listener: %v", err)
	}
	for _, conn := range conns {
		defer conn.Close()
		if err := conn.SetReadBuffer(socketBuffer); err != nil {
			log.Printf("Setting the socket's buffer: %v", err)
		}
	}
	log.Printf("Relay server listening on %v", conns[0].LocalAddr())

	relay := NewRelay(sender(conns[0]))
	relay.rate = *rate
	relay.away = *away
	relay.minProto = *minProto
	relay.maxPlayers = *players
	relay.maxRooms = *rooms
	relay.fillTime = *quickFill
	relay.ranked = *rankedOn
	if *reserveNames == "" {
		relay.reserved = nil
	} else if relay.reserved, err = regexp.Compile(*reserveNames); err != nil {
		log.Fatalf("-reserve-names: %v", err)
	}
	if key := os.Getenv("SPPPD_RESERVE_KEY"); key != "" {
		relay.reserveKey = []byte(key)
	}
	if err := relay.AttachStore(store); err != nil {
		log.Fatalf("Failed to load bans: %v", err)
	}
	stopDrivers, err := relay.KeepDrivers(store)
	if err != nil {
		log.Fatalf("Failed to load drivers: %v", err)
	}
	stopTemp := func() {}
	if *tempPath != "" {
		temp, err := OpenTempStore(*tempPath)
		if err != nil {
			log.Fatalf("Failed to open the temporary database: %v", err)
		}
		defer temp.Close()
		rooms, drivers, err := relay.LoadTemp(temp, *racing+*away)
		if err != nil {
			log.Printf("[TEMP] %v", err)
		}
		stopTemp = relay.KeepTemp(temp)
		if rooms > 0 {
			relay.Note("[RESTORED] %d rooms with %d drivers from before the restart", rooms, drivers)
		}
	}
	if *analytics {
		key, err := store.AnalyticsKey()
		if err != nil {
			log.Fatalf("Failed to set up analytics: %v", err)
		}
		relay.EnableAnalytics(key)
		log.Printf("Analytics on, keeping hashed IPs for %d days", *analyticsDays)
	}

	var tracks *TrackServer
	if *tracksOn {
		if *statusAddr == "" {
			log.Fatalf("-tracks needs -status, which serves /api/tracks")
		}
		tracks = NewTrackServer(store, relay.Note)
		log.Print("Track server on, at /api/tracks")
	}
	var boards *BoardServer
	if *boardsOn {
		if *statusAddr == "" {
			log.Fatalf("-boards needs -status, which serves /api/boards")
		}
		if boards, err = NewBoardServer(store, relay.Note); err != nil {
			log.Fatalf("Failed to set up the boards: %v", err)
		}
		log.Print("Sponsor boards on, at /api/boards")
	}
	var laps *LapServer
	if *lapsOn {
		if *statusAddr == "" {
			log.Fatalf("-laps needs -status, which serves /api/laps")
		}
		if laps, err = NewLapServer(relay, store, relay.Note); err != nil {
			log.Fatalf("Failed to load the lap boards: %v", err)
		}
		log.Print("Lap boards on, at /api/laps")
	}
	if *raceLogsDir != "" {
		if *statusAddr == "" {
			log.Fatalf("-racelogs needs -status, which serves /api/racelogs")
		}
		if relay.raceLogs, err = NewRaceLogServer(*raceLogsDir, int64(*raceLogsKeep*(1<<30)), relay.Note); err != nil {
			log.Fatalf("Failed to set up the race logs: %v", err)
		}
		n, size := relay.raceLogs.Stats()
		log.Printf("Shared race logs on, at /api/racelogs, into %s (%d kept, %s)", *raceLogsDir, n, formatBytes(uint64(size)))
	}
	var ranked *RankedServer
	if *rankedOn && *statusAddr != "" {
		ranked = NewRankedServer(relay, store, laps)
		log.Print("Ranked races on, with the rankings at /api/rankings")
	} else if *rankedOn {
		log.Print("Ranked races on, with no rankings over HTTP: that needs -status")
	}
	if relay.web, err = webAddress(*webFlag, *statusAddr, *tracksOn || *lapsOn || ranked != nil || relay.raceLogs != nil); err != nil {
		log.Fatal(err)
	}
	if relay.web != "" {
		log.Printf("Games are told the web side is at %s", relay.web)
	}

	if *dashboard != "" {
		server := &http.Server{
			Addr:    *dashboard,
			Handler: newDashboard(relay, store, *analyticsDays, tracks, laps, ranked, boards),
			// Nobody holds a connection open for nothing.
			ReadHeaderTimeout: 5 * time.Second,
			ReadTimeout:       10 * time.Second,
			WriteTimeout:      30 * time.Second,
			IdleTimeout:       2 * time.Minute,
			MaxHeaderBytes:    16 << 10,
		}
		go func() {
			log.Printf("Dashboard listening on %s", *dashboard)
			log.Fatalf("Dashboard stopped: %v", server.ListenAndServe())
		}()
	}

	if *statusAddr != "" {
		server := &http.Server{
			Addr:              *statusAddr,
			Handler:           newStatusPage(relay, tracks, laps, ranked, boards),
			ReadHeaderTimeout: 5 * time.Second,
			ReadTimeout:       10 * time.Second,
			WriteTimeout:      10 * time.Second,
			IdleTimeout:       time.Minute,
			MaxHeaderBytes:    16 << 10,
		}
		go func() {
			log.Printf("Status listening on %s", *statusAddr)
			log.Fatalf("Status stopped: %v", server.ListenAndServe())
		}()
	}

	go func() {
		for range time.Tick(time.Second) {
			relay.Sweep(*racing, *waiting)
		}
	}()
	go func() {
		for now := range time.Tick(time.Minute) {
			relay.FlushAnalytics()
			if err := store.Prune(dayOf(now.AddDate(0, 0, -(*analyticsDays-1))), now); err != nil {
				log.Printf("[PRUNE] %v", err)
			}
		}
	}()

	stop, _ := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	go func() {
		<-stop.Done()
		relay.Shutdown(*tempPath != "")
		stopTemp()
		stopDrivers()
		relay.FlushAnalytics()
		store.Close()
		log.Print("Relay server stopped")
		os.Exit(0)
	}()

	for _, conn := range conns[1:] {
		go relay.serve(conn)
	}
	relay.serve(conns[0])
}

func envOr(name, fallback string) string {
	if value := os.Getenv(name); value != "" {
		return value
	}
	return fallback
}
