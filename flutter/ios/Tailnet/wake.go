package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/netip"
	"regexp"
	"time"
)

var (
	wakeDNSName = regexp.MustCompile(`^[a-z0-9][a-z0-9-]{0,62}\.[a-z0-9][a-z0-9-]{0,62}\.ts\.net$`)
	wakeTarget  = regexp.MustCompile(`^[a-z0-9][a-z0-9-]{0,47}$`)
)

func wakeRequest(peerText, name, target string) (netip.Addr, *http.Request, error) {
	peer, err := parsePeer(peerText)
	if err != nil {
		return netip.Addr{}, nil, err
	}
	if !wakeDNSName.MatchString(name) || !wakeTarget.MatchString(target) {
		return netip.Addr{}, nil, errors.New("invalid wake relay name or target")
	}
	request, err := http.NewRequest(http.MethodPost, "https://"+name+"/wake/"+target, nil)
	if err != nil {
		return netip.Addr{}, nil, err
	}
	request.Header.Set("X-MatchDesk-Wake", "1")
	return peer, request, nil
}

func (n *tailnetNode) wake(peerText, name, target string) error {
	peer, request, err := wakeRequest(peerText, name, target)
	if err != nil {
		return err
	}
	status := n.status()
	if status.Error != "" {
		return errors.New(status.Error)
	}
	if status.State != "Running" {
		return errors.New("sign in to the in-app Tailscale connection")
	}
	n.mu.Lock()
	proxy := n.proxy
	n.mu.Unlock()
	destination := netip.AddrPortFrom(peer, 443)
	client := &http.Client{
		Timeout: 8 * time.Second,
		Transport: &http.Transport{
			DisableKeepAlives:      true,
			MaxResponseHeaderBytes: 8 << 10,
			DialContext: func(ctx context.Context, network, address string) (net.Conn, error) {
				if network != "tcp" || address != net.JoinHostPort(name, "443") {
					return nil, errors.New("unexpected wake relay destination")
				}
				conn, _, err := proxy.request(ctx, socksConnect, destination, peer)
				if err != nil {
					return nil, err
				}
				return conn, nil
			},
		},
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	response, err := client.Do(request)
	if err != nil {
		return fmt.Errorf("connect to wake relay: %w", err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusAccepted {
		return fmt.Errorf("wake relay returned HTTP %d", response.StatusCode)
	}
	return nil
}
