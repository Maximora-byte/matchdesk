#!/bin/bash
set -euo pipefail
repo=$PWD
temp=$RUNNER_TEMP/ipad-pairing
mkdir -p "$temp"
cd "$temp"
git init -q moonlight
git -C moonlight fetch -q --depth 1 https://github.com/moonlight-stream/moonlight-ios.git 02dc9780496eeeac6d01c8bbdccb8b6fe71ef28a
git -C moonlight checkout -q --detach FETCH_HEAD
curl -fsSL --retry 3 -o ssl.zip https://github.com/krzyzanowskim/OpenSSL/releases/download/3.6.3000/OpenSSL.xcframework.zip
echo '6c4b064d12b8de2ae77ac59fbcbbd1c20b4fecfb7fc50b8ab326347c52ecbf0c  ssl.zip' | shasum -a 256 --check
unzip -q ssl.zip
framework=$(find "$temp" -type d -name OpenSSL.framework -path '*simulator*' | grep '/ios-' | head -1)
test -d "$framework"
simulators=$(xcrun simctl list devices available -j)
device=$(python3 -c 'import sys,json; groups=json.load(sys.stdin)["devices"]; print(next(d["udid"] for rt, ds in reversed(list(groups.items())) if ".iOS-" in rt for d in ds if d["name"].startswith("iPad")))' <<< "$simulators")
xcrun simctl boot "$device" || xcrun simctl list devices booted | grep "$device"
xcrun simctl bootstatus "$device" -b
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
arch=$(uname -m)
prefix="$temp/prefix.h"
printf '%s\n' '#ifdef __OBJC__' '#import <Foundation/Foundation.h>' '#define Log(level, ...) NSLog(__VA_ARGS__)' '#endif' > "$prefix"
crypto="$temp/moonlight/Limelight/Crypto"
entitlements="$temp/keychain-entitlements.plist"
python3 - "$entitlements" <<'PY'
import plistlib,sys
identifier = "MATCHTEST1.dev.matchall.pairingverify"
with open(sys.argv[1], "wb") as file:
    plistlib.dump({"application-identifier": identifier, "keychain-access-groups": [identifier]}, file)
PY
if ! ruby -rxcodeproj -e 'exit 0'; then
    gem install --user-install xcodeproj -v 1.27.0 --no-document
fi
build() {
    local stage=$1
    mkdir "$temp/build-$stage"
    (
        cd "$temp/build-$stage"
        ruby "$repo/verification/simulator_project.rb" "$repo" "$crypto" "$framework" "$stage" "$entitlements"
        xcodebuild -quiet -project Harness.xcodeproj -target Harness -configuration Debug -sdk iphonesimulator             ARCHS="$arch" ONLY_ACTIVE_ARCH=YES CONFIGURATION_BUILD_DIR="$PWD/product" build
        ditto product/Harness.app "$temp/$stage.app"
    )
}
run_stage() {
    local stage=$1
    local container report
    container=$(xcrun simctl get_app_container "$device" dev.matchall.pairingverify data)
    report="$container/Library/verification.txt"
    rm -f "$report"
    if ! xcrun simctl launch --terminate-running-process "$device" dev.matchall.pairingverify "$stage"; then
        sleep 4
        xcrun simctl launch "$device" dev.matchall.pairingverify "$stage" || {
            xcrun simctl spawn "$device" log show --last 90s --style compact                 --predicate 'eventMessage CONTAINS[c] "dev.matchall.pairingverify"' | tail -45
            return 1
        }
    fi
    for ((i=0; i<90; i++)); do [[ -f "$report" ]] && break; sleep 1; done
    test -f "$report"
    result=$(cat "$report")
    printf '%s: %s\n' "$stage" "$result"
    test "$result" = PASS
    xcrun simctl terminate "$device" dev.matchall.pairingverify
}
build old
git -C moonlight apply "$repo/flutter/ios/Runner/MoonlightEmbedded.patch"
build new
xcrun simctl install "$device" "$temp/old.app"
run_stage seed
xcrun simctl install "$device" "$temp/new.app"
run_stage upgrade
run_stage restart
xcrun simctl install "$device" "$temp/old.app"
# Legacy code regenerates the missing private artifacts as a new complete set.
run_stage seed
xcrun simctl install "$device" "$temp/new.app"
run_stage collision

