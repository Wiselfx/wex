# Decisions

| # | Decision | Choice | Why |
|---|---|---|---|
| D1 | App renderer | libghostty-vt plus our own Metal renderer, ported from Ghostty's MIT renderer design | Upstream-supported API, the same snapshot format as the server, full control over latency. Embedding the full Ghostty app library would need a stale fork. |
| D2 | Ghostty in the app | Swift wrapper over the C API | Fewest layers, simple iOS builds. |
| D3 | Protocol | Control/data split, revisions, `seq`, snapshot-then-stream | Makes full history and instant attach possible together. |
| D4 | PTY ownership | `TerminalHost` message boundary now; a separate `wex-ptyd` process later | Programs will survive server upgrades without a rewrite. |
| D5 | History | 64 MiB per block (uncompressed page size), compressed in memory | Full history at low memory cost; attach cost independent of size. |
| D6 | Server networking | Loopback plus `tailscale serve` now; tailnet identity and an embedded node later | No public exposure, no code needed today. |
| D7 | App networking | TailscaleKit (embedded tailnet) | No system VPN; coexists with other VPN apps. |
| D8 | Ghostty version | One pinned commit (`ghostty.pin`) for server and app, checked in CI | The snapshot format isn't ABI-stable. |
| D9 | On-disk snapshots | Versioned header now, encryption later | Design the format once. |
| D10 | Repo layout | One repository: `server/`, `app/`, `protocol/`, `docs/` | Protocol changes land on both sides atomically. |
| D11 | Builds | Server and WexKit on Linux; the app on macOS (Xcode 27, GitHub Actions) | iOS can't build on Linux; everything else can. |
| D12 | Images | Kitty graphics (what Ghostty supports); SVG via a small `wex img` rasterizer | Matches the engine. |
