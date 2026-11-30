# Embedded Tailnet prototype for iPad

## Scope

Keep the existing RustDesk desktop route and direct Moonlight mode. Add an optional in-app Tailnet route for one Windows host and one foreground Moonlight session. Use a real Tailnet login in the user's browser, a persistent local node state directory, and a SOCKS5 gateway bound to IPv4 loopback using the official tsnet Loopback implementation. Keep host service and client pairing separate. Do not install a packet tunnel extension.

## Implementation and verification

1. Build an isolated Go module under flutter/ios/Tailnet. Pin tailscale.com v1.104.1 and Go 1.27.1. TCP forwards through SOCKS5 CONNECT; UDP uses one association per media channel/client endpoint, binds to loopback, and preserves datagrams. Only numeric CGNAT Tailnet IPv4 addresses and default Sunshine ports are handled. Probe /serverinfo before exposing a bridge. Test TCP, UDP association, and close behavior with local fixtures.
2. Expose the Go module through a C archive compiled on GitHub's macOS runner. RD APIs return UTF-8 JSON strings that caller frees using RDTailnetFree. RDStartTailnet(stateDir) and RDTailnetStatus() return state and optional authURL or error. RDOpenTailnetBridge(peer) returns address or error. RDCloseTailnetBridge() ends the active forwarding session. Add the archive to the generated Runner target when explicitly enabled.
3. Extend the existing Flutter card with a Tailnet mode flag and a one-time sign-in entry. Retain the profile format for old saved LAN entries. The iPad bridge checks availability, exposes an explicit login action, and opens only a valid Tailscale HTTPS sign-in URL. Proxied game mode opens the verified loopback endpoint and closes forwarding on exit. Scope Moonlight host selection and address discovery to the pinned loopback endpoint only in this mode.
4. Run focused Go and Flutter checks, validate the Moonlight patch against its pin and the generated Xcode project, then build an unsigned IPA from the feature branch. Keep the same bundle identifier for a possible in-place personal-signing upgrade. Do not claim live streaming until the Windows node is logged in, its firewall permits the specific iPad, and the iPad app shows video, plays audio, and accepts input over a real game session.
