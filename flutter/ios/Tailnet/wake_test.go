package main

import "testing"

func TestWakeRequestUsesFixedHTTPSRoute(t *testing.T) {
	peer, request, err := wakeRequest("100.64.1.2", "relay.example.ts.net", "game-pc")
	if err != nil {
		t.Fatal(err)
	}
	if peer.String() != "100.64.1.2" || request.Method != "POST" ||
		request.URL.String() != "https://relay.example.ts.net/wake/game-pc" ||
		request.Header.Get("X-MatchDesk-Wake") != "1" {
		t.Fatalf("unexpected wake request: %s %s %v", peer, request.URL, request.Header)
	}
	for _, candidate := range [][3]string{
		{"192.168.1.2", "relay.example.ts.net", "game-pc"},
		{"100.64.1.2", "relay.example.ts.net@other.example", "game-pc"},
		{"100.64.1.2", "relay.example.ts.net:8443", "game-pc"},
		{"100.64.1.2", "relay.example.ts.net", "../game-pc"},
	} {
		if _, _, err := wakeRequest(candidate[0], candidate[1], candidate[2]); err == nil {
			t.Errorf("accepted invalid relay: %q", candidate)
		}
	}
}
