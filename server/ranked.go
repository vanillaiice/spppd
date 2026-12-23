package main

// Ranked races: quick match for drivers with a name, matched by rating, with a
// light referee and a pairwise Elo rating. ONLINE_PLAN §5, trimmed: the referee
// reads only what the games already send, and checks two things a changed game
// could fake: how fast a car covers ground, and that its finish agrees with the
// relay's own clock. A changed game that drives within the cars' limits gets
// through, and the notes say so.
//
// In a ranked room, and only there, the relay reads the hello and sync packets it
// forwards. Everywhere else it still passes them on unread.

import (
	"bytes"
	"database/sql"
	"fmt"
	"math"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	rankedKind = "ranked"
	rankedFill = 20 * time.Second // from the second driver, as quick match's 15 s

	rankedStart    = 1000.0
	rankedFloor    = 100.0
	rankedKNew     = 40.0 // for a driver's first rankedNewRaces
	rankedK        = 24.0
	rankedNewRaces = 10
	rankedOnBoard  = 5                   // counted races before a driver is on the rankings
	rankedActive   = 30 * 24 * time.Hour // and a counted race within this
	rankedPageRows = 50
	rankedMaxPage  = 200

	// Matching: within this of each driver already in the room, growing with how
	// long they've waited, and open to anyone once they've waited a minute.
	rankedWindow = 150.0
	rankedWiden  = 10.0 // a second
	rankedOpen   = 60 * time.Second

	// The same two drivers in more than this many counted races in a day count a
	// quarter, so friends can't trade wins.
	pairLimit  = 3
	pairWindow = 24 * time.Hour
	pairWeight = 0.25

	flagsToHide = 3
	flagWindow  = 30 * 24 * time.Hour

	// The referee.
	refSlackM      = 30.0             // past lapFastestMPS × the time, over windows of a second or more
	refWindow      = 1.0              // s
	refStartSlackM = 10.0             // a car moves no further than this before the lights
	refEarly       = 10.0             // the first seconds of racing set a seat's clock
	refRecent      = 5.0              // and the seconds before its finish are checked against them
	refClockSlack  = 1.0              // s
	refFinishSlack = 0.25             // s
	refShort       = 0.9              // of the race's distance, at the least, to finish
	refAfterFirst  = 35 * time.Second // the game's 25 s finish grace, and some
	refLongest     = 20 * time.Minute

	rankedRestarted = "The server restarted during the race"
	rankedTooFew    = "Not enough drivers finished"
	rankedNeedsName = "Ranked needs a driver name. Pick one on PROFILE"
)

// refSeat is one seat of a ranked race, as the referee sees it.
type refSeat struct {
	Slot     int
	Driver   int // 0 for a seat whose driver was deleted
	Name     string
	Car      string
	Handling string
	Gearbox  string
	Left     bool    // gone before finishing
	Finish   float64 // seconds on the shared clock, once finished
	Distance float64 // the furthest seen, in world pixels
	Flag     string  // why it was flagged, or ""

	started    bool
	startDist  float64
	early      float64 // the least receive time − clock in the first seconds of racing
	hasEarly   bool
	recent     []lagSample
	finishLag  float64 // the least receive time − clock just before the finish
	anchored   bool
	anchorAt   float64
	anchorDist float64
	clock      float64 // the latest clock seen
	hasClock   bool
	unfinished float64 // the latest clock seen before the finish
	// Outcome, once decided.
	place  int
	before float64
	after  float64
}

type lagSample struct{ clock, lag float64 }

// rankedRace is a ranked room's race, from the lock until the room empties.
type rankedRace struct {
	Track   string
	Laps    int
	Time    string
	Metres  float64
	Started time.Time
	Seats   []*refSeat

	firstFinish time.Time
	Decided     bool
	Void        string // why it doesn't count, or ""
	results     string // the rated event's results, once decided
}

func (race *rankedRace) seat(slot int) *refSeat {
	for _, s := range race.Seats {
		if s.Slot == slot {
			return s
		}
	}
	return nil
}

// trackMetres is a built-in track's length, from lapdata.json.
var trackMetres = func() map[string]float64 {
	out := make(map[string]float64)
	if data, err := readLapData(lapDataJSON); err == nil {
		for _, t := range data.Tracks {
			out[t.ID] = t.Metres
		}
	}
	return out
}()

// Matching --------------------------------------------------------------------------

// rankedFits says whether two drivers' ratings are close enough, after the longer
// of them has waited that long.
func rankedFits(a, b float64, waited time.Duration) bool {
	if waited >= rankedOpen {
		return true
	}
	return math.Abs(a-b) <= rankedWindow+rankedWiden*waited.Seconds()
}

