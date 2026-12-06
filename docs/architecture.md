# Architecture

```
iPhone app (Swift)                                  Server (Rust)
┌─────────────────────────────────────┐            ┌──────────────────────────────────────────┐
│ SwiftUI: hosts · blocks · key bar   │  control   │ wex-server (tokio, axum)                 │
│                                     │◄──────────►│  /api/control  JSON, revisions, seq      │
│ WexClient: connections, mirror,     │  WebSocket │  UUIDv7 ids, one-time data tickets       │
│  reconnecting link                  │            ├──────────────────────────────────────────┤
│ Ghostty: mirror terminal per block, │   data     │ per block: PTY + libghostty-vt terminal  │
│  snapshot restore, render state,    │◄──────────►│  snapshots, compression, backpressure    │
│  frame layout, key/paste encoding   │  WebSocket ├──────────────────────────────────────────┤
│ Metal renderer · UITextInput        │  per block │ listeners: loopback TCP · Unix socket ·  │
│ TailscaleKit node (in-app tailnet)  │            │  embedded tailnet node (whois admission) │
└─────────────────────────────────────┘            └──────────────────────────────────────────┘
```

## Code map

Three layers, the same on both sides. A layer depends only on the layers above it in this
table.

| Layer | Rust (`server/crates/`) | Swift (`app/WexKit/Sources/`) | Contents |
|---|---|---|---|
| Wire | `wex-protocol` | `WexProtocol` | Message and frame types, snapshot record framing. No I/O, no libghostty. |
| Terminal | `wex-term` | `Ghostty` | libghostty-vt wrappers. Server: engine, snapshots. App: terminal, snapshot restore, render state, frame layout, smooth-scroll placement, selection, key, mouse and paste encoding. |
| Service | `wex-server`, `wex-tailnet` | `WexClient` | Networking and lifecycles. Server: blocks, channels, backpressure, listeners, tailnet node. App: connections, block mirror, reconnecting link. |

`wex-tailnet` wraps libtailscale: node start, status, listener, LocalAPI `whois`. Admission
policy is in `wex-server` (`tailnet.rs`).

The iOS app (`app/Wex/`) holds UI only, one folder per screen:

| Folder | Contents |
|---|---|
| `Hosts` | Saved servers. Per host: direct, or via the in-app tailnet node. |
| `Home` | The home list: every saved server on one scroll surface, per server its sessions as cards of tab rows. Row geometry is in WexKit (`HomeListMetrics`, `RowStagger`). |
| `Server` | One server's control connection, its blocks and sessions, and the rows of the activity view. |
| `Tailnet` | In-app TailscaleKit node: start, login state, proxied URLSession. |
| `Terminal` | An open block. `Rendering/`: all drawing code. `Scrolling/`: scroll physics. `Input/`: hardware keys, key bar, UITextInput (input methods, dictation), touch selection, Copy and Paste. |

Networking, protocol, selection logic and encoders live in WexKit, where they are tested
without a screen.

### Rendering

1. `RenderState` (Ghostty): changed rows, colors, cursor.
2. `FrameLayout` (Ghostty, unit-tested): what to draw, in cells. Resolved colors (inverse,
   selection), faint text, wide characters, decorations, cursor shape.
3. `QuadBuilder` (app): cells to pixel quads. Sole owner of decoration geometry.
4. `TerminalRenderer` (app): glyph atlas, one instanced Metal draw per frame. A uniform
   shift places the grid (padding, smooth scrolling) in whole device pixels.

The grid is inset by `TerminalUIView.padding`; leftover width is split evenly. A blinking
cursor (as the program sets it) toggles on a 600 ms timer; the display link sleeps when idle.

### Scrolling

`ScrollSurface` (app): a transparent, empty `UIScrollView` over the terminal for system
physics (tracking, deceleration, bounce, indicator). Read once per display-link frame.

| Terminal state | Scroll gesture becomes |
|---|---|
| Primary screen, no mouse tracking | Viewport movement through history, pixel-smooth. |
| Mouse tracking on | Wheel reports (buttons 4/5), `MouseEncoder` (libghostty mouse encoder). |
| Alternate screen, mode 1007 on | Cursor up/down keys, cursor-key mode respected. |

Routing is `Terminal.wheelInput` (Ghostty layer), after Ghostty's `Surface.scrollCallback`.
Smooth history scrolling (`SmoothScroll`, Ghostty layer, unit-tested): libghostty renders
whole-row viewports only, so a fractional position is drawn as the nearest viewport shifted
by the fraction, plus one edge row taken from recently captured rows. Something else moving
the viewport (output while at the bottom, typing) wins unless a finger is on the screen.

### Keyboard

`TerminalContainerView` pins the terminal's bottom to `keyboardLayoutGuide`: the grid
shrinks while the keyboard shows and the server resizes the PTY. The key bar is the
terminal's `inputAccessoryView` (above the software keyboard; at the bottom with a hardware
keyboard) and holds a key that hides the keyboard. A tap on the terminal shows it again.

### Placement of changes

| Change | Location | Required test |
|---|---|---|
| Message or field | Both wire crates; `docs/protocol.md` | Golden fixture (`WEX_UPDATE_FIXTURES=1 cargo test`); Swift fixture tests fail until Swift matches. |
| Terminal behavior: modes, render data, input encoding | Terminal layer | Bytes into a real libghostty terminal. |
| Connection behavior: attach, reconnect, backpressure, admission | Service layer | End to end against the real server. |
| Screens, gestures | App | None automated. |

### Failure detection

