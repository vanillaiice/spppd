package main

import (
	"bytes"
	"compress/zlib"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// makeGhost writes frames as src/ghost_code.lua does.
func makeGhost(hz int, xs, ys []float64) string {
	var raw bytes.Buffer
	put := func(v any) { _ = binary.Write(&raw, binary.LittleEndian, v) }
	put(int32(math.Round(xs[0])))
	put(int32(math.Round(ys[0])))
	put(int32(0))
	for i := 1; i < len(xs); i++ {
		put(int16(math.Round(xs[i]) - math.Round(xs[i-1])))
		put(int16(math.Round(ys[i]) - math.Round(ys[i-1])))
		put(int16(0))
	}
	var packed bytes.Buffer
	zw := zlib.NewWriter(&packed)
	_, _ = zw.Write(raw.Bytes())
	_ = zw.Close()
	return fmt.Sprintf("%s|%d|%s", ghostVersion, hz, base64.StdEncoding.EncodeToString(packed.Bytes()))
}

// circleGhost is a lap of seconds round a circle of the given length in metres.
func circleGhost(seconds, metres float64) string {
	n := int(seconds*15) + 1
	r := metres / (2 * math.Pi) * lapMeter
	xs, ys := make([]float64, n), make([]float64, n)
	for i := range xs {
		a := 2 * math.Pi * float64(i) / float64(n-1)
		xs[i], ys[i] = r*math.Cos(a), r*math.Sin(a)
	}
	return makeGhost(15, xs, ys)
}

type lapRig struct {
	ls    *LapServer
	page  http.Handler
	relay *Relay
	sent  *[]packet
	clock *time.Time
	store *Store
	stop  func()
}

func lapServer(t *testing.T) *lapRig {
	t.Helper()
	store, err := OpenStore("")
	if err != nil {
		t.Fatal(err)
	}
	relay, sent, clock := setup()
	stop, err := relay.KeepDrivers(store)
	if err != nil {
		t.Fatal(err)
	}
	ls, err := NewLapServer(relay, store, relay.Note)
	if err != nil {
		t.Fatal(err)
	}
	ls.now = func() time.Time { return *clock }
	rig := &lapRig{ls: ls, page: newStatusPage(relay, nil, ls, nil, nil), relay: relay, sent: sent, clock: clock, store: store, stop: stop}
	t.Cleanup(func() { stop(); store.Close() })
	return rig
}

// flush waits for the writer to save what's queued.
func (rig *lapRig) flush(t *testing.T) {
	t.Helper()
	done := make(chan struct{})
	if !rig.relay.Queue(func(*Store) error { close(done); return nil }) {
		t.Fatal("the writer is full")
	}
	<-done
}

func (rig *lapRig) driver(t *testing.T, n byte, name string) (int, []byte) {
	t.Helper()
	raw, key := newKey(n)
	got := signUp(t, rig.relay, rig.sent, driverAt(int(n)), name, key, key)
	var id int
	if _, err := fmt.Sscanf(got, "event|driver|%d|", &id); err != nil {
		t.Fatalf("sign-up: %q", got)
	}
	return id, raw
}

func boatHash(t *testing.T, ls *LapServer) string {
	t.Helper()
	info, ok := ls.tracks["boat"]
	if !ok {
		t.Fatal("no boat in lapdata.json")
	}
	return info.Hash
}

func (rig *lapRig) lap(t *testing.T, id int, key []byte, car string, seconds float64) lapRequest {
	t.Helper()
	req := lapRequest{
		Driver: id, At: rig.clock.Unix(), Track: "boat", Hash: boatHash(t, rig.ls), Car: car,
		Handling: "arcade", Gearbox: "auto", Version: "4.3.0", MS: int(seconds * 1000),
		Ghost: circleGhost(seconds, 700),
	}
	req.Proof = proofOf(key, lapMessage(req.At, req))
	return req
}

func postLap(h http.Handler, from string, req lapRequest) *httptest.ResponseRecorder {
	body, _ := json.Marshal(req)
	r := httptest.NewRequest(http.MethodPost, "/api/laps", bytes.NewReader(body))
	r.RemoteAddr = "172.18.0.5:41000"
	if from != "" {
		r.Header.Set("X-Real-IP", from)
	}
	out := httptest.NewRecorder()
	h.ServeHTTP(out, r)
	return out
}

type boardAnswer struct {
	Track   string     `json:"track"`
	Drivers int        `json:"drivers"`
	Laps    []BoardRow `json:"laps"`
}

func readBoard(t *testing.T, h http.Handler, path string) boardAnswer {
	t.Helper()
	out := get(h, path)
	if out.Code != http.StatusOK {
		t.Fatalf("%s: status %d: %s", path, out.Code, out.Body)
	}
	var b boardAnswer
	if err := json.Unmarshal(out.Body.Bytes(), &b); err != nil {
		t.Fatal(err)
	}
	return b
}

func TestALapGoesOnTheBoard(t *testing.T) {
	rig := lapServer(t)
	id, key := rig.driver(t, 1, "speedy")
	out := postLap(rig.page, "203.0.113.9", rig.lap(t, id, key, "rocket", 40))
	if out.Code != http.StatusOK || !strings.Contains(out.Body.String(), `"place":1`) {
		t.Fatalf("status %d: %s", out.Code, out.Body)
	}
	b := readBoard(t, rig.page, "/api/laps/boat")
	if len(b.Laps) != 1 || b.Laps[0].Name != "SPEEDY" || b.Laps[0].MS != 40000 || b.Laps[0].Car != "rocket" {
		t.Fatalf("board %+v", b)
	}
	rig.flush(t)
	ghost := get(rig.page, fmt.Sprintf("/api/laps/ghost/%d", b.Laps[0].ID))
	if ghost.Code != http.StatusOK || !strings.Contains(ghost.Body.String(), `"ghost":"G1|15|`) {
		t.Fatalf("ghost %d: %s", ghost.Code, ghost.Body)
	}
}

func TestOnlyABetterLapReplacesTheOld(t *testing.T) {
	rig := lapServer(t)
	id, key := rig.driver(t, 1, "speedy")
	postLap(rig.page, "", rig.lap(t, id, key, "rocket", 40))
	out := postLap(rig.page, "", rig.lap(t, id, key, "rocket", 45))
	if out.Code != http.StatusOK || !strings.Contains(out.Body.String(), `"best":false`) {
		t.Fatalf("slower: %d %s", out.Code, out.Body)
	}
	if b := readBoard(t, rig.page, "/api/laps/boat"); b.Laps[0].MS != 40000 {
		t.Fatalf("board %+v", b)
	}
	postLap(rig.page, "", rig.lap(t, id, key, "rocket", 38))
	if b := readBoard(t, rig.page, "/api/laps/boat"); b.Laps[0].MS != 38000 || len(b.Laps) != 1 {
		t.Fatalf("board %+v", b)
	}
}

func TestTheBoardShowsEachDriversBestOverEveryCar(t *testing.T) {
	rig := lapServer(t)
	a, aKey := rig.driver(t, 1, "alice")
	b, bKey := rig.driver(t, 2, "bob")
	postLap(rig.page, "", rig.lap(t, a, aKey, "rocket", 42))
	postLap(rig.page, "", rig.lap(t, a, aKey, "wedge", 39))
	postLap(rig.page, "", rig.lap(t, b, bKey, "rocket", 41))
	all := readBoard(t, rig.page, "/api/laps/boat")
	if len(all.Laps) != 2 || all.Laps[0].Name != "ALICE" || all.Laps[0].Car != "wedge" || all.Laps[1].Name != "BOB" || all.Laps[1].Place != 2 {
		t.Fatalf("all %+v", all)
	}
	rockets := readBoard(t, rig.page, "/api/laps/boat?car=rocket")
	if len(rockets.Laps) != 2 || rockets.Laps[0].Name != "BOB" || rockets.Laps[1].MS != 42000 {
		t.Fatalf("rockets %+v", rockets)
	}
	if out := get(rig.page, "/api/laps/boat?car=bus"); out.Code != http.StatusNotFound {
		t.Fatalf("unknown car: %d", out.Code)
	}
	if out := get(rig.page, "/api/laps/nowhere"); out.Code != http.StatusNotFound {
		t.Fatalf("unknown track: %d", out.Code)
	}
	var index struct {
		Tracks []struct {
			ID      string `json:"id"`
			Drivers int    `json:"drivers"`
			Record  *struct {
				Name string `json:"name"`
				MS   int    `json:"ms"`
			} `json:"record"`
		} `json:"tracks"`
	}
	out := get(rig.page, "/api/laps")
	if err := json.Unmarshal(out.Body.Bytes(), &index); err != nil || out.Header().Get("Cache-Control") == "" {
		t.Fatalf("index %s", out.Body)
	}
	for _, tr := range index.Tracks {
		if tr.ID == "boat" && (tr.Drivers != 2 || tr.Record == nil || tr.Record.Name != "ALICE" || tr.Record.MS != 39000) {
			t.Fatalf("boat %+v", tr)
		}
		if tr.ID != "boat" && tr.Record != nil {
			t.Fatalf("%s has a record", tr.ID)
		}
	}
}

func TestLapsThatCantBeTrustedAreRefused(t *testing.T) {
	rig := lapServer(t)
	id, key := rig.driver(t, 1, "speedy")
	_, otherKey := rig.driver(t, 2, "other")
	sign := func(req lapRequest) lapRequest {
		req.Proof = proofOf(key, lapMessage(req.At, req))
		return req
	}
	cases := map[string]struct {
		req  lapRequest
		code int
	}{
		"someone else's key": {func() lapRequest {
			r := rig.lap(t, id, key, "rocket", 40)
			r.Proof = proofOf(otherKey, lapMessage(r.At, r))
			return r
		}(), http.StatusForbidden},
		"changed after signing": {func() lapRequest { r := rig.lap(t, id, key, "rocket", 40); r.MS = 30000; return r }(), http.StatusForbidden},
		"no such driver":        {func() lapRequest { r := rig.lap(t, id, key, "rocket", 40); r.Driver = 999; return r }(), http.StatusForbidden},
		"an old request":        {func() lapRequest { r := rig.lap(t, id, key, "rocket", 40); r.At -= 3600; return sign(r) }(), http.StatusBadRequest},
		"another track version": {func() lapRequest { r := rig.lap(t, id, key, "rocket", 40); r.Hash = "0000000000000000"; return sign(r) }(), http.StatusConflict},
		"a track with no board": {func() lapRequest { r := rig.lap(t, id, key, "rocket", 40); r.Track = "mine"; return sign(r) }(), http.StatusBadRequest},
		"an unknown car":        {func() lapRequest { r := rig.lap(t, id, key, "rocket", 40); r.Car = "bus"; return sign(r) }(), http.StatusConflict},
		"EASY":                  {func() lapRequest { r := rig.lap(t, id, key, "rocket", 40); r.Handling = "easy"; return sign(r) }(), http.StatusBadRequest},
		"too fast for the track": {func() lapRequest {
			r := rig.lap(t, id, key, "rocket", 5)
			return r
		}(), http.StatusBadRequest},
		"a ghost shorter than the lap": {func() lapRequest {
			r := rig.lap(t, id, key, "rocket", 40)
			r.Ghost = circleGhost(30, 700)
			return sign(r)
		}(), http.StatusBadRequest},
		"a ghost that jumps": {func() lapRequest {
			r := rig.lap(t, id, key, "rocket", 40)
			xs, ys := make([]float64, 601), make([]float64, 601)
			for i := range xs {
				xs[i] = float64(i)
			}
			xs[300] += 5000
			r.Ghost = makeGhost(15, xs, ys)
			return sign(r)
		}(), http.StatusBadRequest},
		"a ghost that ends far from its start": {func() lapRequest {
			r := rig.lap(t, id, key, "rocket", 40)
			xs, ys := make([]float64, 601), make([]float64, 601)
			for i := range xs {
				xs[i] = float64(i) * 20
			}
			r.Ghost = makeGhost(15, xs, ys)
			return sign(r)
		}(), http.StatusBadRequest},
		"a ghost that isn't one": {func() lapRequest { r := rig.lap(t, id, key, "rocket", 40); r.Ghost = "G1|15|!!"; return sign(r) }(), http.StatusBadRequest},
	}
	for name, c := range cases {
		if out := postLap(rig.page, "", c.req); out.Code != c.code {
			t.Errorf("%s: status %d, want %d: %s", name, out.Code, c.code, out.Body)
		}
	}
	if b := readBoard(t, rig.page, "/api/laps/boat"); len(b.Laps) != 0 {
		t.Fatalf("board %+v", b)
	}
}

func TestBannedHiddenAndDeletedLapsLeaveTheBoard(t *testing.T) {
	rig := lapServer(t)
	a, aKey := rig.driver(t, 1, "alice")
	b, bKey := rig.driver(t, 2, "bob")
	postLap(rig.page, "", rig.lap(t, a, aKey, "rocket", 40))
	postLap(rig.page, "", rig.lap(t, b, bKey, "rocket", 41))

	rig.relay.BanDriver(a, true, "test")
	if got := readBoard(t, rig.page, "/api/laps/boat"); len(got.Laps) != 1 || got.Laps[0].Name != "BOB" || got.Laps[0].Place != 1 {
		t.Fatalf("after the ban %+v", got)
	}
	if out := postLap(rig.page, "", rig.lap(t, a, aKey, "rocket", 39)); out.Code != http.StatusForbidden {
		t.Fatalf("banned post: %d", out.Code)
	}
	rig.relay.BanDriver(a, false, "test")

	lapID := readBoard(t, rig.page, "/api/laps/boat").Laps[0].ID
	if !rig.ls.Review(lapID, "hide", "test") {
		t.Fatal("hide")
	}
	if got := readBoard(t, rig.page, "/api/laps/boat"); len(got.Laps) != 1 || got.Laps[0].Name != "BOB" {
		t.Fatalf("after hiding %+v", got)
	}
	if out := get(rig.page, fmt.Sprintf("/api/laps/ghost/%d", lapID)); out.Code != http.StatusNotFound {
		t.Fatalf("a hidden lap's ghost: %d", out.Code)
	}
	rig.ls.Review(lapID, "show", "test")
	rig.ls.Review(lapID, "delete", "test")
	if got := readBoard(t, rig.page, "/api/laps/boat"); len(got.Laps) != 1 || got.Laps[0].Name != "BOB" {
		t.Fatalf("after deleting %+v", got)
	}
	rig.flush(t)
	if laps, _ := rig.store.Laps(); len(laps) != 1 {
		t.Fatalf("stored %d laps", len(laps))
	}

	// A driver who deletes themselves takes their laps with them.
	act(t, rig.relay, rig.sent, driverAt(2), "forget", b, bKey)
	if got := readBoard(t, rig.page, "/api/laps/boat"); len(got.Laps) != 0 {
		t.Fatalf("after forgetting %+v", got)
	}
	rig.flush(t)
	if laps, _ := rig.store.Laps(); len(laps) != 0 {
		t.Fatalf("stored %d laps", len(laps))
	}
}

func TestLapsAreLimitedAnHour(t *testing.T) {
	rig := lapServer(t)
	id, key := rig.driver(t, 1, "speedy")
	for i := range lapPostsPerHour {
		if out := postLap(rig.page, "203.0.113.9", rig.lap(t, id, key, "rocket", 60-float64(i))); out.Code != http.StatusOK {
			t.Fatalf("lap %d: %d %s", i, out.Code, out.Body)
		}
	}
	if out := postLap(rig.page, "203.0.113.9", rig.lap(t, id, key, "rocket", 20)); out.Code != http.StatusTooManyRequests {
		t.Fatalf("one too many: %d", out.Code)
	}
	*rig.clock = rig.clock.Add(time.Hour)
	if out := postLap(rig.page, "203.0.113.9", rig.lap(t, id, key, "rocket", 20)); out.Code != http.StatusOK {
		t.Fatalf("an hour on: %d %s", out.Code, out.Body)
	}
}

func TestLapsOutliveARestart(t *testing.T) {
	path := filepath.Join(t.TempDir(), "relay.db")
	store, err := OpenStore(path)
	if err != nil {
		t.Fatal(err)
	}
	relay, sent, clock := setup()
	stop, _ := relay.KeepDrivers(store)
	ls, err := NewLapServer(relay, store, relay.Note)
	if err != nil {
		t.Fatal(err)
	}
	ls.now = func() time.Time { return *clock }
	rig := &lapRig{ls: ls, page: newStatusPage(relay, nil, ls, nil, nil), relay: relay, sent: sent, clock: clock, store: store}
	id, key := rig.driver(t, 1, "speedy")
	postLap(rig.page, "", rig.lap(t, id, key, "rocket", 40))
	postLap(rig.page, "", rig.lap(t, id, key, "rocket", 39))
	stop()
	store.Close()

	store, err = OpenStore(path)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	again, _, _ := setup()
	stop, _ = again.KeepDrivers(store)
	defer stop()
	ls, err = NewLapServer(again, store, again.Note)
	if err != nil {
		t.Fatal(err)
	}
	page := newStatusPage(again, nil, ls, nil, nil)
	b := readBoard(t, page, "/api/laps/boat")
	if len(b.Laps) != 1 || b.Laps[0].MS != 39000 || b.Laps[0].Name != "SPEEDY" {
		t.Fatalf("board %+v", b)
	}
	if out := get(page, fmt.Sprintf("/api/laps/ghost/%d", b.Laps[0].ID)); out.Code != http.StatusOK {
		t.Fatalf("ghost %d", out.Code)
	}
}

func TestLapsAreOffUnlessAskedFor(t *testing.T) {
	relay, _, _ := setup()
	page := newStatusPage(relay, nil, nil, nil, nil)
	if out := get(page, "/api/laps"); out.Code != http.StatusNotFound {
		t.Fatalf("status %d", out.Code)
	}
}

// The game writes a ghost (tests/test_laps.lua checks it makes the same one);
// this reads it.
func TestTheGamesGhostReads(t *testing.T) {
	text, err := os.ReadFile(filepath.Join("testdata", "ghost.txt"))
	if err != nil {
		t.Fatal(err)
	}
	xs, ys, hz, err := decodeGhost(strings.TrimSpace(string(text)))
	if err != nil {
		t.Fatal(err)
	}
	if hz != 15 || len(xs) != 4 || xs[0] != 100 || ys[0] != -200 || xs[3] != 130 || ys[3] != -170 {
		t.Fatalf("hz %d, xs %v, ys %v", hz, xs, ys)
	}
}

// The same lap and message are in tests/test_laps.lua.
func TestLapMessageMatchesTheGame(t *testing.T) {
	req := lapRequest{Track: "boat", Hash: "956696ae4b39c40d", Car: "rocket", Handling: "sport", Gearbox: "manual", MS: 41234, Ghost: "G1|15|AAAA"}
	want := "lap|1700000000|"
	got := lapMessage(1700000000, req)
	if !strings.HasPrefix(got, want) || len(got) != len(want)+64 {
		t.Fatalf("got %q", got)
	}
	if got != lapMessageVector {
		t.Fatalf("got %q, want %q", got, lapMessageVector)
	}
}

const lapMessageVector = "lap|1700000000|ef1205650d6731bc319c21881f00ddbdad299921dd77b8d77d8c079879a6f984"

// The game's cars and built-in tracks, as lapdata.json has them, are the ones in
// its sources: a test in the game checks the file against the game itself.
func TestLapDataReads(t *testing.T) {
	data, err := readLapData(lapDataJSON)
	if err != nil {
		t.Fatal(err)
	}
	for _, tr := range data.Tracks {
		if tr.Metres < 300 || len(tr.Hash) != 16 || tr.Title == "" {
			t.Fatalf("track %+v", tr)
		}
	}
}
