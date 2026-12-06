package main

// Sponsor boards that supporters bought, by the month (spppd.xyz/support). The
// operator adds them on the dashboard once paid, and the game fetches the list at
// start from /api/boards. A board goes in the pool, which every unsold board
// takes from, or on one numbered board of a built-in track (src/sponsors.lua).
// Each shows until its last day, UTC; after that it stays on the dashboard, out
// of the list, until it's extended or deleted.

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

const boardListMaxAge = time.Minute

var (
	boardText   = regexp.MustCompile(`^[A-Z0-9 .\-&!']{1,16}$`) // what the game's font shows, src/sponsors.lua
	boardColour = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)
)

// Board is one supporter's board.
type Board struct {
	ID      int
	Text    string
	Board   string // #rrggbb
	Ink     string // #rrggbb, or "" for black or white, whichever reads
	Track   string // a built-in track's id, or "" for the pool
	N       int    // the board's number on Track; 0 in the pool
	LastDay string // YYYY-MM-DD, the last day it shows
	Note    string // who paid, how, how to reach them: the dashboard only
	Added   int64
	AddedBy string
}

func (b Board) Pool() bool { return b.Track == "" }

func (b Board) Showing(today string) bool { return b.LastDay >= today }

func scanBoard(row interface{ Scan(...any) error }) (Board, error) {
	var b Board
	err := row.Scan(&b.ID, &b.Text, &b.Board, &b.Ink, &b.Track, &b.N, &b.LastDay, &b.Note, &b.Added, &b.AddedBy)
	return b, err
}