func ratingOf(client *Client) float64 {
	if client.Account == nil {
		return rankedStart
	}
	return client.Account.Rating
}

// fitsRanked says whether a driver rated rating fits every driver in a room.
func (r *Relay) fitsRanked(room *Room, rating float64, waited time.Duration) bool {
	now := r.now()
	for _, member := range room.members() {
		if !rankedFits(rating, ratingOf(member), max(waited, now.Sub(member.Since))) {
			return false
		}
	}
	return true
}

// mergeRanked moves a driver waiting alone into an older ranked room they now
// fit, once their windows have grown to meet. Callers hold the lock.
func (r *Relay) mergeRanked() {
	now := r.now()
	list := r.filling[rankedKind]
	for i := len(list) - 1; i > 0; i-- {
		lone := list[i]
		members := lone.members()
		if len(members) != 1 || lone.Locked {
			continue
		}
		client := members[0]
		for _, older := range list[:i] {
			if older.Locked || older.Proto != lone.Proto || len(older.members()) >= maxRoomPlayers ||
				(!older.FillBy.IsZero() && !now.Before(older.FillBy)) {
				continue
			}
			if !r.fitsRanked(older, ratingOf(client), now.Sub(client.Since)) {
				continue
			}
			avoided := false
			for _, member := range older.members() {
				avoided = avoided || r.avoids(client.Addr.IP.String(), member.Addr.IP.String())
			}
			if avoided {
				continue
			}
			r.moveSeat(client, older)
			break
		}
	}
}

// moveSeat takes a waiting driver from their room to another, which forgets the
// one they leave. The game follows the room events. Callers hold the lock.
func (r *Relay) moveSeat(client *Client, to *Room) {
	from := client.Room
	from.Seats[client.Slot-1] = nil
	r.dropRoom(from)
	slot := 1
	for to.Seats[slot-1] != nil {
		slot++
	}
	client.Room, client.Slot = to, slot
	to.Seats[slot-1] = client
	r.filled(to)
	r.event("[RANKED] %v moved to room %q in seat %d", client.Addr, to.Code, slot)
	r.announce(to)
}

// filled starts or brings forward a relay-made room's start after a driver sat down.
func (r *Relay) filled(room *Room) {
	now := r.now()
	fill := r.fillTime
	if room.Kind == rankedKind {
		fill = rankedFill
	}
	switch count := len(room.members()); {
	case count == maxRoomPlayers && (room.FillBy.IsZero() || now.Add(fullFill).Before(room.FillBy)):
		room.FillBy = now.Add(fullFill)
	case count >= 2 && room.FillBy.IsZero():
		room.FillBy = now.Add(fill)
	}
}

// The referee ------------------------------------------------------------------------

// startRanked begins refereeing a ranked room when it locks. Callers hold the lock.
func (r *Relay) startRanked(room *Room) {
	race := &rankedRace{Track: room.Race.Track, Laps: room.Race.Laps, Time: room.Race.Time,
		Metres: room.metres(), Started: r.now()}
	for _, member := range room.members() {
		seat := &refSeat{Slot: member.Slot, Car: member.Car, Handling: member.Handling, Gearbox: member.Gearbox}
		if member.Account != nil {
			seat.Driver, seat.Name = member.Account.ID, member.Account.Name
		}
		race.Seats = append(race.Seats, seat)
	}
	room.Ranked = race
}

// helloPrefix and syncPrefix start the packets the referee reads.
var (
	helloPrefix = []byte("hello|")
	syncPrefix  = []byte("sync|")
)

// referee reads one packet a ranked room's game sent. Callers hold the lock.
func (r *Relay) referee(from *Client, data []byte) {
	room := from.Room
	if !room.Locked && bytes.HasPrefix(data, helloPrefix) {
		// hello|CAR|PAINT|HAVE|READY|VOTE|FEATURES|HANDLING|GEARBOX|…
		parts := strings.SplitN(string(data), "|", 11)
		if len(parts) >= 10 && validID(parts[1]) {
			from.Car = parts[1]
			from.Handling, from.Gearbox = parts[7], parts[8]
		}
		return
	}
	race := room.Ranked
	if race == nil || race.Decided || !bytes.HasPrefix(data, syncPrefix) {
		return
	}
	seat := race.seat(from.Slot)
	if seat == nil || seat.Flag != "" {
		return
	}
	// sync|ROUND|SEQ|X|Y|A|VX|VY|STEER|RPM|THROTTLE|BRAKE|GEAR|FLAGS|SLIDE|DISTANCE|FINISH|CLOCK
	var parts [18][]byte // not strings.Split: this runs for every car's every update
	rest, more := data, true
	for i := range parts {
		if !more {
			return
		}
		parts[i], rest, more = bytes.Cut(rest, []byte("|"))
	}
	if string(parts[1]) != "1" {
		return
	}
	distance, err1 := strconv.ParseFloat(string(parts[15]), 64)
	finish, err2 := strconv.ParseFloat(string(parts[16]), 64)
	clock, err3 := strconv.ParseFloat(string(parts[17]), 64)
	if err1 != nil || err2 != nil || err3 != nil || !finite(distance) || !finite(finish) || !finite(clock) {
		return
	}
	race.see(seat, r.now().Sub(race.Started).Seconds(), distance, finish, clock)
	if seat.Finish > 0 && race.firstFinish.IsZero() {
		race.firstFinish = r.now()
	}
}

