#!/usr/bin/env bash
set -euo pipefail

action=${1:-}
helper=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/gdm-xorg.py

if [[ $(uname -s) != Linux || ! -r /etc/os-release ||
      ! -d /run/systemd/system ]] ||
    grep -qiE 'microsoft|wsl' /proc/sys/kernel/osrelease; then
  printf 'Ubuntu unattended setup requires a native Ubuntu Desktop system with systemd.\n' >&2
  exit 2
fi
. /etc/os-release
if [[ "${ID:-}:${VERSION_ID:-}" != ubuntu:24.04 ]] ||
    [[ $(dpkg --print-architecture) != amd64 ]]; then
  printf 'This unattended setup supports Ubuntu Desktop 24.04 x64.\n' >&2
  exit 2
fi

greeter=$(systemctl show --property=Id --value display-manager.service)
if [[ "$greeter" != gdm.service && "$greeter" != gdm3.service ]]; then
  printf 'Ubuntu GNOME Display Manager (GDM) is required for this sign-in setup.\n' >&2
  exit 2
fi

if [[ "$action" == --configure-xorg-greeter ]]; then
  exec sudo python3 -I "$helper" --apply
fi

services=(rustdesk.service tailscaled.service)
if [[ "$action" == --enable-unattended ]]; then
  for unit in "${services[@]}"; do
    if [[ $(systemctl show --property=LoadState --value "$unit") != loaded ]]; then
      printf '%s is unavailable. Install the vendor packages first.\n' "$unit" >&2
      exit 1
    fi
  done
  sudo systemctl enable --now "${services[@]}"
  printf 'RustDesk and Tailscale are enabled at startup. Verify your existing device authorization in each app.\n'
  exit 0
fi

if [[ "$action" != --check-unattended ]]; then
  exit 2
fi

status=0
for unit in "${services[@]}"; do
  if systemctl is-enabled --quiet "$unit" && systemctl is-active --quiet "$unit"; then
    printf '%s is enabled and running.\n' "$unit"
  else
    printf '%s is not enabled and running.\n' "$unit"
    status=1
  fi
done
if ! systemctl is-active --quiet "$greeter"; then
  printf 'GDM is not running.\n'
  status=1
fi
python3 -I "$helper" || status=1

graphical_session=''
while read -r session _; do
  properties=$(loginctl show-session "$session" --property=Class --property=Active --property=Type 2>/dev/null) || continue
  if [[ "$properties" == *Class=user* && "$properties" == *Active=yes* &&
        ( "$properties" == *Type=x11* || "$properties" == *Type=wayland* ) ]]; then
    graphical_session=yes
    break
  fi
done < <(loginctl list-sessions --no-legend)
if [[ -n "$graphical_session" ]]; then
  printf 'An active graphical user session was found. Check Sunshine from that account with --check.\n'
else
  printf 'No active graphical user session was found. Sign in through RustDesk before streaming with the standard Sunshine user service.\n'
fi

connected=0
disconnected=0
for connector in /sys/class/drm/card*-*/status; do
  [[ -r "$connector" ]] || continue
  read -r state < "$connector" || continue
  case "$state" in
    connected) connected=$((connected + 1)) ;;
    disconnected) disconnected=$((disconnected + 1)) ;;
  esac
done
if (( connected > 0 )); then
  printf 'DRM reports a connected display output. Actual capture still depends on the graphical session.\n'
elif (( disconnected > 0 )); then
  printf 'DRM reports disconnected outputs and no connected output. A virtual compositor display may still be available.\n'
else
  printf 'No display connector state was available. This check cannot determine display availability.\n'
fi
printf 'This checks local prerequisites only. Verify a new RustDesk connection after reboot and a separate Sunshine stream.\n'
exit "$status"
