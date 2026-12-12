package main

import "testing"

func TestOnlyTailscaleEnrollmentURLsAreAccepted(t *testing.T) {
	if err := validateLoginURL("https://login.tailscale.com/a/abcd"); err != nil {
		t.Fatal(err)
	}
	for _, url := range []string{
		"http://login.tailscale.com/a/abcd",
		"https://login.tailscale.com.example.org/a/abcd",
		"https://login.tailscale.com@host.example/a/abcd",
		"https://someone@login.tailscale.com/a/abcd",
		"https://login.tailscale.com/admin/machines",
	} {
		if err := validateLoginURL(url); err == nil {
			t.Errorf("accepted %q", url)
		}
	}
}
