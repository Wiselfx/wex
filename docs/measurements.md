# Measurements

Measured on an aarch64 Linux container (10 cores, 3 GB RAM), release builds unless noted.

## libghostty-vt (P0 spike: `cargo run --release -p wex-term --example p0_spike`)

200,000 lines of colored log output (23 MB, truecolor, 256-color, CJK, emoji), 120×40:

| | |
|---|---|
| Feed rate | ~210 MB/s on one core |
| History kept at a 64 MiB budget | 59,634 rows |
| Memory before / after compression | 63.7 MiB / 8.5 MiB (compression took 40 ms) |
| Snapshot encode | 37 MiB in 29–31 ms |
| Decode to READY (first paint) | 0.07 ms, from the first 36 KiB |
| Restore all history | 167 pages, 59,619 rows in 71 ms, stored compressed (8.5 MiB) |
| Exactness | history text, cursor, a mid-escape-sequence cut and a Kitty image all survive |

## Server end to end (`cargo test -p wex-server`, debug test code)

| | |
|---|---|
| Keystroke → shell → server → mirror | ~41–44 ms including `/bin/sh` startup of the command |
| Flood | 16.9 MB in 0.63 s through PTY, server, WebSocket and a libghostty mirror |
| Slow client | dropped back to a fresh snapshot once, then byte-identical |
| Release binary | 6.3 MiB; 26 MiB RSS idle |
