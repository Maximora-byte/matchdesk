package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"net/netip"
	"time"
)

const (
	socksConnect      = 1
	socksUDPAssociate = 3
	socksIPv4         = 1
	socksUDPHeader    = 10
	socksTimeout      = 4 * time.Second
	// tsnet v1.104.1 reads the encapsulated datagram into an 8192-byte buffer.
	maxUDPPayload = 8192 - socksUDPHeader
)

var loopback = netip.AddrFrom4([4]byte{127, 0, 0, 1})

type socksProxy struct {
	addr      string
	password  string
	checkPeer func(context.Context, netip.Addr) error
}

func (p socksProxy) request(ctx context.Context, cmd byte, addr netip.AddrPort, peer netip.Addr) (*net.TCPConn, netip.AddrPort, error) {
	var noAddr netip.AddrPort
	if len(p.password) == 0 || len(p.password) > 255 {
		return nil, noAddr, errors.New("invalid SOCKS5 credentials")
	}
	ctx, cancel := context.WithTimeout(ctx, socksTimeout)
	defer cancel()
	if p.checkPeer != nil {
		if err := p.checkPeer(ctx, peer); err != nil {
			return nil, noAddr, err
		}
	}
	conn, err := (&net.Dialer{}).DialContext(ctx, "tcp4", p.addr)
	if err != nil {
		return nil, noAddr, err
	}
	tcp := conn.(*net.TCPConn)
	stop := context.AfterFunc(ctx, func() { _ = tcp.Close() })
	ready := false
	defer func() {
		stop()
		if !ready {
			_ = tcp.Close()
		}
	}()
	deadline, _ := ctx.Deadline()
	if err := tcp.SetDeadline(deadline); err != nil {
		return nil, noAddr, err
	}
	if err := exchange(tcp, []byte{5, 1, 2}, []byte{5, 2}); err != nil {
		return nil, noAddr, fmt.Errorf("SOCKS5 method selection: %w", err)
	}
	user := "tsnet"
	auth := []byte{1, byte(len(user))}
	auth = append(auth, user...)
	auth = append(auth, byte(len(p.password)))
	auth = append(auth, p.password...)
	if err := exchange(tcp, auth, []byte{1, 0}); err != nil {
		return nil, noAddr, fmt.Errorf("SOCKS5 authentication: %w", err)
	}
	request := socksIPv4Header([3]byte{5, cmd, 0}, addr)
	if _, err := tcp.Write(request[:]); err != nil {
		return nil, noAddr, err
	}
	var reply [4]byte
	if _, err := io.ReadFull(tcp, reply[:]); err != nil {
		return nil, noAddr, err
	}
	if reply[0] != 5 || reply[2] != 0 || reply[1] != 0 {
		return nil, noAddr, fmt.Errorf("SOCKS5 request failed with reply %d", reply[1])
	}
	bound, err := readBoundAddress(tcp, reply[3])
	if err != nil {
		return nil, noAddr, err
	}
	if !stop() {
		return nil, noAddr, ctx.Err()
	}
	if err := tcp.SetDeadline(time.Time{}); err != nil {
		return nil, noAddr, err
	}
	ready = true
	return tcp, bound, nil
}

func exchange(conn net.Conn, request, expected []byte) error {
	if _, err := conn.Write(request); err != nil {
		return err
	}
	var reply [2]byte
	if _, err := io.ReadFull(conn, reply[:]); err != nil {
		return err
	}
	if !bytes.Equal(reply[:], expected) {
		return errors.New("proxy rejected request")
	}
	return nil
}

func readBoundAddress(r io.Reader, family byte) (netip.AddrPort, error) {
	var n int
	switch family {
	case socksIPv4:
		n = 4
	case 4:
		n = 16
	case 3:
		var length [1]byte
		if _, err := io.ReadFull(r, length[:]); err != nil {
			return netip.AddrPort{}, err
		}
		n = int(length[0])
	default:
		return netip.AddrPort{}, errors.New("unexpected SOCKS5 address type")
	}
	var addressAndPort [257]byte
	if _, err := io.ReadFull(r, addressAndPort[:n+2]); err != nil {
		return netip.AddrPort{}, err
	}
	if family != socksIPv4 {
		return netip.AddrPort{}, nil
	}
	return decodeIPv4AddrPort(addressAndPort[:6]), nil
}

func socksIPv4Header(prefix [3]byte, addr netip.AddrPort) [socksUDPHeader]byte {
	header := [socksUDPHeader]byte{prefix[0], prefix[1], prefix[2], socksIPv4}
	ip := addr.Addr().As4()
	copy(header[4:8], ip[:])
	binary.BigEndian.PutUint16(header[8:10], addr.Port())
	return header
}

func decodeIPv4AddrPort(addr []byte) netip.AddrPort {
	return netip.AddrPortFrom(netip.AddrFrom4([4]byte(addr[:4])), binary.BigEndian.Uint16(addr[4:6]))
}
