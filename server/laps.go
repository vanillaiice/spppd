package main

// The lap boards: each driver's best clean time-trial lap on each built-in track,
// with its ghost for anyone to race. The game sends a lap when it beats the
// driver's own best (src/laps.lua); the website and the game's BOARD screen read
// them back. -laps turns it on.
//
// A lap is signed with the driver's device key, the same as a seat in a room,
// but over HTTP there's no cookie to sign: the proof covers the time it was sent
// and a hash of the lap instead. A copied request can only send the same lap
// again, which changes nothing.
//
// The checks are cheap and generous: a lap faster than any car can drive the
// track, or a ghost that jumps or doesn't last as long as the lap, is refused.
// A changed game that drives within the cars' limits gets through; a dashboard
// user can hide its laps or ban the driver.
//
// Rows are kept in memory and written through the drivers' writer, after the
// driver itself. Ghosts are only on disk, read when someone asks for one.

import (
	"bytes"
	"compress/zlib"
	"crypto/sha256"
	_ "embed"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

// lapdata.json is written by the game (make lap-data): the built-in tracks as
// this version builds them, and the cars. A Lua test fails when it's out of date.
//
//go:embed lapdata.json
var lapDataJSON []byte

type lapTrack struct {
	ID     string  `json:"id"`
	Title  string  `json:"title"`
	Hash   string  `json:"hash"`
	Metres float64 `json:"metres"`
	Boards int     `json:"boards"` // sponsor boards, numbered 1..Boards (boards.go)
}

type lapCar struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

type lapData struct {
	Tracks     []lapTrack `json:"tracks"`
	Cars       []lapCar   `json:"cars"`
	PoolPlaces int        `json:"poolPlaces"` // supporters' places in the boards' pool
}

func readLapData(raw []byte) (lapData, error) {
	var data lapData
	if err := json.Unmarshal(raw, &data); err != nil {
		return data, err
	}
	if len(data.Tracks) == 0 || len(data.Cars) == 0 {
		return data, errors.New("lapdata.json lists no tracks or no cars")
	}
	return data, nil
}

const (
	lapTopRows        = 50
	lapMaxMS          = 5 * 60 * 1000
	lapFastestMPS     = 140.0 // no car goes this fast, even boosted in a tow
	lapStepSlackPx    = 24.0
	lapLoopMetres     = 60.0 // a lap ends near where it started, or near the grid for the first
	lapClockSkew      = 10 * time.Minute
	lapPostsPerHour   = 30 // a driver's
	lapPostsPerHourIP = 60
	lapMaxBody        = 64 << 10
	ghostMaxFrames    = 5*60*15 + 1 // src/ghost_code.lua
	ghostVersion      = "G1"
	lapMeter          = 12.0 // config.METER
)

var (
	lapHandlings = map[string]bool{"arcade": true, "sport": true, "sim": true}
	lapGearboxes = map[string]bool{"auto": true, "manual": true}
	lapVersion   = regexp.MustCompile(`^[0-9][0-9.]{0,15}$`)
)

// Lap is one driver's best with one car on one version of a track.
type Lap struct {
	ID       int
	Driver   int
	Track    string
	Hash     string
	Car      string
	Handling string
	Gearbox  string
	Version  string
	MS       int
	Set      time.Time
	Hidden   bool
}

type lapKey struct {
	driver int
	car    string
}

// Ghosts ---------------------------------------------------------------------------

// decodeGhost reads a ghost the game sent (src/ghost_code.lua): the frames as
// x, y in world pixels, and how many there are a second.
func decodeGhost(text string) (xs, ys []float64, hz int, err error) {
	bad := errors.New("That ghost can't be read")
	parts := strings.SplitN(text, "|", 3)
	if len(parts) != 3 || parts[0] != ghostVersion || len(text) > 200000 {
		return nil, nil, 0, bad
	}
	hz, err = strconv.Atoi(parts[1])
	if err != nil || hz < 1 || hz > 60 {
		return nil, nil, 0, bad
	}
	packed, err := base64.StdEncoding.DecodeString(parts[2])
	if err != nil {
		return nil, nil, 0, bad
	}
	zr, err := zlib.NewReader(bytes.NewReader(packed))
	if err != nil {
		return nil, nil, 0, bad
	}
	limit := int64(12 + 6*ghostMaxFrames)
	raw, err := io.ReadAll(io.LimitReader(zr, limit+1))
	if err != nil || int64(len(raw)) > limit || len(raw) < 18 || (len(raw)-12)%6 != 0 {
		return nil, nil, 0, bad
	}
	x := float64(int32(binary.LittleEndian.Uint32(raw[0:])))
	y := float64(int32(binary.LittleEndian.Uint32(raw[4:])))
	n := 1 + (len(raw)-12)/6
	xs, ys = make([]float64, 0, n), make([]float64, 0, n)
	xs, ys = append(xs, x), append(ys, y)
	for at := 12; at < len(raw); at += 6 {
		x += float64(int16(binary.LittleEndian.Uint16(raw[at:])))
		y += float64(int16(binary.LittleEndian.Uint16(raw[at+2:])))
		xs, ys = append(xs, x), append(ys, y)
	}
	return xs, ys, hz, nil
}

// checkGhost says why a ghost can't be the lap it came with, or nil.
func checkGhost(text string, ms int) error {
	xs, ys, hz, err := decodeGhost(text)
	if err != nil {
		return err
	}
	lap := float64(ms) / 1000
	span := float64(len(xs)-1) / float64(hz)
	if span > lap+0.5 || span < lap-1/float64(hz)-0.5 {
		return errors.New("That ghost doesn't last as long as the lap")
	}
	step := lapFastestMPS*lapMeter/float64(hz) + lapStepSlackPx
	for i := 1; i < len(xs); i++ {
		if math.Hypot(xs[i]-xs[i-1], ys[i]-ys[i-1]) > step {
			return errors.New("That ghost moves faster than any car")
		}
	}
	if math.Hypot(xs[len(xs)-1]-xs[0], ys[len(ys)-1]-ys[0]) > lapLoopMetres*lapMeter {
		return errors.New("That ghost doesn't go round the track")
	}
	return nil
}

// Signing ---------------------------------------------------------------------------

// lapMessage is what a lap's proof signs. src/laps.lua builds the same.
func lapMessage(at int64, req lapRequest) string {
	sum := sha256.Sum256([]byte(strings.Join([]string{
		req.Track, req.Hash, req.Car, req.Handling, req.Gearbox, strconv.Itoa(req.MS), req.Ghost,
	}, "|")))
	return "lap|" + strconv.FormatInt(at, 10) + "|" + hex.EncodeToString(sum[:])
}

// LapDriver finds the driver a lap's proof was made by: its name, and whether
// it's banned. ok is false for no such driver or a wrong proof.
func (r *Relay) LapDriver(id int, message, proof string) (name string, banned, ok bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	account := r.accounts[id]
	if account == nil {
		return "", false, false
	}
	for _, key := range account.Keys {
		if proofMatches(key.Key, message, proof) {
			r.seenToday(account, key)
			return account.Name, account.Banned, true
		}
	}
	return "", false, false
}

// DriverNames gives the names of the drivers in ids that exist and aren't banned.
func (r *Relay) DriverNames(ids map[int]bool) map[int]string {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := make(map[int]string, len(ids))
	for id := range ids {
		if account := r.accounts[id]; account != nil && !account.Banned {
			out[id] = account.Name
		}
	}
	return out
}

// Queue hands change to the writer, after anything already waiting, such as the
// sign-up of the driver it's about. False when the queue is full.
func (r *Relay) Queue(change func(*Store) error) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.canWrite() {
		return false
	}
	r.write(change)
	return true
}

