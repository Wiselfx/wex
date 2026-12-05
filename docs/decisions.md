# Decisions

| # | Decision | Choice | Why |
|---|---|---|---|
| D1 | App renderer | libghostty-vt plus a Wex Metal renderer after Ghostty's renderer design (MIT) | Upstream-supported API, same snapshot format as the server, latency under Wex control. The full Ghostty app library would require a stale fork. |
| D2 | Ghostty in the app | Swift wrapper over the C API | Fewest layers, simple iOS builds. |
| D3 | Protocol | Control/data split, revisions, `seq`, snapshot-then-stream | Makes full history and instant attach possible together. |
| D4 | PTY ownership | `TerminalHost` message boundary now; separate `wex-ptyd` process later | Programs survive server upgrades without a rewrite. |
| D5 | History | 64 MiB per block (uncompressed page size), compressed in memory | Full history at low memory cost; attach cost independent of size. |
| D6 | Server networking | Loopback, Unix socket, embedded libtailscale node with `whois` admission (`--tailnet`) | Self-contained; no system `tailscaled`, no `tailscale serve`; no public exposure. `tailscale-rs` lacks peer login identity and iOS support (2026-12); revisit later behind `wex-tailnet`. |
| D7 | App networking | TailscaleKit: libtailscale at the server's pin (`tailscale.pin`) | No system VPN profile; coexists with VPN apps. |
| D8 | Ghostty version | One pinned commit (`ghostty.pin`) for server and app, checked in CI | The snapshot format isn't ABI-stable. |
| D9 | On-disk snapshots | Versioned header now, encryption later | Design the format once. |
| D10 | Repo layout | One repository: `server/`, `app/`, `protocol/`, `docs/` | Protocol changes land on both sides atomically. |
| D11 | Builds | Server and WexKit on Linux; app on macOS (Xcode 27, GitHub Actions) | iOS builds require macOS; nothing else does. |
| D12 | Images | Kitty graphics (what Ghostty supports); SVG via a small `wex img` rasterizer | Matches the engine. |