func finite(v float64) bool { return !math.IsNaN(v) && !math.IsInf(v, 0) && math.Abs(v) < 1e9 }

// validID is a car id as the game writes it.
func validID(s string) bool {
	if s == "" || len(s) > 32 {
		return false
	}
	for _, c := range []byte(s) {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_' || c == '-') {
			return false
		}
	}
	return true
}

// see checks one sync from a seat, received at received seconds into the race on
// the relay's clock. clock is the shared race clock the game sent it at.
func (race *rankedRace) see(seat *refSeat, received, distance, finish, clock float64) {
	// Packets can arrive out of order; a late one says nothing new.
	if seat.hasClock && clock < seat.clock {
		return
	}
	seat.clock, seat.hasClock = clock, true
	lag := received - clock

	if clock < -0.3 {
		if !seat.started {
			seat.started, seat.startDist = true, distance
		} else if (distance-seat.startDist)/lapMeter > refStartSlackM {
			seat.Flag = "Moved before the lights"
		}
		return
	}
	if clock >= 0 && clock <= refEarly && (!seat.hasEarly || lag < seat.early) {
		seat.early, seat.hasEarly = lag, true
	}
	seat.recent = append(seat.recent, lagSample{clock, lag})
	keep := 0
	for keep < len(seat.recent) && seat.recent[keep].clock < clock-refRecent {
		keep++
	}
	seat.recent = seat.recent[keep:]

	// How far it went: forward only, because a wreck or a cut can put a car back.
	switch {
	case !seat.anchored || distance < seat.anchorDist:
		seat.anchored, seat.anchorAt, seat.anchorDist = true, clock, distance
	case clock-seat.anchorAt >= refWindow:
		span := clock - seat.anchorAt
		metres := (distance - seat.anchorDist) / lapMeter
		if metres > lapFastestMPS*span+refSlackM {
			seat.Flag = fmt.Sprintf("%.0f m in %.1f s", metres, span)
			return
		}
		seat.anchorAt, seat.anchorDist = clock, distance
	}
	seat.Distance = max(seat.Distance, distance)

	if finish <= 0 {
		seat.unfinished = clock
		return
	}
	if seat.Finish > 0 {
		return
	}
	seat.Finish = finish
	seat.finishLag = lag
	for _, s := range seat.recent {
		seat.finishLag = min(seat.finishLag, s.lag)
	}
	switch {
	case finish < seat.unfinished-refFinishSlack || finish > clock+refFinishSlack:
		seat.Flag = fmt.Sprintf("Finished at %.2f s, but its clock said %.2f s", finish, clock)
	case race.Metres > 0 && distance/lapMeter < float64(race.Laps)*race.Metres*refShort:
		seat.Flag = fmt.Sprintf("Finished %.0f m short", float64(race.Laps)*race.Metres-distance/lapMeter)
	}
}

// checkClocks flags a seat whose clock, by its finish, had fallen behind the
// relay's: the race's start on the relay's clock is the earliest any seat
// showed, and a game that says less time has gone by than has is making up time.
func (race *rankedRace) checkClocks() {
	start, found := 0.0, false
	for _, s := range race.Seats {
		if s.hasEarly && (!found || s.early < start) {
			start, found = s.early, true
		}
	}
	if !found {
		return
	}
	for _, s := range race.Seats {
		if s.Flag == "" && s.Finish > 0 && s.finishLag-start > refClockSlack {
			s.Flag = fmt.Sprintf("Its clock ran %.1f s behind the server's", s.finishLag-start)
		}
	}
}

// leftRanked notes a seat leaving a ranked race before it finished.
func (r *Relay) leftRanked(client *Client) {
	race := client.Room.Ranked
	if race == nil || race.Decided {
		return
	}
	if seat := race.seat(client.Slot); seat != nil && seat.Finish == 0 {
		seat.Left = true
	}
}