// Storing -------------------------------------------------------------------------

func (s *Store) Laps() ([]*Lap, error) {
	rows, err := s.db.Query(`SELECT id, driver, track, hash, car, handling, gearbox, version, ms, at, hidden FROM laps`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []*Lap
	for rows.Next() {
		var l Lap
		var at int64
		if err := rows.Scan(&l.ID, &l.Driver, &l.Track, &l.Hash, &l.Car, &l.Handling, &l.Gearbox, &l.Version, &l.MS, &at, &l.Hidden); err != nil {
			return nil, err
		}
		l.Set = time.Unix(at, 0)
		out = append(out, &l)
	}
	return out, rows.Err()
}

// SaveLap keeps a lap unless the driver already has a faster one with that car
// on that track.
func (s *Store) SaveLap(l Lap, ghost string) error {
	_, err := s.db.Exec(`INSERT INTO laps (id, driver, track, hash, car, handling, gearbox, version, ms, at, ghost, hidden)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
		ON CONFLICT (driver, hash, car) DO UPDATE SET
			handling = excluded.handling, gearbox = excluded.gearbox, version = excluded.version,
			ms = excluded.ms, at = excluded.at, ghost = excluded.ghost, hidden = 0
		WHERE excluded.ms < laps.ms`,
		l.ID, l.Driver, l.Track, l.Hash, l.Car, l.Handling, l.Gearbox, l.Version, l.MS, l.Set.Unix(), ghost)
	return err
}

func (s *Store) LapGhost(id int) (string, bool) {
	var ghost string
	if err := s.db.QueryRow(`SELECT ghost FROM laps WHERE id = ?`, id).Scan(&ghost); err != nil {
		return "", false
	}
	return ghost, true
}

func (s *Store) HideLap(id int, hidden bool) error {
	_, err := s.db.Exec(`UPDATE laps SET hidden = ? WHERE id = ?`, hidden, id)
	return err
}

func (s *Store) DeleteLap(id int) error {
	_, err := s.db.Exec(`DELETE FROM laps WHERE id = ?`, id)
	return err
}

// Serving -------------------------------------------------------------------------

// LapServer answers /api/laps.
type LapServer struct {
	relay *Relay
	store *Store
	note  func(format string, args ...any)
	now   func() time.Time
	data  lapData

	mu       sync.Mutex
	tracks   map[string]lapTrack
	cars     map[string]bool
	laps     map[string]map[lapKey]*Lap // by the hash of the track they were driven on
	byID     map[int]*Lap
	nextID   int
	byDriver map[string]*hourCount
	byIP     map[string]*hourCount
}

func NewLapServer(relay *Relay, store *Store, note func(string, ...any)) (*LapServer, error) {
	data, err := readLapData(lapDataJSON)
	if err != nil {
		return nil, err
	}
	ls := &LapServer{
		relay: relay, store: store, note: note, now: time.Now, data: data,
		tracks: make(map[string]lapTrack), cars: make(map[string]bool),
		laps: make(map[string]map[lapKey]*Lap), byID: make(map[int]*Lap), nextID: 1,
		byDriver: make(map[string]*hourCount), byIP: make(map[string]*hourCount),
	}
	for _, t := range data.Tracks {
		ls.tracks[t.ID] = t
	}
	for _, c := range data.Cars {
		ls.cars[c.ID] = true
	}
	laps, err := store.Laps()
	if err != nil {
		return nil, err
	}
	for _, l := range laps {
		ls.keep(l)
	}
	return ls, nil
}

// keep adds a lap to memory. Callers hold ls.mu, or are making the server.
func (ls *LapServer) keep(l *Lap) {
	if ls.laps[l.Hash] == nil {
		ls.laps[l.Hash] = make(map[lapKey]*Lap)
	}
	ls.laps[l.Hash][lapKey{l.Driver, l.Car}] = l
	ls.byID[l.ID] = l
	ls.nextID = max(ls.nextID, l.ID+1)
}

func (ls *LapServer) allow(counts map[string]*hourCount, key string, limit int) bool {
	now := ls.now()
	c := counts[key]
	if c == nil || now.Sub(c.Since) >= time.Hour {
		if c == nil && len(counts) >= maxRateEntries {
			for other := range counts {
				delete(counts, other)
				break
			}
		}
		c = &hourCount{Since: now}
		counts[key] = c
	}
	if c.N >= limit {
		return false
	}
	c.N++
	return true
}

// BoardRow is one line of a board, as the website and the game read it.
type BoardRow struct {
	ID       int    `json:"id"`
	Place    int    `json:"place"`
	Name     string `json:"name"`
	Car      string `json:"car"`
	Handling string `json:"handling"`
	Gearbox  string `json:"gearbox"`
	MS       int    `json:"ms"`
	Date     string `json:"date"`
	driver   int
}

// board is a track's laps in order: each driver's best with car, or over every
// car when car is "". Laps on another version of the track, hidden ones and
// those of banned or deleted drivers are left out.
func (ls *LapServer) board(track, car string) []BoardRow {
	ls.mu.Lock()
	info, found := ls.tracks[track]
	var picked []*Lap
	if found {
		best := make(map[int]*Lap)
		for _, l := range ls.laps[info.Hash] {
			if l.Hidden || (car != "" && l.Car != car) {
				continue
			}
			if b := best[l.Driver]; b == nil || l.MS < b.MS || l.MS == b.MS && l.Set.Before(b.Set) {
				best[l.Driver] = l
			}
		}
		for _, l := range best {
			copied := *l
			picked = append(picked, &copied)
		}
	}
	ls.mu.Unlock()

	ids := make(map[int]bool, len(picked))
	for _, l := range picked {
		ids[l.Driver] = true
	}
	names := ls.relay.DriverNames(ids)
	sort.Slice(picked, func(i, j int) bool {
		if picked[i].MS != picked[j].MS {
			return picked[i].MS < picked[j].MS
		}
		return picked[i].Set.Before(picked[j].Set)
	})
	rows := make([]BoardRow, 0, len(picked))
	for _, l := range picked {
		name, ok := names[l.Driver]
		if !ok {
			continue
		}
		rows = append(rows, BoardRow{
			ID: l.ID, Place: len(rows) + 1, Name: name, Car: l.Car, Handling: l.Handling,
			Gearbox: l.Gearbox, MS: l.MS, Date: dayOf(l.Set), driver: l.Driver,
		})
	}
	return rows
}

type lapRequest struct {
	Driver   int    `json:"driver"`
	At       int64  `json:"at"`
	Proof    string `json:"proof"`
	Track    string `json:"track"`
	Hash     string `json:"hash"`
	Car      string `json:"car"`
	Handling string `json:"handling"`
	Gearbox  string `json:"gearbox"`
	Version  string `json:"version"`
	MS       int    `json:"ms"`
	Ghost    string `json:"ghost"`
}

func (ls *LapServer) servePost(w http.ResponseWriter, r *http.Request) {
	refuse := func(code int, message string) { writeJSON(w, code, map[string]string{"error": message}) }
	var req lapRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, lapMaxBody)).Decode(&req); err != nil {
		refuse(http.StatusBadRequest, "That lap can't be read")
		return
	}
	ls.mu.Lock()
	ipOK := ls.allow(ls.byIP, uploaderIP(r), lapPostsPerHourIP)
	info, known := ls.tracks[req.Track]
	carOK := ls.cars[req.Car]
	ls.mu.Unlock()
	if !ipOK {
		refuse(http.StatusTooManyRequests, "That's a lot of laps. Try again in an hour")
		return
	}
	switch {
	case !known:
		refuse(http.StatusBadRequest, "Only the built-in tracks have boards")
		return
	case req.Hash != info.Hash:
		refuse(http.StatusConflict, "Update the game to post laps on this track")
		return
	case !carOK:
		refuse(http.StatusConflict, "Update the game to post laps with this car")
		return
	case !lapHandlings[req.Handling] || !lapGearboxes[req.Gearbox] || !lapVersion.MatchString(req.Version):
		refuse(http.StatusBadRequest, "That lap can't be read")
		return
	}
	now := ls.now()
	if sent := time.Unix(req.At, 0); sent.Before(now.Add(-lapClockSkew)) || sent.After(now.Add(lapClockSkew)) {
		refuse(http.StatusBadRequest, "Your device's clock is off, so the lap can't be checked")
		return
	}
	name, banned, ok := ls.relay.LapDriver(req.Driver, lapMessage(req.At, req), req.Proof)
	switch {
	case !ok:
		refuse(http.StatusForbidden, "This device isn't signed in to that driver")
		return
	case banned:
		refuse(http.StatusForbidden, "This driver is banned")
		return
	}
	fastest := int(math.Ceil(info.Metres / lapFastestMPS * 1000))
	if req.MS < fastest || req.MS > lapMaxMS {
		refuse(http.StatusBadRequest, "No car can drive that lap in that time")
		return
	}
	if err := checkGhost(req.Ghost, req.MS); err != nil {
		refuse(http.StatusBadRequest, err.Error())
		return
	}

	ls.mu.Lock()
	if !ls.allow(ls.byDriver, strconv.Itoa(req.Driver), lapPostsPerHour) {
		ls.mu.Unlock()
		refuse(http.StatusTooManyRequests, "That's a lot of laps. Try again in an hour")
		return
	}
	old := ls.laps[req.Hash][lapKey{req.Driver, req.Car}]
	better := old == nil || req.MS < old.MS
	var lap Lap
	if better {
		id := ls.nextID
		if old != nil {
			id = old.ID
		}
		lap = Lap{ID: id, Driver: req.Driver, Track: req.Track, Hash: req.Hash, Car: req.Car,
			Handling: req.Handling, Gearbox: req.Gearbox, Version: req.Version, MS: req.MS, Set: now}
		kept := lap
		ls.keep(&kept)
	}
	ls.mu.Unlock()

	if better {
		ghost := req.Ghost
		if !ls.relay.Queue(func(s *Store) error { return s.SaveLap(lap, ghost) }) {
			ls.note("[LAP] %s's lap on %s couldn't be saved: the writer is busy", name, info.Title)
		}
	}
	rows := ls.board(req.Track, "")
	place := 0
	for _, row := range rows {
		if row.driver == req.Driver {
			place = row.Place
			break
		}
	}
	message := fmt.Sprintf("%s on %s", ordinal(place), info.Title)
	if !better {
		message = "Your best on " + info.Title + " is faster"
	}
	writeJSON(w, http.StatusOK, map[string]any{"best": better, "place": place, "of": len(rows), "message": message})
}

