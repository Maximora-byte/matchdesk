#!/usr/bin/env bash
set -euo pipefail

if [[ $(uname -s) != Linux || ! -r /etc/os-release ]]; then
  printf 'Automatic host installation requires Ubuntu 24.04 amd64.\n' >&2
  exit 2
fi
# /etc/os-release is the operating system's standard shell-compatible metadata.
. /etc/os-release
if [[ "${ID:-}:${VERSION_ID:-}" != ubuntu:24.04 ]] ||
  [[ $(dpkg --print-architecture) != amd64 ]]; then
  printf 'Automatic host installation requires Ubuntu 24.04 amd64.\n' >&2
  exit 2
fi

installed() {
  command -v "$1" >/dev/null ||
    [[ $(dpkg-query --show --showformat='${Status}' "$1" 2>/dev/null) == 'install ok installed' ]]
}

flatpak_installed() {
  command -v flatpak >/dev/null && flatpak info "$1" >/dev/null 2>&1
}

stage=''
packages=()
trap 'if [[ -n "$stage" ]]; then rm -rf -- "$stage"; fi' EXIT

download_package() {
  local url=$1 hash=$2 filename=$3
  if [[ -z "$stage" ]]; then
    stage=$(mktemp -d /tmp/matchdesk-host.XXXXXXXX)
    # APT's unprivileged _apt user also needs read access to the public vendor files.
    chmod 0755 "$stage"
    umask 022
  fi
  local destination="$stage/$filename"
  printf 'Downloading %s from its official release.\n' "$filename"
  curl --disable --fail --silent --show-error --location --retry 2 \
    --proto '=https' --proto-redir '=https' --max-time 180 --output "$destination" "$url"
  if ! printf '%s  %s\n' "$hash" "$destination" | sha256sum --check --status; then
    printf 'SHA-256 verification failed for %s. No packages installed.\n' "$filename" >&2
    exit 1
  fi
  packages+=("$destination")
}

if installed rustdesk || flatpak_installed com.rustdesk.RustDesk; then
  printf 'Keeping the existing RustDesk installation and server configuration.\n'
else
  download_package \
    'https://github.com/rustdesk/rustdesk/releases/download/1.5.3/rustdesk-1.5.3-x86_64.deb' \
    '81096d2f65fd43352540c351bca15bb0712a2a6f9efa4c95e9fff25cb97b3b81' \
    'rustdesk-1.5.3-x86_64.deb'
fi
if installed tailscale; then
  printf 'Keeping the existing Tailscale installation and device identity.\n'
else
  download_package \
    'https://pkgs.tailscale.com/stable/ubuntu/pool/tailscale_1.104.7_amd64.deb' \
    'a41efd469875e27b4d8f313e07476f9bae459bafab305a3f2621ff5b5254a885' \
    'tailscale_1.104.7_amd64.deb'
fi
if installed sunshine || flatpak_installed dev.lizardbyte.app.Sunshine; then
  printf 'Keeping the existing Sunshine installation and pairing state.\n'
else
  download_package \
    'https://github.com/SunshineStream/Sunshine/releases/download/v2026.914.233613/sunshine_2026.914.233613-1%2Bubuntu24.04_amd64.deb' \
    'c38e9c705f650f8705f61702717e99bec34044c5028fcb8f23a08fe041292c21' \
    'sunshine_2026.914.233613-1+ubuntu24.04_amd64.deb'
fi

if (( ${#packages[@]} )); then
  sudo apt-get install --no-remove "${packages[@]}"
fi
printf '%s\n' 'Run --enable-sunshine from your desktop session and --check to verify the host. Sign in to Tailscale only if needed.'
