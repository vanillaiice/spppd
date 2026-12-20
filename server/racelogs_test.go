package main

import (
	"bytes"
	"compress/zlib"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// makeRaceLog writes text as src/race_log.lua does, one frame per part.
func makeRaceLog(parts ...string) []byte {
	var out bytes.Buffer
	for _, p := range parts {
		var packed bytes.Buffer
		zw := zlib.NewWriter(&packed)
		_, _ = zw.Write([]byte(p))
		_ = zw.Close()
		_ = binary.Write(&out, binary.LittleEndian, uint32(packed.Len()))
		out.Write(packed.Bytes())
	}
	return out.Bytes()
}

// sharedLog is a small lite log a game sharing its races would send, with header
// changes from edit.
func sharedLog(t *testing.T, edit func(h map[string]any)) []byte {
	t.Helper()
	h := map[string]any{
		"format": 1, "profile": "lite", "shared": true, "game": "5.3.2", "mode": "race", "online": false,
		"session": "0011223344556677",
		"track":   map[string]any{"name": "mirage", "builtin": true, "hash": "abc"},
		"people":  []any{map[string]any{"car": "hot_hatch", "tier": "arcade"}},
	}
	if edit != nil {
		edit(h)
	}
	head, err := json.Marshal(h)
	if err != nil {
		t.Fatal(err)
	}
	return makeRaceLog(
		"#SPPPDLOG 1\nH "+string(head)+"\nC P slot,tick,throttle\nC O tick,car,x,y,a,speed\n",
		"P 1,4,1.000\nP 1,8,0.500\nE 8 lap {\"time\":61.2,\"slot\":1,\"car\":1}\n",
		"E 9 end {\"reason\":\"stop\",\"t\":95.5}\n",
	)
}

// uploadID is what the game names an upload: the log's SHA-256, half of it.
func uploadID(body []byte) string {
	sum := sha256.Sum256(body)
	return hex.EncodeToString(sum[:16])
}

// postPart sends one part as the game does.
func postPart(rs *RaceLogServer, part []byte, upload string, i, n int, ip, install string) *httptest.ResponseRecorder {
	mux := http.NewServeMux()
	rs.handle(mux)
	target := fmt.Sprintf("/api/racelogs?upload=%s&part=%d&parts=%d", upload, i, n)
	if install != "" {
		target += "&install=" + url.QueryEscape(install)
	}
	req := httptest.NewRequest("POST", target, bytes.NewReader(part))
	req.RemoteAddr = ip + ":5000"
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

// postRaceLog sends a log in 48 kB parts, as src/log_share.lua does, and returns
// the last answer.
func postRaceLog(t *testing.T, rs *RaceLogServer, body []byte, ip, install string) *httptest.ResponseRecorder {
	t.Helper()
	const size = 48 << 10
	n := max(1, (len(body)+size-1)/size)
	upload := uploadID(body)
	var rec *httptest.ResponseRecorder
	for i := 1; i <= n; i++ {
		rec = postPart(rs, body[(i-1)*size:min(i*size, len(body))], upload, i, n, ip, install)
		if i < n && rec.Code != http.StatusAccepted {
			return rec
		}
	}
	return rec
}

func newTestRaceLogs(t *testing.T, keep int64) (*RaceLogServer, string) {
	t.Helper()
	dir := t.TempDir()
	rs, err := NewRaceLogServer(dir, keep, nil)
	if err != nil {
		t.Fatal(err)
	}
	rs.now = func() time.Time { return time.Date(2026, 12, 20, 12, 0, 0, 0, time.UTC) }
	return rs, dir
}

func TestRaceLogKept(t *testing.T) {
	rs, dir := newTestRaceLogs(t, 0)
	body := sharedLog(t, nil)
	install := strings.Repeat("ab", 16)
	rec := postRaceLog(t, rs, body, "203.0.113.5", install)
	if rec.Code != http.StatusCreated {
		t.Fatalf("got %d %s", rec.Code, rec.Body)
	}
	logs, _ := filepath.Glob(filepath.Join(dir, "2026-12-20", "*.slog"))
	if len(logs) != 1 {
		t.Fatalf("want one log kept, got %v", logs)
	}
	kept, _ := os.ReadFile(logs[0])
	if !bytes.Equal(kept, body) {
		t.Error("the log isn't kept as it came")
	}
	raw, err := os.ReadFile(strings.TrimSuffix(logs[0], ".slog") + ".json")
	if err != nil {
		t.Fatal(err)
	}
	var meta raceLogMeta
	if err := json.Unmarshal(raw, &meta); err != nil {
		t.Fatal(err)
	}
	if meta.Install != install || meta.Track != "mirage" || meta.Seconds != 95.5 || len(meta.Cars) != 1 ||
		meta.Cars[0] != "hot_hatch" || meta.Tiers[0] != "arcade" || meta.Game != "5.3.2" || meta.Bytes != len(body) {
		t.Errorf("meta: %+v", meta)
	}
	if strings.Contains(string(raw), "203.0.113.5") {
		t.Error("the sender's address is written down")
	}
	if n, size := rs.Stats(); n != 1 || size != int64(len(body)) {
		t.Errorf("stats %d %d", n, size)
	}
	// A made-up install id is left out.
	postRaceLog(t, rs, body, "203.0.113.5", "../../etc")
	metas, _ := filepath.Glob(filepath.Join(dir, "2026-12-20", "*.json"))
	for _, m := range metas {
		raw, _ := os.ReadFile(m)
		if strings.Contains(string(raw), "etc") {
			t.Error("a bad install id is kept")
		}
	}
}

func TestRaceLogRefused(t *testing.T) {
	rs, dir := newTestRaceLogs(t, 0)
	cases := map[string]struct {
		body []byte
		code int
	}{
		"garbage":     {[]byte("hello there"), http.StatusBadRequest},
		"cut short":   {sharedLog(t, nil)[:30], http.StatusBadRequest},
		"not shared":  {sharedLog(t, func(h map[string]any) { delete(h, "shared") }), http.StatusBadRequest},
		"full":        {sharedLog(t, func(h map[string]any) { h["profile"] = "full" }), http.StatusBadRequest},
		"online":      {sharedLog(t, func(h map[string]any) { h["online"] = true }), http.StatusBadRequest},
		"new format":  {sharedLog(t, func(h map[string]any) { h["format"] = 2 }), http.StatusBadRequest},
		"own track":   {sharedLog(t, func(h map[string]any) { h["track"] = map[string]any{"name": "mine", "builtin": false} }), http.StatusConflict},
		"odd track":   {sharedLog(t, func(h map[string]any) { h["track"] = map[string]any{"name": "nowhere", "builtin": true} }), http.StatusConflict},
		"odd car":     {sharedLog(t, func(h map[string]any) { h["people"] = []any{map[string]any{"car": "batmobile"}} }), http.StatusConflict},
		"nobody":      {sharedLog(t, func(h map[string]any) { h["people"] = []any{} }), http.StatusBadRequest},
		"not a log":   {makeRaceLog("#NOTALOG\n"), http.StatusBadRequest},
		"bad version": {sharedLog(t, func(h map[string]any) { h["game"] = "../x" }), http.StatusBadRequest},
	}
	ip := 0
	for name, c := range cases {
		ip++
		rec := postRaceLog(t, rs, c.body, "198.51.100."+string(rune('0'+ip%10))+string(rune('0'+ip/10)), "")
		if rec.Code != c.code {
			t.Errorf("%s: got %d %s, want %d", name, rec.Code, rec.Body, c.code)
		}
	}
	if logs, _ := filepath.Glob(filepath.Join(dir, "*", "*")); len(logs) != 0 {
		t.Errorf("refused logs were kept: %v", logs)
	}
}

func TestRaceLogBomb(t *testing.T) {
	// A small upload that unpacks past the limit is refused, not unpacked whole.
	var packed bytes.Buffer
	zw := zlib.NewWriter(&packed)
	zero := make([]byte, 1<<20)
	for i := 0; i < raceLogMaxText>>20+1; i++ {
		_, _ = zw.Write(zero)
	}
	_ = zw.Close()
	var body bytes.Buffer
	_ = binary.Write(&body, binary.LittleEndian, uint32(packed.Len()))
	body.Write(packed.Bytes())
	if body.Len() > raceLogMaxBody {
		t.Skip("the bomb doesn't fit the body limit")
	}
	if _, _, err := readRaceLog(body.Bytes()); err == nil {
		t.Error("a log past the unpacked limit was read")
	}
}

func TestRaceLogRateLimit(t *testing.T) {
	rs, _ := newTestRaceLogs(t, 0)
	body := sharedLog(t, nil)
	for i := 0; i < raceLogsPerHourIP; i++ {
		if rec := postRaceLog(t, rs, body, "192.0.2.7", ""); rec.Code != http.StatusCreated {
			t.Fatalf("log %d: %d", i, rec.Code)
		}
	}
	if rec := postRaceLog(t, rs, body, "192.0.2.7", ""); rec.Code != http.StatusTooManyRequests {
		t.Errorf("past the hour's limit: %d", rec.Code)
	}
	if rec := postRaceLog(t, rs, body, "192.0.2.8", ""); rec.Code != http.StatusCreated {
		t.Errorf("another address: %d", rec.Code)
	}
}

func TestRaceLogCap(t *testing.T) {
	body := sharedLog(t, nil)
	rs, dir := newTestRaceLogs(t, int64(len(body))*3)
	day := 0
	rs.now = func() time.Time { return time.Date(2026, 12, 1+day, 12, 0, 0, 0, time.UTC) }
	for day = 0; day < 5; day++ {
		if rec := postRaceLog(t, rs, body, "192.0.2.9", ""); rec.Code != http.StatusCreated {
			t.Fatalf("day %d: %d", day, rec.Code)
		}
	}
	logs, _ := filepath.Glob(filepath.Join(dir, "*", "*.slog"))
	if len(logs) != 3 {
		t.Fatalf("want 3 kept under the cap, got %v", logs)
	}
	for _, old := range []string{"2026-12-01", "2026-12-02"} {
		if _, err := os.Stat(filepath.Join(dir, old)); !os.IsNotExist(err) {
			t.Errorf("%s should be gone", old)
		}
	}
	// A restart counts what's there.
	again, err := NewRaceLogServer(dir, int64(len(body))*3, nil)
	if err != nil {
		t.Fatal(err)
	}
	if n, size := again.Stats(); n != 3 || size != int64(len(body))*3 {
		t.Errorf("after a restart: %d %d", n, size)
	}
}

func TestRaceLogRoute(t *testing.T) {
	relay := NewRelay(nil)
	page := newStatusPage(relay, nil, nil, nil, nil)
	req := httptest.NewRequest("POST", "/api/racelogs", strings.NewReader("x"))
	rec := httptest.NewRecorder()
	page.ServeHTTP(rec, req)
	if rec.Code != http.StatusNotFound {
		t.Errorf("without -racelogs: %d", rec.Code)
	}
	relay.raceLogs, _ = newTestRaceLogs(t, 0)
	rec = httptest.NewRecorder()
	page = newStatusPage(relay, nil, nil, nil, nil)
	body := sharedLog(t, nil)
	page.ServeHTTP(rec, httptest.NewRequest("POST", "/api/racelogs?part=1&parts=1&upload="+uploadID(body), bytes.NewReader(body)))
	if rec.Code != http.StatusCreated {
		t.Errorf("with -racelogs: %d %s", rec.Code, rec.Body)
	}
}

// bigLog is a shared log of a few hundred kB that doesn't squeeze, so it
// comes in several parts.
func bigLog(t *testing.T) []byte {
	t.Helper()
	noise := make([]byte, 150<<10)
	_, _ = rand.Read(noise)
	head := sharedLog(t, nil)
	// One more frame of incompressible text, as comment lines the reader skips.
	text := "X " + hex.EncodeToString(noise) + "\n"
	frame := makeRaceLog(text)
	return append(head, frame...)
}

func TestRaceLogInParts(t *testing.T) {
	rs, dir := newTestRaceLogs(t, 0)
	body := bigLog(t)
	if len(body) < 3*(48<<10) {
		t.Fatalf("want a log of several parts, got %d bytes", len(body))
	}
	if rec := postRaceLog(t, rs, body, "192.0.2.20", ""); rec.Code != http.StatusCreated {
		t.Fatalf("got %d %s", rec.Code, rec.Body)
	}
	logs, _ := filepath.Glob(filepath.Join(dir, "*", "*.slog"))
	if len(logs) != 1 {
		t.Fatalf("kept %v", logs)
	}
	if kept, _ := os.ReadFile(logs[0]); !bytes.Equal(kept, body) {
		t.Error("the parts don't make the log")
	}
	if len(rs.pending) != 0 || rs.waiting != 0 {
		t.Errorf("parts left waiting: %d, %d bytes", len(rs.pending), rs.waiting)
	}
}

func TestRaceLogPartsAgain(t *testing.T) {
	// A send broken off and started again from part 1 makes one log, counted once.
	rs, dir := newTestRaceLogs(t, 0)
	body := bigLog(t)
	const size = 48 << 10
	n := (len(body) + size - 1) / size
	upload := uploadID(body)
	for i := 1; i <= 2; i++ {
		if rec := postPart(rs, body[(i-1)*size:i*size], upload, i, n, "192.0.2.21", ""); rec.Code != http.StatusAccepted {
			t.Fatalf("part %d: %d", i, rec.Code)
		}
	}
	if rec := postRaceLog(t, rs, body, "192.0.2.21", ""); rec.Code != http.StatusCreated {
		t.Fatalf("again: %d %s", rec.Code, rec.Body)
	}
	logs, _ := filepath.Glob(filepath.Join(dir, "*", "*.slog"))
	if len(logs) != 1 {
		t.Errorf("kept %v", logs)
	}
	if c := rs.byIP["192.0.2.21"]; c == nil || c.N != 1 {
		t.Errorf("counted as %+v logs", c)
	}
}

func TestRaceLogSpoiled(t *testing.T) {
	rs, dir := newTestRaceLogs(t, 0)
	body := sharedLog(t, nil)
	upload := uploadID(body)
	spoiled := append([]byte{}, body...)
	spoiled[len(spoiled)/2] ^= 0xff
	if rec := postPart(rs, spoiled, upload, 1, 1, "192.0.2.22", ""); rec.Code != http.StatusBadRequest {
		t.Errorf("a log not matching its id: %d", rec.Code)
	}
	if logs, _ := filepath.Glob(filepath.Join(dir, "*", "*")); len(logs) != 0 {
		t.Errorf("kept %v", logs)
	}
}

func TestRaceLogBadParts(t *testing.T) {
	rs, _ := newTestRaceLogs(t, 0)
	body := sharedLog(t, nil)
	upload := uploadID(body)
	cases := map[string]*httptest.ResponseRecorder{
		"no upload id":   postPart(rs, body, "", 1, 1, "192.0.2.23", ""),
		"odd upload id":  postPart(rs, body, "../../x", 1, 1, "192.0.2.23", ""),
		"part 0":         postPart(rs, body, upload, 0, 1, "192.0.2.23", ""),
		"past the parts": postPart(rs, body, upload, 3, 2, "192.0.2.23", ""),
		"too many parts": postPart(rs, body, upload, 1, raceLogMaxParts+1, "192.0.2.23", ""),
		"empty":          postPart(rs, nil, upload, 1, 1, "192.0.2.23", ""),
	}
	for name, rec := range cases {
		if rec.Code != http.StatusBadRequest {
			t.Errorf("%s: %d", name, rec.Code)
		}
	}
	if rec := postPart(rs, make([]byte, raceLogPartMax+1), upload, 1, 1, "192.0.2.23", ""); rec.Code != http.StatusRequestEntityTooLarge {
		t.Errorf("a part past 64 kB: %d", rec.Code)
	}
	// The same upload can't change how many parts it has.
	other := uploadID([]byte("other"))
	postPart(rs, []byte("a"), other, 1, 3, "192.0.2.23", "")
	if rec := postPart(rs, []byte("b"), other, 2, 4, "192.0.2.23", ""); rec.Code != http.StatusBadRequest {
		t.Errorf("parts changed: %d", rec.Code)
	}
}

func TestRaceLogPartsExpire(t *testing.T) {
	rs, _ := newTestRaceLogs(t, 0)
	now := time.Date(2026, 12, 20, 12, 0, 0, 0, time.UTC)
	rs.now = func() time.Time { return now }
	upload := uploadID([]byte("never finished"))
	postPart(rs, []byte("half"), upload, 1, 2, "192.0.2.24", "")
	if len(rs.pending) != 1 || rs.waiting != 4 {
		t.Fatalf("pending %d, %d bytes", len(rs.pending), rs.waiting)
	}
	now = now.Add(raceLogPendingTime + time.Minute)
	postPart(rs, []byte("x"), uploadID([]byte("next")), 1, 2, "192.0.2.25", "")
	if _, ok := rs.pending[upload]; ok || rs.waiting != 1 {
		t.Errorf("an hour on, the half log still waits: %d bytes", rs.waiting)
	}
}
