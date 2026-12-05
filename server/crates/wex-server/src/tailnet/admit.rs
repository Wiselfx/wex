//! Connection admission: identify, authorize, then upgrade (TLS), one task per connection.
//!
//! The accept loop never waits on a peer: `whois` and the TLS handshake run in the
//! connection's own task, so a slow or silent client delays only itself.

use std::{future::Future, io, sync::Arc, time::Duration};

use tokio::{
    io::{AsyncRead, AsyncWrite},
    net::UnixStream,
    sync::mpsc,
};
use wex_tailnet::{Listener, LocalApi, Node};

use super::access::Access;

/// Time allowed for `whois` and the upgrade together.
const ADMISSION_TIMEOUT: Duration = Duration::from_secs(10);

/// Admitted connections of one tailnet port. Serve it with `axum::serve`.
pub struct Admitted<Io> {
    connections: mpsc::Receiver<(Io, String)>,
}

/// Starts accepting on `listener`. Each connection is identified, checked against
/// `access`, and passed through `upgrade` before it reaches [`Admitted`].
pub fn admit<Io, Up, Fut>(
    node: Arc<Node>,
    mut listener: Listener,
    api: LocalApi,
    access: Arc<Access>,
    upgrade: Up,
) -> Admitted<Io>
where
    Io: Send + 'static,
    Up: Fn(UnixStream) -> Fut + Clone + Send + Sync + 'static,
    Fut: Future<Output = io::Result<Io>> + Send,
{
    let (tx, connections) = mpsc::channel(16);
    tokio::spawn(async move {
        let _node = node;
        loop {
            let conn = match listener.accept().await {
                Ok(conn) => conn,
                Err(e) => {
                    tracing::error!("tailnet: accept: {e}");
                    tokio::time::sleep(Duration::from_secs(1)).await;
                    continue;
                }
            };
            let (tx, api, access, upgrade) =
                (tx.clone(), api.clone(), access.clone(), upgrade.clone());
            tokio::spawn(async move {
                let remote = conn.remote;
                let admission = async {
                    let peer = api.whois(&remote).await.map_err(io::Error::other)?;
                    if !access.permits(&peer) {
                        return Err(io::Error::other(format!(
                            "{} ({}): login not allowed",
                            peer.device, peer.login
                        )));
                    }
                    let io = upgrade(conn.stream).await?;
                    io::Result::Ok((io, format!("{} ({})", peer.device, peer.login)))
                };
                match tokio::time::timeout(ADMISSION_TIMEOUT, admission).await {
                    Ok(Ok((io, who))) => {
                        tracing::debug!("tailnet: {who} connected");
                        let _ = tx.send((io, who)).await;
                    }
                    Ok(Err(e)) => tracing::warn!("tailnet: refused {remote}: {e}"),
                    Err(_) => tracing::warn!("tailnet: refused {remote}: admission timed out"),
                }
            });
        }
    });
    Admitted { connections }
}

impl<Io> axum::serve::Listener for Admitted<Io>
where
    Io: AsyncRead + AsyncWrite + Unpin + Send + 'static,
{
    type Io = Io;
    type Addr = String;

    async fn accept(&mut self) -> (Self::Io, Self::Addr) {
        match self.connections.recv().await {
            Some(conn) => conn,
            None => std::future::pending().await,
        }
    }

    fn local_addr(&self) -> io::Result<Self::Addr> {
        Ok("tailnet".into())
    }
}