func ordinal(n int) string {
	suffix := "TH"
	if n%100 < 11 || n%100 > 13 {
		switch n % 10 {
		case 1:
			suffix = "ST"
		case 2:
			suffix = "ND"
		case 3:
			suffix = "RD"
		}
	}
	return strconv.Itoa(n) + suffix
}

// serveTracks lists the tracks with boards, and who holds each record.
func (ls *LapServer) serveTracks(w http.ResponseWriter, r *http.Request) {
	type record struct {
		Name string `json:"name"`
		Car  string `json:"car"`
		MS   int    `json:"ms"`
	}
	type entry struct {
		ID      string  `json:"id"`
		Title   string  `json:"title"`
		Metres  int     `json:"metres"`
		Drivers int     `json:"drivers"`
		Record  *record `json:"record"`
	}
	out := make([]entry, 0, len(ls.data.Tracks))
	for _, t := range ls.data.Tracks {
		e := entry{ID: t.ID, Title: t.Title, Metres: int(math.Round(t.Metres))}
		rows := ls.board(t.ID, "")
		e.Drivers = len(rows)
		if len(rows) > 0 {
			e.Record = &record{Name: rows[0].Name, Car: rows[0].Car, MS: rows[0].MS}
		}
		out = append(out, e)
	}
	w.Header().Set("Cache-Control", "public, max-age=30")
	writeJSON(w, http.StatusOK, map[string]any{"tracks": out, "cars": ls.data.Cars})
}

