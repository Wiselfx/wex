//! The Wex wire protocol, shared by the server and (mirrored in Swift) the app.
//!
//! Two WebSocket channels, as described in `docs/protocol.md`:
//!
//! - **control** (`/api/control`, subprotocol [`CONTROL_SUBPROTOCOL`]): JSON requests,
//!   responses and sequenced events. See [`control`].
//! - **data** (`/api/data`, subprotocol [`DATA_SUBPROTOCOL`]): one socket per attached
//!   block, carrying binary frames. See [`data`].
//!
//! Terminal state travels as libghostty-vt snapshots; [`snapshot`] frames them on record
//! boundaries without needing libghostty itself.

pub mod control;
pub mod data;
pub mod ids;
pub mod session;
pub mod snapshot;

/// Protocol revision. Bump on any wire change; clients send theirs in `hello`.
pub const API_REVISION: u32 = 1;

/// libghostty-vt snapshot format version this build produces. It is versioned separately from
/// the library and is not ABI-stable, so server and app pin the same Ghostty revision.
pub const SNAPSHOT_FORMAT: u16 = 1;

pub const CONTROL_SUBPROTOCOL: &str = "wex.control.v1";
pub const DATA_SUBPROTOCOL: &str = "wex.data.v1";
pub const CONTROL_PATH: &str = "/api/control";
pub const DATA_PATH: &str = "/api/data";
/// `GET /api/tunnel?port=N`: a WebSocket carrying one TCP connection to the server's
/// loopback port N, as binary frames both ways.
pub const TUNNEL_PATH: &str = "/api/tunnel";
pub const TUNNEL_SUBPROTOCOL: &str = "wex.tunnel.v1";
