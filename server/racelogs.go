package main

// Race logs players share (SHARE RACE LOGS in the game, off unless they turn it
// on), kept as files for teaching the bots to drive like people. A log is as the
// game wrote it (src/race_log.lua): frames of a little-endian uint32 length and
// that many bytes of zlib, which together make lines of text that start
// "#SPPPDLOG 1" and a header line "H {json}".
//
// It comes in parts, as LÖVE 12's lua-https breaks on a body of 64 kB or more:
//
//	POST /api/racelogs?install=<id>&upload=<id>&part=<i>&parts=<n>
//
// upload is the first 16 bytes of the whole log's SHA-256, in hex, and install
// a random id the game keeps (optional). Each part but the last gets 202; the
// last gets 201 once the log is whole, checked and kept. Parts wait in memory
// for an hour at most.
//
// The server checks it reads, that it's a lite log the game meant to share, on a
// built-in track with known cars, then keeps it as it came:
//
//	<dir>/2006-01-02/<random id>.slog   the log
//	<dir>/2006-01-02/<random id>.json   what's known about it (raceLogMeta)
//
// Nothing here is served back: the files are fetched over SSH by whoever trains
// the bots. When they take more than the cap, the oldest go.

import (
	"bufio"
	"bytes"
	"compress/zlib"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	raceLogMaxBody     = 2 << 20  // a lite log of a long race is a few hundred kB
	raceLogPartMax     = 64 << 10 // the game sends 48 kB parts
	raceLogMaxParts    = 64
	raceLogPendingMax  = 64 << 20 // parts waiting for the rest, from everyone
	raceLogPendingTime = time.Hour
	raceLogPartsPerIP  = 2000     // an hour, as the logs are
	raceLogMaxText     = 64 << 20 // decompressed, so a small upload can't unpack into a huge one
	raceLogsPerHourIP  = 30
	raceLogFormat      = 1
	raceLogDefaultKeep = 5 << 30
)

var raceLogID = regexp.MustCompile(`^[0-9a-f]{32}$`)

// raceLogUpload is a log arriving in parts.
type raceLogUpload struct {
	parts [][]byte
	got   int
	size  int
	since time.Time
}

// raceLogHeader is the part of a log's header the server reads.
type raceLogHeader struct {
	Format  int    `json:"format"`
	Profile string `json:"profile"`
	Shared  bool   `json:"shared"`
	Game    string `json:"game"`
	Mode    string `json:"mode"`
	Online  bool   `json:"online"`
	Track   struct {
		Name    string `json:"name"`
		Builtin bool   `json:"builtin"`
		Hash    string `json:"hash"`
	} `json:"track"`
	People []struct {
		Car  string `json:"car"`
		Tier string `json:"tier"`
	} `json:"people"`
}

// raceLogMeta is kept beside each log.
type raceLogMeta struct {
	Received time.Time `json:"received"`
	Install  string    `json:"install,omitempty"`
	Game     string    `json:"game"`
	Track    string    `json:"track"`
	Hash     string    `json:"hash,omitempty"`
	Mode     string    `json:"mode"`
	Cars     []string  `json:"cars"`
	Tiers    []string  `json:"tiers"`
	Seconds  float64   `json:"seconds"`
	Bytes    int       `json:"bytes"`
}

// RaceLogServer answers /api/racelogs.
type RaceLogServer struct {
	dir  string
	keep int64
	note func(format string, args ...any)
	now  func() time.Time

	tracks map[string]bool
	cars   map[string]bool

	mu        sync.Mutex
	byIP      map[string]*hourCount // new uploads
	partsByIP map[string]*hourCount
	pending   map[string]*raceLogUpload
	waiting   int           // bytes in pending
	files     []raceLogFile // oldest first
	total     int64
}

type raceLogFile struct {
	path string // the .slog; its .json sits beside it
	size int64
}

