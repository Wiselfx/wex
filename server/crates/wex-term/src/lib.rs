//! Wex's libghostty-vt layer.
//!
//! - [`engine::Engine`]: the server-side terminal of a block.
//! - [`mirror::Mirror`]: a client-side mirror that applies data-channel frames (the reference
//!   for the Swift app, and the oracle for end-to-end tests).

pub mod activity;
pub mod engine;
pub mod mirror;

pub use engine::{Effects, Engine, EngineConfig, Notification};
pub use libghostty_vt;
pub use mirror::{Mirror, MirrorError};
