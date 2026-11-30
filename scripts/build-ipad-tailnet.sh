#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
module_dir="$repo_dir/flutter/ios/Tailnet"
output_dir="$repo_dir/flutter/ios/.moonlight/tailnet"
mkdir -p "$output_dir"

export RUSTDESK_TAILNET_IOS_CLANG="$(xcrun --sdk iphoneos --find clang)"
export RUSTDESK_TAILNET_IOS_SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
clang_wrapper="$(mktemp -t rustdesk-tailnet-clang)"
trap 'rm -f -- "$clang_wrapper"' EXIT
cat >"$clang_wrapper" <<'CLANG'
#!/bin/sh
exec "$RUSTDESK_TAILNET_IOS_CLANG" -arch arm64 -isysroot "$RUSTDESK_TAILNET_IOS_SDK" -miphoneos-version-min=15.0 "$@"
CLANG
chmod +x "$clang_wrapper"

archive="$output_dir/librustdesktailnet.a"
(
    cd "$module_dir"
    GOOS=ios GOARCH=arm64 CGO_ENABLED=1 CC="$clang_wrapper" \
        go build -mod=readonly -trimpath -ldflags=-w -buildmode=c-archive -o "$archive" .
)
xcrun lipo "$archive" -verify_arch arm64
test -s "$output_dir/librustdesktailnet.h"
symbols="$(xcrun nm -gU "$archive")"
grep -q ' _RDOpenTailnetBridge$' <<< "$symbols"