func (ls *LapServer) serveBoard(w http.ResponseWriter, r *http.Request) {
	track := r.PathValue("track")
	info, found := ls.tracks[track]
	if !found {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "There's no board for that track"})
		return
	}
	car := r.URL.Query().Get("car")
	if car != "" && !ls.cars[car] {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "There's no such car"})
		return
	}
	rows := ls.board(track, car)
	drivers := len(rows)
	if len(rows) > lapTopRows {
		rows = rows[:lapTopRows]
	}
	w.Header().Set("Cache-Control", "public, max-age=30")
	writeJSON(w, http.StatusOK, map[string]any{
		"track": info.ID, "title": info.Title, "car": car, "drivers": drivers, "laps": rows,
	})
}

func (ls *LapServer) serveGhost(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.Atoi(r.PathValue("id"))
	if err != nil {
		http.NotFound(w, r)
		return
	}
	ls.mu.Lock()
	l, found := ls.byID[id]
	var lap Lap
	if found {
		lap = *l
	}
	ls.mu.Unlock()
	if !found || lap.Hidden {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "That lap isn't on the board"})
		return
	}
	if _, ok := ls.relay.DriverNames(map[int]bool{lap.Driver: true})[lap.Driver]; !ok {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "That lap isn't on the board"})
		return
	}
	ghost, ok := ls.store.LapGhost(id)
	if !ok {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "That ghost isn't ready yet. Try again in a moment"})
		return
	}
	w.Header().Set("Cache-Control", "public, max-age=60")
	writeJSON(w, http.StatusOK, map[string]any{"id": id, "car": lap.Car, "ms": lap.MS, "ghost": ghost})
}

