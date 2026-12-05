//! `--tailnet`: wex-server as its own device on the tailnet.
//!
//! The embedded node (libtailscale) listens on a tailnet port. Every connection is
//! identified through the node's LocalAPI before any HTTP is read; connections from logins
//! other than the node's owner and the allow-list are closed. Login state is polled and
//! logged, including the interactive login URL. Funnel is never enabled.

use std::{
    io,
    path::PathBuf,
    sync::{Arc, RwLock},
    time::Duration,
};

use tokio::net::UnixStream;
use wex_tailnet::{BackendState, Listener, LocalApi, Node, Options, Peer};

/// Tailnet configuration from the command line.
#[derive(Debug, Clone)]
pub struct TailnetConfig {
    pub hostname: String,
    pub dir: PathBuf,
    pub port: u16,
    /// Logins allowed in addition to the node's owner.
    pub allow: Vec<String>,
    /// Admit every identified tailnet peer.
    pub allow_members: bool,
    pub auth_key: Option<String>,
}

/// Who may connect: the owner of the node (once known), an explicit allow-list, or, with
/// `members`, every peer the tailnet identifies (its access rules already admitted them).
#[derive(Debug, Default)]
pub struct Access {
    owner: RwLock<Option<String>>,
    allow: Vec<String>,
    members: bool,
}

impl Access {
    pub fn new(allow: Vec<String>, members: bool) -> Access {
        Access {
            owner: RwLock::new(None),
            allow,
            members,
        }
    }

    pub fn set_owner(&self, owner: Option<String>) {
        *self.owner.write().unwrap_or_else(|e| e.into_inner()) = owner;
    }

    pub fn permits(&self, peer: &Peer) -> bool {
        if self.members {
            return true;
        }
        let owner = self.owner.read().unwrap_or_else(|e| e.into_inner());
        owner.as_deref() == Some(peer.login.as_str()) || self.allow.contains(&peer.login)
    }

    fn describe(&self) -> String {
        if self.members {
            return "every tailnet member".into();
        }
        let owner = self.owner.read().unwrap_or_else(|e| e.into_inner());
        let mut logins: Vec<&str> = owner.iter().map(String::as_str).collect();
        logins.extend(self.allow.iter().map(String::as_str));
        if logins.is_empty() {
            "nobody (tagged node, empty --tailnet-allow)".into()
        } else {
            logins.join(", ")
        }
    }
}

/// A started node with its listener. Serve it with `axum::serve`.
pub struct TailnetListener {
    _node: Arc<Node>,
    listener: Listener,
    api: LocalApi,
    access: Arc<Access>,
}

/// Starts the node, listens on the tailnet port and begins watching login state.
pub fn start(config: &TailnetConfig) -> anyhow::Result<TailnetListener> {
    let node = Arc::new(Node::start(&Options {
        dir: config.dir.clone(),
        hostname: config.hostname.clone(),
        auth_key: config.auth_key.clone(),
        control_url: None,
        ephemeral: false,
        log: std::env::var_os("WEX_TAILNET_LOG").is_some(),
    })?);
    let listener = node.listen(config.port)?;
    let api = node.local_api()?;
    let access = Arc::new(Access::new(config.allow.clone(), config.allow_members));
    tracing::info!(
        "tailnet: starting {} (state in {})",
        config.hostname,
        config.dir.display()
    );
    watch(node.clone(), access.clone(), config.port);
    Ok(TailnetListener {
        _node: node,
        listener,
        api,
        access,
    })
}

/// Logs state changes: the login URL while login is pending, the address once running.
///
/// A detached thread: `Node::status` blocks, and a blocking task that never returns would
/// hold up runtime shutdown.
fn watch(node: Arc<Node>, access: Arc<Access>, port: u16) {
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
                            last = Some(key);
                        }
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

impl axum::serve::Listener for TailnetListener {
    type Io = UnixStream;
    type Addr = String;

    async fn accept(&mut self) -> (Self::Io, Self::Addr) {
        loop {
            let conn = match self.listener.accept().await {
                Ok(conn) => conn,
                Err(e) => {
                    tracing::error!("tailnet: accept: {e}");
                    tokio::time::sleep(Duration::from_secs(1)).await;
                    continue;
                }
            };
            match self.api.whois(&conn.remote).await {
                Ok(peer) if self.access.permits(&peer) => {
                    tracing::debug!("tailnet: {} ({}) connected", peer.device, peer.login);
                    return (conn.stream, format!("{} ({})", peer.device, peer.login));
                }
                Ok(peer) => tracing::warn!(
                    "tailnet: refused {} ({}) from {}: login not allowed",
                    peer.device,
                    peer.login,
                    conn.remote
                ),
                Err(e) => tracing::warn!("tailnet: refused {}: {e}", conn.remote),
            }
        }
    }

    fn local_addr(&self) -> io::Result<Self::Addr> {
        Ok("tailnet".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn peer(login: &str) -> Peer {
        Peer {
            login: login.into(),
            device: "phone".into(),
        }
    }

    #[test]
    fn owner_and_allow_list() {
        let access = Access::new(vec!["friend@example.com".into()], false);
        assert!(
            !access.permits(&peer("me@example.com")),
            "owner unknown yet"
        );
        access.set_owner(Some("me@example.com".into()));
        assert!(access.permits(&peer("me@example.com")));
        assert!(access.permits(&peer("friend@example.com")));
        assert!(!access.permits(&peer("other@example.com")));
        assert!(!access.permits(&peer("tagged-devices")));
    }

    #[test]
    fn tagged_node_allows_only_the_list() {
        let access = Access::new(vec![], false);
        access.set_owner(None);
        assert!(!access.permits(&peer("me@example.com")));
        assert_eq!(
            access.describe(),
            "nobody (tagged node, empty --tailnet-allow)"
        );
    }

    #[test]
    fn members_admits_every_identified_peer() {
        let access = Access::new(vec![], true);
        assert!(access.permits(&peer("anyone@example.com")));
        assert_eq!(access.describe(), "every tailnet member");
    }
}
