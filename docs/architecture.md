# Architecture

```
iPhone app (Swift)                                  Server (Rust)
┌─────────────────────────────────────┐            ┌──────────────────────────────────────────┐
│ SwiftUI shell                       │  control   │ wex-server (tokio, axum)                 │
│  hosts · blocks · settings · keybar │◄──────────►│  /api/control  JSON, revisions, seq      │
│                                     │  WebSocket │  typed UUIDv7 ids, one-time tickets      │
│ Ghostty (Swift over libghostty-vt)  │            ├──────────────────────────────────────────┤
│  one mirror terminal per block      │   data     │ TerminalHost (in-process now; wex-ptyd   │
│  SnapshotStream: head → live → hist │◄──────────►│  process later, so programs survive      │
│ Renderer (Metal, Ghostty's design)  │  WebSocket │  server upgrades)                        │
│ Input: UITextInput + libghostty     │  per block │  per block: PTY + libghostty-vt engine   │
│  key/mouse/paste encoders           │            │  snapshots, compression, Kitty images    │
└─────────────────────────────────────┘            └──────────────────────────────────────────┘
          reachable over the tailnet (tailscale serve), never the public internet
```

## Code map

Both sides have the same three layers. Each layer depends only on the ones above it, and
each has one job:

| Layer | Rust (`server/crates/`) | Swift (`app/WexKit/Sources/`) | Job |
|---|---|---|---|
| Wire | `wex-protocol` | `WexProtocol` | Message and frame types, snapshot record framing. No I/O, no libghostty. |
| Terminal | `wex-term` | `Ghostty` | libghostty-vt wrappers: engine and snapshots (server); terminal, snapshot restore, render state, frame layout, key encoding (app). |
| Service | `wex-server` | `WexClient` | Networking and lifecycles: blocks, channels, backpressure (server); connections, block mirror, reconnecting link (app). |

On top of them, the iOS app (`app/Wex/`) is UI only, one folder per screen:

- `Hosts`: saved servers.
- `Server`: one server's connection and its terminals.
- `Terminal`: an open terminal. `Rendering/` is the only code that draws; `Input/` is the
  touch and keyboard: hardware keys, the key bar, UITextInput for input methods and
  dictation (its document is just the text being composed; committed text goes to the
  terminal), and long-press selection with Copy and Paste. Selection and paste encoding
  themselves live in the Ghostty layer, where they're tested.

Rendering is split so that almost all of it is testable without a GPU:

1. `RenderState` (Ghostty layer) captures what changed in the terminal.
2. `FrameLayout` (Ghostty layer, unit-tested) decides what to draw, in cells: resolved
   colors (inverse, selection), faint text, wide characters, decorations, cursor shape.
3. `QuadBuilder` (app) turns cells into pixel quads, the only place that knows where an
   underline sits in a cell.
4. `TerminalRenderer` (app) rasterizes each glyph once into an atlas and draws every quad
   in one instanced Metal call.

The app has no networking or protocol logic of its own: everything that can be tested
without a screen lives in WexKit.

### Where a change goes

- **A new message or field:** both wire crates, plus a golden fixture
  (`WEX_UPDATE_FIXTURES=1 cargo test`); the Swift fixture tests then fail until Swift
  matches. Then `docs/protocol.md`.
- **Terminal behavior** (modes, rendering data, input): the terminal layer, with a test
  that feeds bytes to a real libghostty terminal.
- **Connection behavior** (attach, reconnect, backpressure): the service layer, with an
  end-to-end test against the real server.
- **Screens and gestures:** the app only.

### What catches a mistake

| If you break… | This fails |
|---|---|
| The wire format on either side | Golden fixture tests (Rust writes them, Swift and Rust check them) |
| Snapshot decoding across languages | `protocol/fixtures/snapshot` and the recorded attach stream in `protocol/fixtures/stream` |
| The Ghostty pin drifting between sides | `scripts/check-ghostty-pin.sh` in CI |
| Server behavior: streaming, resync, multi-client | `wex-server` end-to-end tests (real shells, a libghostty mirror) |
| The Swift client against the server: attach, I/O, reconnect | WexKit's end-to-end and block-link suites (real server process) |
| WexKit on iOS itself | `xcodebuild test` on an iPhone simulator in CI |
| The app build | Unsigned archive in CI (Xcode 27) |

## A block

A block is one PTY, one program and one libghostty-vt terminal. On the server each block has:

- an **actor thread** that owns the libghostty terminal (terminals aren't `Send`). It feeds
  PTY output into the terminal and fans the same bytes out to clients *in the same step*,
  tagged with the block's output offset. Snapshots are taken on this thread between those
  steps, so a snapshot and the live stream after it always line up exactly.
- a **reader** thread that hands PTY output to the actor as soon as it is read (no timers),
- a **writer** thread, so a program that stops reading input can't stall output,
- a **waiter** thread for the exit status.

Only the server's terminal answers programs' queries (device attributes, cursor position,
cell size). Client mirrors never reply. Programs get exactly one answer and never hang
waiting while no client is attached.

## Attach: snapshot, then stream

libghostty-vt snapshots are ordered for this: terminal state and the active screen, a
`READY` marker, then history pages newest to oldest, with Kitty image pixels interleaved. On
attach the server:

1. takes a snapshot on the block's thread at output offset *N*,
2. sends `SnapshotBegin{offset: N}` and the head (everything through `READY`) at once,
3. then sends live output (offset ≥ *N*) with priority, filling idle time with
   record-aligned, deflated history chunks until `SnapshotEnd`.

The app decodes to `READY` as soon as the head arrives (well under a millisecond), renders,
applies live output, and prepends history as it streams in. Attach time doesn't depend on
history size.

The client passes its size when it attaches, so the server resizes before taking the
snapshot. libghostty drops history pages if the width changes after `READY`. If that still
happens mid-restore, the app keeps the live screen and asks for a fresh snapshot.

libghostty's decoder pulls bytes through a callback that must not run dry, so the app only
calls it when its record index (`SnapshotRecordIndex`) shows that the next unit plus two
records of lookahead are buffered. A test feeds a real snapshot in awkward chunks under
exactly this rule, with a reader that fails instead of blocking.

## Backpressure

Each client has a byte counter for queued live output. Past 1 MiB behind, the server stops
queueing for it; once its socket drains, it gets a fresh snapshot and continues from there.
Clients never see a corrupted stream, and the server never buffers without bound. Output
offsets let a client detect any gap and ask for a resync.

## History

Each block keeps up to 64 MiB of scrollback, counted at uncompressed page size. Idle history
is compressed in the background (about 8× smaller on typical output), and restored history
is compressed while it decodes, so memory stays low on both sides.

## Security model (current)

The server binds loopback and a Unix socket only, and refuses other addresses. Remote access
goes through `tailscale serve`, which limits it to your tailnet. Identity checks (tailnet
`whois`) and an embedded tailnet node are planned; see [decisions](decisions.md).
