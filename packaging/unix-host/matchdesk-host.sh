#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: bash matchdesk-host.sh [--check | --install | --start-sunshine | --enable-sunshine |
                             --enable-unattended | --configure-xorg-greeter | --check-unattended]
  --check             Check installed RustDesk, Tailnet IPv4 and local GameStream (default).
  --install           On Ubuntu 24.04 amd64, install missing vendor packages.
  --start-sunshine    Start Sunshine in the current desktop session.
  --enable-sunshine   On Linux with systemd, enable and start the installed user service.
  --enable-unattended On Ubuntu Desktop 24.04 x64, enable installed RustDesk and Tailscale system services.
  --configure-xorg-greeter
                      On Ubuntu Desktop 24.04 x64, back up GDM configuration and configure Xorg sign-in.
  --check-unattended  Report Ubuntu or macOS unattended prerequisites without writing settings.
EOF
}

if (( $# > 1 )); then
  usage >&2
  exit 2
fi

action=${1:---check}
case "$action" in
  --help|-h) usage; exit 0 ;;
  --check|--install|--start-sunshine|--enable-sunshine|--enable-unattended|--configure-xorg-greeter|--check-unattended) ;;
  *) usage >&2; exit 2 ;;
esac

os=$(uname -s)
case "$os" in
  Darwin|Linux) ;;
  *) printf 'MatchDesk host setup supports macOS and Linux.\n' >&2; exit 2 ;;
esac

case "$action" in
  --enable-unattended|--configure-xorg-greeter|--check-unattended)
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    if [[ "$os" == Darwin && "$action" == --check-unattended ]]; then
      exec /bin/bash "$script_dir/macos-unattended.sh" --check
    fi
    exec bash "$script_dir/unattended-ubuntu.sh" "$action"
    ;;
esac

if [[ "$action" == --install ]]; then
  if [[ "$os" != Linux ]]; then
    printf 'For macOS, use the official installers listed in the MatchDesk host setup guide.\n' >&2
    exit 2
  fi
  script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
  exec bash "$script_dir/install-ubuntu.sh"
fi

sunshine_unit() {
  local unit
  for unit in app-dev.lizardbyte.app.Sunshine.service sunshine.service; do
    if [[ $(systemctl --user show --property=LoadState --value "$unit" 2>/dev/null) == loaded ]]; then
      printf '%s\n' "$unit"
      return
    fi
  done
  printf 'No Sunshine user service found. Install the vendor package and run from your desktop session.\n' >&2
  return 1
}

if [[ "$action" != --check ]]; then
  if [[ "$os" == Darwin ]]; then
    if [[ "$action" == --enable-sunshine ]]; then
      printf 'Add Sunshine.app in System Settings > General > Login Items.\n' >&2
      exit 2
    fi
    open -a Sunshine
  else
    unit=$(sunshine_unit)
    if [[ "$action" == --enable-sunshine ]]; then
      systemctl --user enable --now "$unit"
    else
      systemctl --user start "$unit"
    fi
  fi
  printf 'Sunshine start requested. Run --check to verify the local GameStream endpoint.\n'
  exit 0
fi

missing=0
if command -v rustdesk >/dev/null ||
  [[ "$os" == Darwin && ( -d /Applications/RustDesk.app || -d "$HOME/Applications/RustDesk.app" ) ]]; then
  printf 'RustDesk detected. Check its connection and existing ID/Relay Server settings in the app.\n'
else
  printf 'RustDesk not found in PATH or Applications. See the setup guide for the official client.\n'
  missing=1
fi

ts=$(command -v tailscale || true)
if [[ -z "$ts" && "$os" == Darwin ]]; then
  for app in /Applications/Tailscale.app "$HOME/Applications/Tailscale.app"; do
    executable="$app/Contents/MacOS/Tailscale"
    if [[ -x "$executable" ]]; then
      ts=$executable
      break
    fi
  done
fi

backend_pattern='"BackendState"[[:space:]]*:[[:space:]]*"([[:alpha:]]+)"'
ip_pattern='^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.([0-9]{1,3})\.([0-9]{1,3})$'
backend=unavailable
if [[ -n "$ts" ]] &&
  status=$(TAILSCALE_BE_CLI=1 "$ts" status --json --peers=false 2>/dev/null) &&
  [[ "$status" =~ $backend_pattern ]]; then
  backend=${BASH_REMATCH[1]}
fi

if [[ "$backend" == Running ]] &&
  ip=$(TAILSCALE_BE_CLI=1 "$ts" ip -4 2>/dev/null) &&
  [[ "$ip" =~ $ip_pattern ]] &&
  (( 10#${BASH_REMATCH[2]} <= 255 && 10#${BASH_REMATCH[3]} <= 255 )); then
  printf 'Tailscale ready. Moonlight host address: %s\n' "$ip"
else
  printf 'Tailscale has no usable Tailnet IPv4 (%s). Check Tailscale login and connection.\n' "$backend"
  missing=1
fi

response_pattern='<root[[:space:]][^>]*status_code="200"([[:space:]]|/?>)'
if response=$(curl --disable --fail --silent --max-time 3 --max-filesize 65536 --noproxy '*' \
    http://127.0.0.1:47989/serverinfo 2>/dev/null) &&
  [[ "$response" =~ $response_pattern ]]; then
  printf 'Sunshine GameStream ready on localhost. Pair through https://localhost:47990.\n'
else
  printf 'Sunshine returned no GameStream response on localhost:47989. Check the app and its port setting.\n'
  missing=1
fi
exit "$missing"
