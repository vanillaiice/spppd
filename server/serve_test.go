package main

import (
	"bytes"
	"fmt"
	"net"
	"runtime"
	"testing"
	"time"
)

func loopback(t *testing.T, n int) []*net.UDPConn {
	t.Helper()
	conns, err := listenOn(&net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)}, n)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		for _, conn := range conns {
			conn.Close()
		}
	})
	return conns
}

func TestEverySocketServesTheSameRelay(t *testing.T) {
	conns := loopback(t, 4)
	relay := NewRelay(sender(conns[0]))
	for _, conn := range conns {
		go relay.serve(conn)
	}
	// Enough games that they can't all land on one socket.
	var games []*net.UDPConn
	for i := range 16 {
		game, err := net.DialUDP("udp", nil, conns[0].LocalAddr().(*net.UDPAddr))
		if err != nil {
			t.Fatal(err)
		}
		defer game.Close()
		games = append(games, game)
		intent := "join"
		if i%4 == 0 {
			intent = "host"
		}
		fmt.Fprintf(game, "event|%s|2|ROOM%d", intent, i/4)
		waitFor(t, game, "event|room|")
	}
	for i, game := range games {
		const count = 50
		for n := range count {
			fmt.Fprintf(game, "sync|%d", n)
		}
		to := games[i/4*4+(i+1)%4]
		for n := range count {
			// In the order they were sent.
			want := fmt.Sprintf("%d|sync|%d", i%4+1, n)
			if got := waitFor(t, to, fmt.Sprintf("%d|sync|", i%4+1)); got != want {
				t.Fatalf("game %d: got %q, want %q", i, got, want)
			}
		}
	}
}

// waitFor is the next packet a game gets that starts with prefix.
func waitFor(t *testing.T, game *net.UDPConn, prefix string) string {
	t.Helper()
	buffer := make([]byte, 2048)
	_ = game.SetReadDeadline(time.Now().Add(5 * time.Second))
	for {
		n, err := game.Read(buffer)
		if err != nil {
			t.Fatalf("waiting for %q: %v", prefix, err)
		}
		if bytes.HasPrefix(buffer[:n], []byte(prefix)) {
			return string(buffer[:n])
		}
	}
}

func TestASecondRelayCantShareThePort(t *testing.T) {
	conns := loopback(t, 2)
	if more, err := listenOn(conns[0].LocalAddr().(*net.UDPAddr), 2); err == nil {
		for _, conn := range more {
			conn.Close()
		}
		t.Fatal("two relays on one port would each get half the players")
	}
}

func TestForwardingDoesntHoldTheLock(t *testing.T) {
	relay, _, _ := setup()
	pair(relay)
	sent := 0
	relay.raw = func(data []byte, to *net.UDPAddr) {
		sent++
		if !relay.mu.TryLock() {
			t.Fatal("the relay was locked while it sent a packet on")
		}
		relay.mu.Unlock()
	}
	before := relay.Snapshot().Total
	relay.Handle([]byte("sync|1"), addr(1))
	if sent != 1 {
		t.Fatalf("sent %d", sent)
	}
	if out := relay.Snapshot().Total.minus(before); out.PacketsOut != 1 || out.BytesOut != uint64(len("1|sync|1")) {
		t.Fatalf("counted %+v", out)
	}
}

func TestAFullAddressIsWithinTheRate(t *testing.T) {
	relay, _, now := setup()
	for i := range maxPerIP {
		if i%4 == 0 {
			host(relay, fmt.Sprintf("LAN%d", i/4), i+1)
		} else {
			join(relay, fmt.Sprintf("LAN%d", i/4), i+1)
		}
	}
	if len(relay.clients) != maxPerIP {
		t.Fatalf("%d seated", len(relay.clients))
	}
	// 30 packets a second from every game, for half a minute.
	for range 30 * 30 {
		*now = now.Add(time.Second / 30)
		for i := range maxPerIP {
			relay.Handle([]byte("sync|1"), addr(i+1))
		}
	}
	if relay.dropped != 0 {
		t.Fatalf("dropped %d packets from a full address", relay.dropped)
	}
}

func TestUnchangedRoomsAreSavedTheSame(t *testing.T) {
	relay, sent, _ := setup()
	for i := range 8 {
		enter(t, relay, sent, "host", fmt.Sprintf("ROOM%d", i), "", addr(i+1))
	}
	first := fmt.Sprint(relay.saveRooms())
	for range 20 {
		if again := fmt.Sprint(relay.saveRooms()); again != first {
			t.Fatalf("the same rooms read differently:\n%s\n%s", first, again)
		}
	}
}

func TestUnpackingALogTakesLittleMemory(t *testing.T) {
	line := []byte("O 1,1,0,0,0,0\n")
	big := string(bytes.Repeat(line, (6<<20)/len(line)))
	parts := []string{"#SPPPDLOG 1\nH {\"format\":1}\n"}
	for range 10 {
		parts = append(parts, big)
	}
	body := makeRaceLog(append(parts, "E 9 end {\"t\":95.5}\n")...)
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	_, seconds, err := readRaceLog(body)
	runtime.ReadMemStats(&after)
	if err != nil || seconds != 95.5 {
		t.Fatal(seconds, err)
	}
	if used := after.TotalAlloc - before.TotalAlloc; used > 4<<20 {
		t.Fatalf("a %d kB upload took %d MB to read", len(body)>>10, used>>20)
	}
}

func TestPairsAreForgottenAfterADay(t *testing.T) {
	relay, sent, now := rankedSetup()
	relay.pairs[[2]int{1, 2}] = []time.Time{now.Add(-pairWindow)}
	relay.pairs[[2]int{1, 3}] = []time.Time{now.Add(-time.Hour)}
	twoInARankedRoom(t, relay, sent)
	var room *Room
	for _, room = range relay.rooms {
	}
	relay.lock(room)
	room.Ranked.Seats[0].Finish = 60
	relay.decide(room)
	if room.Ranked.Void != "" {
		t.Fatalf("not rated: %s", room.Ranked.Void)
	}
	if relay.pairs[[2]int{1, 2}] != nil || relay.pairs[[2]int{1, 3}] == nil || len(relay.pairs) != 2 {
		t.Fatalf("kept %v", relay.pairs)
	}
}
