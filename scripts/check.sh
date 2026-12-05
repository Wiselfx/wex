#!/usr/bin/env bash
# Local CI: what the GitHub workflows check, minus the macOS/iOS jobs.
#   server: fmt, clippy, tests, build without the tailnet feature
#   app:    WexKit build and tests (Swift on Linux)
#   pins:   Ghostty pin equality
# Usage: scripts/check.sh [server|app|pins]...   (default: all)
# Requires: cargo, zig, go (tailnet), swift.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
parts=("$@")
[ ${#parts[@]} -eq 0 ] && parts=(pins server app)

step() { printf '\n== %s\n' "$*"; }

for part in "${parts[@]}"; do
  case $part in
    pins)
      step "ghostty pin"
      "$ROOT/scripts/check-ghostty-pin.sh"
      ;;
    server)
      cd "$ROOT/server"
      step "cargo fmt --check"; cargo fmt --all --check
      step "cargo clippy"; cargo clippy --workspace --all-targets -- -D warnings
      step "cargo test"; cargo test --workspace
      step "cargo check --no-default-features"; cargo check -p wex-server --no-default-features
      ;;
    app)
      step "libghostty-vt"
      [ -f "$ROOT/app/WexKit/Vendor/linux/lib/libghostty-vt.a" ] || "$ROOT/scripts/build-libghostty.sh"
      step "swift test"; swift test --package-path "$ROOT/app/WexKit"
      ;;
    *) echo "check.sh: unknown part: $part" >&2; exit 2 ;;
  esac
done
step "ok"
