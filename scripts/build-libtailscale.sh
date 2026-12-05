#!/usr/bin/env bash
# Builds libtailscale (embedded tsnet) from the pinned commit in tailscale.pin.
#
#   build-libtailscale.sh c-archive OUT   OUT/libtailscale.a, OUT/tailscale.h (this host; server)
#   build-libtailscale.sh ios OUT         OUT/TailscaleKit.xcframework (device + simulator; app)
#
# Requires: git, Go (version per libtailscale's go.mod). ios requires macOS and Xcode.
set -euo pipefail

MODE=${1:?mode: c-archive | ios}
OUT=${2:?output directory}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
COMMIT=$(tr -d '[:space:]' < "$ROOT/tailscale.pin")
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
SRC="$OUT/src"

command -v go >/dev/null || { echo "go: not found; required to build the embedded Tailscale" >&2; exit 1; }

if [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || true)" != "$COMMIT" ]; then
    rm -rf "$SRC"
    mkdir -p "$SRC"
    git -C "$SRC" init -q
    git -C "$SRC" remote add origin https://github.com/tailscale/libtailscale.git
    git -C "$SRC" fetch -q --depth 1 origin "$COMMIT"
    git -C "$SRC" checkout -q FETCH_HEAD
fi
echo "libtailscale $COMMIT, $(go version)" >&2

case "$MODE" in
c-archive)
    (cd "$SRC" && CGO_ENABLED=1 go build -trimpath -buildmode=c-archive -o "$OUT/libtailscale.a")
    cp "$SRC/tailscale.h" "$OUT/tailscale.h"
    ;;
ios)
    make -C "$SRC/swift" ios-fat XCPRETTIFIER=cat >&2
    rm -rf "$OUT/TailscaleKit.xcframework"
    cp -R "$SRC/swift/build/Build/Products/Release-iphonefat/TailscaleKit.xcframework" "$OUT/"
    ;;
*)
    echo "unknown mode: $MODE" >&2
    exit 2
    ;;
esac