func (ls *LapServer) handle(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/laps", ls.serveTracks)
	mux.HandleFunc("POST /api/laps", ls.servePost)
	mux.HandleFunc("GET /api/laps/{track}", ls.serveBoard)
	mux.HandleFunc("GET /api/laps/ghost/{id}", ls.serveGhost)
}

// Dashboard -----------------------------------------------------------------------

// LapView is a lap on the dashboard.
type LapView struct {
	ID       int
	Name     string
	Track    string
	Car      string
	Handling string
	Gearbox  string
	Version  string
	MS       int
	Set      time.Time
	Hidden   bool
	Old      bool // on a version of the track that isn't this one
}

// Newest gives the latest laps, on one track or all of them, for the dashboard.
func (ls *LapServer) Newest(track string, limit int) []LapView {
	ls.mu.Lock()
	var laps []Lap
	for _, l := range ls.byID {
		if track == "" || l.Track == track {
			laps = append(laps, *l)
		}
	}
	ls.mu.Unlock()
	sort.Slice(laps, func(i, j int) bool {
		return laps[i].Set.After(laps[j].Set) || laps[i].Set.Equal(laps[j].Set) && laps[i].ID > laps[j].ID
	})
	if len(laps) > limit {
		laps = laps[:limit]
	}
	ids := make(map[int]bool)
	for _, l := range laps {
		ids[l.Driver] = true
	}
	names := ls.relay.AllDriverNames(ids)
	out := make([]LapView, 0, len(laps))
	for _, l := range laps {
		name := names[l.Driver]
		if name == "" {
			name = "DELETED"
		}
		out = append(out, LapView{ID: l.ID, Name: name, Track: ls.tracks[l.Track].Title, Car: l.Car,
			Handling: l.Handling, Gearbox: l.Gearbox, Version: l.Version, MS: l.MS, Set: l.Set,
			Hidden: l.Hidden, Old: ls.tracks[l.Track].Hash != l.Hash})
	}
	return out
}

