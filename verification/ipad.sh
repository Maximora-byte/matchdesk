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
printf '%s\n' '#import <Foundation/Foundation.h>' '#define Log(level, ...) NSLog(__VA_ARGS__)' > "$prefix"
crypto="$temp/moonlight/Limelight/Crypto"
entitlements="$temp/keychain-entitlements.plist"
python3 - "$entitlements" <<'PY'
import plistlib,sys
identifier = "MATCHTEST1.dev.matchall.pairingverify"
with open(sys.argv[1], "wb") as file:
    plistlib.dump({"application-identifier": identifier, "keychain-access-groups": [identifier]}, file)
PY
common=(-isysroot "$sdk" -target "$arch-apple-ios15.0-simulator" -F "$(dirname "$framework")" -I "$crypto")
build() {
    local stage=$1
    local app="$temp/$stage.app"
    mkdir -p "$app/Frameworks"
    local defs=()
    if [[ "$stage" == old ]]; then defs=(-DSEED=1); fi
    xcrun --sdk iphonesimulator clang "${common[@]}" -c "$crypto/mkcert.c" -o "$temp/mkcert.o"
    xcrun --sdk iphonesimulator clang "${common[@]}" ${defs[@]+"${defs[@]}"} -fobjc-arc -fblocks -include "$prefix" "$repo/verification/Harness.m" "$crypto/CryptoManager.m" "$temp/mkcert.o" -Wl,-sectcreate,__TEXT,__entitlements,"$entitlements" -framework UIKit -framework Foundation -framework Security -framework OpenSSL -Wl,-rpath,@executable_path/Frameworks -o "$app/Harness"
    if file "$framework/OpenSSL" | grep -q 'dynamically linked shared library'; then
        ditto "$framework" "$app/Frameworks/OpenSSL.framework"
        codesign --force --sign - "$app/Frameworks/OpenSSL.framework"
    fi
    python3 - "$app/Info.plist" "$stage" <<'PY'
import plistlib,sys
with open(sys.argv[1],"wb") as f:
    plistlib.dump(dict(CFBundleIdentifier="dev.matchall.pairingverify",CFBundleVersion="1" if sys.argv[2]=="old" else "2",CFBundleShortVersionString="1.0",CFBundleExecutable="Harness",CFBundleName="Harness",CFBundlePackageType="APPL",UIDeviceFamily=[2],MinimumOSVersion="15.0",CFBundleSupportedPlatforms=["iPhoneSimulator"]),f)
PY
    codesign --force --sign - --entitlements "$entitlements" "$app"
}
run_stage() {
    local stage=$1
    local container report
    container=$(xcrun simctl get_app_container "$device" dev.matchall.pairingverify data)
    report="$container/Library/verification.txt"
    rm -f "$report"
    xcrun simctl launch --terminate-running-process "$device" dev.matchall.pairingverify "$stage"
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

