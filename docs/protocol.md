# Wire protocol (revision 1)

Two WebSocket channels. Constants: `wex-protocol` (Rust), `WexProtocol` (Swift). Golden
examples of every message: `protocol/fixtures/`, checked by both test suites.

Requests with an `Origin` header get 403: browsers send it on every WebSocket handshake
and cross-origin request, Wex clients never do. A web page open on a machine that reaches
the server, its loopback included, therefore cannot use it.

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

The first request is `hello`. Rejected: `api_revision` newer than the server's; no common
snapshot format.

| Method | Params | Result |
|---|---|---|
| `hello` | `client{name,version}`, `api_revision`, `snapshot_formats[]` | `server`, `api_revision`, `snapshot_format`, `hostname`, `seq`, `limits` |
| `block.list` | none | `blocks[]` |
| `block.get` | `block` | `BlockInfo` |
| `block.create` | `command[]?`, `cwd?` (`~` expanded; must exist), `env{}?`, `cols`, `rows` | `BlockInfo` |
| `block.close` | `block`, `undoable_for_secs?` | `{}` |
| `block.undo_close` | none | `BlockInfo` of the reopened block |
| `block.rename` | `block`, `name` (empty: none; control characters removed, 100 max) | `{}` |
| `block.upload` | `block`, `name`, `size` (exact bytes, 1 GiB max) | `ticket`, `url`, `path` |
| `block.download` | `block`, `path`, `if_none_match?` | `path`, `name`, `size`, `modified_ms`, `version`, `not_modified?`, `ticket?`, `url?` |
| `block.write` | `block`, `data` (UTF-8, 64 KiB max), typed as by a keyboard | `{}` |
| `block.focus` | `block` | `{}`; sends the `block.focus` event |
| `block.capture` | `block`, `lines?` (the last N only) | `text`: plain text of history and screen, trailing blanks trimmed |
| `block.attach` | `block`, `size?{cols, rows, cell_width_px, cell_height_px}` | `ticket`, `path`: a one-time ticket for the data socket, valid 30 s |

`size` in `block.attach`: the server resizes the block before taking the snapshot, so the
snapshot has the client's width. libghostty cannot apply history pages to a terminal whose
width changed after `READY`. A width change while history streams (rotation, another client):
the client keeps the live screen, discards the rest of that snapshot and sends `Resync`.
Clients that know their size send it.

`BlockInfo`: `id`, `command[]`, `name`, `title`, `pwd`, `process` (PTY foreground process),
`activity`, `cols`, `rows`, `state` (`running`, `exited`), `exit_code?`, `created_at` (Unix
ms). `name`, `process` and `activity` are omitted when empty.

`activity`: the program's own status report (OSC 7501) and progress (OSC 9;4). `state?`
(`idle`, `working`, `done`, `blocked`, `error`), `need?` (`permission`, `question`, `auth`),
`app`, `message`, `progress?` (0 to 100), `busy`, `failed`. Program text, cleaned of control
and formatting characters, 300 bytes max. With several records (OSC 7501 ids), the root record,
else the most urgent. Working and blocked records end at the next prompt (OSC 133 `A`) and on
exit.

Events are notify-then-fetch: `block.created`, `block.updated` (name, title, directory, size,
process or activity; fetch with `block.get`), `block.exited {exit_code}`, `block.closed`.
Carrying data: `block.notification {block, title, body}` (OSC 9, OSC 777; program text,
cleaned), `block.bell {block}` (at most every 500 ms), `block.focus {block}` (after a
`block.focus` call: clients showing the server show the block). `seq` increases by one
per event. Events with `seq` at or below the value returned by `hello` are stale. A client
that falls too far behind is disconnected; it reconnects and re-lists.

Uploads. `block.upload` reserves a file; `path` is where it will be (absolute, on the
server). The client sends exactly `size` bytes with `PUT url?ticket=…` within 120 s; the
ticket works once. 204: the file is at `path`. 400: fewer bytes; 413: more; 403: unknown or
used ticket. The file is written beside `path` and renamed into place when complete, so
`path` never names a partial file. Files live in `$XDG_CACHE_HOME/wex/uploads/<id>/` (mode
0600, folders 0700) and are removed after 7 days. Only the last component of `name` is used.
The client types the paths (shell-quoted) into the terminal or adds them to its composer
draft. At most 32 reservations wait at once (`limit_reached`).

Ports. `BlockInfo.ports` lists the TCP ports in LISTEN state owned by processes in the
block's session (its shell and what it started), looked up every 2 s (Linux; empty
elsewhere); a change sends `block.updated`. `GET /api/tunnel?port=N` with subprotocol
`wex.tunnel.v1` carries one TCP connection to the server's loopback port N (IPv4, then
IPv6) as binary frames both ways. The connection is made before the upgrade: a closed port
answers 502, port 0 answers 400. A close from the client shuts down the TCP write half; the
TCP peer closing sends its last bytes, then a close. The app serves each forwarded port on
the device's loopback (same number when free) and opens it in the in-app browser.

Undoable close. With `undoable_for_secs` above zero (600 at most), `block.close` keeps the
program running, unlisted, and sends `block.closed` at once; `block.get` and `block.attach`
answer `not_found`. `block.undo_close` lists the most recently held block again (same ID,
history intact), sends `block.created` and returns its `BlockInfo`; calling again reopens
the one before. The hold ends the program when it runs out. At most 16 blocks are held;
the oldest closes beyond that. `not_found`: nothing held. `limit_reached`: the block limit
is full. Events may still name a held block; `block.get` then answers `not_found`.

Downloads. `block.download` names a file as a terminal shows it: absolute, `~/…`,
`file://HOST/…` (percent-decoded; HOST ignored), or relative to the block's working
directory (OSC 7). Regular files up to 1 GiB. The result describes the resolved file;
`GET url?ticket=…` within 120 s returns its bytes (200; 403 for an unknown or used ticket).
`version` changes with the file; a request whose `if_none_match` equals it gets
`not_modified: true` and no ticket, so a cached copy is reused. Errors: `not_found`;
`bad_request` for a directory or a file over the limit; `limit_reached` past 32 waiting
tickets. Any file the server user can read is served: clients can already run commands.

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
with no gaps. On a gap the client sends `Resync`.

**Snapshots** are libghostty-vt snapshots, format version 1. The format is versioned
separately from the library and is not ABI-stable; app and server embed the same Ghostty
commit (`ghostty.pin`).
