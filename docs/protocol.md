# Wire protocol (revision 1)

Two WebSocket channels. Constants live in `wex-protocol` (Rust) and `WexProtocol` (Swift);
`protocol/fixtures/` holds golden examples of every message, checked by both test suites.

## Control: `GET /api/control`, subprotocol `wex.control.v1`

JSON text messages.

```jsonc
// request
{"id": 3, "method": "block.create", "params": {"cols": 80, "rows": 24}}
// response
{"id": 3, "result": { /* BlockInfo */ }}
{"id": 3, "error": {"code": "not_found", "message": "no such block"}}
// event
{"seq": 18, "event": "block.exited", "data": {"block": "block:0193…", "exit_code": 0}}
```

The first request must be `hello`. The server rejects clients whose `api_revision` is newer
than its own, or that can't decode its snapshot format.

| Method | Params | Result |
|---|---|---|
| `hello` | `client{name,version}`, `api_revision`, `snapshot_formats[]` | `server`, `api_revision`, `snapshot_format`, `hostname`, `seq`, `limits` |
| `block.list` | none | `blocks[]` |
| `block.get` | `block` | `BlockInfo` |
| `block.create` | `command[]?`, `cwd?`, `env{}?`, `cols`, `rows` | `BlockInfo` |
| `block.close` | `block` | `{}` |
| `block.attach` | `block`, `size?{cols, rows, cell_width_px, cell_height_px}` | `ticket`, `path`: a one-time ticket for the data socket, valid 30 s |

Always send `size` with `block.attach` when the client knows it. The server resizes the
block first, so the snapshot is taken at the client's width. libghostty can't apply history
pages to a terminal whose width changed after the snapshot's `READY` point. If the width
changes while history is still streaming (a rotation, another client), the client keeps the
live screen, ignores the rest of that snapshot and sends `Resync`.

Events are notify-then-fetch: `block.created`, `block.updated` (title, directory or size;
fetch with `block.get`), `block.exited {exit_code}`, `block.closed`. `seq` increases by one
per event. Ignore events with `seq` at or below the one `hello` returned. A client that falls
too far behind is disconnected; it reconnects and re-lists.

Error codes: `bad_request`, `not_found`, `unsupported_revision`, `limit_reached`, `internal`.

IDs are typed UUIDv7 strings: `block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e2f`.

## Data: `GET /api/data?ticket=…`, subprotocol `wex.data.v1`

One socket per attached block. Binary frames `[u8 kind][payload]`, little-endian integers.

| Kind | Direction | Payload |
|---|---|---|
| `0x01` SnapshotBegin | server→client | `u64 offset`, `u64 length`, `u8 compression` (0 none, 1 raw DEFLATE) |
| `0x02` SnapshotChunk | server→client | compressed bytes; decompress to whole snapshot records, the first ending at `READY` |
| `0x03` SnapshotEnd | server→client | none |
| `0x04` Output | server→client | `u64 offset`, raw PTY bytes |
| `0x05` Size | server→client | `u64 offset`, `u16 cols`, `u16 rows`: the terminal was resized at this point in the stream |
| `0x06` Exited | server→client | `i32 code` |
| `0x81` Input | client→server | bytes for the PTY (already encoded by libghostty's key, mouse and paste encoders) |
| `0x82` Resize | client→server | `u16 cols`, `u16 rows`, `u32 cell_width_px`, `u32 cell_height_px` |
| `0x83` Resync | client→server | none: discard the stream, send a fresh snapshot |

**Offsets.** A block's output offset counts PTY bytes since it started. After a snapshot at
offset *N*, every `Output` and `Size` frame carries the offset it applies at, starting at *N*
with no gaps. On a gap, send `Resync`.

**Snapshots** are libghostty-vt snapshots, format version 1. The format is versioned
separately from the library and is not ABI-stable, so the app and server embed the same
Ghostty commit (`ghostty.pin`).
