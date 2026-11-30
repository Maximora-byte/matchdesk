package main

import (
	"context"
	"encoding/xml"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"sync"
)

var (
	tailnetRange = netip.MustParsePrefix("100.64.0.0/10")
	tcpPorts     = [...]uint16{47984, 47989, 48010}
	udpPorts     = [...]uint16{47998, 47999, 48000, 48002, 48010}
)

const serverInfoPort = 47989

func parsePeer(peer string) (netip.Addr, error) {
	addr, err := netip.ParseAddr(peer)
	if err != nil || !tailnetRange.Contains(addr) {
		return netip.Addr{}, errors.New("enter a numeric Tailscale IPv4 address in 100.64.0.0/10")
	}
	return addr, nil
}

func probeSunshine(ctx context.Context, proxy socksProxy, peer netip.Addr) error {
	addr := netip.AddrPortFrom(peer, serverInfoPort)
	transport := &http.Transport{
		DisableKeepAlives:      true,
		MaxResponseHeaderBytes: 8 << 10,
		DialContext: func(ctx context.Context, network, address string) (net.Conn, error) {
			if network != "tcp" || address != addr.String() {
				return nil, errors.New("unexpected serverinfo destination")
			}
			conn, _, err := proxy.request(ctx, socksConnect, addr, peer)
			if err != nil {
				return nil, err
			}
			return conn, nil
		},
	}
	client := &http.Client{
		Transport: transport,
		Timeout:   socksTimeout,
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://"+addr.String()+"/serverinfo", nil)
	if err != nil {
		return err
	}
	response, err := client.Do(request)
	if err != nil {
		return fmt.Errorf("Sunshine serverinfo: %w", err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("Sunshine serverinfo returned HTTP %d", response.StatusCode)
	}
	const maxServerInfoBytes = 64 << 10
	body, err := io.ReadAll(io.LimitReader(response.Body, maxServerInfoBytes+1))
	if err != nil {
		return fmt.Errorf("read Sunshine serverinfo: %w", err)
	}
	var info struct {
		XMLName    xml.Name `xml:"root"`
		StatusCode int      `xml:"status_code,attr"`
		UniqueID   string   `xml:"uniqueid"`
		AppVersion string   `xml:"appversion"`
	}
	if len(body) > maxServerInfoBytes || xml.Unmarshal(body, &info) != nil ||
		info.StatusCode != http.StatusOK || info.UniqueID == "" || info.AppVersion == "" {
		return errors.New("invalid Sunshine serverinfo response")
	}
	return nil
}

type bridge struct {
	ctx    context.Context
	cancel context.CancelFunc
	proxy  socksProxy
	tcp    []*net.TCPListener
	udp    []*net.UDPConn
	group  sync.WaitGroup
}

func startBridge(ctx context.Context, proxy socksProxy, peer netip.Addr) (*bridge, error) {
	ctx, cancel := context.WithCancel(ctx)
	b := &bridge{ctx: ctx, cancel: cancel, proxy: proxy}
	for _, port := range tcpPorts {
		addr := netip.AddrPortFrom(loopback, port)
		listener, err := net.ListenTCP("tcp4", net.TCPAddrFromAddrPort(addr))
		if err != nil {
			b.close()
			return nil, fmt.Errorf("bind TCP %s: %w", addr, err)
		}
		b.tcp = append(b.tcp, listener)
	}
	for _, port := range udpPorts {
		addr := netip.AddrPortFrom(loopback, port)
		listener, err := net.ListenUDP("udp4", net.UDPAddrFromAddrPort(addr))
		if err != nil {
			b.close()
			return nil, fmt.Errorf("bind UDP %s: %w", addr, err)
		}
		b.udp = append(b.udp, listener)
	}
	for i, listener := range b.tcp {
		b.group.Go(func() { b.forwardTCP(listener, netip.AddrPortFrom(peer, tcpPorts[i])) })
	}
	for i, listener := range b.udp {
		b.group.Go(func() { b.forwardUDP(listener, netip.AddrPortFrom(peer, udpPorts[i])) })
	}
	return b, nil
}

func (b *bridge) close() {
	b.cancel()
	for _, listener := range b.tcp {
		_ = listener.Close()
	}
	for _, listener := range b.udp {
		_ = listener.Close()
	}
	b.group.Wait()
}

func (b *bridge) forwardTCP(listener *net.TCPListener, target netip.AddrPort) {
	for {
		incoming, err := listener.AcceptTCP()
		if err != nil {
			return
		}
		b.group.Go(func() {
			defer incoming.Close()
			outgoing, _, err := b.proxy.request(b.ctx, socksConnect, target, target.Addr())
			if err != nil {
				return
			}
			defer outgoing.Close()
			stop := context.AfterFunc(b.ctx, func() {
				_ = incoming.Close()
				_ = outgoing.Close()
			})
			defer stop()

			copied := make(chan error, 2)
			go func() { copied <- copyTCP(outgoing, incoming) }()
			go func() { copied <- copyTCP(incoming, outgoing) }()
			if err := <-copied; err != nil {
				_ = incoming.Close()
				_ = outgoing.Close()
			}
			<-copied
		})
	}
}

func copyTCP(dst, src *net.TCPConn) error {
	if _, err := io.Copy(dst, src); err != nil {
		return err
	}
	return dst.CloseWrite()
}

type udpFlow struct {
	control *net.TCPConn
	packets *net.UDPConn
	relay   netip.AddrPort
	done    chan struct{}
}

func (f *udpFlow) close() {
	_ = f.control.Close()
	_ = f.packets.Close()
}

func (b *bridge) forwardUDP(listener *net.UDPConn, target netip.AddrPort) {
	flows := make(map[netip.AddrPort]*udpFlow)
	defer func() {
		for _, flow := range flows {
			flow.close()
		}
	}()
	header := socksIPv4Header([3]byte{}, target)
	// Read full packets so oversize datagrams can be rejected before forwarding.
	var packet [socksUDPHeader + 64<<10]byte
	copy(packet[:], header[:])
	for {
		n, src, err := listener.ReadFromUDPAddrPort(packet[socksUDPHeader:])
		if err != nil {
			return
		}
		if n > maxUDPPayload {
			continue
		}
		flow := flows[src]
		if flow != nil {
			select {
			case <-flow.done:
				delete(flows, src)
				flow = nil
			default:
			}
		}
		if flow == nil {
			for endpoint, previous := range flows {
				select {
				case <-previous.done:
					delete(flows, endpoint)
				default:
				}
			}
			// Each Moonlight media socket gets a distinct SOCKS association.
			const maxEndpointsPerPort = 8
			if len(flows) >= maxEndpointsPerPort {
				continue
			}
			flow, err = b.openUDPFlow(listener, src, target)
			if err != nil {
				continue
			}
			flows[src] = flow
		}
		if _, err := flow.packets.WriteToUDPAddrPort(packet[:socksUDPHeader+n], flow.relay); err != nil {
			flow.close()
			delete(flows, src)
		}
	}
}

func (b *bridge) openUDPFlow(listener *net.UDPConn, source, target netip.AddrPort) (*udpFlow, error) {
	packets, err := net.ListenUDP("udp4", net.UDPAddrFromAddrPort(netip.AddrPortFrom(loopback, 0)))
	if err != nil {
		return nil, err
	}
	// The relay endpoint is assigned in the SOCKS reply, so bind the sending
	// endpoint first and include it in UDP ASSOCIATE.
	local := netip.AddrPortFrom(loopback, uint16(packets.LocalAddr().(*net.UDPAddr).Port))
	control, relay, err := b.proxy.request(b.ctx, socksUDPAssociate, local, target.Addr())
	if err != nil {
		_ = packets.Close()
		return nil, err
	}
	if relay.Addr() != loopback || relay.Port() == 0 {
		_ = packets.Close()
		_ = control.Close()
		return nil, errors.New("SOCKS5 UDP relay is outside IPv4 loopback")
	}
	flow := &udpFlow{control: control, packets: packets, relay: relay, done: make(chan struct{})}
	b.group.Go(func() {
		defer flow.close()
		_, _ = io.Copy(io.Discard, control)
	})
	b.group.Go(func() {
		defer close(flow.done)
		defer flow.close()
		flow.receive(listener, source, target)
	})
	return flow, nil
}

func (f *udpFlow) receive(listener *net.UDPConn, source, target netip.AddrPort) {
	var packet [64 << 10]byte
	expected := socksIPv4Header([3]byte{}, target)
	for {
		n, from, err := f.packets.ReadFromUDPAddrPort(packet[:])
		if err != nil {
			return
		}
		if from != f.relay || n < socksUDPHeader || n-socksUDPHeader > maxUDPPayload || [socksUDPHeader]byte(packet[:socksUDPHeader]) != expected {
			continue
		}
		if _, err := listener.WriteToUDPAddrPort(packet[socksUDPHeader:n], source); err != nil {
			return
		}
	}
}