// sweepRanked decides the ranked races that are over: everyone finished or gone,
// a while after the first finish, or far too long after the start. Callers hold
// the lock.
func (r *Relay) sweepRanked() {
	now := r.now()
	for _, room := range r.rooms {
		race := room.Ranked
		if race == nil || race.Decided {
			continue
		}
		done := true
		for _, s := range race.Seats {
			done = done && (s.Finish > 0 || s.Left || s.Flag != "")
		}
		if done || (!race.firstFinish.IsZero() && now.Sub(race.firstFinish) >= refAfterFirst) ||
			now.Sub(race.Started) >= refLongest {
			r.decide(room)
			r.announce(room)
		}
	}
}

// outcome of a seat once the race is over.
func (s *refSeat) outcome() string {
	switch {
	case s.Flag != "":
		return "flagged"
	case s.Finish > 0:
		return "ok"
	}
	return "dnf"
}

// decide places every seat, moves the ratings if the race counts, and keeps it.
// Callers hold the lock.
func (r *Relay) decide(room *Room) {
	race := room.Ranked
	if race == nil || race.Decided {
		return
	}
	race.Decided = true
	race.checkClocks()

	order := append([]*refSeat(nil), race.Seats...)
	rank := map[string]int{"ok": 0, "dnf": 1, "flagged": 2}
	sort.SliceStable(order, func(i, j int) bool {
		a, b := order[i], order[j]
		if rank[a.outcome()] != rank[b.outcome()] {
			return rank[a.outcome()] < rank[b.outcome()]
		}
		switch a.outcome() {
		case "ok":
			return a.Finish < b.Finish
		case "dnf":
			return a.Distance > b.Distance
		}
		return a.Slot < b.Slot
	})
	for i, s := range order {
		s.place = i + 1
	}

	var rated []*refSeat
	finished := false
	for _, s := range order {
		if account := r.accounts[s.Driver]; account != nil && s.Driver != 0 {
			s.before = account.Rating
			s.after = account.Rating
			rated = append(rated, s)
		}
		finished = finished || s.outcome() == "ok"
	}
	if race.Void == "" && (len(rated) < 2 || !finished) {
		race.Void = rankedTooFew
	}
	now := r.now()
	if race.Void == "" {
		r.rateSeats(rated, now)
		// Pairs that haven't met for a day count in full again: forget them.
		for pair, races := range r.pairs {
			if now.Sub(races[len(races)-1]) >= pairWindow {
				delete(r.pairs, pair)
			}
		}
	}

	flagged := false
	for _, s := range rated {
		account := r.accounts[s.Driver]
		if race.Void == "" {
			account.Rating = s.after
			account.Races++
			account.Last = dayOf(now)
			if s.outcome() == "ok" && s.place == 1 {
				account.Wins++
			}
			if s.outcome() == "ok" && s.place <= 3 {
				account.Podiums++
			}
			if s.Car != "" {
				if account.Cars == nil {
					account.Cars = make(map[string]int)
				}
				account.Cars[s.Car]++
			}
		}
		if s.Flag != "" {
			flagged = true
			r.flagDriver(account, now)
		}
	}

	parts := make([]string, 0, len(order))
	summary := make([]string, 0, len(order))
	for _, s := range race.Seats {
		parts = append(parts, fmt.Sprintf("%d:%d:%d:%d:%s", s.Slot, s.place, int(math.Round(s.after)),
			int(math.Round(s.after))-int(math.Round(s.before)), s.outcome()))
	}
	for _, s := range order {
		line := fmt.Sprintf("%d %s %s", s.place, nameOr(s.Name), s.outcome())
		if race.Void == "" && s.Driver != 0 {
			line += fmt.Sprintf(" %+d", int(math.Round(s.after))-int(math.Round(s.before)))
		}
		if s.Flag != "" {
			line += " (" + s.Flag + ")"
		}
		summary = append(summary, line)
	}
	race.results = strings.Join(parts, ",")
	note := ""
	if race.Void != "" {
		note = " not rated: " + race.Void
	}
	r.event("[RANKED] room %q on %s%s: %s", room.Code, race.Track, note, strings.Join(summary, ", "))

	if race.Void != "" && !flagged {
		return
	}
	record := rankedRecord{Started: race.Started, Ended: now, Track: race.Track, Laps: race.Laps,
		Time: race.Time, Void: race.Void}
	for _, s := range order {
		var driver sql.NullInt64
		if s.Driver != 0 && r.accounts[s.Driver] != nil {
			driver = sql.NullInt64{Int64: int64(s.Driver), Valid: true}
		}
		ms := 0
		if s.outcome() == "ok" {
			ms = int(math.Round(s.Finish * 1000))
		}
		record.Results = append(record.Results, rankedResult{Seat: s.Slot, Driver: driver, Car: s.Car,
			Handling: s.Handling, Gearbox: s.Gearbox, Place: s.place, Outcome: s.outcome(), Finish: ms,
			Before: s.before, After: s.after, Reason: s.Flag})
	}
	for _, s := range rated {
		a := r.accounts[s.Driver]
		record.Drivers = append(record.Drivers, rankedStanding{ID: a.ID, Rating: a.Rating, Races: a.Races,
			Wins: a.Wins, Podiums: a.Podiums, Last: a.Last, Hidden: a.Hidden})
	}
	if r.canWrite() {
		r.write(func(s *Store) error { return s.SaveRankedRace(record) })
	} else {
		r.event("[RANKED] the disk is behind: this race wasn't saved")
	}
}

