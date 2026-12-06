//! Control channel: JSON text messages.
//!
//! ```text
//! client → server  {"id":1,"method":"block.create","params":{"cols":80,"rows":24}}
//! server → client  {"id":1,"result":{...}}            or {"id":1,"error":{"code":"not_found","message":"..."}}
//! server → client  {"event":"block.exited","seq":7,"data":{"block":"block:…","exit_code":0}}
//! ```
//!
//! Events are small notifications with a strictly increasing `seq`. They name what changed;
//! clients fetch details they care about (`block.get`). A client that sees a gap in `seq`
//! re-lists. `hello` returns the current `seq` so a client can tell what it missed.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use crate::ids::{BlockId, SessionId};
pub use crate::session::*;

/// A request from the client. `id` is chosen by the client and echoed in the response.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Request {
    pub id: u64,
    #[serde(flatten)]
    pub call: Call,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "method", content = "params")]
pub enum Call {
    #[serde(rename = "hello")]
    Hello(Hello),
    #[serde(rename = "block.list")]
    BlockList,
    #[serde(rename = "block.get")]
    BlockGet(BlockRef),
    #[serde(rename = "block.create")]
    BlockCreate(BlockCreate),
    #[serde(rename = "block.close")]
    BlockClose(BlockClose),
    /// Reopens the block closed most recently with `undoable_for_secs`, while it is held.
    #[serde(rename = "block.undo_close")]
    BlockUndoClose,
    /// Returns a one-time ticket for opening the block's data socket.
    #[serde(rename = "block.attach")]
    BlockAttach(BlockAttach),
    /// Sets the block's name; an empty name removes it.
    #[serde(rename = "block.rename")]
    BlockRename(BlockRename),
    /// Reserves a file upload for paths typed into the block; see [`UploadResult`].
    #[serde(rename = "block.upload")]
    BlockUpload(BlockUpload),
    /// Reserves a download of a file a block names; see [`DownloadResult`].
    #[serde(rename = "block.download")]
    BlockDownload(BlockDownload),
    /// Types `data` into the block, as a client's keyboard would.
    #[serde(rename = "block.write")]
    BlockWrite(BlockWrite),
    /// The block's text, history and screen; see [`CaptureResult`].
    #[serde(rename = "block.capture")]
    BlockCapture(BlockCapture),
    /// Asks clients showing this server to show the block (`block.focus` event).
    #[serde(rename = "block.focus")]
    BlockFocus(BlockRef),
    /// Sessions in creation order.
    #[serde(rename = "session.list")]
    SessionList,
    /// A new session, optionally with its first window; returns its [`SessionView`].
    #[serde(rename = "session.create")]
    SessionCreate(SessionCreate),
    /// Closes the session's windows and their blocks.
    #[serde(rename = "session.destroy")]
    SessionDestroy(SessionRef),
    /// The session's windows and layouts.
    #[serde(rename = "session.view")]
    SessionView(SessionRef),
    #[serde(rename = "session.set_label")]
    SessionSetLabel(SessionSetLabel),
    /// A window with new blocks; returns [`NewBlocksResult`].
    #[serde(rename = "session.new_window")]
    SessionNewWindow(NewWindow),
    /// New blocks beside a block or split; returns [`NewBlocksResult`].
    #[serde(rename = "session.new_split")]
    SessionNewSplit(NewSplit),
    /// Closes the window and its blocks.
    #[serde(rename = "session.close_window")]
    SessionCloseWindow(WindowRef),
    #[serde(rename = "session.set_window_label")]
    SessionSetWindowLabel(WindowSetLabel),
    #[serde(rename = "session.move_window")]
    SessionMoveWindow(MoveWindow),
    #[serde(rename = "session.focus_window")]
    SessionFocusWindow(WindowRef),
    #[serde(rename = "session.focus_block")]
    SessionFocusBlock(SessionBlockRef),
    #[serde(rename = "session.focus_direction")]
    SessionFocusDirection(FocusDirectionParams),
    #[serde(rename = "session.focus_next_pane")]
    SessionFocusNextPane(FocusStep),
    #[serde(rename = "session.focus_previous_pane")]
    SessionFocusPreviousPane(FocusStep),
    #[serde(rename = "session.focus_next_window")]
    SessionFocusNextWindow(FocusStep),
    #[serde(rename = "session.focus_previous_window")]
    SessionFocusPreviousWindow(FocusStep),
    #[serde(rename = "session.zoom_block")]
    SessionZoomBlock(ZoomBlock),
    #[serde(rename = "session.resize_pane")]
    SessionResizePane(ResizePane),
    /// Gives every pane of a window the same share of its row or column.
    #[serde(rename = "session.balance_window")]
    SessionBalanceWindow(BalanceWindow),
    #[serde(rename = "session.swap_blocks")]
    SessionSwapBlocks(SwapBlocks),
    /// Places a block beside another, from any window or detached.
    #[serde(rename = "session.move_block")]
    SessionMoveBlock(MoveBlock),
    /// Takes a block out of its window; it keeps running.
    #[serde(rename = "session.detach_block")]
    SessionDetachBlock(SessionBlockRef),
}

