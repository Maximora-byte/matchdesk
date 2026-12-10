package main

import (
	"context"
	"io"
	"net"
	"net/netip"
	"testing"
	"time"
)

const testTimeout = 5 * time.Second

func TestTCPRelayLetsMoonlightReadResponseAfterSendingRequest(t *testing.T) {
	host, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer host.Close()
	remote, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	done := make(chan struct{})
	go func() {
		defer close(done)
		_ = (tcpRelay{remote, host.Addr().String()}).forward(ctx)
	}()
	defer func() {
		cancel()
		_ = remote.Close()
		<-done
	}()

	hostResult := make(chan error, 1)
	go func() {
		conn, err := host.Accept()
		if err != nil {
			hostResult <- err
			return
		}
		defer conn.Close()
		if err := conn.SetDeadline(time.Now().Add(testTimeout)); err != nil {
			hostResult <- err
			return
		}
		payload, err := io.ReadAll(conn)
		if err == nil {
			_, err = conn.Write(append([]byte("Sunshine: "), payload...))
		}
		hostResult <- err
	}()

	client, err := net.DialTCP("tcp4", nil, remote.Addr().(*net.TCPAddr))
	if err != nil {
		t.Fatal(err)
	}
	defer client.Close()
	if err := client.SetDeadline(time.Now().Add(testTimeout)); err != nil {
		t.Fatal(err)
	}
	if _, err := client.Write([]byte("RTSP setup")); err != nil {
		t.Fatal(err)
	}
	if err := client.CloseWrite(); err != nil {
		t.Fatal(err)
	}
	reply, err := io.ReadAll(client)
	if err != nil {
		t.Fatal(err)
	}
	if err := <-hostResult; err != nil {
		t.Fatal(err)
	}
	if got, want := string(reply), "Sunshine: RTSP setup"; got != want {
		t.Fatalf("response = %q, want %q", got, want)
	}
}

func TestUDPRelayReturnsEachDatagramToItsPeer(t *testing.T) {
	host := listenUDP(t)
	defer host.Close()
	remote := listenUDP(t)
	ctx, cancel := context.WithCancel(t.Context())
	done := make(chan struct{})
	go func() {
		defer close(done)
		target := host.LocalAddr().(*net.UDPAddr).AddrPort()
		_ = (udpRelay{remote, target}).forward(ctx)
	}()
	defer func() {
		cancel()
		_ = remote.Close()
		<-done
	}()

	peers := []*net.UDPConn{listenUDP(t), listenUDP(t)}
	for i, peer := range peers {
		defer peer.Close()
		if _, err := peer.WriteToUDP([]byte{byte(i)}, remote.LocalAddr().(*net.UDPAddr)); err != nil {
			t.Fatal(err)
		}
	}

	var packet [1]byte
	var sources [2]netip.AddrPort
	for range peers {
		count, source, err := host.ReadFromUDPAddrPort(packet[:])
		if err != nil || count != 1 || packet[0] > 1 {
			t.Fatalf("host read %d bytes [%d] from %s, error %v", count, packet[0], source, err)
		}
		sources[packet[0]] = source
		if _, err := host.WriteToUDPAddrPort(packet[:], source); err != nil {
			t.Fatal(err)
		}
	}
	if sources[0] == sources[1] {
		t.Fatal("peer endpoints shared a Sunshine socket")
	}
	for i, peer := range peers {
		count, source, err := peer.ReadFromUDPAddrPort(packet[:])
		want := remote.LocalAddr().(*net.UDPAddr).AddrPort()
		if err != nil || count != 1 || packet[0] != byte(i) || source != want {
			t.Fatalf("peer %d read %d bytes [%d] from %s, error %v", i, count, packet[0], source, err)
		}
	}
}

func listenUDP(t *testing.T) *net.UDPConn {
	t.Helper()
	conn, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	if err := conn.SetDeadline(time.Now().Add(testTimeout)); err != nil {
		_ = conn.Close()
		t.Fatal(err)
	}
	return conn
}
