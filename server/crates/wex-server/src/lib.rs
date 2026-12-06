//! wex-server: a latency-first terminal server built on libghostty-vt.
//!
//! See `docs/architecture.md` and `docs/protocol.md` in the repository.

pub mod api;
pub mod block;
pub mod client;
pub mod config;
pub mod download;
pub mod events;
pub mod host;
pub mod idempotency;
pub mod layout;
pub mod persist;
pub mod ports;
pub mod process;
pub mod shell;
#[cfg(feature = "tailnet")]
pub mod tailnet;
pub mod tickets;
pub mod upload;

use std::sync::Arc;

use axum::{
    Json, Router,
    extract::{Request, State},
    http::{StatusCode, header},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{get, put},
};
use wex_protocol::{API_REVISION, CONTROL_PATH, DATA_PATH, SNAPSHOT_FORMAT, TUNNEL_PATH};

pub use config::Config;

pub const UPLOAD_PATH: &str = "/api/upload";
pub const DOWNLOAD_PATH: &str = "/api/download";

/// Shared server state.
pub struct App {
    pub config: Arc<Config>,
    pub events: Arc<events::Events>,
    pub host: host::Host,
    pub tickets: tickets::Tickets,
    /// Responses of create calls by key, for safe retries.
    pub idempotency: idempotency::Idempotency,
    pub uploads: upload::Uploads,
    pub downloads: download::Downloads,
    pub hostname: String,
    /// Random per start; clients compare it across reconnects to notice a restart.
    pub instance: String,
    /// The address remote clients use (tailnet HTTPS), once known.
    pub url: std::sync::RwLock<Option<String>>,
}

impl App {
    pub fn new(config: Config) -> Arc<Self> {
        let config = Arc::new(config);
        let events = Arc::new(events::Events::default());
        Arc::new(Self {
            host: host::Host::new(config.clone(), events.clone()),
            uploads: upload::Uploads::new(config.uploads_dir.clone()),
            downloads: Default::default(),
            config,
            events,
            tickets: tickets::Tickets::default(),
            idempotency: Default::default(),
            hostname: hostname(),
            instance: uuid::Uuid::new_v4().to_string(),
            url: Default::default(),
        })
    }
}

pub fn router(app: Arc<App>) -> Router {
    Router::new()
        .route(CONTROL_PATH, get(api::control::upgrade))
        .route(DATA_PATH, get(api::data::upgrade))
        .route(TUNNEL_PATH, get(api::tunnel::upgrade))
        .route(UPLOAD_PATH, put(upload::put))
        .route(DOWNLOAD_PATH, get(download::get))
        .route("/api/health", get(health))
        .layer(middleware::from_fn(refuse_browsers))
        .with_state(app)
}

/// Refuses requests that carry `Origin`: browsers send it on every WebSocket handshake and
/// cross-origin request, Wex clients never do. Without this, any web page open on a machine
/// that reaches the server (its loopback included) could open the control socket and run
/// commands.
async fn refuse_browsers(request: Request, next: Next) -> Response {
    if request.headers().contains_key(header::ORIGIN) {
        return (StatusCode::FORBIDDEN, "browser requests are refused\n").into_response();
    }
    next.run(request).await
}

/// Server identity, and `url` (the tailnet address) for `wex-server pair`.
async fn health(State(app): State<Arc<App>>) -> Json<serde_json::Value> {
    let url = app.url.read().unwrap_or_else(|e| e.into_inner()).clone();
    Json(serde_json::json!({
        "name": "wex-server",
        "version": env!("CARGO_PKG_VERSION"),
        "api_revision": API_REVISION,
        "snapshot_format": SNAPSHOT_FORMAT,
        "hostname": app.hostname,
        "url": url,
    }))
}

fn hostname() -> String {
    std::fs::read_to_string("/proc/sys/kernel/hostname")
        .or_else(|_| std::fs::read_to_string("/etc/hostname"))
        .map(|s| s.trim().to_owned())
        .unwrap_or_else(|_| "localhost".into())
}