// NewRaceLogServer keeps logs in dir, up to keep bytes in all.
func NewRaceLogServer(dir string, keep int64, note func(string, ...any)) (*RaceLogServer, error) {
	data, err := readLapData(lapDataJSON)
	if err != nil {
		return nil, err
	}
	if keep <= 0 {
		keep = raceLogDefaultKeep
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	rs := &RaceLogServer{
		dir: dir, keep: keep, note: note, now: time.Now,
		tracks: make(map[string]bool), cars: make(map[string]bool), byIP: make(map[string]*hourCount),
		partsByIP: make(map[string]*hourCount), pending: make(map[string]*raceLogUpload),
	}
	for _, t := range data.Tracks {
		rs.tracks[t.ID] = true
	}
	for _, c := range data.Cars {
		rs.cars[c.ID] = true
	}
	// What's there already, so the cap counts it.
	err = filepath.WalkDir(dir, func(path string, e os.DirEntry, err error) error {
		if err != nil || e.IsDir() || !strings.HasSuffix(path, ".slog") {
			return err
		}
		if info, err := e.Info(); err == nil {
			rs.files = append(rs.files, raceLogFile{path, info.Size()})
			rs.total += info.Size()
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	// Day folders, then random names: oldest day first, which is what the cap needs.
	sort.Slice(rs.files, func(i, j int) bool { return rs.files[i].path < rs.files[j].path })
	return rs, nil
}

func (rs *RaceLogServer) handle(mux *http.ServeMux) {
	mux.HandleFunc("POST /api/racelogs", rs.servePost)
}

// Stats is how many logs are kept and their size, for the dashboard.
func (rs *RaceLogServer) Stats() (int, int64) {
	rs.mu.Lock()
	defer rs.mu.Unlock()
	return len(rs.files), rs.total
}

// raceLogText reads a log's lines out of its frames as they're asked for, so a
// small upload that unpacks into a huge one never sits in memory.
type raceLogText struct {
	body []byte        // the frames not yet opened
	zr   io.ReadCloser // the last frame opened, used again for the next
	open bool
	left int // of raceLogMaxText
}

func (t *raceLogText) Read(p []byte) (int, error) {
	for {
		if !t.open {
			if len(t.body) == 0 {
				return 0, io.EOF
			}
			if err := t.next(); err != nil {
				return 0, err
			}
		}
		n, err := t.zr.Read(p)
		if t.left -= n; t.left < 0 {
			return 0, errors.New("too big")
		}
		if err == io.EOF {
			t.open, err = false, nil
		}
		if n > 0 || err != nil {
			return n, err
		}
	}
}

// next opens the next frame.
func (t *raceLogText) next() error {
	if len(t.body) < 4 {
		return errors.New("cut short")
	}
	size := int(binary.LittleEndian.Uint32(t.body))
	if size <= 0 || size > len(t.body)-4 {
		return errors.New("cut short")
	}
	frame := bytes.NewReader(t.body[4 : 4+size])
	t.body = t.body[4+size:]
	var err error
	if t.zr == nil {
		t.zr, err = zlib.NewReader(frame)
	} else {
		err = t.zr.(zlib.Resetter).Reset(frame, nil)
	}
	t.open = err == nil
	return err
}

// readRaceLog unpacks a log and returns its header and how long the race ran.
func readRaceLog(body []byte) (raceLogHeader, float64, error) {
	var h raceLogHeader
	sc := bufio.NewScanner(&raceLogText{body: body, left: raceLogMaxText})
	sc.Buffer(make([]byte, 0, 64<<10), 1<<20)
	if !sc.Scan() || sc.Text() != "#SPPPDLOG "+strconv.Itoa(raceLogFormat) {
		return h, 0, errors.New("not a race log")
	}
	if !sc.Scan() || !strings.HasPrefix(sc.Text(), "H ") {
		return h, 0, errors.New("no header")
	}
	if err := json.Unmarshal([]byte(sc.Text()[2:]), &h); err != nil {
		return h, 0, errors.New("bad header")
	}
	// The race's length is in the last "end" event: E <tick> end {"t":...}.
	var seconds float64
	for sc.Scan() {
		if rest, ok := bytes.CutPrefix(sc.Bytes(), []byte("E ")); ok {
			if _, ev, ok := bytes.Cut(rest, []byte(" ")); ok && bytes.HasPrefix(ev, []byte("end ")) {
				var end struct {
					T float64 `json:"t"`
				}
				if json.Unmarshal(ev[4:], &end) == nil {
					seconds = end.T
				}
			}
		}
	}
	if err := sc.Err(); err != nil {
		return h, 0, err
	}
	return h, seconds, nil
}

// takePart files one part of an upload. It returns the whole log once every part
// is in, else nil and the status to answer with.
func (rs *RaceLogServer) takePart(ip, upload string, part, parts int, body []byte) ([]byte, int, string) {
	rs.mu.Lock()
	defer rs.mu.Unlock()
	now := rs.now()
	for id, u := range rs.pending {
		if now.Sub(u.since) > raceLogPendingTime {
			rs.waiting -= u.size
			delete(rs.pending, id)
		}
	}
	if !allowHourly(rs.partsByIP, ip, raceLogPartsPerIP, now) {
		return nil, http.StatusTooManyRequests, "That's a lot of logs. Try again in an hour"
	}
	u := rs.pending[upload]
	if u != nil && len(u.parts) != parts {
		return nil, http.StatusBadRequest, "That log can't be read"
	}
	if u == nil {
		// A new log counts against the hour's logs. Its first part needn't come
		// first: a retry may start again from part 1 of an upload still here.
		if !allowHourly(rs.byIP, ip, raceLogsPerHourIP, now) {
			return nil, http.StatusTooManyRequests, "That's a lot of logs. Try again in an hour"
		}
		u = &raceLogUpload{parts: make([][]byte, parts), since: now}
		rs.pending[upload] = u
	}
	old := u.parts[part-1]
	if rs.waiting-len(old)+len(body) > raceLogPendingMax || u.size-len(old)+len(body) > raceLogMaxBody {
		if u.got == 0 {
			delete(rs.pending, upload)
		}
		return nil, http.StatusServiceUnavailable, "Busy. Try again later"
	}
	if old == nil {
		u.got++
	}
	u.parts[part-1] = body
	u.size += len(body) - len(old)
	rs.waiting += len(body) - len(old)
	if u.got < parts {
		return nil, http.StatusAccepted, ""
	}
	whole := bytes.Join(u.parts, nil)
	rs.waiting -= u.size
	delete(rs.pending, upload)
	return whole, 0, ""
}

func (rs *RaceLogServer) servePost(w http.ResponseWriter, r *http.Request) {
	refuse := func(code int, message string) { writeJSON(w, code, map[string]string{"error": message}) }
	q := r.URL.Query()
	upload := q.Get("upload")
	part, err1 := strconv.Atoi(q.Get("part"))
	parts, err2 := strconv.Atoi(q.Get("parts"))
	if !raceLogID.MatchString(upload) || err1 != nil || err2 != nil || parts < 1 || parts > raceLogMaxParts ||
		part < 1 || part > parts {
		refuse(http.StatusBadRequest, "That log can't be read")
		return
	}
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, raceLogPartMax))
	if err != nil {
		refuse(http.StatusRequestEntityTooLarge, "That part is too big")
		return
	}
	if len(body) == 0 {
		refuse(http.StatusBadRequest, "That log can't be read")
		return
	}
	whole, code, message := rs.takePart(uploaderIP(r), upload, part, parts, body)
	if whole == nil {
		if code == http.StatusAccepted {
			writeJSON(w, code, map[string]int{"next": part + 1})
		} else {
			refuse(code, message)
		}
		return
	}
	if sum := sha256.Sum256(whole); hex.EncodeToString(sum[:16]) != upload {
		refuse(http.StatusBadRequest, "That log came in spoiled")
		return
	}
	h, seconds, err := readRaceLog(whole)
	if err != nil {
		refuse(http.StatusBadRequest, "That log can't be read")
		return
	}
	switch {
	case h.Format != raceLogFormat || h.Profile != "lite" || !h.Shared || h.Online:
		refuse(http.StatusBadRequest, "That log wasn't meant to be shared")
		return
	case !h.Track.Builtin || !rs.tracks[h.Track.Name]:
		refuse(http.StatusConflict, "Only logs from the built-in tracks are kept")
		return
	case len(h.People) == 0 || len(h.People) > 2 || !lapVersion.MatchString(h.Game):
		refuse(http.StatusBadRequest, "That log can't be read")
		return
	}
	meta := raceLogMeta{
		Received: rs.now().UTC(), Game: h.Game, Track: h.Track.Name, Hash: clipText(h.Track.Hash, 64),
		Mode: clipText(h.Mode, 16), Seconds: seconds, Bytes: len(whole),
	}
	for _, p := range h.People {
		if !rs.cars[p.Car] {
			refuse(http.StatusConflict, "Update the game to share logs with this car")
			return
		}
		meta.Cars = append(meta.Cars, p.Car)
		meta.Tiers = append(meta.Tiers, clipText(p.Tier, 16))
	}
	if id := q.Get("install"); raceLogID.MatchString(id) {
		meta.Install = id
	}
	if err := rs.store(whole, meta); err != nil {
		log.Printf("[RACELOG] storing: %v", err)
		refuse(http.StatusInternalServerError, "Couldn't keep that log")
		return
	}
	if rs.note != nil {
		rs.note("Race log in: %s, %s, %.0f s", meta.Track, strings.Join(meta.Cars, "+"), seconds)
	}
	writeJSON(w, http.StatusCreated, map[string]bool{"ok": true})
}

func (rs *RaceLogServer) store(body []byte, meta raceLogMeta) error {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return err
	}
	dir := filepath.Join(rs.dir, meta.Received.Format("2006-01-02"))
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	base := filepath.Join(dir, hex.EncodeToString(b[:]))
	m, err := json.MarshalIndent(meta, "", "  ")
	if err != nil {
		return err
	}
	if err := os.WriteFile(base+".json", append(m, '\n'), 0o644); err != nil {
		return err
	}
	if err := os.WriteFile(base+".slog", body, 0o644); err != nil {
		os.Remove(base + ".json")
		return err
	}
	rs.mu.Lock()
	defer rs.mu.Unlock()
	rs.files = append(rs.files, raceLogFile{base + ".slog", int64(len(body))})
	rs.total += int64(len(body))
	for rs.total > rs.keep && len(rs.files) > 1 {
		old := rs.files[0]
		rs.files = rs.files[1:]
		rs.total -= old.size
		os.Remove(old.path)
		os.Remove(strings.TrimSuffix(old.path, ".slog") + ".json")
		os.Remove(filepath.Dir(old.path)) // only goes when it's empty
	}
	return nil
}

// allowHourly counts one for key in counts, false when it's had limit this hour.
func allowHourly(counts map[string]*hourCount, key string, limit int, now time.Time) bool {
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

func clipText(s string, n int) string {
	if len(s) > n {
		return s[:n]
	}
	return s
}