impl Call {
    pub fn method(&self) -> &'static str {
        match self {
            Call::Hello(_) => "hello",
            Call::BlockList => "block.list",
            Call::BlockGet(_) => "block.get",
            Call::BlockCreate(_) => "block.create",
            Call::BlockClose(_) => "block.close",
            Call::BlockUndoClose => "block.undo_close",
            Call::BlockAttach(_) => "block.attach",
            Call::BlockRename(_) => "block.rename",
            Call::BlockUpload(_) => "block.upload",
            Call::BlockDownload(_) => "block.download",
            Call::BlockWrite(_) => "block.write",
            Call::BlockCapture(_) => "block.capture",
            Call::BlockFocus(_) => "block.focus",
            Call::SessionList => "session.list",
            Call::SessionCreate(_) => "session.create",
            Call::SessionDestroy(_) => "session.destroy",
            Call::SessionView(_) => "session.view",
            Call::SessionSetLabel(_) => "session.set_label",
            Call::SessionNewWindow(_) => "session.new_window",
            Call::SessionNewSplit(_) => "session.new_split",
            Call::SessionCloseWindow(_) => "session.close_window",
            Call::SessionSetWindowLabel(_) => "session.set_window_label",
            Call::SessionMoveWindow(_) => "session.move_window",
            Call::SessionFocusWindow(_) => "session.focus_window",
            Call::SessionFocusBlock(_) => "session.focus_block",
            Call::SessionFocusDirection(_) => "session.focus_direction",
            Call::SessionFocusNextPane(_) => "session.focus_next_pane",
            Call::SessionFocusPreviousPane(_) => "session.focus_previous_pane",
            Call::SessionFocusNextWindow(_) => "session.focus_next_window",
            Call::SessionFocusPreviousWindow(_) => "session.focus_previous_window",
            Call::SessionZoomBlock(_) => "session.zoom_block",
            Call::SessionResizePane(_) => "session.resize_pane",
            Call::SessionBalanceWindow(_) => "session.balance_window",
            Call::SessionSwapBlocks(_) => "session.swap_blocks",
            Call::SessionMoveBlock(_) => "session.move_block",
            Call::SessionDetachBlock(_) => "session.detach_block",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Hello {
    pub client: Software,
    pub api_revision: u32,
    /// Snapshot format versions the client can decode, newest first.
    pub snapshot_formats: Vec<u16>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Software {
    pub name: String,
    pub version: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HelloResult {
    pub server: Software,
    pub api_revision: u32,
    /// The snapshot format this server will send.
    pub snapshot_format: u16,
    pub hostname: String,
    /// Picked when the server starts: a client that sees it change knows the server
    /// restarted, and that programs it saw running ended.
    #[serde(default)]
    pub instance: String,
    /// Current event sequence number.
    pub seq: u64,
    pub limits: Limits,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Limits {
    pub max_blocks: u32,
    /// Scrollback budget per block, counted at uncompressed page size.
    pub scrollback_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockRef {
    pub block: BlockId,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockClose {
    pub block: BlockId,
    /// Hold the block, running but unlisted, this long (600 at most) so `block.undo_close`
    /// can bring it back. Send it when a person closed the block. 0 or absent: close now.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub undoable_for_secs: Option<u32>,
}

/// Attach to a block, optionally resizing it first.
///
/// Give the client's size whenever it is known: the server resizes before taking the
/// snapshot, so the snapshot already has the client's width. (History pages can't be
/// applied to a terminal whose width changed after READY, so resizing later, while history
/// is still streaming, costs a resync.)
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockAttach {
    pub block: BlockId,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub size: Option<TerminalSize>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockRename {
    pub block: BlockId,
    pub name: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockUpload {
    pub block: BlockId,
    /// File name; only its last path component is used.
    pub name: String,
    /// Exact size in bytes.
    pub size: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockDownload {
    pub block: BlockId,
    /// Absolute, `~/…`, `file://HOST/…`, or relative to the block's working directory.
    pub path: String,
    /// The `version` of a copy the client holds; when it still matches, no ticket is issued.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub if_none_match: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct TerminalSize {
    pub cols: u16,
    pub rows: u16,
    pub cell_width_px: u32,
    pub cell_height_px: u32,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockCreate {
    /// Program and arguments. Empty means the user's login shell.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub command: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cwd: Option<String>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub env: BTreeMap<String, String>,
    pub cols: u16,
    pub rows: u16,
    /// Retrying with the same key returns the first call's response instead of creating
    /// again (see `docs/protocol.md`, idempotency). At most 128 bytes.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub idempotency_key: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockInfo {
    pub id: BlockId,
    pub command: Vec<String>,
    /// Set by a client (`block.rename`); shown instead of the title when not empty.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub name: String,
    pub title: String,
    pub pwd: String,
    /// Name of the PTY's foreground process (the shell, or the program it runs).
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub process: String,
    #[serde(default, skip_serializing_if = "Activity::is_empty")]
    pub activity: Activity,
    /// TCP ports the block's programs listen on, ascending; reach them with
    /// `GET /api/tunnel?port=N`.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub ports: Vec<u16>,
    pub cols: u16,
    pub rows: u16,
    pub state: BlockState,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub exit_code: Option<i32>,
    /// Unix time in milliseconds.
    pub created_at: u64,
}

/// What the block's program says it is doing: its program status (OSC 7501) and its
/// progress (OSC 9;4).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Activity {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub state: Option<ActivityState>,
    /// What a blocked program needs.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub need: Option<ActivityNeed>,
    /// Machine name of the reporting program (`claude-code`, `cargo`).
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub app: String,
    /// One line for people. Untrusted program text.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub message: String,
    /// Percent done, 0–100. Absent: none or indeterminate.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub progress: Option<u8>,
    /// Set while a program reports indeterminate work (OSC 9;4;3).
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub busy: bool,
    /// The last progress report was an error (OSC 9;4;2).
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub failed: bool,
    /// When `state` last changed, Unix milliseconds (server clock).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub since: Option<u64>,
}

impl Activity {
    pub fn is_empty(&self) -> bool {
        *self == Self::default()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ActivityState {
    Idle,
    Working,
    Done,
    Blocked,
    Error,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ActivityNeed {
    Permission,
    Question,
    Auth,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BlockState {
    Running,
    Exited,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockListResult {
    pub blocks: Vec<BlockInfo>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AttachResult {
    /// One-time, short-lived ticket: open `path?ticket=<ticket>` with the data subprotocol.
    pub ticket: String,
    pub path: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UploadResult {
    /// One-time ticket: `PUT url?ticket=<ticket>` with exactly `size` bytes. Valid 120 s.
    pub ticket: String,
    pub url: String,
    /// Absolute path of the file on the server once the PUT succeeds.
    pub path: String,
}

/// At most [`BlockWrite::MAX`] bytes of UTF-8.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockWrite {
    pub block: BlockId,
    pub data: String,
}

impl BlockWrite {
    pub const MAX: usize = 64 * 1024;
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockCapture {
    pub block: BlockId,
    /// Only the last this many lines. Absent: all of history and the screen.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lines: Option<u32>,
}

/// Plain text, no styles; trailing blanks trimmed; lines end with `\n`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CaptureResult {
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadResult {
    /// Absolute path of the file.
    pub path: String,
    pub name: String,
    pub size: u64,
    /// Modification time, Unix milliseconds.
    pub modified_ms: u64,
    /// Opaque; changes when the file does.
    pub version: String,
    /// `version` equals the request's `if_none_match`; `ticket` and `url` are absent.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub not_modified: bool,
    /// One-time ticket: `GET url?ticket=<ticket>`. Valid 120 s.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ticket: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub url: Option<String>,
}

/// Empty result object, for methods that return nothing.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Empty {}

/// A response to [`Request`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Response {
    pub id: u64,
    #[serde(flatten)]
    pub outcome: Outcome,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Outcome {
    Result(serde_json::Value),
    Error(ErrorBody),
}

impl Response {
    pub fn ok<T: Serialize>(id: u64, result: &T) -> Self {
        let value = serde_json::to_value(result).unwrap_or(serde_json::Value::Null);
        Self {
            id,
            outcome: Outcome::Result(value),
        }
    }

    pub fn err(id: u64, code: ErrorCode, message: impl Into<String>) -> Self {
        Self {
            id,
            outcome: Outcome::Error(ErrorBody {
                code,
                message: message.into(),
            }),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ErrorBody {
    pub code: ErrorCode,
    pub message: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ErrorCode {
    BadRequest,
    NotFound,
    UnsupportedRevision,
    LimitReached,
    Internal,
}

/// A server-initiated notification.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Event {
    pub seq: u64,
    #[serde(flatten)]
    pub kind: EventKind,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "event", content = "data")]
pub enum EventKind {
    #[serde(rename = "block.created")]
    BlockCreated { block: BlockId },
    /// Name, title, working directory, size, process or activity changed; fetch with
    /// `block.get`.
    #[serde(rename = "block.updated")]
    BlockUpdated { block: BlockId },
    #[serde(rename = "block.exited")]
    BlockExited { block: BlockId, exit_code: i32 },
    #[serde(rename = "block.closed")]
    BlockClosed { block: BlockId },
    /// The program asked for a desktop notification (OSC 9, OSC 777). Untrusted text.
    #[serde(rename = "block.notification")]
    BlockNotification {
        block: BlockId,
        title: String,
        body: String,
    },
    /// The program rang the bell.
    #[serde(rename = "block.bell")]
    BlockBell { block: BlockId },
    /// Someone asked for the block to be shown (`block.focus`).
    #[serde(rename = "block.focus")]
    BlockFocus { block: BlockId },
    #[serde(rename = "session.created")]
    SessionCreated { session: SessionId },
    /// The last event about the session; its blocks closed with it.
    #[serde(rename = "session.destroyed")]
    SessionDestroyed { session: SessionId },
    /// The session's view changed; fetch it with `session.view` when `revision` is above
    /// the one held.
    #[serde(rename = "session.view_changed")]
    SessionViewChanged { session: SessionId, revision: u64 },
}

/// Anything the server sends on the control socket.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ServerMessage {
    Response(Response),
    Event(Event),
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn request_wire_shape() {
        let req = Request {
            id: 3,
            call: Call::BlockCreate(BlockCreate {
                idempotency_key: None,
                cols: 80,
                rows: 24,
                ..Default::default()
            }),
        };
        assert_eq!(
            serde_json::to_value(&req).unwrap(),
            json!({"id":3,"method":"block.create","params":{"cols":80,"rows":24}})
        );
        let back: Request = serde_json::from_value(serde_json::to_value(&req).unwrap()).unwrap();
        assert_eq!(back, req);
    }

    #[test]
    fn method_without_params() {
        let req: Request = serde_json::from_str(r#"{"id":1,"method":"block.list"}"#).unwrap();
        assert_eq!(req.call, Call::BlockList);
        assert_eq!(
            serde_json::to_value(&req).unwrap(),
            json!({"id":1,"method":"block.list"})
        );
    }

    #[test]
    fn unknown_method_is_an_error() {
        assert!(serde_json::from_str::<Request>(r#"{"id":1,"method":"nope"}"#).is_err());
    }

    #[test]
    fn responses_and_events_are_distinguishable() {
        let ok = ServerMessage::Response(Response::ok(1, &Empty {}));
        let err = ServerMessage::Response(Response::err(2, ErrorCode::NotFound, "no such block"));
        let id = BlockId::new();
        let ev = ServerMessage::Event(Event {
            seq: 9,
            kind: EventKind::BlockExited {
                block: id,
                exit_code: 1,
            },
        });
        assert_eq!(
            serde_json::to_value(&ok).unwrap(),
            json!({"id":1,"result":{}})
        );
        assert_eq!(
            serde_json::to_value(&err).unwrap(),
            json!({"id":2,"error":{"code":"not_found","message":"no such block"}})
        );
        assert_eq!(
            serde_json::to_value(&ev).unwrap(),
            json!({"seq":9,"event":"block.exited","data":{"block":id.to_string(),"exit_code":1}})
        );
        for m in [ok, err, ev] {
            let s = serde_json::to_string(&m).unwrap();
            assert_eq!(serde_json::from_str::<ServerMessage>(&s).unwrap(), m);
        }
    }
}