func nameOr(name string) string {
	if name == "" {
		return "(no driver)"
	}
	return name
}

// rateSeats works out the new ratings: pairwise Elo, each pair once. Callers hold the lock.
func (r *Relay) rateSeats(seats []*refSeat, now time.Time) {
	n := float64(len(seats))
	sums := make([]float64, len(seats))
	for i, a := range seats {
		for j := i + 1; j < len(seats); j++ {
			b := seats[j]
			score := 0.5
			bothOut := a.outcome() != "ok" && b.outcome() == a.outcome()
			if !bothOut {
				score = 0
				if a.place < b.place {
					score = 1
				}
			}
			expected := 1 / (1 + math.Pow(10, (b.before-a.before)/400))
			weight := r.pairWeight(a.Driver, b.Driver, now)
			sums[i] += weight * (score - expected)
			sums[j] += weight * ((1 - score) - (1 - expected))
		}
	}
	for i, s := range seats {
		k := rankedK
		if r.accounts[s.Driver].Races < rankedNewRaces {
			k = rankedKNew
		}
		s.after = max(rankedFloor, s.before+k/(n-1)*sums[i])
	}
}

// pairWeight counts one more race between two drivers, and says how much their
// pair counts in it.
func (r *Relay) pairWeight(a, b int, now time.Time) float64 {
	if b < a {
		a, b = b, a
	}
	key := [2]int{a, b}
	recent := r.pairs[key][:0]
	for _, at := range r.pairs[key] {
		if now.Sub(at) < pairWindow {
			recent = append(recent, at)
		}
	}
	weight := 1.0
	if len(recent) >= pairLimit {
		weight = pairWeight
	}
	r.pairs[key] = append(recent, now)
	return weight
}

// flagDriver counts a flag, and takes the driver off the rankings at the third
// in 30 days. Callers hold the lock.
func (r *Relay) flagDriver(account *Account, now time.Time) {
	recent := account.Flags[:0]
	for _, at := range account.Flags {
		if now.Sub(at) < flagWindow {
			recent = append(recent, at)
		}
	}
	account.Flags = append(recent, now)
	if len(account.Flags) >= flagsToHide && !account.Hidden {
		account.Hidden = true
		r.event("[RANKED] %s is off the rankings: %d flags in 30 days", account.Name, len(account.Flags))
	}
}

// ratedEvent is what a ranked room's drivers hear once its race is decided:
// event|rated|ROUND|seat:place:rating:delta:outcome,…|NOTE. NOTE says why the race
// didn't count, or is empty.
func (race *rankedRace) ratedEvent() string {
	return "event|rated|1|" + race.results + "|" + race.Void
}

// Storage ------------------------------------------------------------------------------

type rankedResult struct {
	Seat     int
	Driver   sql.NullInt64
	Car      string
	Handling string
	Gearbox  string
	Place    int
	Outcome  string
	Finish   int
	Before   float64
	After    float64
	Reason   string
}

type rankedStanding struct {
	ID      int
	Rating  float64
	Races   int
	Wins    int
	Podiums int
	Last    string
	Hidden  bool
}

type rankedRecord struct {
	Started, Ended time.Time
	Track          string
	Laps           int
	Time           string
	Void           string
	Results        []rankedResult
	Drivers        []rankedStanding
}

