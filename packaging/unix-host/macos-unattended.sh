#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

usage() {
  cat <<'EOF'
Usage: bash macos-unattended.sh [--check | --enable-sunshine-login | --disable-sunshine-login]
  --check                    Read current RustDesk, Tailscale and Sunshine readiness.
  --enable-sunshine-login    Start Sunshine at login for the current desktop user.
  --disable-sunshine-login   Remove the MatchDesk-managed Sunshine login item.
EOF
}

action=${1:---check}
if (( $# > 1 )); then usage >&2; exit 2; fi
case "$action" in
  --help|-h) usage; exit 0 ;;
  --check|--enable-sunshine-login|--disable-sunshine-login) ;;
  *) usage >&2; exit 2 ;;
esac
if [[ $(uname -s) != Darwin ]]; then
  printf '%s\n' 'This command requires macOS.' >&2
  exit 2
fi

label=local.matchdesk.sunshine-login
sunshine_id=dev.lizardbyte.app.Sunshine
agent_dir="$HOME/Library/LaunchAgents"
plist="$agent_dir/$label.plist"
console_uid=$(stat -f '%u' /dev/console 2>/dev/null || true)

plist_content() {
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>RunAtLoad</key>
  <true/>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/open</string>
    <string>-g</string>
    <string>-b</string>
    <string>$sunshine_id</string>
  </array>
</dict>
</plist>
EOF
}

managed_plist() {
  [[ ! -L "$plist" && -f "$plist" ]] && cmp -s "$plist" <(plist_content)
}

desktop_session() {
  [[ "$console_uid" =~ ^[1-9][0-9]*$ ]] &&
    launchctl print "gui/$console_uid" >/dev/null 2>&1
}

sunshine_installed() {
  local app identifier
  for app in /Applications/Sunshine.app "$HOME/Applications/Sunshine.app"; do
    if [[ -d "$app" ]] &&
      identifier=$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist" 2>/dev/null) &&
      [[ "$identifier" == "$sunshine_id" ]]; then
      return 0
    fi
  done
  return 1
}

if [[ "$action" != --check ]]; then
  if ! desktop_session || [[ $(id -u) != "$console_uid" ]]; then
    printf '%s\n' 'Run as the logged-in Mac desktop user, without sudo.' >&2
    exit 1
  fi
  domain="gui/$console_uid"
  service="$domain/$label"
  if [[ -e "$plist" || -L "$plist" ]] && ! managed_plist; then
    printf '%s\n' 'A different LaunchAgent uses this path. The file was preserved.' >&2
    exit 1
  fi
  if [[ "$action" == --disable-sunshine-login ]]; then
    if managed_plist; then
      if launchctl print "$service" >/dev/null 2>&1; then launchctl bootout "$service"; fi
      rm -- "$plist"
    fi
    printf '%s\n' 'MatchDesk Sunshine login item is disabled.'
    exit 0
  fi
  if ! sunshine_installed; then
    printf '%s\n' 'Install the official Sunshine.app in Applications first.' >&2
    exit 1
  fi
  if launchctl print "$service" >/dev/null 2>&1; then
    if ! managed_plist; then
      printf '%s\n' 'The Sunshine login service label is already in use.' >&2
      exit 1
    fi
  else
    created=0
    if ! managed_plist; then
      mkdir -p -- "$agent_dir"
      temporary=$(mktemp "$agent_dir/.matchdesk-sunshine.XXXXXXXX")
      trap 'rm -f -- "$temporary"' EXIT
      plist_content > "$temporary"
      ln -- "$temporary" "$plist"
      created=1
    fi
    if ! launchctl bootstrap "$domain" "$plist"; then
      if (( created )) && managed_plist; then rm -- "$plist"; fi
      printf '%s\n' 'macOS declined to load the MatchDesk Sunshine login item.' >&2
      exit 1
    fi
  fi
  printf '%s\n' 'MatchDesk Sunshine login item enabled for this macOS user.'
  exit 0
fi

running() {
  launchctl print "$1" 2>/dev/null | grep -E '^[[:space:]]*state = running$' >/dev/null
}

pending=0
if running system/com.carriez.RustDesk_service; then
  printf '%s\n' 'RustDesk system helper is running. Verify remote access using the saved ID and server.'
else
  printf '%s\n' 'RustDesk system helper is not running. Use the service installation prompt in RustDesk.'
  pending=1
fi

case $(fdesetup status 2>/dev/null || true) in
  'FileVault is On.'*) printf '%s\n' 'FileVault is enabled. A locked startup volume blocks these host services.' ;;
  'FileVault is Off.'*) printf '%s\n' 'FileVault reports off.' ;;
  *) printf '%s\n' 'FileVault status is unknown.' ;;
esac

if running system/com.tailscale.tailscaled || running system/homebrew.mxcl.tailscale; then
  printf '%s\n' 'System tailscaled is running. Verify network access before login from another device.'
  ts=$(command -v tailscale || true)
else
  printf '%s\n' 'No running system tailscaled detected. GUI Tailscale is session-bound.'
  ts=''
  for app in /Applications/Tailscale.app "$HOME/Applications/Tailscale.app"; do
    if [[ -x "$app/Contents/MacOS/Tailscale" ]]; then
      ts="$app/Contents/MacOS/Tailscale"
      break
    fi
  done
  if [[ -z "$ts" ]]; then ts=$(command -v tailscale || true); fi
fi

tailnet_state='"BackendState"[[:space:]]*:[[:space:]]*"Running"'
tailnet_ipv4='^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.([0-9]{1,3})\.([0-9]{1,3})$'
if [[ -n "$ts" ]] &&
  status=$(TAILSCALE_BE_CLI=1 "$ts" status --json --peers=false 2>/dev/null) && [[ "$status" =~ $tailnet_state ]] &&
  ip=$(TAILSCALE_BE_CLI=1 "$ts" ip -4 2>/dev/null) && [[ "$ip" =~ $tailnet_ipv4 ]] &&
  (( 10#${BASH_REMATCH[2]} <= 255 && 10#${BASH_REMATCH[3]} <= 255 )); then
  printf 'Tailnet is connected now. Host IPv4: %s\n' "$ip"
else
  printf '%s\n' 'Tailnet has no usable IPv4 address. Check connection in your existing Tailscale client.'
  pending=1
fi

if managed_plist; then
  printf '%s\n' 'The calling user has a MatchDesk-managed Sunshine login item.'
fi
response_pattern='<root[[:space:]][^>]*status_code="200"([[:space:]]|/?>)'
if ! desktop_session; then
  printf '%s\n' 'No active desktop session. Sunshine needs an active Mac desktop.'
  pending=1
elif response=$(curl --disable --fail --silent --max-time 3 --max-filesize 65536 --noproxy '*' \
    http://127.0.0.1:47989/serverinfo 2>/dev/null) && [[ "$response" =~ $response_pattern ]]; then
  printf '%s\n' 'Sunshine GameStream responds on localhost. Verify capture and input from Moonlight.'
else
  printf '%s\n' 'Sunshine GameStream did not respond on localhost:47989. Start Sunshine and check the port.'
  pending=1
fi
exit "$pending"
