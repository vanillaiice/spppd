package main

import (
	"encoding/json"
	"fmt"
	"math"
	mrand "math/rand/v2"
	"net"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"
)

// rankedSetup is a relay with ranked races on.
func rankedSetup() (*Relay, *[]packet, *time.Time) {
	relay, sent, now := setup()
	relay.ranked = true
	return relay, sent, now
}

// rankedDriver signs driver n up at driverAt(n), and gives back its number and key.
func rankedDriver(t *testing.T, relay *Relay, sent *[]packet, n int) (int, []byte) {
	t.Helper()
	raw, key := newKey(byte(n))
	_, recovery := newKey(byte(100 + n))
	answer := signUp(t, relay, sent, driverAt(n), fmt.Sprintf("RACER%d", n), key, recovery)
	var id int
	if _, err := fmt.Sscanf(answer, "event|driver|%d|", &id); err != nil {
		t.Fatalf("sign-up answered %q", answer)
	}
	return id, raw
}

// rankedAsk queues for ranked as a game does, with a proof when key isn't nil.
func rankedAsk(t *testing.T, relay *Relay, sent *[]packet, from *net.UDPAddr, features, id int, key []byte) string {
	t.Helper()
	ask := func(cookie string) {
		account, proof := "", ""
		if key != nil {
			account, proof = fmt.Sprint(id), proofOf(key, "queue|"+cookie)
		}
		text := fmt.Sprintf("event|queue|5||%s||%d|%s|%s|ranked||", cookie, features, account, proof)
		text += strings.Repeat(".", max(0, minRegisterBytes-len(text)))
		relay.Handle([]byte(text), from)
	}
	ask("")
	cookie, found := strings.CutPrefix(lastTo(sent, from), "event|cookie|")
	if !found {
		t.Fatalf("expected a cookie, got %q", lastTo(sent, from))
	}
	ask(cookie)
	return lastTo(sent, from)
}

// rankedIn signs driver n up and queues them for ranked.
func rankedIn(t *testing.T, relay *Relay, sent *[]packet, n int) int {
	t.Helper()
	id, key := rankedDriver(t, relay, sent, n)
	rankedAsk(t, relay, sent, driverAt(n), 2, id, key)
	if roomOf(relay, driverAt(n)) == nil {
		t.Fatalf("driver %d has no seat: %q", n, lastTo(sent, driverAt(n)))
	}
	return id
}

func TestRankedNeedsADriverANewGameAndTheServer(t *testing.T) {
	relay, sent, _ := rankedSetup()
	id, key := rankedDriver(t, relay, sent, 1)
	if got := rankedAsk(t, relay, sent, driverAt(1), 2, 0, nil); got != "event|error|"+rankedNeedsName {
		t.Fatalf("no driver: %q", got)
	}
	wrong, _ := newKey(99)
	if got := rankedAsk(t, relay, sent, driverAt(1), 2, id, wrong); got != "event|error|"+rankedNeedsName {
		t.Fatalf("a wrong proof: %q", got)
	}
	if got := rankedAsk(t, relay, sent, driverAt(1), 1, id, key); got != "event|error|"+outOfDate {
		t.Fatalf("a 3.x game without the clock: %q", got)
	}
	relay.ranked = false
	if got := rankedAsk(t, relay, sent, driverAt(1), 2, id, key); !strings.Contains(got, "doesn't have that kind of race") {
		t.Fatalf("a server without ranked: %q", got)
	}
	relay.ranked = true
	rankedAsk(t, relay, sent, driverAt(1), 2, id, key)
	if match := lastMatch(sent, driverAt(1)); match == nil || match[2] != rankedKind {
		t.Fatalf("got %v", match)
	}
}

