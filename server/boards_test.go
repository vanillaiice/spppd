package main

import (
	"encoding/json"
	"net/http"
	"net/url"
	"strings"
	"testing"
	"time"
)

func boardServer(t *testing.T) (*BoardServer, *Store, *time.Time) {
	t.Helper()
	store := memoryStore(t)
	bs, err := NewBoardServer(store, func(string, ...any) {})
	if err != nil {
		t.Fatal(err)
	}
	clock := time.Date(2026, 12, 6, 12, 0, 0, 0, time.UTC)
	bs.now = func() time.Time { return clock }
	return bs, store, &clock
}

type boardList struct {
	Pool  []publicBoard                     `json:"pool"`
	Spots map[string]map[string]publicBoard `json:"spots"`
}

func listBoards(t *testing.T, bs *BoardServer) boardList {
	t.Helper()
	page := newStatusPage(NewRelay(nil), nil, nil, nil, bs)
	out := request(page, http.MethodGet, "/api/boards", nil, nil)
	if out.Code != http.StatusOK {
		t.Fatalf("status %d: %s", out.Code, out.Body)
	}
	var list boardList
	if err := json.Unmarshal(out.Body.Bytes(), &list); err != nil {
		t.Fatal(err)
	}
	return list
}

func TestBoardsKnowTheTracks(t *testing.T) {
	bs, _, _ := boardServer(t)
	if bs.places < 1 || len(bs.tracks) == 0 {
		t.Fatalf("places %d, tracks %d", bs.places, len(bs.tracks))
	}
	for _, tr := range bs.tracks {
		if tr.Boards < 15 {
			t.Fatalf("%s has %d boards in lapdata.json", tr.ID, tr.Boards)
		}
	}
}

func TestBoardsTakeOnlyWhatTheGameShows(t *testing.T) {
	bs, _, _ := boardServer(t)
	last := bs.byID["mirage"].Boards // the last board on MIRAGE, from lapdata.json
	bad := []BoardRequest{
		{Text: "", Board: "#FFFFFF", Months: 1},
		{Text: "A VERY LONG SUPPORTER", Board: "#FFFFFF", Months: 1},
		{Text: "ÉTÉ", Board: "#FFFFFF", Months: 1},
		{Text: "OK", Board: "red", Months: 1},
		{Text: "OK", Board: "#FFFFFF", Ink: "#FFF", Months: 1},
		{Text: "OK", Board: "#FFFFFF", Months: 0},
		{Text: "OK", Board: "#FFFFFF", Track: "nowhere", N: 1, Months: 1},
		{Text: "OK", Board: "#FFFFFF", Track: "mirage", N: 0, Months: 1},
		{Text: "OK", Board: "#FFFFFF", Track: "mirage", N: last + 1, Months: 1},
	}
	for _, req := range bad {
		if _, err := bs.Add(req, "admin"); err == nil {
			t.Errorf("took %+v", req)
		}
	}
	// Lower case is put in capitals, as the game would need.
	b, err := bs.Add(BoardRequest{Text: "kerb & co", Board: "#123abc", Track: "mirage", N: last, Months: 1}, "admin")
	if err != nil {
		t.Fatal(err)
	}
	if b.Text != "KERB & CO" || b.Board != "#123ABC" || b.LastDay != "2027-01-06" {
		t.Fatalf("%+v", b)
	}
}

func TestBoardsServeWhatsShowingWithoutNotes(t *testing.T) {
	bs, _, clock := boardServer(t)
	if _, err := bs.Add(BoardRequest{Text: "ALICE", Board: "#F5C518", Months: 1, Note: "alice@example.com"}, "admin"); err != nil {
		t.Fatal(err)
	}
	if _, err := bs.Add(BoardRequest{Text: "BOB", Board: "#141820", Ink: "#ffffff", Track: "touge", N: 3, Months: 2}, "admin"); err != nil {
		t.Fatal(err)
	}
	list := listBoards(t, bs)
	if len(list.Pool) != 1 || list.Pool[0].Text != "ALICE" || list.Pool[0].Until != "2027-01-06" {
		t.Fatalf("pool %+v", list.Pool)
	}
	if got := list.Spots["touge"]["3"]; got.Text != "BOB" || got.Ink != "#FFFFFF" || got.Until != "2027-02-06" {
		t.Fatalf("spots %+v", list.Spots)
	}
	page := newStatusPage(NewRelay(nil), nil, nil, nil, bs)
	if body := request(page, http.MethodGet, "/api/boards", nil, nil).Body.String(); strings.Contains(body, "example.com") {
		t.Fatal("the note is public")
	}
	// The last day still shows; the day after doesn't.
	*clock = time.Date(2027, 1, 6, 23, 0, 0, 0, time.UTC)
	if list := listBoards(t, bs); len(list.Pool) != 1 {
		t.Fatal("ALICE went before her last day was over")
	}
	*clock = time.Date(2027, 1, 7, 0, 30, 0, 0, time.UTC)
	if list := listBoards(t, bs); len(list.Pool) != 0 || list.Spots["touge"]["3"].Text != "BOB" {
		t.Fatalf("%+v", list)
	}
}

