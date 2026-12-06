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
IPv6) as binary frames both ways; with `&host=H`, to port N on H as the server resolves it
(a machine on the server's network; at most 253 characters, no spaces). The connection is
made before the upgrade: a closed port or unknown host answers 502, port 0 or a bad host
400. A close from the client shuts down the TCP write half; the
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

Sessions. A session holds windows in order, one active. A window holds a layout: a binary
tree whose leaves are blocks and whose inner nodes are splits. A split has an `id`
(`split:…`), a `direction` (`horizontal`: `before` left, `after` right; `vertical`:
`before` above, `after` below) and a `ratio` (the `before` part's share, above 0 and below
1). Each window has a focused block and at most one zoomed block, which fills the window
while the layout stays as it is underneath. A block is in at most one window of all
sessions. Blocks made with `block.create`, and blocks taken out with `detach_block`, are in
no window (detached) and keep running.

| Method | Params | Result |
|---|---|---|
| `session.list` | none | `sessions: [{id, label, revision, windows, blocks}]` |
| `session.create` | `label?`, `layout?`, `size?{cols, rows}` | `SessionView` |
| `session.view` | `session` | `SessionView` |
| `session.destroy` | `session` | `{}`; closes its blocks |
| `session.set_label` | `session`, `label` (empty: the picked label) | `{}` |
| `session.new_window` | `session`, `layout`, `label?`, `focus?` (default true), `size?` | `window`, `blocks[]` |
| `session.new_split` | `session`, `anchor?` (block or split ID) or `window?`, `direction`, `side?` (`before`, `after`; default `after`), `ratio?`, `layout`, `focus?` (default false), `size?` | `window`, `blocks[]` |
| `session.close_window` | `session`, `window?` | `{}`; closes its blocks |
| `session.set_window_label` | `session`, `window`, `label` | `{}` |
| `session.move_window` | `session`, `window`, `before_window?` (absent: last) | `{}` |
| `session.focus_window` | `session`, `window` | `{}` |
| `session.focus_block` | `session`, `block` | `{}`; activates its window |
| `session.focus_direction` | `session`, `direction` (`left`, `right`, `up`, `down`), `wrap?` | `{}` |
| `session.focus_next_pane`, `focus_previous_pane` | `session`, `wrap?` | `{}`; layout order |
| `session.focus_next_window`, `focus_previous_window` | `session`, `wrap?` | `{}` |
| `session.zoom_block` | `session`, `block?` or `window?`, `zoom?` (absent: switch) | `{}` |
| `session.resize_pane` | `session`, `direction`, `before_block`, `after_block`, `ratio` | `{}` |
| `session.balance_window` | `session`, `window?` (absent: active), `keep_resized?` | `{}`; panes side by side get equal shares; with `keep_resized`, splits whose divider was dragged keep their ratio |
| `session.swap_blocks` | `session`, `block`, `other_block` | `{}` |
| `session.move_block` | `session`, `block`, `anchor` (a block), `direction?` (default `horizontal`), `side?`, `ratio?` | `{}` |
| `session.detach_block` | `session`, `block` | `{}` |

`block.create`, `session.create`, `session.new_window` and `session.new_split` take an
optional `idempotency_key` (a string of at most 128 bytes; longer: `bad_request`, nothing
created). A later call to the same method with the same key creates nothing and returns the
first call's result, so a client that lost the answer to a timeout or a dropped connection
can send the request again. Only successes are remembered; a failed call runs again. Keys
are compared alone, never the rest of the request. They live in memory for 10 minutes, at
most 1024 of them, and are forgotten when the server restarts. A replayed result says what
the first call did, not what exists now. An absent or empty key asks for nothing.

`layout` describes new blocks: `{"block": {command?, cwd?, env?, name?}}` or `{"split":
{direction, ratio?, before, after}}`, nested; 16 blocks per window at most. Every block of a
layout starts, or none does. `size` applies to each new block until a client resizes it
(default 80×24). Absent `anchor` and `window`: the active window's focused block.
`new_split` divides the anchor's space; a split anchor puts the new part beside everything
under that split. Without `window`, focus and zoom calls act on the active window.

`SessionView`: `id`, `label`, `revision`, `active_window?`, `windows: [{id, label,
is_active, focused_block, zoomed_block?, layout}]`. A layout node is `{rect, block}` or
`{rect, split: {id, direction, ratio, before, after}}`; `rect {x, y, width, height}` is in
fractions of the window, from its top-left corner. `revision` rises with every change.

Rules. A closed block leaves its layout: the other half of its split takes the split's
place, and focus moves to it. A window whose last block leaves closes; the window after it
(else before) becomes active. An undoable close remembers where the block was; undo puts it
back beside the same neighbour, else in a new window of its session. Focusing another block
ends the window's zoom. `focus_direction` picks the block nearest the edge, then one level
with the focused block, then the nearest center. `resize_pane` sets the innermost split in
`direction` with `before_block` on its before side and `after_block` on its after side.
`swap_blocks` exchanges places, across windows too; focus follows a block that was focused
in the active window. `move_block` takes a block from any window or from detached and puts
it beside `anchor`. Limits: 32 sessions, 32 windows per session (`limit_reached`).

Session events: `session.created {session}`, `session.destroyed {session}`,
`session.view_changed {session, revision}`. Fetch `session.view` when `revision` is above
the one held. Labels: the server picks two words (`amber-harbor`) for a session and
`Window N` for a window; a label of 128 characters or fewer, without control characters,
replaces it.

Error codes: `bad_request`, `not_found`, `unsupported_revision`, `limit_reached`, `internal`.

IDs are typed UUIDv7 strings: `block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e2f`; also
`session:`, `window:` and `split:`.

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