// Boards lists every board, the pool first, then by track and number.
func (s *Store) Boards() ([]Board, error) {
	rows, err := s.db.Query(`SELECT id, text, board, ink, track, n, last_day, note, added, added_by FROM boards
		ORDER BY track, n, last_day`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Board
	for rows.Next() {
		b, err := scanBoard(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, b)
	}
	return out, rows.Err()
}

func (s *Store) AddBoard(b Board) (int, error) {
	res, err := s.db.Exec(`INSERT INTO boards (text, board, ink, track, n, last_day, note, added, added_by)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`, b.Text, b.Board, b.Ink, b.Track, b.N, b.LastDay, b.Note, b.Added, b.AddedBy)
	if err != nil {
		return 0, err
	}
	id, err := res.LastInsertId()
	return int(id), err
}

func (s *Store) Board(id int) (Board, bool) {
	b, err := scanBoard(s.db.QueryRow(`SELECT id, text, board, ink, track, n, last_day, note, added, added_by
		FROM boards WHERE id = ?`, id))
	return b, err == nil
}

func (s *Store) SetBoardLastDay(id int, day string) bool {
	res, err := s.db.Exec(`UPDATE boards SET last_day = ? WHERE id = ?`, day, id)
	if err != nil {
		return false
	}
	n, _ := res.RowsAffected()
	return n == 1
}

func (s *Store) DeleteBoard(id int) bool {
	res, err := s.db.Exec(`DELETE FROM boards WHERE id = ?`, id)
	if err != nil {
		return false
	}
	n, _ := res.RowsAffected()
	return n == 1
}

// BoardServer serves the list and keeps the dashboard's changes in line.
type BoardServer struct {
	store  *Store
	note   func(format string, args ...any)
	now    func() time.Time
	tracks []lapTrack
	byID   map[string]lapTrack
	places int // supporters' places in the pool

	mu     sync.Mutex
	list   []byte
	listAt time.Time
	listOn string // the day the list was made for
}

func NewBoardServer(store *Store, note func(string, ...any)) (*BoardServer, error) {
	data, err := readLapData(lapDataJSON)
	if err != nil {
		return nil, err
	}
	if data.PoolPlaces < 1 {
		return nil, errors.New("lapdata.json has no poolPlaces")
	}
	bs := &BoardServer{store: store, note: note, now: time.Now, tracks: data.Tracks, byID: make(map[string]lapTrack),
		places: data.PoolPlaces}
	for _, t := range data.Tracks {
		bs.byID[t.ID] = t
	}
	return bs, nil
}

func (bs *BoardServer) today() string { return dayOf(bs.now()) }

// BoardRequest is what the dashboard's form sends.
type BoardRequest struct {
	Text   string
	Board  string
	Ink    string
	Track  string
	N      int
	Months int
	Note   string
}

// Add checks a new board against the game's rules and the boards already
// showing, and keeps it for Months months from today.
func (bs *BoardServer) Add(req BoardRequest, by string) (Board, error) {
	b := Board{
		Text: strings.ToUpper(strings.TrimSpace(req.Text)), Board: strings.ToUpper(strings.TrimSpace(req.Board)),
		Ink: strings.ToUpper(strings.TrimSpace(req.Ink)), Track: strings.TrimSpace(req.Track), N: req.N,
		Note: strings.TrimSpace(req.Note), Added: bs.now().Unix(), AddedBy: by,
	}
	if !boardText.MatchString(b.Text) {
		return b, errors.New("the text must be 1 to 16 of A-Z, 0-9, space and . - & ! '")
	}
	if !boardColour.MatchString(b.Board) {
		return b, errors.New("the board colour must be #rrggbb")
	}
	if b.Ink != "" && !boardColour.MatchString(b.Ink) {
		return b, errors.New("the lettering colour must be #rrggbb, or empty for black or white")
	}
	if len(b.Note) > 500 {
		return b, errors.New("the note is longer than 500 characters")
	}
	if req.Months < 1 || req.Months > 24 {
		return b, errors.New("months must be 1 to 24")
	}
	b.LastDay = dayOf(bs.now().UTC().AddDate(0, req.Months, 0))
	today := bs.today()
	all, err := bs.store.Boards()
	if err != nil {
		return b, err
	}
	if b.Track == "" {
		b.N = 0
		taken := 0
		for _, o := range all {
			if o.Pool() && o.Showing(today) {
				taken++
			}
		}
		if taken >= bs.places {
			return b, fmt.Errorf("all %d places in the pool are taken", bs.places)
		}
	} else {
		t, ok := bs.byID[b.Track]
		if !ok {
			return b, errors.New("no built-in track " + b.Track)
		}
		if b.N < 1 || b.N > t.Boards {
			return b, fmt.Errorf("%s has boards 1 to %d", t.Title, t.Boards)
		}
		for _, o := range all {
			if o.Track == b.Track && o.N == b.N && o.Showing(today) {
				return b, fmt.Errorf("%s %d is %q's until %s", t.Title, b.N, o.Text, o.LastDay)
			}
		}
	}
	if b.ID, err = bs.store.AddBoard(b); err != nil {
		return b, err
	}
	bs.changed()
	bs.note("[BOARDS] %q on %s until %s, added by %s", b.Text, bs.Where(b), b.LastDay, by)
	return b, nil
}

// Extend gives a board another month, from its last day or from today if it has
// ended.
func (bs *BoardServer) Extend(id int, by string) bool {
	b, ok := bs.store.Board(id)
	if !ok {
		return false
	}
	from, err := time.Parse("2006-01-02", b.LastDay)
	today := bs.now().UTC().Truncate(24 * time.Hour)
	if err != nil || from.Before(today) {
		from = today
	}
	day := dayOf(from.AddDate(0, 1, 0))
	if !b.Showing(bs.today()) {
		// Back after a break: its spot may have gone to someone else meanwhile.
		all, _ := bs.store.Boards()
		taken := 0
		for _, o := range all {
			if o.ID == b.ID || !o.Showing(bs.today()) {
				continue
			}
			if !b.Pool() && o.Track == b.Track && o.N == b.N {
				return false
			}
			if b.Pool() && o.Pool() {
				taken++
			}
		}
		if b.Pool() && taken >= bs.places {
			return false
		}
	}
	if !bs.store.SetBoardLastDay(id, day) {
		return false
	}
	bs.changed()
	bs.note("[BOARDS] %q extended until %s by %s", b.Text, day, by)
	return true
}

func (bs *BoardServer) Delete(id int, by string) bool {
	b, ok := bs.store.Board(id)
	if !ok || !bs.store.DeleteBoard(id) {
		return false
	}
	bs.changed()
	bs.note("[BOARDS] %q on %s deleted by %s", b.Text, bs.Where(b), by)
	return true
}

// Where says where a board is: "the pool" or "MIRAGE 3".
func (bs *BoardServer) Where(b Board) string {
	if b.Pool() {
		return "the pool"
	}
	if t, ok := bs.byID[b.Track]; ok {
		return fmt.Sprintf("%s %d", t.Title, b.N)
	}
	return fmt.Sprintf("%s %d", strings.ToUpper(b.Track), b.N)
}

// PoolTaken is how many places in the pool are showing someone.
func (bs *BoardServer) PoolTaken(all []Board) int {
	today, n := bs.today(), 0
	for _, b := range all {
		if b.Pool() && b.Showing(today) {
			n++
		}
	}
	return n
}

// publicBoard is a board as the game reads it: no note, no who.
type publicBoard struct {
	Text  string `json:"text"`
	Board string `json:"board"`
	Ink   string `json:"ink,omitempty"`
	Until string `json:"until"`
}

func (bs *BoardServer) publicList() ([]byte, error) {
	bs.mu.Lock()
	defer bs.mu.Unlock()
	today := bs.today()
	if bs.list != nil && bs.listOn == today && bs.now().Sub(bs.listAt) < boardListMaxAge {
		return bs.list, nil
	}
	all, err := bs.store.Boards()
	if err != nil {
		return nil, err
	}
	pool := []publicBoard{}
	spots := map[string]map[string]publicBoard{}
	for _, b := range all {
		if !b.Showing(today) {
			continue
		}
		p := publicBoard{Text: b.Text, Board: b.Board, Ink: b.Ink, Until: b.LastDay}
		if b.Pool() {
			pool = append(pool, p)
			continue
		}
		if spots[b.Track] == nil {
			spots[b.Track] = map[string]publicBoard{}
		}
		spots[b.Track][strconv.Itoa(b.N)] = p
	}
	list, err := json.Marshal(map[string]any{"pool": pool, "spots": spots})
	if err != nil {
		return nil, err
	}
	bs.list, bs.listAt, bs.listOn = list, bs.now(), today
	return list, nil
}

// changed drops the kept list, so a change shows at once.
func (bs *BoardServer) changed() {
	bs.mu.Lock()
	bs.list = nil
	bs.mu.Unlock()
}

func (bs *BoardServer) serveList(w http.ResponseWriter, r *http.Request) {
	list, err := bs.publicList()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "The boards couldn't be read"})
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=300")
	_, _ = w.Write(list)
}

func (bs *BoardServer) handle(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/boards", bs.serveList)
}
