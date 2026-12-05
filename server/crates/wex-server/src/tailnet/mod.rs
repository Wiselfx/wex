//! `--tailnet`: wex-server as its own device on the tailnet.
//!
//! The embedded node (libtailscale) listens on a plain HTTP port and on 443 (HTTPS, when
//! the tailnet issues certificates). Every connection is identified through the node's
//! LocalAPI before any byte of it is read; connections from logins outside [`Access`] are
//! closed. Login state is polled and logged, including the interactive login URL. Funnel is
//! never enabled.

mod access;
mod admit;
mod tls;

use std::{path::PathBuf, sync::Arc, time::Duration};

use tokio::{net::UnixStream, sync::watch};
use tokio_rustls::{TlsAcceptor, server::TlsStream};
use wex_tailnet::{BackendState, Node, Options, Status};

pub use access::Access;
pub use admit::Admitted;

/// TLS port. Fixed: the address is `https://HOSTNAME.TAILNET.ts.net/`.
pub const HTTPS_PORT: u16 = 443;

/// Tailnet configuration from the command line.
#[derive(Debug, Clone)]
pub struct TailnetConfig {
    pub hostname: String,
    pub dir: PathBuf,
    /// Plain HTTP port.
    pub port: u16,
    /// Logins allowed in addition to the node's owner.
    pub allow: Vec<String>,
    /// Admit every identified tailnet peer.
    pub allow_members: bool,
    pub auth_key: Option<String>,
}

/// The node's two listeners. Serve each with `axum::serve`.
pub struct Tailnet {
    pub http: Admitted<UnixStream>,
    pub https: Admitted<TlsStream<UnixStream>>,
    /// `https://NAME.TAILNET.ts.net` once the certificate is installed.
    pub url: watch::Receiver<Option<String>>,
}

/// Starts the node, listens on both ports, and begins watching login state and fetching
/// the certificate. Requires a tokio runtime.
pub fn start(config: &TailnetConfig) -> anyhow::Result<Tailnet> {
    anyhow::ensure!(
        config.port != HTTPS_PORT,
        "--tailnet-port {HTTPS_PORT} is the HTTPS port"
    );
    let node = Arc::new(Node::start(&Options {
        dir: config.dir.clone(),
        hostname: config.hostname.clone(),
        auth_key: config.auth_key.clone(),
        control_url: None,
        ephemeral: false,
        log: std::env::var_os("WEX_TAILNET_LOG").is_some(),
    })?);
    let api = node.local_api()?;
    let access = Arc::new(Access::new(config.allow.clone(), config.allow_members));
    let certs = Arc::new(tls::Certificates::default());
    let acceptor = TlsAcceptor::from(Arc::new(tls::server_config(certs.clone())?));
    tracing::info!(
        "tailnet: starting {} (state in {})",
        config.hostname,
        config.dir.display()
    );

    let http = admit::admit(
        node.clone(),
        node.listen(config.port)?,
        api.clone(),
        access.clone(),
        |stream| async { Ok(stream) },
    );
    let https = admit::admit(
        node.clone(),
        node.listen(HTTPS_PORT)?,
        api.clone(),
        access.clone(),
        move |stream| {
            let acceptor = acceptor.clone();
            async move { acceptor.accept(stream).await }
        },
    );

    let (status_tx, status_rx) = watch::channel(Status {
        backend: BackendState::NoState,
        auth_url: None,
        dns_name: None,
        ips: vec![],
        owner: None,
        cert_domains: vec![],
    });
    watch_status(node, access, config.port, status_tx);
    let (url_tx, url) = watch::channel(None);
    tokio::spawn(tls::refresh(api, certs, status_rx, url_tx));
    Ok(Tailnet { http, https, url })
}

/// Polls status every 2 s: updates the owner, publishes the status, and logs changes (the
/// login URL while login is pending, the address once running).
///
/// A detached thread: `Node::status` blocks, and a blocking task that never returns would
/// hold up runtime shutdown.
fn watch_status(node: Arc<Node>, access: Arc<Access>, port: u16, publish: watch::Sender<Status>) {
    let spawned = std::thread::Builder::new()
        .name("tailnet-status".into())
        .spawn(move || {
            let mut last: Option<(BackendState, Option<String>)> = None;
            loop {
                match node.status() {
                    Ok(status) => {
                        access.set_owner(status.owner.clone());
                        let key = (status.backend.clone(), status.auth_url.clone());
                        if last.as_ref() != Some(&key) {
                            log_change(&status, &access, port);
                            last = Some(key);
                        }
                        publish.send_if_modified(|current| {
                            let changed = *current != status;
                            *current = status;
                            changed
                        });
                    }
                    Err(e) => tracing::debug!("tailnet: {e}"),
                }
                std::thread::sleep(Duration::from_secs(2));
            }
        });
    if let Err(e) = spawned {
        tracing::error!("tailnet: status thread: {e}");
    }
}

fn log_change(status: &Status, access: &Access, port: u16) {
    match (&status.backend, &status.auth_url) {
        (BackendState::Running, _) => {
            let name = status.dns_name.as_deref().unwrap_or("?");
            let url = if port == 80 {
                format!("http://{name}/")
            } else {
                format!("http://{name}:{port}/")
            };
            tracing::info!(
                "tailnet: up at {url} [{}]; allowed: {}",
                status.ips.join(" "),
                access.describe()
            );
        }
        (_, Some(url)) => tracing::warn!("tailnet: login required: {url}"),
        (state, None) => tracing::info!("tailnet: {state:?}"),
    }
}