func TestRankedMatchesByRatingAndWidensWithTime(t *testing.T) {
	relay, sent, now := rankedSetup()
	rankedIn(t, relay, sent, 1)
	b, keyB := rankedDriver(t, relay, sent, 2)
	relay.accounts[b].Rating = 1400
	rankedAsk(t, relay, sent, driverAt(2), 2, b, keyB)
	if roomOf(relay, driverAt(1)) == roomOf(relay, driverAt(2)) {
		t.Fatal("400 apart shouldn't share a room at once")
	}

	// 400 apart: the window reaches that after 25 s of waiting.
	for i := range 26 {
		if i == 20 && roomOf(relay, driverAt(2)) == roomOf(relay, driverAt(1)) {
			t.Fatal("moved too soon")
		}
		*now = now.Add(time.Second)
		talk(relay, driverAt(1), driverAt(2))
		relay.Sweep(5*time.Second, time.Minute)
	}
	if roomOf(relay, driverAt(2)) != roomOf(relay, driverAt(1)) {
		t.Fatal("the waiting driver should have been moved in once the windows met")
	}
	if got := lastRoom(sent, driverAt(2)); got == nil || got[4] != "1,2" || got[2] != "2" {
		t.Fatalf("the moved driver hears %v", got)
	}
	if len(relay.rooms) != 1 {
		t.Fatalf("the empty room should be gone: %d rooms", len(relay.rooms))
	}

	// Close ratings share a room at once.
	c, keyC := rankedDriver(t, relay, sent, 3)
	relay.accounts[c].Rating = 1100
	rankedAsk(t, relay, sent, driverAt(3), 2, c, keyC)
	if roomOf(relay, driverAt(3)) != roomOf(relay, driverAt(1)) {
		t.Fatal("within the window should share the room")
	}
	if !rankedFits(1000, 2000, rankedOpen) || rankedFits(1000, 1151, 0) {
		t.Fatal("the window")
	}
}

// A simulated race. Each car drives at its own speed, sends a sync every 50 ms on
// its own clock, and each packet takes its own time to arrive.
type raceCar struct {
	from    *net.UDPAddr
	speed   float64 // m/s
	latency float64 // s, the least a packet takes
	jitter  float64 // s, added at random
	loss    float64
	// Cheats.
	clockRate  float64 // 1 for a true clock
	clockShift float64 // s taken off the clock
	fakeFinish float64 // s taken off the finish
	teleportAt float64 // s into the race, a 300 m jump
	earlyStart bool
	leaveAt    float64
}

type sentSync struct {
	at   float64
	from *net.UDPAddr
	data string
}

// runRace locks a ranked room and drives the cars around a race of metres,
// starting 4 s after the lock. It returns the room.
func runRace(t *testing.T, relay *Relay, now *time.Time, cars []*raceCar, metres float64, seed uint64) *Room {
	t.Helper()
	room := roomOf(relay, cars[0].from)
	room.Race = MatchRace{Track: "boat", Laps: 5, Time: "day"}
	for _, car := range cars {
		relay.Handle([]byte("hello|rocket|1|1|1|0|2|sport|manual|"), car.from)
	}
	relay.Handle([]byte("event|lock"), cars[0].from)
	if room.Ranked == nil {
		t.Fatal("the lock should start the referee")
	}
	room.Ranked.Metres = metres / float64(room.Race.Laps)
	rng := mrand.New(mrand.NewPCG(seed, seed))
	base := *now
	const lights = 4.0
	var queue []sentSync
	for _, car := range cars {
		if car.clockRate == 0 {
			car.clockRate = 1
		}
		finish := metres / car.speed
		for at := 0.0; at < lights+finish+5; at += 0.05 {
			if car.leaveAt > 0 && at-lights >= car.leaveAt {
				break
			}
			race := at - lights
			clock := race*car.clockRate - car.clockShift
			drive := max(race, 0)
			if car.earlyStart && race > -2 {
				drive = race + 2
			}
			distance := min(drive*car.speed, metres+5)
			if car.teleportAt > 0 && race >= car.teleportAt {
				distance += 300
			}
			done := 0.0
			if race >= finish {
				done = finish*car.clockRate - car.clockShift - car.fakeFinish
			}
			if rng.Float64() < car.loss {
				continue
			}
			arrive := at + car.latency + rng.Float64()*car.jitter
			queue = append(queue, sentSync{arrive, car.from,
				fmt.Sprintf("sync|1|1|0|0|0|0|0|0|0|1|0|3|0|0|%.0f|%.3f|%.3f", distance*lapMeter, done, clock)})
		}
	}
	sort.SliceStable(queue, func(i, j int) bool { return queue[i].at < queue[j].at })
	lastSweep := 0.0
	for _, p := range queue {
		*now = base.Add(time.Duration(p.at * float64(time.Second)))
		relay.Handle([]byte(p.data), p.from)
		if p.at-lastSweep >= 1 {
			relay.Sweep(5*time.Second, time.Minute)
			lastSweep = p.at
		}
	}
	for _, car := range cars {
		if car.leaveAt > 0 {
			relay.Handle([]byte("event|leave"), car.from)
		}
	}
	for range 40 {
		*now = now.Add(time.Second)
		talk(relay, cars[0].from)
		relay.Sweep(time.Minute, time.Hour)
	}
	return room
}

