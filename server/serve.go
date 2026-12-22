package main

import (
	"errors"
	"log"
	"net"
	"time"
)

const (
	maxSockets = 4 // past this the bench shows more CPU and nothing for it
	// What the kernel may hold for a socket while the relay is busy or the server
	// stalls. Linux gives no more than net.core.rmem_max allows.
	socketBuffer = 2 << 20
)

// outbox is a packet on its way to the rest of a room. Handling a packet fills it
// under the lock, and it's sent after, because sending takes far longer than
// everything else the relay does. Each reader reuses its own.
type outbox struct {
	packet []byte
	to     []*net.UDPAddr
}

func (o *outbox) flush(send Sender) {
	for _, addr := range o.to {
		send(o.packet, addr)
	}
	o.to = o.to[:0]
}

// sender sends from one of the relay's sockets. They share an address, so games
// can't tell which one a packet came from.
func sender(conn *net.UDPConn) Sender {
	return func(data []byte, to *net.UDPAddr) {
		if _, err := conn.WriteToUDP(data, to); err != nil && !errors.Is(err, net.ErrClosed) {
			log.Printf("[SEND] %v: %v", to, err)
		}
	}
}

// serve handles the packets that arrive on one socket, until it closes.
func (r *Relay) serve(conn *net.UDPConn) {
	send := sender(conn)
	var out outbox
	// One byte over the limit, so an oversized packet is seen rather than cut.
	buffer := make([]byte, maxPacketBytes+1)
	for {
		n, remote, err := conn.ReadFromUDP(buffer)
		if errors.Is(err, net.ErrClosed) {
			return
		}
		if err != nil {
			log.Printf("[READ] %v", err)
			time.Sleep(10 * time.Millisecond) // don't spin on an error that stays
			continue
		}
		if n == 0 {
			continue
		}
		r.handle(buffer[:n], remote, &out)
		out.flush(send)
	}
}
