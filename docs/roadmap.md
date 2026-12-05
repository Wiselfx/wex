# Roadmap

Phases. ✅ done, ⏳ open.

- **P0, spikes.** ✅ libghostty-vt in Rust: snapshot, compression, Kitty, continuation.
  ✅ Swift wrapper restoring server snapshots. ✅ Render state: dirty rows, synchronized-output
  holds. ✅ Metal renderer (CI build; device verification ⏳).
- **P1, protocol and fixtures.** ✅ Wire protocol, golden fixtures shared by Rust and Swift.
  ⏳ Recorded-session fixtures (TUIs, floods, emoji/CJK, animations, Kitty images) and a replay
  server for renderer tests.
- **P2, server v0.** ✅ Blocks, control and data channels, snapshot attach, backpressure,
  multi-client. ✅ Embedded tailnet node with `whois` admission. ⏳ SQLite and `.snap`
  persistence; restore after restart.
- **P3, app MVP.** ✅ Swift clients and block mirror, tested against the real server.
  ✅ Hosts, block list, terminal, key bar, hardware keys. ✅ Metal renderer, libghostty key
  encoder, input methods and dictation, scrollback, selection, Copy and Paste, reconnect.
  ✅ TailscaleKit in-app node, HTTPS on the tailnet; verified on a device. ✅ Pixel-smooth
  history scrolling with system physics; wheel input for full-screen programs and mouse
  tracking; keyboard-tracking layout, key bar on the keyboard, hide-keyboard key; grid
  padding; cursor blink (device verification ⏳). ⏳ Find, settings, touch mouse reporting,
  proxy rebuild after resume.
- **P4, multiplexer and durability.** Sessions, windows, panes. `wex-ptyd`: programs survive
  upgrades. Restore after reboot.
- **P5, extras.** Program status badges, resume records, `wex` CLI, `wex img` (SVG), SSH
  transport, Mac app.
