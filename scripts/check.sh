#!/usr/bin/env bash
# Local CI: the server's checks and the end-to-end suite run only here; GitHub runs the
# macOS/iOS jobs (app.yml) and, on request, the same server checks (server.yml).
#   server: fmt, clippy, tests, build without the tailnet feature, debug binary
#   app:    WexKit build and tests (Swift on Linux), with the end-to-end suite against
#           the server binary when one is built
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
      step "cargo clippy"; cargo clippy --workspace --all-targets --locked -- -D warnings
      step "cargo test"; cargo test --workspace --locked
      step "cargo check --no-default-features"; cargo check -p wex-server --no-default-features --locked
      step "cargo build (binary for the end-to-end suite)"; cargo build -p wex-server --locked
      ;;
    app)
      step "libghostty-vt"
      [ -f "$ROOT/app/WexKit/Vendor/linux/lib/libghostty-vt.a" ] || "$ROOT/scripts/build-libghostty.sh"
      bin="$ROOT/server/target/debug/wex-server"
      if [ -x "$bin" ]; then
        step "swift test (end-to-end against $bin)"
        WEX_SERVER_BIN="$bin" swift test --package-path "$ROOT/app/WexKit"
      else
        step "swift test (no server binary: end-to-end skipped)"
        swift test --package-path "$ROOT/app/WexKit"
      fi
      ;;
    *) echo "check.sh: unknown part: $part" >&2; exit 2 ;;
  esac
done
step "ok"
