package main

import (
	"bytes"
	"errors"
	"fmt"
	"math/rand/v2"
	"net"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// What a game sends in a race: its car 20 times a second (race_manager.lua), its
// look twice, and its hello, with a ping from all but the leader, four times.
const (
	turns     = 20
	helloEach = 5  // turns
	lookEach  = 10 // turns
)

var clockStart = time.Now()

func clock() int64 { return int64(time.Since(clockStart)) }

// driver is one game on the relay.
type driver struct {
	conn  *net.UDPConn
	slot  int
	from  int64 // only updates sent between these count
	until int64

	sent    int // cars sent in that time
	packets int // everything sent in that time
	lags    []float32
}

// address gives driver n an address of its own, or everyone the same.
func address(n int, oneIP bool) net.IP {
	if oneIP {
		return net.IPv4(127, 1, 0, 1)
	}
	return net.IPv4(127, byte(2+n>>16), byte(n>>8), byte(n))
}

func dial(relay *net.UDPAddr, ip net.IP) (*driver, error) {
	conn, err := net.DialUDP("udp4", &net.UDPAddr{IP: ip}, relay)
	if err != nil {
		return nil, err
	}
	_ = conn.SetReadBuffer(1 << 20) // so nothing is lost on the bench's side
	return &driver{conn: conn}, nil
}

// seat gets a driver into a room as a protocol 5 game does: ask, get a cookie,
// ask again with it.
func (d *driver) seat(intent, code string) error {
	cookie := ""
	buf := make([]byte, 2048)
	for range 20 {
		ask := fmt.Sprintf("event|%s|5|%s|%s||4|||", intent, code, cookie)
		if len(ask) < 64 {
			ask += strings.Repeat(".", 64-len(ask))
		}
		if _, err := d.conn.Write([]byte(ask)); err != nil {
			return err
		}
		_ = d.conn.SetReadDeadline(time.Now().Add(time.Second))
		for {
			n, err := d.conn.Read(buf)
			if err != nil {
				break
			}
			parts := strings.Split(string(buf[:n]), "|")
			if len(parts) < 3 || parts[0] != "event" {
				continue
			}
			switch parts[1] {
			case "cookie":
				cookie = parts[2]
			case "room":
				d.slot, _ = strconv.Atoi(parts[2])
				_ = d.conn.SetReadDeadline(time.Time{})
				return nil
			case "error":
				return errors.New(parts[2])
			default:
				continue
			}
			break
		}
	}
	return errors.New("the relay doesn't answer")
}

var stampMark = []byte("|T")

// listen files how late every other car's update arrives, until the socket closes.
func (d *driver) listen(done *sync.WaitGroup) {
	defer done.Done()
	buf := make([]byte, 4096)
	for {
		n, err := d.conn.Read(buf)
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return
			}
			continue // the relay is gone: nothing listens on its port
		}
		at := clock()
		packet := buf[:n]
		if n < 8 || !bytes.HasPrefix(packet[1:], []byte("|sync|")) {
			continue
		}
		i := bytes.LastIndex(packet, stampMark)
		if i < 0 {
			continue
		}
		stamp, err := strconv.ParseInt(string(packet[i+2:]), 10, 64)
		if err == nil && stamp >= d.from && stamp < d.until {
			d.lags = append(d.lags, float32(at-stamp)/1e6)
		}
	}
}

// drive sends what a game does until stop. Drivers start out of step.
func (d *driver) drive(stop <-chan struct{}, done *sync.WaitGroup) {
	defer done.Done()
	const step = time.Second / turns
	next := time.Now().Add(time.Duration(rand.Int64N(int64(step))))
	timer := time.NewTimer(time.Until(next))
	defer timer.Stop()
	offset := rand.IntN(lookEach)
	send := func(packet []byte, at int64) {
		_, _ = d.conn.Write(packet)
		if at >= d.from && at < d.until {
			d.packets++
		}
	}
	var packet []byte
	for turn := 0; ; turn++ {
		select {
		case <-stop:
			return
		case <-timer.C:
		}
		at := clock()
		t := float64(turn) / turns
		packet = fmt.Appendf(packet[:0],
			"sync|1|%d|%.1f|%.1f|%.3f|%.1f|%.1f|%.3f|%d|%.2f|%.2f|%d|%d|%.2f|%.0f|%.3f|%.3f|%d|%.3f|%.3f|T%d",
			turn, 12034.5+t*600, -8841.2-t*90, 1.234, 612.3, -88.1, -0.12, 6400, 1.0, 0.0, 4, 8, 0.07, t*600, 0.0, t, 1, 61.234, t, at)
		send(packet, at)
		if at >= d.from && at < d.until {
			d.sent++
		}
		if (turn+offset)%lookEach == 0 {
			send([]byte("look|1|0|0|0|0.00"), at)
		}
		if (turn+offset)%helloEach == 0 {
			send([]byte("hello|wedge|3|1|1|0|4|arcade|auto|daefb8b0870c2498:3:day"), at)
			if d.slot != 1 {
				send(fmt.Appendf(nil, "ping|%.4f", t), at)
			}
		}
		next = next.Add(step)
		timer.Reset(time.Until(next))
	}
}

// field is every driver of a scenario, seated in rooms of four that are racing.
type field struct {
	drivers []*driver
	wait    sync.WaitGroup // the listeners
}

func (f *field) close() {
	for _, d := range f.drivers {
		d.conn.Close()
	}
	f.wait.Wait()
}

func seatField(relay *net.UDPAddr, l load) (*field, error) {
	f := &field{}
	for i := range l.rooms * 4 {
		d, err := dial(relay, address(i+1, l.oneIP))
		if err != nil {
			f.close()
			return nil, err
		}
		f.drivers = append(f.drivers, d)
	}
	var seating sync.WaitGroup
	var failed atomic.Pointer[error]
	line := make(chan int)
	for range min(16, l.rooms) {
		seating.Go(func() {
			for room := range line {
				code := fmt.Sprintf("BENCH%d", room)
				for i, d := range f.drivers[room*4 : room*4+4] {
					intent := "join"
					if i == 0 {
						intent = "host"
					}
					if err := d.seat(intent, code); err != nil {
						err = fmt.Errorf("seating driver %d of room %d: %w", i+1, room, err)
						failed.Store(&err)
						return
					}
				}
				_, _ = f.drivers[room*4].conn.Write([]byte("event|lock|"))
			}
		})
	}
	for room := range l.rooms {
		if failed.Load() != nil {
			break
		}
		line <- room
	}
	close(line)
	seating.Wait()
	if err := failed.Load(); err != nil {
		f.close()
		return nil, *err
	}
	return f, nil
}
