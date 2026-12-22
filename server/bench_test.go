package main

import (
	"fmt"
	"net"
	"net/http/httptest"
	"testing"
	"time"
)

// The pieces of the relay that work under its one lock, or on a player's upload,
// timed alone. bench/ measures the whole relay under load; these say which piece
// a change came from. go test -run '^$' -bench . -benchmem

const benchSync = "sync|1|812|12034.5|-8841.2|1.234|612.3|-88.1|-0.120|6400|1.00|0.00|4|8|0.07|24360|0.000|40.600|1|61.234|40.600"

func benchRelay() *Relay {
	r := NewRelay(func([]byte, *net.UDPAddr) {})
	r.rate = 0
	r.maxPlayers = 1 << 20
	r.EnableAnalytics(make([]byte, 32))
	return r
}

func benchAddr(n int) *net.UDPAddr {
	return &net.UDPAddr{IP: net.IPv4(10, byte(n>>16), byte(n>>8), byte(n)).To4(), Port: 40000}
}

// benchRooms puts full rooms on a relay, racing, with every driver signed in.
func benchRooms(r *Relay, rooms int, kind string) {
	for i := range rooms {
		room := &Room{Code: fmt.Sprintf("BENCH%d", i), Proto: "5", Since: r.now(), Kind: kind,
			Race: MatchRace{Track: "mirage", Laps: 3, Time: "day"}}
		r.rooms[room.Code] = room
		for slot := 1; slot <= maxRoomPlayers; slot++ {
			n := i*maxRoomPlayers + slot
			account := &Account{ID: firstDriverID + n, Name: fmt.Sprintf("RACER%d", n), Rating: rankedStart}
			r.addAccount(account)
			client := r.seat(room, slot, benchAddr(n), fmt.Sprintf("token%d", n))
			client.Account = account
		}
		r.lock(room)
	}
}

func BenchmarkForward(b *testing.B) {
	for _, kind := range []string{"", rankedKind} {
		name := "hosted"
		if kind != "" {
			name = kind
		}
		b.Run(name, func(b *testing.B) {
			r := benchRelay()
			benchRooms(r, 25, kind)
			from, packet := benchAddr(1), []byte(benchSync)
			b.ReportAllocs()
			for b.Loop() {
				r.Handle(packet, from)
			}
		})
	}
}

func BenchmarkSweep(b *testing.B) {
	for _, rooms := range []int{2, 500} {
		b.Run(fmt.Sprintf("players=%d", rooms*4), func(b *testing.B) {
			r := benchRelay()
			benchRooms(r, rooms, "")
			now := time.Now()
			r.now = func() time.Time { return now }
			for _, c := range r.clients {
				c.LastSeen = now
			}
			b.ReportAllocs()
			for b.Loop() {
				r.Sweep(5*time.Second, time.Minute)
			}
		})
	}
}

func BenchmarkStatus(b *testing.B) {
	r := benchRelay()
	benchRooms(r, 500, "")
	b.ReportAllocs()
	for b.Loop() {
		r.Status()
	}
}

func BenchmarkSnapshot(b *testing.B) {
	r := benchRelay()
	benchRooms(r, 500, "")
	b.ReportAllocs()
	for b.Loop() {
		r.Snapshot()
	}
}

// BenchmarkLapBoards is the list of tracks on spppd.xyz/laps, with 500 drivers
// who each have a lap in three cars on every track.
func BenchmarkLapBoards(b *testing.B) {
	store, err := OpenStore("")
	if err != nil {
		b.Fatal(err)
	}
	defer store.Close()
	r := benchRelay()
	benchRooms(r, 125, "")
	ls, err := NewLapServer(r, store, func(string, ...any) {})
	if err != nil {
		b.Fatal(err)
	}
	id := 0
	for driver := range 500 {
		for _, track := range ls.data.Tracks {
			for c := range 3 {
				id++
				ls.keep(&Lap{ID: id, Driver: firstDriverID + 1 + driver, Track: track.ID, Hash: track.Hash,
					Car: ls.data.Cars[c].ID, Handling: "arcade", Gearbox: "auto", MS: 60000 + id*7%9000, Set: time.Unix(int64(id), 0)})
			}
		}
	}
	b.ReportAllocs()
	for b.Loop() {
		w := httptest.NewRecorder()
		ls.serveTracks(w, nil)
	}
}

func BenchmarkReadRaceLog(b *testing.B) {
	parts := []string{"#SPPPDLOG 1\nH {\"format\":1,\"profile\":\"lite\",\"shared\":true}\n"}
	for second := range 180 {
		text := ""
		for tick := range 80 {
			text += fmt.Sprintf("O %d,%d,%d.5,%d.25,1.%d,612.3\n", second*20+tick/4, tick%4, second*911%9000, tick*773%9000, tick*37%1000)
		}
		parts = append(parts, text)
	}
	body := makeRaceLog(append(parts, "E 3600 end {\"t\":180.5}\n")...)
	b.ReportAllocs()
	for b.Loop() {
		if _, seconds, err := readRaceLog(body); err != nil || seconds != 180.5 {
			b.Fatal(seconds, err)
		}
	}
}
