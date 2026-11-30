#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
fixtures=$(mktemp -d)
trap 'rm -rf -- "$fixtures"' EXIT
export MATCHDESK_TEST_LOG="$fixtures/commands.log"
export PATH="$fixtures:$PATH"
export TEST_OS=Linux TEST_STATE=Running TEST_IP=100.65.2.3
export TEST_INFO='<?xml version="1.0"?><root status_code="200"><hostname>desktop</hostname></root>'

cat > "$fixtures/uname" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$TEST_OS"
SH
cat > "$fixtures/rustdesk" <<'SH'
#!/usr/bin/env bash
exit 1
SH
cat > "$fixtures/tailscale" <<'SH'
#!/usr/bin/env bash
case "$*" in
  'status --json --peers=false')
    printf '{\n  "BackendState": "%s",\n  "AuthURL": "https://invalid.example/secret"\n}' "$TEST_STATE"
    ;;
  'ip -4') printf '%s\n' "$TEST_IP" ;;
  *) exit 1 ;;
esac
SH
cat > "$fixtures/curl" <<'SH'
#!/usr/bin/env bash
[[ "$1" == --disable && " $* " == *' --noproxy * '* && "${@: -1}" == http://127.0.0.1:47989/serverinfo ]] || exit 9
printf '%s\n' "$TEST_INFO"
SH
cat > "$fixtures/systemctl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MATCHDESK_TEST_LOG"
case "$*" in
  '--user show --property=LoadState --value sunshine.service') printf '%s\n' loaded ;;
  '--user enable --now sunshine.service') ;;
  *) exit 1 ;;
esac
SH
cat > "$fixtures/open" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MATCHDESK_TEST_LOG"
[[ "$*" == '-a Sunshine' ]]
SH
chmod +x "$fixtures"/{uname,rustdesk,tailscale,curl,systemctl,open}

host() {
  bash "$script_dir/matchdesk-host.sh" "$@"
}

output=$(host)
[[ "$output" == *'RustDesk detected'* && "$output" == *'100.65.2.3'* && "$output" == *'GameStream ready'* ]]
[[ ! -e "$MATCHDESK_TEST_LOG" ]]

if output=$(TEST_STATE=NeedsLogin host); then
  printf '%s\n' 'The check accepted a signed-out Tailnet.' >&2
  exit 1
fi
[[ "$output" == *'NeedsLogin'* && "$output" != *'invalid.example'* && "$output" != *'100.65.2.3'* ]]

if output=$(TEST_INFO='<html><body>status_code="200"</body></html>' host); then
  printf '%s\n' 'The check accepted a non-GameStream endpoint.' >&2
  exit 1
fi
[[ "$output" == *'no GameStream response'* ]]

host --enable-sunshine
grep -Fxq -- '--user enable --now sunshine.service' "$MATCHDESK_TEST_LOG"
TEST_OS=Darwin host --start-sunshine
grep -Fxq -- '-a Sunshine' "$MATCHDESK_TEST_LOG"

printf '%s\n' 'MatchDesk host checks passed.'
