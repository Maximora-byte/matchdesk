#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
case_root="$fixture/host"
mkdir -p "$fixture/bin" "$case_root/Applications/Sunshine.app/Contents"
export PATH="$fixture/bin:$PATH" MATCHDESK_FIXTURE="$fixture"
export MATCHDESK_TEST_CONSOLE=501 MATCHDESK_TEST_RUSTDESK=1 MATCHDESK_TEST_DAEMON=0
export MATCHDESK_TEST_BOOTSTRAP_FAILURE=0

cat > "$fixture/bin/mock" <<'SH'
#!/usr/bin/env bash
set -eu
case "${0##*/}" in
  uname) printf '%s\n' Darwin ;;
  stat) printf '%s\n' "$MATCHDESK_TEST_CONSOLE" ;;
  id) printf '%s\n' 501 ;;
  fdesetup) printf '%s\n' 'FileVault is On.' ;;
  launchctl)
    case "$*" in
      'print system/com.carriez.RustDesk_service')
        [[ "$MATCHDESK_TEST_RUSTDESK" == 1 ]] && printf '\tstate = running\n' ;;
      'print system/com.tailscale.tailscaled')
        [[ "$MATCHDESK_TEST_DAEMON" == 1 ]] && printf '\tstate = running\n' ;;
      'print gui/501') [[ "$MATCHDESK_TEST_CONSOLE" == 501 ]] ;;
      'print gui/501/local.matchdesk.sunshine-login') [[ -f "$MATCHDESK_FIXTURE/loaded" ]] ;;
      'bootstrap gui/501 '*)
        [[ -f "$3" ]]
        [[ "$MATCHDESK_TEST_BOOTSTRAP_FAILURE" == 0 ]] || exit 1
        touch "$MATCHDESK_FIXTURE/loaded"
        printf '%s\n' bootstrap >> "$MATCHDESK_FIXTURE/writes" ;;
      'bootout gui/501/local.matchdesk.sunshine-login')
        rm -- "$MATCHDESK_FIXTURE/loaded"
        printf '%s\n' bootout >> "$MATCHDESK_FIXTURE/writes" ;;
      *) exit 1 ;;
    esac ;;
  plutil) printf '%s\n' 'dev.lizardbyte.app.Sunshine' ;;
  tailscale)
    case "$*" in
      'status --json --peers=false') printf '{"BackendState":"Running","AuthURL":"https://hidden.invalid/secret"}\n' ;;
      'ip -4') printf '100.72.32.1\n' ;;
      *) exit 1 ;;
    esac ;;
  curl) printf '%s\n' '<root status_code="200" />' ;;
  *) exit 1 ;;
esac
SH
chmod +x "$fixture/bin/mock"
for command in uname stat id fdesetup launchctl plutil tailscale curl; do
  ln -s mock "$fixture/bin/$command"
done

mac() {
  HOME="$case_root" bash "$script_dir/macos-unattended.sh" "$@"
}

output=$(mac --check)
[[ "$output" == *'RustDesk system helper is running'* && "$output" == *'100.72.32.1'* ]]
[[ "$output" == *'GUI Tailscale is session-bound'* && "$output" == *'FileVault is enabled'* ]]
[[ "$output" == *'GameStream responds on localhost'* && "$output" != *'hidden.invalid'* ]]
[[ ! -e "$fixture/writes" && ! -e "$case_root/Library" ]]

if output=$(MATCHDESK_TEST_CONSOLE=0 MATCHDESK_TEST_DAEMON=1 mac --check); then
  printf '%s\n' 'Host readiness accepted a login window without an Aqua session.' >&2
  exit 1
fi
[[ "$output" == *'No active desktop session'* && "$output" == *'System tailscaled is running'* ]]

if MATCHDESK_TEST_CONSOLE=0 mac --enable-sunshine-login >/dev/null 2>&1; then
  printf '%s\n' 'Sunshine login setup accepted a logged-out desktop.' >&2
  exit 1
fi
[[ ! -e "$case_root/Library" ]]

mac --enable-sunshine-login
mac --enable-sunshine-login
plist="$case_root/Library/LaunchAgents/local.matchdesk.sunshine-login.plist"
grep -Fq '<string>Aqua</string>' "$plist"
grep -Fq '<string>dev.lizardbyte.app.Sunshine</string>' "$plist"
[[ $(cat "$fixture/writes") == bootstrap ]]

mac --disable-sunshine-login
[[ ! -e "$plist" ]]
if MATCHDESK_TEST_BOOTSTRAP_FAILURE=1 mac --enable-sunshine-login >/dev/null 2>&1; then
  printf '%s\n' 'A rejected LaunchAgent registration was accepted.' >&2
  exit 1
fi
[[ ! -e "$plist" ]]
printf 'foreign preference\n' > "$plist"
if mac --enable-sunshine-login >/dev/null 2>&1 || mac --disable-sunshine-login >/dev/null 2>&1; then
  printf '%s\n' 'An unowned LaunchAgent file was accepted.' >&2
  exit 1
fi
grep -Fxq 'foreign preference' "$plist"

printf '%s\n' 'MatchDesk macOS unattended checks passed.'