func TestBoardsAreNotSoldTwice(t *testing.T) {
	bs, _, clock := boardServer(t)
	if _, err := bs.Add(BoardRequest{Text: "FIRST", Board: "#FFFFFF", Track: "oasis", N: 5, Months: 1}, "admin"); err != nil {
		t.Fatal(err)
	}
	if _, err := bs.Add(BoardRequest{Text: "SECOND", Board: "#FFFFFF", Track: "oasis", N: 5, Months: 1}, "admin"); err == nil {
		t.Fatal("OASIS 5 sold twice")
	}
	for i := 0; i < bs.places; i++ {
		if _, err := bs.Add(BoardRequest{Text: "POOL", Board: "#FFFFFF", Months: 1}, "admin"); err != nil {
			t.Fatalf("place %d: %v", i+1, err)
		}
	}
	if _, err := bs.Add(BoardRequest{Text: "ONE TOO MANY", Board: "#FFFFFF", Months: 1}, "admin"); err == nil {
		t.Fatal("more supporters in the pool than it has places")
	}
	// Once the month is over, the board is free again.
	*clock = clock.AddDate(0, 1, 2)
	if _, err := bs.Add(BoardRequest{Text: "SECOND", Board: "#FFFFFF", Track: "oasis", N: 5, Months: 1}, "admin"); err != nil {
		t.Fatal(err)
	}
}

func TestBoardsExtendFromTheirLastDay(t *testing.T) {
	bs, store, clock := boardServer(t)
	b, err := bs.Add(BoardRequest{Text: "ALICE", Board: "#FFFFFF", Track: "boat", N: 2, Months: 1}, "admin")
	if err != nil {
		t.Fatal(err)
	}
	if !bs.Extend(b.ID, "admin") {
		t.Fatal("not extended")
	}
	if got, _ := store.Board(b.ID); got.LastDay != "2027-02-06" {
		t.Fatalf("last day %s", got.LastDay)
	}
	// Ended, then back: a month from today.
	*clock = time.Date(2027, 3, 1, 9, 0, 0, 0, time.UTC)
	if !bs.Extend(b.ID, "admin") {
		t.Fatal("not extended")
	}
	if got, _ := store.Board(b.ID); got.LastDay != "2027-04-01" {
		t.Fatalf("last day %s", got.LastDay)
	}
	// Ended while someone else took the board: it can't come back.
	*clock = time.Date(2027, 5, 1, 9, 0, 0, 0, time.UTC)
	if _, err := bs.Add(BoardRequest{Text: "BOB", Board: "#FFFFFF", Track: "boat", N: 2, Months: 1}, "admin"); err != nil {
		t.Fatal(err)
	}
	if bs.Extend(b.ID, "admin") {
		t.Fatal("BOAT 2 is BOB's now")
	}
	if !bs.Delete(b.ID, "admin") || bs.Delete(b.ID, "admin") {
		t.Fatal("delete")
	}
}

func TestDashboardAddsBoards(t *testing.T) {
	relay, _, _ := setup()
	store := memoryStore(t)
	if err := relay.AttachStore(store); err != nil {
		t.Fatal(err)
	}
	bs, err := NewBoardServer(store, relay.Note)
	if err != nil {
		t.Fatal(err)
	}
	page := newDashboard(relay, store, 30, nil, nil, nil, bs)
	headers := logIn(t, page, store, "admin")
	if body := request(page, http.MethodGet, "/", nil, headers).Body.String(); !strings.Contains(body, "Sponsor boards") {
		t.Fatal("no boards section")
	}
	out := request(page, http.MethodPost, "/boards/add", url.Values{
		"text": {"supra fund"}, "board": {"#e8202a"}, "ink": {"#ffffff"}, "track": {"mirage"}, "n": {"1"},
		"months": {"3"}, "note": {"paypal, discord: someone"},
	}, headers)
	body := out.Body.String()
	if out.Code != http.StatusOK || !strings.Contains(body, "SUPRA FUND") || !strings.Contains(body, "MIRAGE 1") ||
		!strings.Contains(body, "color: #FFFFFF") || !strings.Contains(body, "paypal, discord: someone") {
		t.Fatalf("status %d: %s", out.Code, body)
	}
	if out := request(page, http.MethodPost, "/boards/add", url.Values{
		"text": {"AGAIN"}, "board": {"#e8202a"}, "track": {"mirage"}, "n": {"1"}, "months": {"1"},
	}, headers); !strings.Contains(out.Body.String(), "couldn&#39;t be added") {
		t.Fatalf("sold twice: %s", out.Body)
	}
	// Black or white, as the game picks, when the box is ticked.
	out = request(page, http.MethodPost, "/boards/add", url.Values{
		"text": {"POOL"}, "board": {"#F5C518"}, "ink": {"#ff0000"}, "autoInk": {"on"}, "months": {"1"},
	}, headers)
	all, _ := store.Boards()
	if len(all) != 2 || all[0].Text != "POOL" || all[0].Ink != "" {
		t.Fatalf("%+v", all)
	}
	if !strings.Contains(out.Body.String(), "1 of 14 places") {
		t.Fatalf("%s", out.Body)
	}
	// Nobody logged out can.
	if out := request(page, http.MethodPost, "/boards/add", url.Values{"text": {"X"}}, remote()); out.Code == http.StatusOK {
		t.Fatal("added without a login")
	}
}