// SaveRankedRace writes a decided race and its drivers' standings in one go.
func (s *Store) SaveRankedRace(rec rankedRecord) error {
	tx, err := s.db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	res, err := tx.Exec(`INSERT INTO ranked_races (started, ended, track, laps, time, void) VALUES (?, ?, ?, ?, ?, ?)`,
		rec.Started.Unix(), rec.Ended.Unix(), rec.Track, rec.Laps, rec.Time, rec.Void)
	if err != nil {
		return err
	}
	race, err := res.LastInsertId()
	if err != nil {
		return err
	}
	for _, x := range rec.Results {
		if _, err := tx.Exec(`INSERT INTO ranked_results (race, seat, driver, car, handling, gearbox, place, outcome,
			finish, before, after, reason) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
			race, x.Seat, x.Driver, x.Car, x.Handling, x.Gearbox, x.Place, x.Outcome, x.Finish, x.Before, x.After, x.Reason); err != nil {
			return err
		}
	}
	for _, d := range rec.Drivers {
		if _, err := tx.Exec(`UPDATE drivers SET rating = ?, races = ?, wins = ?, podiums = ?, last = ?, hidden = ? WHERE id = ?`,
			d.Rating, d.Races, d.Wins, d.Podiums, d.Last, d.Hidden, d.ID); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// SetRankedHidden takes a driver off the rankings or puts them back. Putting one
// back clears their flags.
func (s *Store) SetRankedHidden(id int, hidden bool, at time.Time) error {
	if hidden {
		_, err := s.db.Exec(`UPDATE drivers SET hidden = 1 WHERE id = ?`, id)
		return err
	}
	_, err := s.db.Exec(`UPDATE drivers SET hidden = 0, cleared = ? WHERE id = ?`, at.Unix(), id)
	return err
}

// loadRanked fills in each driver's flags and cars from the results.
func (s *Store) loadRanked(byID map[int]*Account) error {
	since := time.Now().Add(-flagWindow).Unix()
	rows, err := s.db.Query(`SELECT r.driver, x.ended FROM ranked_results r
		JOIN ranked_races x ON x.id = r.race JOIN drivers d ON d.id = r.driver
		WHERE r.outcome = 'flagged' AND x.ended > ? AND x.ended > d.cleared ORDER BY x.ended`, since)
	if err != nil {
		return err
	}
	for rows.Next() {
		var driver int
		var ended int64
		if err := rows.Scan(&driver, &ended); err != nil {
			rows.Close()
			return err
		}
		if a := byID[driver]; a != nil {
			a.Flags = append(a.Flags, time.Unix(ended, 0))
		}
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return err
	}
	cars, err := s.db.Query(`SELECT r.driver, r.car, COUNT(*) FROM ranked_results r
		JOIN ranked_races x ON x.id = r.race WHERE x.void = '' AND r.driver IS NOT NULL GROUP BY r.driver, r.car`)
	if err != nil {
		return err
	}
	defer cars.Close()
	for cars.Next() {
		var driver, count int
		var car string
		if err := cars.Scan(&driver, &car, &count); err != nil {
			return err
		}
		if a := byID[driver]; a != nil {
			if a.Cars == nil {
				a.Cars = make(map[string]int)
			}
			a.Cars[car] = count
		}
	}
	return cars.Err()
}

// DriverResult is one of a driver's ranked races.
type DriverResult struct {
	Date     string  `json:"date"`
	Track    string  `json:"track"`
	Laps     int     `json:"laps"`
	Place    int     `json:"place"`
	Of       int     `json:"of"`
	Car      string  `json:"car"`
	Handling string  `json:"handling"`
	Gearbox  string  `json:"gearbox"`
	Outcome  string  `json:"outcome"`
	Finish   int     `json:"ms"`
	Rating   float64 `json:"rating"`
	Delta    float64 `json:"delta"`
	Void     string  `json:"void,omitempty"`
	Reason   string  `json:"-"`
}

// DriverResults is a driver's latest ranked races, newest first.
func (s *Store) DriverResults(id, limit int) ([]DriverResult, error) {
	rows, err := s.db.Query(`SELECT x.ended, x.track, x.laps, r.place,
		(SELECT COUNT(*) FROM ranked_results o WHERE o.race = r.race),
		r.car, r.handling, r.gearbox, r.outcome, r.finish, r.after, r.after - r.before, x.void, r.reason
		FROM ranked_results r JOIN ranked_races x ON x.id = r.race
		WHERE r.driver = ? ORDER BY r.race DESC LIMIT ?`, id, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []DriverResult
	for rows.Next() {
		var d DriverResult
		var ended int64
		if err := rows.Scan(&ended, &d.Track, &d.Laps, &d.Place, &d.Of, &d.Car, &d.Handling, &d.Gearbox,
			&d.Outcome, &d.Finish, &d.Rating, &d.Delta, &d.Void, &d.Reason); err != nil {
			return nil, err
		}
		d.Date = time.Unix(ended, 0).UTC().Format("2006-01-02")
		d.Rating, d.Delta = math.Round(d.Rating), math.Round(d.Delta)
		out = append(out, d)
	}
	return out, rows.Err()
}

// RankedRaceView is a decided race on the dashboard.
type RankedRaceView struct {
	Ended time.Time
	Track string
	Laps  int
	Void  string
	Seats []RankedSeatView
}

type RankedSeatView struct {
	Driver  int
	Name    string
	Place   int
	Car     string
	Outcome string
	Finish  int
	Delta   int
	Reason  string
}

// RankedRaces is the latest saved ranked races, newest first, for the dashboard.
func (s *Store) RankedRaces(limit int) ([]RankedRaceView, error) {
	rows, err := s.db.Query(`SELECT x.id, x.ended, x.track, x.laps, x.void, r.place, COALESCE(r.driver, 0),
		COALESCE(d.name, ''), r.car, r.outcome, r.finish, r.after - r.before, r.reason
		FROM (SELECT * FROM ranked_races ORDER BY id DESC LIMIT ?) x
		JOIN ranked_results r ON r.race = x.id LEFT JOIN drivers d ON d.id = r.driver
		ORDER BY x.id DESC, r.place`, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []RankedRaceView
	last := int64(-1)
	for rows.Next() {
		var id, ended int64
		var race RankedRaceView
		var seat RankedSeatView
		var delta float64
		if err := rows.Scan(&id, &ended, &race.Track, &race.Laps, &race.Void, &seat.Place, &seat.Driver, &seat.Name,
			&seat.Car, &seat.Outcome, &seat.Finish, &delta, &seat.Reason); err != nil {
			return nil, err
		}
		if id != last {
			race.Ended = time.Unix(ended, 0)
			out = append(out, race)
			last = id
		}
		seat.Delta = int(math.Round(delta))
		if seat.Name == "" {
			seat.Name = "DELETED"
		}
		out[len(out)-1].Seats = append(out[len(out)-1].Seats, seat)
	}
	return out, rows.Err()
}

// The rankings over HTTP ----------------------------------------------------------------

// RankRow is one line of the rankings.
type RankRow struct {
	Rank    int    `json:"rank"`
	Name    string `json:"name"`
	Rating  int    `json:"rating"`
	Races   int    `json:"races"`
	Wins    int    `json:"wins"`
	Podiums int    `json:"podiums"`
	Car     string `json:"car"`
	id      int
}

func mostRaced(cars map[string]int) string {
	best, count := "", 0
	for car, n := range cars {
		if n > count || n == count && car < best {
			best, count = car, n
		}
	}
	return best
}

// onRankings says whether a driver is listed. Callers hold the lock.
func (r *Relay) onRankings(a *Account) bool {
	if a.Banned || a.Hidden || a.Races < rankedOnBoard || a.Last == "" {
		return false
	}
	last, err := time.Parse("2006-01-02", a.Last)
	return err == nil && r.now().Sub(last) < rankedActive+24*time.Hour
}

// Rankings is everyone on the board, best first.
func (r *Relay) Rankings() []RankRow {
	r.mu.Lock()
	defer r.mu.Unlock()
	var out []RankRow
	for _, a := range r.accounts {
		if r.onRankings(a) {
			out = append(out, RankRow{Name: a.Name, Rating: int(math.Round(a.Rating)), Races: a.Races, Wins: a.Wins,
				Podiums: a.Podiums, Car: mostRaced(a.Cars), id: a.ID})
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Rating != out[j].Rating {
			return out[i].Rating > out[j].Rating
		}
		return out[i].id < out[j].id
	})
	for i := range out {
		out[i].Rank = i + 1
	}
	return out
}

// RankedDriver is a driver's ranked standing, for their page.
type RankedDriver struct {
	ID      int
	Name    string
	Since   time.Time
	Rating  float64
	Races   int
	Wins    int
	Podiums int
	Cars    map[string]int
	Hidden  bool
}

// RankedDriver finds a driver by name, unless they're banned.
func (r *Relay) RankedDriver(name string) (RankedDriver, bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	a := r.accounts[r.names[strings.ToUpper(name)]]
	if a == nil || a.Banned {
		return RankedDriver{}, false
	}
	cars := make(map[string]int, len(a.Cars))
	for k, v := range a.Cars {
		cars[k] = v
	}
	return RankedDriver{ID: a.ID, Name: a.Name, Since: a.Created, Rating: a.Rating, Races: a.Races, Wins: a.Wins,
		Podiums: a.Podiums, Cars: cars, Hidden: a.Hidden}, true
}

// HideRanked takes a driver off the rankings, or puts them back and clears their
// flags, from the dashboard.
func (r *Relay) HideRanked(id int, hidden bool, by string) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	a := r.accounts[id]
	if a == nil || !r.canWrite() {
		return false
	}
	a.Hidden = hidden
	if !hidden {
		a.Flags = nil
	}
	at := r.now()
	r.write(func(s *Store) error { return s.SetRankedHidden(id, hidden, at) })
	if hidden {
		r.event("[RANKED] %s taken off the rankings by %s", a.Name, by)
	} else {
		r.event("[RANKED] %s put back on the rankings by %s", a.Name, by)
	}
	return true
}

// HiddenDrivers is the drivers off the rankings, for the dashboard.
func (r *Relay) HiddenDrivers() []DriverView {
	r.mu.Lock()
	defer r.mu.Unlock()
	var out []DriverView
	for _, a := range r.accounts {
		if a.Hidden {
			out = append(out, DriverView{ID: a.ID, Name: a.Name, Created: a.Created, Seen: a.Seen, Banned: a.Banned})
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ID < out[j].ID })
	return out
}

// RankedServer serves the rankings and drivers' pages on the -status address.
type RankedServer struct {
	relay *Relay
	store *Store
	laps  *LapServer // for a driver's lap records, nil without -laps

	mu    sync.Mutex
	board []RankRow
	built time.Time
}

func NewRankedServer(relay *Relay, store *Store, laps *LapServer) *RankedServer {
	return &RankedServer{relay: relay, store: store, laps: laps}
}

// rankings is the board, made again at most every 5 s.
func (rs *RankedServer) rankings() []RankRow {
	rs.mu.Lock()
	defer rs.mu.Unlock()
	if rs.board == nil || time.Since(rs.built) >= 5*time.Second {
		rs.board = rs.relay.Rankings()
		if rs.board == nil {
			rs.board = []RankRow{}
		}
		rs.built = time.Now()
	}
	return rs.board
}

func (rs *RankedServer) serveRankings(w http.ResponseWriter, r *http.Request) {
	board := rs.rankings()
	page, err := strconv.Atoi(r.URL.Query().Get("page"))
	if err != nil || page < 1 {
		page = 1
	}
	page = min(page, rankedMaxPage)
	pages := max(1, (len(board)+rankedPageRows-1)/rankedPageRows)
	from := min((page-1)*rankedPageRows, len(board))
	to := min(from+rankedPageRows, len(board))
	w.Header().Set("Cache-Control", "public, max-age=30")
	writeJSON(w, http.StatusOK, map[string]any{"page": page, "pages": pages, "drivers": len(board), "rows": board[from:to]})
}

func (rs *RankedServer) serveDriver(w http.ResponseWriter, r *http.Request) {
	d, found := rs.relay.RankedDriver(r.PathValue("name"))
	if !found || d.Hidden {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "There's no driver by that name"})
		return
	}
	rank := 0
	for _, row := range rs.rankings() {
		if row.id == d.ID {
			rank = row.Rank
		}
	}
	type carCount struct {
		Car   string `json:"car"`
		Races int    `json:"races"`
	}
	cars := make([]carCount, 0, len(d.Cars))
	for car, n := range d.Cars {
		cars = append(cars, carCount{car, n})
	}
	sort.Slice(cars, func(i, j int) bool {
		if cars[i].Races != cars[j].Races {
			return cars[i].Races > cars[j].Races
		}
		return cars[i].Car < cars[j].Car
	})
	results, err := rs.store.DriverResults(d.ID, 20)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "Something went wrong. Try again soon"})
		return
	}
	if results == nil {
		results = []DriverResult{}
	}
	laps := []DriverLap{}
	if rs.laps != nil {
		laps = rs.laps.DriverBests(d.ID)
	}
	w.Header().Set("Cache-Control", "public, max-age=30")
	writeJSON(w, http.StatusOK, map[string]any{
		"name": d.Name, "since": d.Since.UTC().Format("2006-01-02"), "rating": int(math.Round(d.Rating)), "rank": rank,
		"races": d.Races, "placement": rankedOnBoard, "wins": d.Wins, "podiums": d.Podiums, "cars": cars,
		"results": results, "laps": laps,
	})
}

func (rs *RankedServer) handle(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/rankings", rs.serveRankings)
	mux.HandleFunc("GET /api/drivers/{name}", rs.serveDriver)
}

// RecentRanked is the latest ranked races for the dashboard.
func (rs *RankedServer) RecentRanked(limit int) []RankedRaceView {
	races, err := rs.store.RankedRaces(limit)
	if err != nil {
		return nil
	}
	return races
}