// lastRated is the newest rated event one address heard: seat → "place:rating:delta:outcome".
func lastRated(sent *[]packet, to *net.UDPAddr) (map[string]string, string) {
	for i := range slices.Backward(*sent) {
		if p := (*sent)[i]; p.to == to.String() && strings.HasPrefix(p.data, "event|rated|") {
			parts := strings.Split(p.data, "|")
			out := map[string]string{}
			for s := range strings.SplitSeq(parts[3], ",") {
				if seat, rest, ok := strings.Cut(s, ":"); ok {
					out[seat] = rest
				}
			}
			return out, parts[4]
		}
	}
	return nil, "never heard"
}

func twoInARankedRoom(t *testing.T, relay *Relay, sent *[]packet) (int, int) {
	t.Helper()
	a := rankedIn(t, relay, sent, 1)
	b := rankedIn(t, relay, sent, 2)
	if roomOf(relay, driverAt(1)) != roomOf(relay, driverAt(2)) {
		t.Fatal("two new drivers should share a room")
	}
	return a, b
}

func TestHonestRacesAreNeverFlagged(t *testing.T) {
	for seed := range uint64(40) {
		relay, sent, now := rankedSetup()
		a, b := twoInARankedRoom(t, relay, sent)
		rng := mrand.New(mrand.NewPCG(seed, 7))
		cars := []*raceCar{
			{from: driverAt(1), speed: 50 + rng.Float64()*40, latency: 0.02 + rng.Float64()*0.2, jitter: rng.Float64() * 0.4, loss: rng.Float64() * 0.2},
			{from: driverAt(2), speed: 50 + rng.Float64()*40, latency: 0.02 + rng.Float64()*0.2, jitter: rng.Float64() * 0.4, loss: rng.Float64() * 0.2},
		}
		room := runRace(t, relay, now, cars, 3934, seed)
		for _, s := range room.Ranked.Seats {
			if s.Flag != "" {
				t.Fatalf("seed %d: seat %d flagged: %s (%+v %+v)", seed, s.Slot, s.Flag, *cars[0], *cars[1])
			}
		}
		results, note := lastRated(sent, driverAt(1))
		if note != "" || len(results) != 2 {
			t.Fatalf("seed %d: rated %v %q", seed, results, note)
		}
		winner, loser := a, b
		if cars[1].speed > cars[0].speed {
			winner, loser = b, a
		}
		if relay.accounts[winner].Rating != 1020 || relay.accounts[loser].Rating != 980 {
			t.Fatalf("seed %d: ratings %v %v", seed, relay.accounts[winner].Rating, relay.accounts[loser].Rating)
		}
		if relay.accounts[winner].Wins != 1 || relay.accounts[loser].Podiums != 1 || relay.accounts[a].Races != 1 {
			t.Fatalf("seed %d: standings %+v %+v", seed, *relay.accounts[winner], *relay.accounts[loser])
		}
	}
}

func TestTheRefereeCatchesImpossibleDriving(t *testing.T) {
	cases := []struct {
		name   string
		cheat  func(*raceCar)
		reason string
	}{
		{"teleport", func(c *raceCar) { c.teleportAt = 20 }, " m in "},
		{"too fast", func(c *raceCar) { c.speed = 170 }, " m in "},
		{"made-up finish", func(c *raceCar) { c.fakeFinish = 2 }, "but its clock said"},
		{"slow clock", func(c *raceCar) { c.clockRate = 0.96 }, "behind the server's"},
		{"late start on its clock", func(c *raceCar) { c.clockShift = 2 }, "before the lights"},
		{"clock drifting back late", func(c *raceCar) { c.clockRate = 0.98 }, "behind the server's"},
		{"jump start", func(c *raceCar) { c.earlyStart = true }, "before the lights"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			relay, sent, now := rankedSetup()
			a, b := twoInARankedRoom(t, relay, sent)
			cheat := &raceCar{from: driverAt(1), speed: 70, latency: 0.05, jitter: 0.1}
			tc.cheat(cheat)
			honest := &raceCar{from: driverAt(2), speed: 60, latency: 0.08, jitter: 0.1}
			room := runRace(t, relay, now, []*raceCar{cheat, honest}, 3934, 1)
			if s := room.Ranked.seat(1); !strings.Contains(s.Flag, tc.reason) {
				t.Fatalf("flag %q, want %q", s.Flag, tc.reason)
			}
			if s := room.Ranked.seat(2); s.Flag != "" {
				t.Fatalf("the honest driver was flagged: %s", s.Flag)
			}
			results, _ := lastRated(sent, driverAt(2))
			if results["1"] != "2:980:-20:flagged" || results["2"] != "1:1020:20:ok" {
				t.Fatalf("got %v", results)
			}
			if len(relay.accounts[a].Flags) != 1 || relay.accounts[b].Rating != 1020 {
				t.Fatalf("flags %v", relay.accounts[a].Flags)
			}
		})
	}
}

