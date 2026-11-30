package main

import (
	"context"
	"errors"
	"fmt"
	"net/netip"
	"os"
	"path/filepath"
	"sync"
	"time"

	"tailscale.com/client/local"
	"tailscale.com/ipn"
	"tailscale.com/tsnet"
)

const localAPITimeout = time.Second

type tailnetStatus struct {
	State   string `json:"state"`
	AuthURL string `json:"authURL,omitempty"`
	Error   string `json:"error,omitempty"`
}

type bridgeResult struct {
	Address string `json:"address,omitempty"`
	Error   string `json:"error,omitempty"`
}

type tailnetNode struct {
	mu       sync.Mutex
	starting bool
	startErr error
	client   *local.Client
	proxy    socksProxy

	bridgeMu sync.Mutex
	bridge   *bridge
}

func (n *tailnetNode) start(stateDir string) tailnetStatus {
	n.mu.Lock()
	client := n.client
	if client == nil && !n.starting {
		if !filepath.IsAbs(stateDir) {
			n.mu.Unlock()
			return tailnetStatus{State: ipn.Stopped.String(), Error: "Tailnet state directory must be an absolute path"}
		}
		n.starting = true
		n.startErr = nil
		go n.startBackend(stateDir)
	}
	n.mu.Unlock()
	status := n.status()
	if client != nil && status.State == ipn.NeedsLogin.String() && status.AuthURL == "" {
		ctx, cancel := context.WithTimeout(context.Background(), localAPITimeout)
		defer cancel()
		if err := client.StartLoginInteractive(ctx); err != nil {
			status.Error = fmt.Sprintf("request Tailnet sign-in: %v", err)
		}
	}
	return status
}

func (n *tailnetNode) startBackend(stateDir string) {
	client, proxy, err := newBackend(stateDir)
	n.mu.Lock()
	defer n.mu.Unlock()
	n.client, n.proxy, n.startErr = client, proxy, err
	n.starting = false
}

func newBackend(stateDir string) (*local.Client, socksProxy, error) {
	if err := os.MkdirAll(stateDir, 0700); err != nil {
		return nil, socksProxy{}, fmt.Errorf("create Tailnet state directory: %w", err)
	}
	server := &tsnet.Server{
		Dir:      stateDir,
		Hostname: "rustdesk-ipad",
		// The UI retrieves the interactive login URL via the local client.
		UserLogf: func(string, ...any) {},
	}
	client, err := server.LocalClient()
	if err != nil {
		return nil, socksProxy{}, fmt.Errorf("start Tailnet node: %w", err)
	}
	addr, password, _, err := server.Loopback()
	if err != nil {
		_ = server.Close()
		return nil, socksProxy{}, fmt.Errorf("start Tailnet loopback: %w", err)
	}
	return client, socksProxy{addr: addr, password: password, checkPeer: func(ctx context.Context, peer netip.Addr) error {
		// tsnet may also dial via the system network. Confirm this address
		// currently belongs to a peer before handing it to the proxy.
		self, _ := server.TailscaleIPs()
		if peer == self {
			return errors.New("select the Windows host's Tailscale address")
		}
		if _, err := client.WhoIs(ctx, peer.String()); err != nil {
			if errors.Is(err, local.ErrPeerNotFound) {
				return errors.New("the selected address is not a visible Tailnet peer")
			}
			return fmt.Errorf("check Tailnet peer: %w", err)
		}
		return nil
	}}, nil
}

func (n *tailnetNode) status() tailnetStatus {
	n.mu.Lock()
	client, starting, startErr := n.client, n.starting, n.startErr
	n.mu.Unlock()
	if starting {
		return tailnetStatus{State: ipn.Starting.String()}
	}
	if startErr != nil {
		return tailnetStatus{State: ipn.Stopped.String(), Error: startErr.Error()}
	}
	if client == nil {
		return tailnetStatus{State: ipn.Stopped.String()}
	}
	ctx, cancel := context.WithTimeout(context.Background(), localAPITimeout)
	defer cancel()
	status, err := client.StatusWithoutPeers(ctx)
	if err != nil {
		return tailnetStatus{State: ipn.NoState.String(), Error: fmt.Sprintf("read Tailnet status: %v", err)}
	}
	return tailnetStatus{State: status.BackendState, AuthURL: status.AuthURL}
}

func (n *tailnetNode) open(peerText string) error {
	peer, err := parsePeer(peerText)
	if err != nil {
		return err
	}
	n.bridgeMu.Lock()
	defer n.bridgeMu.Unlock()
	if n.bridge != nil {
		return errors.New("a Tailnet bridge is already open")
	}
	status := n.status()
	if status.Error != "" {
		return errors.New(status.Error)
	}
	if status.State != ipn.Running.String() {
		return fmt.Errorf("Tailnet node is %s", status.State)
	}
	n.mu.Lock()
	proxy := n.proxy
	n.mu.Unlock()
	ctx := context.Background()
	if err := probeSunshine(ctx, proxy, peer); err != nil {
		return err
	}
	n.bridge, err = startBridge(ctx, proxy, peer)
	return err
}

func (n *tailnetNode) closeBridge() {
	n.bridgeMu.Lock()
	defer n.bridgeMu.Unlock()
	if n.bridge != nil {
		n.bridge.close()
		n.bridge = nil
	}
}

func main() {}
