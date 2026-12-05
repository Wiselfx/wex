#!/usr/bin/env bash
# Install Zig (default 0.17.1, what the pinned Ghostty needs) into $1 and print the binary dir.
# Verifies the tarball against ziglang.org's published SHA-256.
set -euo pipefail
DEST=${1:?usage: install-zig.sh <dest-dir> [version]}
VERSION=${2:-0.17.1}
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) PLATFORM=x86_64-linux ;;
    Linux-aarch64) PLATFORM=aarch64-linux ;;
    Darwin-arm64) PLATFORM=aarch64-macos ;;
    Darwin-x86_64) PLATFORM=x86_64-macos ;;
    *) echo "unsupported platform $(uname -s)-$(uname -m)" >&2; exit 1 ;;
esac
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
curl -fsSL https://ziglang.org/download/index.json -o "$TMP/index.json"
read -r URL SHA < <(python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))[sys.argv[2]][sys.argv[3]]; print(d["tarball"], d["shasum"])' \
    "$TMP/index.json" "$VERSION" "$PLATFORM")
curl -fsSL "$URL" -o "$TMP/zig.tar.xz"
if command -v sha256sum >/dev/null; then
    echo "$SHA  $TMP/zig.tar.xz" | sha256sum -c - >&2
else
    echo "$SHA  $TMP/zig.tar.xz" | shasum -a 256 -c - >&2
fi
mkdir -p "$DEST"
tar -xJf "$TMP/zig.tar.xz" -C "$DEST" --strip-components=1
"$DEST/zig" version >&2
echo "$DEST"