func TestLeavingCountsAsLast(t *testing.T) {
	relay, sent, now := rankedSetup()
	twoInARankedRoom(t, relay, sent)
	quitter := &raceCar{from: driverAt(1), speed: 80, latency: 0.05, leaveAt: 20}
	stayer := &raceCar{from: driverAt(2), speed: 50, latency: 0.05}
	runRace(t, relay, now, []*raceCar{quitter, stayer}, 3934, 3)
	results, note := lastRated(sent, driverAt(2))
	if note != "" || results["1"] != "2:980:-20:dnf" || results["2"] != "1:1020:20:ok" {
		t.Fatalf("got %v %q", results, note)
	}
}

func TestARaceNobodyFinishesIsNotRated(t *testing.T) {
	relay, sent, now := rankedSetup()
	a, _ := twoInARankedRoom(t, relay, sent)
	runRace(t, relay, now, []*raceCar{
		{from: driverAt(1), speed: 80, latency: 0.05, leaveAt: 10},
		{from: driverAt(2), speed: 50, latency: 0.05, leaveAt: 12},
	}, 3934, 4)
	if relay.accounts[a].Rating != rankedStart || relay.accounts[a].Races != 0 {
		t.Fatalf("got %+v", *relay.accounts[a])
	}
}

func seatsRated(ratings []float64, places []int, outcomes []string) []*refSeat {
	seats := make([]*refSeat, len(ratings))
	for i := range ratings {
		seats[i] = &refSeat{Slot: i + 1, Driver: 1001 + i, before: ratings[i], place: places[i]}
		switch outcomes[i] {
		case "ok":
			seats[i].Finish = float64(60 + places[i])
		case "flagged":
			seats[i].Flag = "x"
		}
	}
	return seats
}

func TestEloByHand(t *testing.T) {
	relay, _, now := setup()
	for i := range 4 {
		relay.addAccount(&Account{ID: 1001 + i, Name: fmt.Sprintf("D%d", i)})
	}
	near := func(got, want float64) bool { return math.Abs(got-want) < 0.01 }

	// Two equal drivers, new: K 40 → ±20.
	two := seatsRated([]float64{1000, 1000}, []int{1, 2}, []string{"ok", "ok"})
	relay.rateSeats(two, *now)
	if !near(two[0].after, 1020) || !near(two[1].after, 980) {
		t.Fatalf("two: %v %v", two[0].after, two[1].after)
	}

	// Three: 1200 wins, 1000 second, 800 third. Expected scores by hand.
	three := seatsRated([]float64{1200, 1000, 800}, []int{1, 2, 3}, []string{"ok", "ok", "ok"})
	relay.rateSeats(three, *now)
	e := func(a, b float64) float64 { return 1 / (1 + math.Pow(10, (b-a)/400)) }
	want0 := 1200 + 40.0/2*((1-e(1200, 1000))+(1-e(1200, 800)))
	want2 := 800 + 40.0/2*((0-e(800, 1200))+(0-e(800, 1000)))
	if !near(three[0].after, want0) || !near(three[2].after, want2) {
		t.Fatalf("three: %v (want %v), %v (want %v)", three[0].after, want0, three[2].after, want2)
	}

	// Two dnf tie each other, and a settled driver moves by 24.
	relay.accounts[1001].Races = rankedNewRaces
	four := seatsRated([]float64{1000, 1000, 1000, 1000}, []int{1, 2, 3, 4}, []string{"ok", "ok", "dnf", "dnf"})
	relay.rateSeats(four, now.Add(48*time.Hour))
	if !near(four[0].after, 1000+24.0/3*1.5) || !near(four[2].after, 1000+40.0/3*(-1+0)) || !near(four[2].after, four[3].after) {
		t.Fatalf("four: %v %v %v", four[0].after, four[2].after, four[3].after)
	}

	// Nobody goes below the floor.
	low := seatsRated([]float64{110, 110}, []int{1, 2}, []string{"ok", "ok"})
	relay.rateSeats(low, now.Add(96*time.Hour))
	if low[1].after != rankedFloor {
		t.Fatalf("floor: %v", low[1].after)
	}
}

