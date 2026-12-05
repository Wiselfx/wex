#!/usr/bin/env bash
# Build libghostty-vt from the pinned Ghostty commit (ghostty.pin) for the Swift package.
#
#   Linux: app/WexKit/Vendor/linux/{include,lib}  (static library + headers + module map, for tests)
#   macOS: app/WexKit/Vendor/GhosttyVt.xcframework (iOS device, iOS simulator, macOS universal)
#
# Needs Zig >= 0.17 (the pinned Ghostty requires it); macOS also needs Xcode.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
COMMIT=$(tr -d '[:space:]' < "$ROOT/ghostty.pin")
VENDOR="$ROOT/app/WexKit/Vendor"
SRC="$VENDOR/build/ghostty-src"
OPTIMIZE=${OPTIMIZE:-ReleaseFast}

command -v zig >/dev/null || { echo "zig not found (need >= 0.17)" >&2; exit 1; }
echo "zig $(zig version), ghostty $COMMIT"

if [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || true)" != "$COMMIT" ]; then
    rm -rf "$SRC"
    mkdir -p "$SRC"
    git -C "$SRC" init -q
    git -C "$SRC" remote add origin https://github.com/ghostty-org/ghostty.git
    git -C "$SRC" fetch -q --depth 1 origin "$COMMIT"
    git -C "$SRC" checkout -q FETCH_HEAD
fi

case "$(uname -s)" in
Linux)
    PREFIX="$VENDOR/build/linux-install"
    (cd "$SRC" && zig build -Demit-lib-vt=true -Demit-xcframework=false -Dapp-runtime=none \
        -Doptimize="$OPTIMIZE" -Dcpu=baseline --prefix "$PREFIX")
    OUT="$VENDOR/linux"
    rm -rf "$OUT"
    mkdir -p "$OUT/include" "$OUT/lib"
    cp -R "$PREFIX/include/ghostty" "$OUT/include/"
    cp "$PREFIX/lib/libghostty-vt.a" "$OUT/lib/"
    # A C target named like the xcframework's module, so `import GhosttyVt` works everywhere.
    # (A C target, not a system library: SwiftPM then puts include/ on dependents' paths.)
    cat > "$OUT/include/module.modulemap" <<'MAP'
module GhosttyVt {
    umbrella header "ghostty/vt.h"
    export *
}
MAP
    echo '/* Empty: SwiftPM C targets need one source; the code is in lib/libghostty-vt.a. */' > "$OUT/shim.c"
    echo "built $OUT"
    ;;
Darwin)
    PREFIX="$VENDOR/build/apple-install"
    (cd "$SRC" && zig build -Demit-lib-vt=true -Demit-xcframework=true -Dapp-runtime=none \
        -Doptimize="$OPTIMIZE" --prefix "$PREFIX")
    rm -rf "$VENDOR/GhosttyVt.xcframework"
    cp -R "$PREFIX/lib/ghostty-vt.xcframework" "$VENDOR/GhosttyVt.xcframework"
    echo "built $VENDOR/GhosttyVt.xcframework"
    ;;
*)
    echo "unsupported host $(uname -s)" >&2
    exit 1
    ;;
esac