| Defect | Detected by |
|---|---|
| Wire format, either side | Golden fixture tests. Rust writes, both check. |
| Cross-language snapshot decoding | `protocol/fixtures/snapshot`, recorded attach stream `protocol/fixtures/stream`. |
| Ghostty pin mismatch | `scripts/check-ghostty-pin.sh` in CI. |
| Server streaming, resync, multi-client | `wex-server` end-to-end tests: real shells, libghostty mirror. |
| Swift client against server: attach, I/O, reconnect | WexKit end-to-end and block-link suites: real server process. |
| Tailnet status parsing, `whois`, admission policy | `wex-tailnet` and `wex-server` unit tests. |
| WexKit on iOS | `xcodebuild test` on an iPhone simulator in CI. |
| App build | Unsigned archive in CI (Xcode 27). |

## Block

One PTY, one program, one libghostty-vt terminal. Threads per block:

| Thread | Role |
|---|---|
| actor | Owns the terminal (not `Send`). Feeds PTY output into it and to subscribers in the same step, tagged with the output offset. Takes snapshots between steps, so a snapshot and the stream after it align exactly. |
| reader | Hands PTY output to the actor as read. No timers. |
| writer | Writes input. A program that stops reading input cannot stall output. |
| waiter | Collects exit status. |

Only the server terminal answers program queries (device attributes, cursor position, cell
size, program status support). Mirrors never reply. A program receives exactly one answer,
attached client or not.

Shell integration. A block without a command runs the login shell with scripts from
`crates/wex-server/shell/`, written to `$XDG_STATE_HOME/wex/shell/` at startup: zsh through
`ZDOTDIR` (restored before the user's files are read), bash through `--rcfile` (the script
reads the login startup files), fish through `XDG_DATA_DIRS`. The scripts report prompt
marks (OSC 133 A, B, C, D with exit status), the working directory (OSC 7) and a title (the
directory, or the running command). Prompt marks drive prompt jumps and end working and
blocked activity. `--no-shell-integration` turns this off.

Activity. The actor keeps program status records (OSC 7501), progress (OSC 9;4) and the
foreground process (polled every 500 ms, and after input). Changes become `block.updated`.
Programs that ask (`OSC 7501 ; ?`), such as Claude Code, get the supported states and kinds.

## Attach

libghostty-vt snapshot order: terminal state and active screen, `READY`, history pages newest
to oldest, Kitty image data interleaved. On attach the server:

1. takes a snapshot on the actor thread at output offset *N*;
2. sends `SnapshotBegin{offset: N}` and the head (through `READY`);
3. sends live output (offset ≥ *N*) with priority; fills idle time with record-aligned,
   deflated history chunks until `SnapshotEnd`.

The client decodes to `READY` from the head (under 1 ms), renders, applies live output, and
appends history as it arrives. Attach time is independent of history size.

The attach request carries the client grid size; the server resizes before the snapshot.
libghostty drops history pages if the width changes after `READY`. On a width change during
restore the client keeps the live screen and requests a fresh snapshot.

The decoder pulls bytes through a callback that must not run dry. The client advances it only
when `SnapshotRecordIndex` shows the next unit plus two records of lookahead buffered. A test
feeds a real snapshot in irregular chunks under this rule, with a reader that fails instead
of blocking.

## Backpressure

Per subscriber: a counter of queued live bytes. Above 1 MiB the server stops queueing; when the
socket drains, the subscriber receives a fresh snapshot. Streams are never corrupted; server
buffers are bounded. Output offsets expose gaps; a client resyncs on any gap.

## Reconnect

`BlockLink` (WexClient): attach, stream, and on disconnect retry with backoff, 0.25 s doubling
to 5 s. The previous screen remains until the new snapshot is ready. WebSocket pings every
5 s; an unanswered ping closes the connection. `reconnectNow()` skips the remaining backoff
(app foregrounded).

## History

Up to 64 MiB scrollback per block, counted at uncompressed page size. Idle history is
compressed in the background (about 8× on typical output). Restored history on the client is
compressed during decode.

## Remote access

Server listeners: loopback TCP, Unix socket, and with `--tailnet`, an embedded Tailscale node
(libtailscale) that is its own tailnet device. Non-loopback TCP addresses are refused.

Tailnet ports: plain HTTP (`--tailnet-port`, default 80) and HTTPS on 443. The TLS
certificate comes from the node's LocalAPI (`cert`, issued through the tailnet), held in a
rustls certificate resolver and re-requested every 12 hours.

Tailnet admission: for each accepted connection, `whois` on the node's LocalAPI (loopback,
per-process credential) yields the peer's login. Admitted: the node owner's login and
`--tailnet-allow` logins; with `--tailnet-allow-members`, every identified peer. Others are
closed before any request is read. Identification, authorization and the TLS handshake run
in a task per connection with a 10 s limit; the accept loop never waits on a peer. Funnel is never enabled. The auth key is read from a file
or stdin only.

App side: TailscaleKit, libtailscale at the server's pin, as an in-app node named
`wex-iphone`. Started on first connection to a tailnet host, and at launch once enabled.
Login: the node's login URL, opened from the Tailnet screen. Connections to tailnet hosts use
a URLSession routed through the node's SOCKS5 loopback proxy (`ServerEndpoint.session`). No
system VPN profile. Status JSON parsing (`TailnetStatus`) is in WexClient and tested on
Linux.

Known gap: iOS may reclaim the node's loopback proxy listener while the app is suspended; the
session is not yet rebuilt after resume.
