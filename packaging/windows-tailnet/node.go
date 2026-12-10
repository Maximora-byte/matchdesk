package main

import (
	"context"
	"errors"
	"fmt"
	"net/netip"
	"net/url"
	"os"
	"strings"
	"sync"
	"time"

	"tailscale.com/client/local"
	"tailscale.com/ipn"
	"tailscale.com/tsnet"
	"tailscale.com/util/dnsname"
)

const (
	statusInterval = 2 * time.Second
	apiTimeout     = 2 * time.Second
	loginTimeout   = 8 * time.Second
)

type nodeStatus struct {
	State string `json:"state"`
	IPv4  string `json:"ipv4,omitempty"`
	URL   string `json:"url,omitempty"`
	Error string `json:"error,omitempty"`
}

type node struct {
	mu     sync.RWMutex
	status nodeStatus
	client *local.Client
}

func (n *node) snapshot() nodeStatus {
	n.mu.RLock()
	defer n.mu.RUnlock()
	return n.status
}

func (n *node) publish(status nodeStatus) {
	n.mu.Lock()
	defer n.mu.Unlock()
	n.status = status
}

func (n *node) run(ctx context.Context, dir string) {
	host, _ := os.Hostname()
	host, _, _ = strings.Cut(host, ".")
	hostname := "matchdesk"
	if host != "" {
		hostname += "-" + strings.ToLower(host)
	}
	// Enrollment is initiated through the local administrator's login command.
	for _, name := range []string{"TS_AUTHKEY", "TS_AUTH_KEY", "TS_CLIENT_SECRET", "TS_CLIENT_ID", "TS_ID_TOKEN", "TS_AUDIENCE", "TS_CONTROL_URL"} {
		if err := os.Unsetenv(name); err != nil {
			n.publish(nodeStatus{State: "Error", Error: fmt.Sprintf("clear inherited Tailnet enrollment settings: %v", err)})
			return
		}
	}
	server := &tsnet.Server{
		Dir:      dir,
		Hostname: dnsname.SanitizeLabel(hostname),
		UserLogf: func(string, ...any) {},
	}
	client, err := server.LocalClient()
	if err != nil {
		n.publish(nodeStatus{State: "Error", Error: fmt.Sprintf("start embedded Tailnet node: %v", err)})
		return
	}
	defer server.Close()
	n.mu.Lock()
	n.client = client
	n.mu.Unlock()
	defer func() {
		n.mu.Lock()
		n.client = nil
		n.mu.Unlock()
	}()

	var active *relays
	var boundIP netip.Addr
	defer func() {
		if active != nil {
			active.close()
		}
	}()
	ticker := time.NewTicker(statusInterval)
	defer ticker.Stop()
	for ctx.Err() == nil {
		status, ip, observed := currentStatus(ctx, client)
		if observed && active != nil && boundIP != ip {
			active.close()
			active = nil
		}

		if ip.IsValid() && active == nil {
			active, err = startRelays(ctx, server, ip)
			if err != nil {
				status = nodeStatus{State: "Error", Error: err.Error()}
			} else {
				boundIP = ip
			}
		}
		n.publish(status)

		var failed <-chan error
		if active != nil {
			failed = active.failed
		}
		select {
		case <-ctx.Done():
			return
		case err := <-failed:
			active.close()
			active = nil
			n.publish(nodeStatus{State: "Error", Error: fmt.Sprintf("GameStream relay stopped: %v", err)})
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
			}
		case <-ticker.C:
		}
	}
}

func currentStatus(ctx context.Context, client *local.Client) (nodeStatus, netip.Addr, bool) {
	ctx, cancel := context.WithTimeout(ctx, apiTimeout)
	defer cancel()
	status, err := client.StatusWithoutPeers(ctx)
	if err != nil {
		return nodeStatus{State: "Error", Error: fmt.Sprintf("read Tailnet status: %v", err)}, netip.Addr{}, false
	}
	if status.BackendState != ipn.Running.String() {
		return nodeStatus{State: status.BackendState}, netip.Addr{}, true
	}
	for _, ip := range status.TailscaleIPs {
		if ip.Is4() {
			return nodeStatus{State: status.BackendState, IPv4: ip.String()}, ip, true
		}
	}
	return nodeStatus{State: "Error", Error: "The Tailnet node has no IPv4 address."}, netip.Addr{}, true
}

func (n *node) login(ctx context.Context) nodeStatus {
	n.mu.RLock()
	client := n.client
	n.mu.RUnlock()
	if client == nil {
		return n.snapshot()
	}
	ctx, cancel := context.WithTimeout(ctx, loginTimeout)
	defer cancel()
	status, err := client.StatusWithoutPeers(ctx)
	if err != nil {
		return nodeStatus{State: "Error", Error: "Could not read Tailnet login status."}
	}
	if status.BackendState != ipn.NeedsLogin.String() {
		return n.snapshot()
	}

	// Subscribe first so a reused valid URL cannot arrive before we listen.
	// StartLoginInteractive renews expired URLs instead of returning cached status.
	watcher, err := client.WatchIPNBus(ctx, 0)
	if err != nil {
		return nodeStatus{State: "Error", Error: "Could not watch Tailnet login status."}
	}
	defer watcher.Close()
	if err := client.StartLoginInteractive(ctx); err != nil {
		return nodeStatus{State: "Error", Error: "Could not start interactive Tailnet login."}
	}
	for {
		update, err := watcher.Next()
		if err != nil {
			return nodeStatus{State: status.BackendState, Error: "Tailnet did not return a login URL in time."}
		}
		if update.BrowseToURL != nil {
			if err := validateLoginURL(*update.BrowseToURL); err != nil {
				return nodeStatus{State: "Error", Error: err.Error()}
			}
			return nodeStatus{State: status.BackendState, URL: *update.BrowseToURL}
		}
		if update.State != nil && *update.State != ipn.NeedsLogin {
			return nodeStatus{State: update.State.String()}
		}
	}
}

func validateLoginURL(raw string) error {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme != "https" || u.Host != "login.tailscale.com" ||
		u.User != nil || !strings.HasPrefix(u.Path, "/a/") {
		return errors.New("Tailnet returned an unexpected login URL.")
	}
	return nil
}
