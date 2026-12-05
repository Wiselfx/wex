//! wex-server: a latency-first terminal server built on libghostty-vt.
//!
//! See `docs/architecture.md` and `docs/protocol.md` in the repository.

pub mod api;
pub mod block;
pub mod config;
pub mod events;
pub mod host;
pub mod process;
pub mod shell;
#[cfg(feature = "tailnet")]
pub mod tailnet;
pub mod tickets;
pub mod upload;

use std::sync::Arc;

use axum::{
    Json, Router,
    routing::{get, put},
};
use wex_protocol::{API_REVISION, CONTROL_PATH, DATA_PATH, SNAPSHOT_FORMAT};

pub use config::Config;

pub const UPLOAD_PATH: &str = "/api/upload";

/// Shared server state.
pub struct App {
    pub config: Arc<Config>,
    pub events: Arc<events::Events>,
    pub host: host::Host,
    pub tickets: tickets::Tickets,
    pub uploads: upload::Uploads,
    pub hostname: String,
}

impl App {
    pub fn new(config: Config) -> Arc<Self> {
        let config = Arc::new(config);
        let events = Arc::new(events::Events::default());
        Arc::new(Self {
            host: host::Host::new(config.clone(), events.clone()),
            uploads: upload::Uploads::new(config.uploads_dir.clone()),
            config,
            events,
            tickets: tickets::Tickets::default(),
            hostname: hostname(),
        })
    }
}

pub fn router(app: Arc<App>) -> Router {
    Router::new()
        .route(CONTROL_PATH, get(api::control::upgrade))
        .route(DATA_PATH, get(api::data::upgrade))
        .route(UPLOAD_PATH, put(upload::put))
        .route("/api/health", get(health))
        .with_state(app)
}

async fn health() -> Json<serde_json::Value> {
    Json(serde_json::json!({
        "name": "wex-server",
        "version": env!("CARGO_PKG_VERSION"),
        "api_revision": API_REVISION,
        "snapshot_format": SNAPSHOT_FORMAT,
    }))
}

fn hostname() -> String {
    std::fs::read_to_string("/proc/sys/kernel/hostname")
        .or_else(|_| std::fs::read_to_string("/etc/hostname"))
        .map(|s| s.trim().to_owned())
        .unwrap_or_else(|_| "localhost".into())
}