func TestTheSamePairCountsAQuarterAfterThreeRacesADay(t *testing.T) {
	relay, _, now := setup()
	relay.addAccount(&Account{ID: 1001, Name: "A"})
	relay.addAccount(&Account{ID: 1002, Name: "B"})
	var deltas []float64
	for i := range 5 {
		seats := seatsRated([]float64{1000, 1000}, []int{1, 2}, []string{"ok", "ok"})
		relay.rateSeats(seats, now.Add(time.Duration(i)*time.Hour))
		deltas = append(deltas, seats[0].after-1000)
	}
	if deltas[2] != 20 || deltas[3] != 5 || deltas[4] != 5 {
		t.Fatalf("got %v", deltas)
	}
	seats := seatsRated([]float64{1000, 1000}, []int{1, 2}, []string{"ok", "ok"})
	relay.rateSeats(seats, now.Add(30*time.Hour))
	if seats[0].after != 1020 {
		t.Fatalf("a day later: %v", seats[0].after)
	}
}

func TestThreeFlagsTakeADriverOffTheRankings(t *testing.T) {
	relay, _, now := setup()
	a := &Account{ID: 1001, Name: "CHEAT"}
	relay.addAccount(a)
	for i := range 3 {
		relay.flagDriver(a, now.Add(time.Duration(i)*time.Hour))
	}
	if !a.Hidden {
		t.Fatal("three flags should hide")
	}
	if !relay.HideRanked(1001, false, "admin") || a.Hidden || len(a.Flags) != 0 {
		t.Fatalf("putting back: %+v", *a)
	}
	// Flags older than 30 days don't count.
	relay.flagDriver(a, *now)
	relay.flagDriver(a, now.Add(24*time.Hour))
	relay.flagDriver(a, now.Add(40*24*time.Hour))
	if a.Hidden {
		t.Fatal("old flags shouldn't count")
	}
}

func TestARankedRaceUnderWayIsVoidAfterARestart(t *testing.T) {
	relay, sent, _ := rankedSetup()
	a, _ := twoInARankedRoom(t, relay, sent)
	relay.Handle([]byte("event|lock"), driverAt(1))
	saved := relay.saveRooms()

	again, sentAgain, _ := rankedSetup()
	again.accounts, again.names = relay.accounts, relay.names
	if rooms, _ := again.RestoreRooms(saved); rooms != 1 {
		t.Fatalf("restored %d", rooms)
	}
	again.Sweep(5*time.Second, time.Minute)
	results, note := lastRated(sentAgain, driverAt(1))
	if note != rankedRestarted || len(results) != 0 {
		t.Fatalf("got %v %q", results, note)
	}
	if again.accounts[a].Races != 0 {
		t.Fatal("nobody's rating moves")
	}
}

