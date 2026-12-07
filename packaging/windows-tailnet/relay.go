package main

import (
	"context"
	"fmt"
	"io"
	"net"
	"net/netip"
	"sync"
	"time"
)

var (
	gameStreamTCP = [...]uint16{47984, 47989, 48010}
	gameStreamUDP = [...]uint16{47998, 47999, 48000}
	loopback      = netip.MustParseAddr("127.0.0.1")
)

const (
	tcpDialTimeout = 3 * time.Second
	udpIdleTimeout = time.Minute
	maxTCPFlows    = 64
	maxUDPFlows    = 64
	maxUDPPacket   = 65507
)

type streamNode interface {
	Listen(network, addr string) (net.Listener, error)
	ListenPacket(network, addr string) (net.PacketConn, error)
}

type tcpRelay struct {
	listener net.Listener
	target   string
}

type udpRelay struct {
	listener net.PacketConn
	target   netip.AddrPort
}

type relays struct {
	cancel context.CancelFunc
	tcp    []tcpRelay
	udp    []udpRelay
	done   sync.WaitGroup
	failed chan error
}

func startRelays(ctx context.Context, node streamNode, ip netip.Addr) (*relays, error) {
	ctx, cancel := context.WithCancel(ctx)
	set := &relays{cancel: cancel, failed: make(chan error, 1)}
	for _, port := range gameStreamTCP {
		address := netip.AddrPortFrom(ip, port)
		listener, err := node.Listen("tcp4", address.String())
		if err != nil {
			set.close()
			return nil, fmt.Errorf("listen GameStream TCP %d: %w", port, err)
		}
		set.tcp = append(set.tcp, tcpRelay{listener, netip.AddrPortFrom(loopback, port).String()})
	}
	for _, port := range gameStreamUDP {
		address := netip.AddrPortFrom(ip, port)
		listener, err := node.ListenPacket("udp4", address.String())
		if err != nil {
			set.close()
			return nil, fmt.Errorf("listen GameStream UDP %d: %w", port, err)
		}
		set.udp = append(set.udp, udpRelay{listener, netip.AddrPortFrom(loopback, port)})
	}
	for _, relay := range set.tcp {
		set.done.Go(func() { set.report(relay.forward(ctx)) })
	}
	for _, relay := range set.udp {
		set.done.Go(func() { set.report(relay.forward(ctx)) })
	}
	return set, nil
}

func (s *relays) report(err error) {
	select {
	case s.failed <- err:
	default:
	}
}

func (s *relays) close() {
	s.cancel()
	for _, relay := range s.tcp {
		_ = relay.listener.Close()
	}
	for _, relay := range s.udp {
		_ = relay.listener.Close()
	}
	s.done.Wait()
}

func (r tcpRelay) forward(ctx context.Context) error {
	ctx, cancel := context.WithCancel(ctx)
	capacity := make(chan struct{}, maxTCPFlows)
	var connections sync.WaitGroup
	defer connections.Wait()
	defer cancel()
	for {
		incoming, err := r.listener.Accept()
		if err != nil {
			return err
		}
		select {
		case capacity <- struct{}{}:
			connections.Go(func() {
				defer func() { <-capacity }()
				r.forwardOne(ctx, incoming)
			})
		default:
			_ = incoming.Close()
		}
	}
}

func (r tcpRelay) forwardOne(ctx context.Context, incoming net.Conn) {
	defer incoming.Close()
	dialer := net.Dialer{Timeout: tcpDialTimeout}
	outgoing, err := dialer.DialContext(ctx, "tcp4", r.target)
	if err != nil {
		return
	}
	defer outgoing.Close()
	stop := context.AfterFunc(ctx, func() {
		_ = incoming.Close()
		_ = outgoing.Close()
	})
	defer stop()

	upstream := make(chan struct{})
	go func() {
		defer close(upstream)
		copyStream(outgoing, incoming)
	}()
	copyStream(incoming, outgoing)
	<-upstream
}

func copyStream(dst, src net.Conn) {
	if _, err := io.Copy(dst, src); err == nil {
		if stream, ok := dst.(interface{ CloseWrite() error }); ok {
			if stream.CloseWrite() == nil {
				return
			}
		}
	}
	_ = src.Close()
	_ = dst.Close()
}

type udpFlow struct {
	socket *net.UDPConn
	done   chan struct{}
}

func (r udpRelay) forward(ctx context.Context) error {
	flows := make(map[string]udpFlow)
	var replies sync.WaitGroup
	defer func() {
		for _, flow := range flows {
			_ = flow.socket.Close()
		}
		replies.Wait()
	}()

	var packet [maxUDPPacket]byte
	for {
		n, peer, err := r.listener.ReadFrom(packet[:])
		if err != nil {
			return err
		}
		if ctx.Err() != nil {
			return ctx.Err()
		}
		key := peer.String()
		flow, found := flows[key]
		if found && flow.finished() {
			delete(flows, key)
			found = false
		}
		if !found {
			if len(flows) == maxUDPFlows {
				for key, flow := range flows {
					if flow.finished() {
						delete(flows, key)
					}
				}
			}
			if len(flows) == maxUDPFlows {
				continue
			}
			socket, err := net.DialUDP("udp4", nil, net.UDPAddrFromAddrPort(r.target))
			if err != nil {
				continue
			}
			flow = udpFlow{socket: socket, done: make(chan struct{})}
			flows[key] = flow
			replies.Go(func() {
				defer close(flow.done)
				defer flow.socket.Close()
				r.reply(flow.socket, peer)
			})
		}
		if err := flow.socket.SetDeadline(time.Now().Add(udpIdleTimeout)); err == nil {
			if _, err := flow.socket.Write(packet[:n]); err == nil {
				continue
			}
		}
		_ = flow.socket.Close()
		delete(flows, key)
	}
}

func (f udpFlow) finished() bool {
	select {
	case <-f.done:
		return true
	default:
		return false
	}
}

func (r udpRelay) reply(socket *net.UDPConn, peer net.Addr) {
	var packet [maxUDPPacket]byte
	for {
		if err := socket.SetReadDeadline(time.Now().Add(udpIdleTimeout)); err != nil {
			return
		}
		n, err := socket.Read(packet[:])
		if err != nil {
			return
		}
		if _, err := r.listener.WriteTo(packet[:n], peer); err != nil {
			return
		}
	}
}
