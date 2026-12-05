#!/usr/bin/env bash
# The app and the server must embed the same Ghostty (the snapshot format is not ABI-stable).
# Fails if ghostty.pin differs from the commit libghostty-rs builds for the server.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PIN=$(tr -d '[:space:]' < "$ROOT/ghostty.pin")
MANIFEST=$(cd "$ROOT/server" && cargo metadata --format-version 1 --locked \
    | python3 -c 'import json,sys; print(next(p["manifest_path"] for p in json.load(sys.stdin)["packages"] if p["name"]=="libghostty-vt-sys"))')
RUST=$(sed -n 's/^const GHOSTTY_COMMIT: &str = "\([0-9a-f]*\)";/\1/p' "$(dirname "$MANIFEST")/build.rs")
if [ "$PIN" != "$RUST" ]; then
    echo "ghostty.pin ($PIN) != libghostty-rs GHOSTTY_COMMIT ($RUST)" >&2
    exit 1
fi
echo "ghostty pin OK: $PIN"