// AllDriverNames is DriverNames with the banned too, for the dashboard.
func (r *Relay) AllDriverNames(ids map[int]bool) map[int]string {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := make(map[int]string, len(ids))
	for id := range ids {
		if account := r.accounts[id]; account != nil {
			out[id] = account.Name
		}
	}
	return out
}

// Review is a dashboard user hiding, showing or deleting a lap.
func (ls *LapServer) Review(id int, action, by string) bool {
	ls.mu.Lock()
	l, found := ls.byID[id]
	if !found {
		ls.mu.Unlock()
		return false
	}
	var change func(*Store) error
	switch action {
	case "hide", "show":
		hidden := action == "hide"
		l.Hidden = hidden
		change = func(s *Store) error { return s.HideLap(id, hidden) }
	case "delete":
		delete(ls.laps[l.Hash], lapKey{l.Driver, l.Car})
		delete(ls.byID, id)
		change = func(s *Store) error { return s.DeleteLap(id) }
	default:
		ls.mu.Unlock()
		return false
	}
	lap := *l
	ls.mu.Unlock()
	ls.relay.Queue(change)
	past := map[string]string{"hide": "hidden", "show": "shown again", "delete": "deleted"}
	ls.note("[LAP] %s on %s (%s) %s by %s", formatMS(lap.MS), ls.tracks[lap.Track].Title, lap.Car, past[action], by)
	return true
}

// formatMS is a lap time as the game shows it: 1:02.345.
func formatMS(ms int) string {
	return fmt.Sprintf("%d:%02d.%03d", ms/60000, ms/1000%60, ms%1000)
}

// Tracks gives the boards' tracks in order, for the dashboard's filter.
func (ls *LapServer) Tracks() []lapTrack { return ls.data.Tracks }

// DriverLap is a driver's best lap on a track, over every car, for their page.
type DriverLap struct {
	Track string `json:"track"`
	Title string `json:"title"`
	Car   string `json:"car"`
	MS    int    `json:"ms"`
	Place int    `json:"place"`
	Of    int    `json:"of"`
}

// DriverBests is a driver's place on each board they're on, in the game's order.
func (ls *LapServer) DriverBests(driver int) []DriverLap {
	out := []DriverLap{}
	for _, t := range ls.data.Tracks {
		rows := ls.board(t.ID, "")
		for _, row := range rows {
			if row.driver == driver {
				out = append(out, DriverLap{Track: t.ID, Title: t.Title, Car: row.Car, MS: row.MS, Place: row.Place, Of: len(rows)})
				break
			}
		}
	}
	return out
}
