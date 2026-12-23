package main

import (
	"context"
	"net"
	"syscall"

	"golang.org/x/sys/unix"
)

// listenOn opens n sockets on one address. The kernel hands each game's packets to
// the same one every time, so they stay in order, and each socket has a reader of
// its own, so the relay can use more than one core.
func listenOn(addr *net.UDPAddr, n int) ([]*net.UDPConn, error) {
	// Sockets that share an address would share it with another relay too, and each
	// would get half the players. Opening it alone first says when it's taken.
	alone, err := net.ListenUDP("udp", addr)
	if err != nil {
		return nil, err
	}
	at := &net.UDPAddr{IP: addr.IP, Port: alone.LocalAddr().(*net.UDPAddr).Port, Zone: addr.Zone}
	alone.Close()

	config := net.ListenConfig{Control: func(_, _ string, raw syscall.RawConn) error {
		var failed error
		if err := raw.Control(func(fd uintptr) {
			failed = unix.SetsockoptInt(int(fd), unix.SOL_SOCKET, unix.SO_REUSEPORT, 1)
		}); err != nil {
			return err
		}
		return failed
	}}
	var conns []*net.UDPConn
	for range n {
		conn, err := config.ListenPacket(context.Background(), "udp", at.String())
		if err != nil {
			for _, open := range conns {
				open.Close()
			}
			return nil, err
		}
		conns = append(conns, conn.(*net.UDPConn))
	}
	return conns, nil
}
