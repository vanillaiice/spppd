//go:build !linux

package main

import "net"

// listenOn opens one socket: sharing an address between several, as on Linux,
// isn't the same everywhere.
func listenOn(addr *net.UDPAddr, _ int) ([]*net.UDPConn, error) {
	conn, err := net.ListenUDP("udp", addr)
	if err != nil {
		return nil, err
	}
	return []*net.UDPConn{conn}, nil
}
