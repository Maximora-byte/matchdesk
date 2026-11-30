#!/usr/bin/env bash
set -euo pipefail

if [[ ! -r /etc/os-release ]]; then
  printf 'Ubuntu 24.04 fixture requires /etc/os-release.\n' >&2
  exit 2
fi
. /etc/os-release
if [[ "${ID:-}:${VERSION_ID:-}" != ubuntu:24.04 ]]; then
  printf 'Ubuntu 24.04 is required to run this test.\n' >&2
  exit 2
fi

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
fixtures=$(mktemp -d)
trap 'rm -rf -- "$fixtures"' EXIT
export INSTALL_LOG="$fixtures/install.log"
export TEST_INSTALLED='' TEST_REJECT_HASH=0

for tool in bash cat chmod dirname grep mkdir mktemp rm uname; do
  ln -s "$(command -v "$tool")" "$fixtures/$tool"
done
cat > "$fixtures/dpkg" <<'SH'
#!/usr/bin/env bash
[[ "$*" == --print-architecture ]] || exit 9
printf '%s\n' amd64
SH
cat > "$fixtures/dpkg-query" <<'SH'
#!/usr/bin/env bash
package="${@: -1}"
[[ " $TEST_INSTALLED " == *" $package "* ]] || exit 1
printf 'install ok installed'
SH
cat > "$fixtures/curl" <<'SH'
#!/usr/bin/env bash
output=''
while (( $# > 1 )); do
  if [[ "$1" == --output ]]; then output=$2; shift; fi
  shift
done
[[ -n "$output" && "$1" == https://* ]] || exit 9
printf 'download %s\n' "$1" >> "$INSTALL_LOG"
printf '%s' downloaded > "$output"
SH
cat > "$fixtures/sha256sum" <<'SH'
#!/usr/bin/env bash
[[ "$*" == '--check --status' ]] || exit 9
read -r expected filename
[[ "$TEST_REJECT_HASH" == 0 && "${#expected}" == 64 && -f "$filename" ]]
SH
cat > "$fixtures/sudo" <<'SH'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >> "$INSTALL_LOG"
[[ "$1 $2 $3" == 'apt-get install --no-remove' ]]
SH
cat > "$fixtures/apt-get" <<'SH'
#!/usr/bin/env bash
exit 9
SH
chmod +x "$fixtures"/{dpkg,dpkg-query,curl,sha256sum,sudo,apt-get}

bootstrap() {
  PATH="$fixtures" bash "$script_dir/matchdesk-host.sh" --install
}

if TEST_REJECT_HASH=1 bootstrap; then
  printf 'Installer accepted a failed SHA-256 check.\n' >&2
  exit 1
fi
grep -q '^download ' "$INSTALL_LOG"
if grep -q '^sudo ' "$INSTALL_LOG"; then
  printf 'Installer ran apt after checksum failure.\n' >&2
  exit 1
fi

: > "$INSTALL_LOG"
bootstrap
[[ $(grep -c '^download ' "$INSTALL_LOG") == 3 ]]
grep -q '^sudo apt-get install --no-remove .*/rustdesk-.*\.deb .*/tailscale_.*\.deb .*/sunshine_.*\.deb$' "$INSTALL_LOG"
[[ $(grep -c '^sudo ' "$INSTALL_LOG") == 1 ]]

: > "$INSTALL_LOG"
TEST_INSTALLED='rustdesk tailscale' bootstrap
grep -q '^download https://github.com/SunshineStream/Sunshine/releases/' "$INSTALL_LOG"
grep -q '^sudo apt-get install --no-remove .*/sunshine_.*\.deb$' "$INSTALL_LOG"
[[ $(wc -l < "$INSTALL_LOG") == 2 ]]

: > "$INSTALL_LOG"
TEST_INSTALLED='rustdesk tailscale sunshine' bootstrap
[[ ! -s "$INSTALL_LOG" ]]

printf 'MatchDesk Ubuntu package checks passed.\n'
