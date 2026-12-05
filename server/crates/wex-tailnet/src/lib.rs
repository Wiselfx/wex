//! Embedded Tailscale node for wex-server, on libtailscale (tsnet).
//!
//! The node joins the tailnet as its own device, from state kept in a directory, with no
//! system `tailscaled`. Connections arrive as Unix stream sockets. Peer identity comes from
//! the node's LocalAPI (`whois`); authorization is the caller's decision.
//!
//! - [`Node`]: start, status, listen.
//! - [`Listener`]: incoming tailnet connections with their remote addresses.
//! - [`LocalApi`]: `whois` for a connection's remote address; TLS certificates.

mod ffi;
mod listener;
mod local_api;
mod node;
mod status;

pub use listener::{Conn, Listener};
pub use local_api::{LocalApi, Peer};
pub use node::{Node, Options};
pub use status::{BackendState, Status};

/// A libtailscale call failed.
#[derive(Debug, thiserror::Error)]
#[error("tailscale {op}: {message}")]
pub struct Error {
    pub op: &'static str,
    pub message: String,
}

pub type Result<T> = std::result::Result<T, Error>;
