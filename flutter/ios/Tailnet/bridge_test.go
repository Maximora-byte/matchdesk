package main

import (
	"bytes"
	"context"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"sync/atomic"
	"testing"
	"time"

	"tailscale.com/client/local"
	"tailscale.com/net/socks5"
)

var testPeer = netip.MustParseAddr("100.64.0.8")

func fixtureProxy(t *testing.T, dial func(context.Context, string, string) (net.Conn, error)) socksProxy {
	t.Helper()
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = listener.Close() })
	proxy := socksProxy{addr: listener.Addr().String(), password: "test-secret"}
	server := &socks5.Server{Username: "tsnet", Password: proxy.password, Dialer: dial, Logf: t.Logf}
	go func() { _ = server.Serve(listener) }()
	return proxy
}

func TestSunshineProbe(t *testing.T) {
	for name, body := range map[string]string{
		"Sunshine":     `<root status_code="200"><uniqueid>fixture</uniqueid><appversion>7.1.431.0</appversion></root>`,
		"WrongService": `<html>hello</html>`,
	} {
		t.Run(name, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.RequestURI() != "/serverinfo" {
					t.Errorf("unexpected request URI %q", r.URL.RequestURI())
				}
				_, _ = io.WriteString(w, body)
			}))
			defer server.Close()
			proxy := fixtureProxy(t, func(ctx context.Context, network, address string) (net.Conn, error) {
				if network != "tcp" || address != "100.64.0.8:47989" {
					return nil, fmt.Errorf("unexpected proxy destination %s %s", network, address)
				}
				return (&net.Dialer{}).DialContext(ctx, "tcp4", server.Listener.Addr().String())
			})
			err := probeSunshine(context.Background(), proxy, testPeer)
			if (err == nil) != (name == "Sunshine") {
				t.Fatalf("serverinfo result = %v", err)
			}
		})
	}
}

func TestBridgeTCPUDPAndClose(t *testing.T) {
	tcpEcho, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer tcpEcho.Close()
	go func() {
		conn, err := tcpEcho.AcceptTCP()
		if err == nil {
			defer conn.Close()
			_, _ = io.Copy(conn, conn)
		}
	}()
	udpEcho := localUDP(t)
	remoteUDPEndpoints := make(chan netip.AddrPort, 8)
	go func() {
		buf := make([]byte, 8192)
		for {
			n, src, err := udpEcho.ReadFromUDPAddrPort(buf)
			if err != nil {
				return
			}
			remoteUDPEndpoints <- src
			_, _ = udpEcho.WriteToUDPAddrPort(buf[:n], src)
		}
	}()
	proxy := fixtureProxy(t, func(ctx context.Context, network, address string) (net.Conn, error) {
		dialer := net.Dialer{}
		switch {
		case network == "tcp" && address == "100.64.0.8:47984":
			return dialer.DialContext(ctx, "tcp4", tcpEcho.Addr().String())
		case network == "udp" && address == "100.64.0.8:47998":
			return dialer.DialContext(ctx, "udp4", udpEcho.LocalAddr().String())
		default:
			return nil, fmt.Errorf("unexpected proxy destination %s %s", network, address)
		}
	})
	bridge, err := startBridge(context.Background(), proxy, testPeer)
	if err != nil {
		t.Fatal(err)
	}
	defer bridge.close()

	tcp, err := net.DialTimeout("tcp4", "127.0.0.1:47984", 2*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer tcp.Close()
	_ = tcp.SetDeadline(time.Now().Add(2 * time.Second))
	if _, err := tcp.Write([]byte("pairing")); err != nil {
		t.Fatal(err)
	}
	echo := make([]byte, 7)
	if _, err := io.ReadFull(tcp, echo); err != nil || string(echo) != "pairing" {
		t.Fatalf("TCP echo = %q, %v", echo, err)
	}

	udp1, udp2 := localUDP(t), localUDP(t)
	udpBridge := netip.MustParseAddrPort("127.0.0.1:47998")
	first := []byte{0, 1, 2, 3}
	second := bytes.Repeat([]byte{0xA5}, maxUDPPayload)
	oversize := bytes.Repeat([]byte{0xFF}, maxUDPPayload+1)
	for _, payload := range [][]byte{first, oversize, second} {
		if _, err := udp1.WriteToUDPAddrPort(payload, udpBridge); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := udp2.WriteToUDPAddrPort([]byte("control"), udpBridge); err != nil {
		t.Fatal(err)
	}
	_ = udp1.SetReadDeadline(time.Now().Add(3 * time.Second))
	_ = udp2.SetReadDeadline(time.Now().Add(3 * time.Second))
	packet := make([]byte, maxUDPPayload)
	for _, expected := range [][]byte{first, second, []byte("control")} {
		conn := udp1
		if string(expected) == "control" {
			conn = udp2
		}
		n, source, err := conn.ReadFromUDPAddrPort(packet)
		if err != nil || source != udpBridge || !bytes.Equal(packet[:n], expected) {
			t.Fatalf("UDP echo = %d bytes from %v, err %v, want %d bytes from %v", n, source, err, len(expected), udpBridge)
		}
	}
	endpoints := map[netip.AddrPort]int{}
	for range 3 {
		endpoints[<-remoteUDPEndpoints]++
	}
	if len(endpoints) != 2 {
		t.Fatalf("remote endpoints = %v, want two distinct associations", endpoints)
	}

	bridge.close()
	if _, err := tcp.Read(echo); err != io.EOF {
		t.Fatalf("TCP read after bridge closed: %v", err)
	}
	reopened, err := startBridge(context.Background(), proxy, testPeer)
	if err != nil {
		t.Fatalf("restart after closing: %v", err)
	}
	reopened.close()
}

func localUDP(t *testing.T) *net.UDPConn {
	t.Helper()
	conn, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	return conn
}

func TestTailnetPeer(t *testing.T) {
	for _, peer := range []string{"100.63.255.255", "100.128.0.0", "127.0.0.1", "::ffff:100.64.0.8", "machine.tailnet.ts.net", "100.64.0.8:47989"} {
		if _, err := parsePeer(peer); err == nil {
			t.Errorf("unexpectedly accepted %s", peer)
		}
	}
	if addr, err := parsePeer(testPeer.String()); addr != testPeer || err != nil {
		t.Errorf("valid peer result = %v, %v", addr, err)
	}
}

func TestTailnetStartRefreshesInteractiveLogin(t *testing.T) {
	var prompted atomic.Bool
	const authURL = "https://login.tailscale.com/a/local-fixture"
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/localapi/v0/status":
			url := ""
			if prompted.Load() {
				url = authURL
			}
			_, _ = fmt.Fprintf(w, `{"BackendState":"NeedsLogin","AuthURL":%q}`, url)
		case "/localapi/v0/login-interactive":
			prompted.Store(true)
			w.WriteHeader(http.StatusNoContent)
		default:
			http.NotFound(w, r)
		}
	}))
	defer server.Close()
	node := &tailnetNode{client: &local.Client{OmitAuth: true, Dial: func(ctx context.Context, network, _ string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, network, server.Listener.Addr().String())
	}}}
	if status := node.start(t.TempDir()); status.State != "NeedsLogin" || status.Error != "" {
		t.Fatalf("start result = %+v", status)
	}
	if status := node.status(); status.AuthURL != authURL {
		t.Fatalf("login URL = %q, want %q", status.AuthURL, authURL)
	}
}
