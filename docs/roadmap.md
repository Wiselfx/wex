# Roadmap

Each phase ends with something you can run.

- **P0, spikes:** ✅ libghostty-vt in Rust (snapshot, compression, Kitty, continuation);
  ✅ Swift wrapper restoring server snapshots; ✅ render state with dirty rows and
  synchronized-output holds; ⏳ Metal renderer on device;
  ⏳ TailscaleKit to the server with a VPN app active.
- **P1, protocol and fixtures:** ✅ wire protocol with golden fixtures shared by Rust and
  Swift; ⏳ recorded-session fixtures (TUIs, floods, emoji/CJK, animations, Kitty images) and a
  replay server for the renderer.
- **P2, server v0:** ✅ blocks, control/data channels, snapshot attach, backpressure,
  multi-client; ⏳ SQLite and `.snap` persistence, restore after restart, tailnet identity.
- **P3, app MVP:** ✅ Swift control/data clients and block mirror, tested against the real
  server; ✅ first app build: hosts, block list, terminal with a Core Text renderer, key bar,
  hardware keys; ⏳ Metal renderer, libghostty key encoder, IME, selection, scrollback, find,
  reconnect, settings.
- **P4, multiplexer and durability:** sessions, windows and panes; `wex-ptyd` so upgrades
  keep programs running; restore after reboot.
- **P5, extras:** program status badges, resume records, a `wex` CLI, `wex img` (SVG), SSH
  transport, an embedded tailnet node, a Mac app.