func TestRankedRacesAreSavedAndRead(t *testing.T) {
	path := filepath.Join(t.TempDir(), "relay.db")
	store, err := OpenStore(path)
	if err != nil {
		t.Fatal(err)
	}
	relay, sent, now := rankedSetup()
	*now = time.Now() // flags are loaded back from the last 30 days of real time
	stop, err := relay.KeepDrivers(store)
	if err != nil {
		t.Fatal(err)
	}
	a, b := twoInARankedRoom(t, relay, sent)
	runRace(t, relay, now, []*raceCar{
		{from: driverAt(1), speed: 70, latency: 0.05, fakeFinish: 3},
		{from: driverAt(2), speed: 60, latency: 0.05},
	}, 3934, 5)
	stop()

	accounts, err := store.Drivers()
	if err != nil {
		t.Fatal(err)
	}
	byID := map[int]*Account{}
	for _, x := range accounts {
		byID[x.ID] = x
	}
	if byID[b].Rating != 1020 || byID[b].Races != 1 || byID[b].Wins != 1 || byID[b].Cars["rocket"] != 1 {
		t.Fatalf("saved %+v", *byID[b])
	}
	if len(byID[a].Flags) != 1 || byID[a].Rating != 980 {
		t.Fatalf("the flag should be loaded back: %+v", *byID[a])
	}
	results, err := store.DriverResults(a, 20)
	if err != nil || len(results) != 1 || results[0].Outcome != "flagged" || results[0].Of != 2 || results[0].Delta != -20 {
		t.Fatalf("results %+v %v", results, err)
	}
	races, err := store.RankedRaces(10)
	if err != nil || len(races) != 1 || len(races[0].Seats) != 2 || races[0].Seats[1].Reason == "" {
		t.Fatalf("races %+v %v", races, err)
	}
	store.Close()

	// Deleting a driver keeps the race, without them.
	store, _ = OpenStore(path)
	defer store.Close()
	if err := store.DeleteDriver(a); err != nil {
		t.Fatal(err)
	}
	races, _ = store.RankedRaces(10)
	if races[0].Seats[1].Name != "DELETED" {
		t.Fatalf("got %+v", races[0].Seats)
	}
}

func TestTheRankingsOverHTTP(t *testing.T) {
	relay, _, now := setup()
	store, _ := OpenStore("")
	defer store.Close()
	relay.addAccount(&Account{ID: 1001, Name: "ACE", Rating: 1300, Races: 9, Wins: 5, Last: dayOf(*now), Cars: map[string]int{"rocket": 6, "wedge": 3}})
	relay.addAccount(&Account{ID: 1002, Name: "BOB", Rating: 1100, Races: 5, Last: dayOf(*now)})
	relay.addAccount(&Account{ID: 1003, Name: "NEW", Rating: 1500, Races: 2, Last: dayOf(*now)})
	relay.addAccount(&Account{ID: 1004, Name: "GONE", Rating: 1400, Races: 8, Last: dayOf(now.AddDate(0, 0, -40))})
	relay.addAccount(&Account{ID: 1005, Name: "HID", Rating: 1400, Races: 8, Last: dayOf(*now), Hidden: true})
	page := newStatusPage(relay, nil, nil, NewRankedServer(relay, store, nil), nil)

	get := func(path string) (int, map[string]any, http.Header) {
		w := httptest.NewRecorder()
		page.ServeHTTP(w, httptest.NewRequest(http.MethodGet, path, nil))
		var body map[string]any
		_ = json.Unmarshal(w.Body.Bytes(), &body)
		return w.Code, body, w.Header()
	}
	code, body, header := get("/api/rankings")
	rows, _ := body["rows"].([]any)
	if code != 200 || len(rows) != 2 || header.Get("Cache-Control") != "public, max-age=30" {
		t.Fatalf("%d %v", code, body)
	}
	first := rows[0].(map[string]any)
	if first["name"] != "ACE" || first["rank"] != 1.0 || first["car"] != "rocket" {
		t.Fatalf("first %v", first)
	}
	code, body, _ = get("/api/drivers/new")
	if code != 200 || body["rank"] != 0.0 || body["races"] != 2.0 || body["placement"] != 5.0 {
		t.Fatalf("a driver still placing: %d %v", code, body)
	}
	if code, _, _ = get("/api/drivers/HID"); code != 404 {
		t.Fatalf("a hidden driver: %d", code)
	}
	if code, _, _ = get("/api/drivers/NOBODY"); code != 404 {
		t.Fatalf("nobody: %d", code)
	}
	code, body, _ = get("/api/drivers/BOB")
	if code != 200 || body["rank"] != 2.0 {
		t.Fatalf("bob %v", body)
	}
	if code, _, _ = get("/api/rankings?page=x"); code != 200 {
		t.Fatalf("a bad page: %d", code)
	}
}

func TestADatabaseGainsRanked(t *testing.T) {
	path := filepath.Join(t.TempDir(), "relay.db")
	store, err := OpenStore(path)
	if err != nil {
		t.Fatal(err)
	}
	store.Close()
	// Running the migration again changes nothing.
	store, err = OpenStore(path)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	var version int
	if err := store.db.QueryRow(`PRAGMA user_version`).Scan(&version); err != nil || version != 5 {
		t.Fatalf("version %d %v", version, err)
	}
}
