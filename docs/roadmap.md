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
  padding; cursor blink (device verification ⏳). ✅ Settings: font (bundled JetBrains Mono,
  Nerd Font symbols), themes with Ghostty import, cursor, scrolling, keyboard. ✅ Composer,
  sticky modifiers, arrow joystick, selection handles and loupe, links (OSC 8 and detected),
  bell. ✅ Find over screen and history (libghostty search, system find navigator, ⌘F).
  ⏳ Touch mouse reporting, proxy rebuild after resume.
- **P3.5, activity.** ✅ Program status (OSC 7501), progress, notifications, foreground
  process; block list with program marks and status; local notifications; rename; block
  switching (title menu, two-finger swipe, keys). ✅ Shell integration for zsh, bash and fish;
  prompt jumps. ✅ Photo and file upload: insert paths into the terminal, composer
  attachments, pasted images. ✅ Command palette (terminals, commands, themes; fuzzy
  search). ✅ QR pairing (`wex-server pair`, `wex://add` links, in-app scanner).
  ✅ Downloads: paths and `file://` links open in Quick Look (`block.download`, cached by
  version). ✅ Keyboard settings: autocorrect (typed-word context, corrections as
  Backspace), Keep Keyboard Open, hardware key repeat, key bar layout, characters and
  symbols, joystick timing. ✅ Undoable close (`block.undo_close`, Undo banner, ⌘⇧T).
  ✅ Appearance: color scheme, tint with theme, cursor blink speed, improved text contrast.
  ✅ Remote focus: `wex focus` and `block.focus` bring a block to the front on devices
  showing the server.
  ✅ Shortcuts (App Intents): New Terminal and Run Command on a saved server, in a folder;
  Siri phrases. Requests stay in the app's process (no URL scheme runs commands).
  ✅ Theme editor: new, edit, duplicate, delete; background, foreground, cursor, 16 ANSI
  colors; live preview; stored as Ghostty theme text.
  ✅ `wex` command: ls, new, send, capture, wait, close, rename, notify, events over the
  Unix socket; `block.write`, `block.capture`; `WEX_SOCKET` in blocks.
  ✅ Resize hold: after a full-screen program's resize the last frame stays until its redraw
  (150 ms at most); the old grid stays drawn, cursor line anchored, until the server's size
  arrives.
  ✅ Touch mouse: a tap clicks and a two-finger tap right-clicks in programs that track the mouse.
  ✅ Repeat Held Letters: hardware text keys repeat instead of opening the accent menu.
  ✅ Cursor animation: glide between cells, optional trail; off with Reduce Motion.
  ✅ Ports: listening ports per block, TCP tunnels, forwarding to the device's loopback,
  in-app browser.
- **P4, multiplexer and durability.** Sessions, windows, panes. `wex-ptyd`: programs survive
  upgrades. Restore after reboot.
- **P5, extras.** Program status badges, resume records, `wex` CLI, `wex img` (SVG), SSH
  transport, Mac app.
