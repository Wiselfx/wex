//! `/api/tunnel?port=N[&host=H]`: one TCP connection to port N on the server's loopback, or
//! on host H as the server resolves it (a machine on the server's network), carried as
//! binary WebSocket frames. Clients can already run commands, so any port and host the
//! server can reach is allowed. The TCP connection is made before the upgrade: a closed
//! port or an unknown host answers 502.

use std::net::{Ipv4Addr, Ipv6Addr};

use axum::{
    extract::{
        Query, WebSocketUpgrade,
        ws::{Message, WebSocket},
    },
    http::StatusCode,
    response::{IntoResponse, Response},
};
use futures_util::{SinkExt, StreamExt};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpStream,
};
use wex_protocol::TUNNEL_SUBPROTOCOL;

const READ_BUF: usize = 64 * 1024;

#[derive(serde::Deserialize)]
pub struct TunnelQuery {
    port: u16,
    #[serde(default)]
    host: Option<String>,
}

/// Longest host name (DNS), or an address.
const MAX_HOST: usize = 253;

pub async fn upgrade(ws: WebSocketUpgrade, Query(q): Query<TunnelQuery>) -> Response {
    if q.port == 0 {
        return (StatusCode::BAD_REQUEST, "port must be 1 to 65535").into_response();
    }
    let host = q.host.filter(|h| !h.is_empty());
    if let Some(host) = &host
        && (host.len() > MAX_HOST || host.chars().any(|c| c.is_whitespace() || c.is_control()))
    {
        return (StatusCode::BAD_REQUEST, "host must be a name or address").into_response();
    }
    let connected = match &host {
        // `[::1]` and other bracketed IPv6 addresses arrive as written in URLs.
        Some(host) => {
            let host = host.trim_start_matches('[').trim_end_matches(']');
            TcpStream::connect((host, q.port)).await
        }
        None => match TcpStream::connect((Ipv4Addr::LOCALHOST, q.port)).await {
            Ok(tcp) => Ok(tcp),
            Err(_) => TcpStream::connect((Ipv6Addr::LOCALHOST, q.port)).await,
        },
    };
    let tcp = match connected {
        Ok(tcp) => tcp,
        Err(e) => {
            let target = host.as_deref().unwrap_or("loopback");
            return (
                StatusCode::BAD_GATEWAY,
                format!("{target} port {}: {e}", q.port),
            )
                .into_response();
        }
    };
    let _ = tcp.set_nodelay(true);
    ws.protocols([TUNNEL_SUBPROTOCOL])
        .on_upgrade(move |socket| pipe(socket, tcp))
}

/// Copies both ways. The client closing its side shuts down the TCP write half; the TCP
/// peer closing ends the socket once its last bytes are sent.
async fn pipe(socket: WebSocket, tcp: TcpStream) {
    let (mut ws_tx, mut ws_rx) = socket.split();
    let (mut rd, mut wr) = tcp.into_split();
    let up = async move {
        while let Some(Ok(message)) = ws_rx.next().await {
            match message {
                Message::Binary(bytes) => {
                    if wr.write_all(&bytes).await.is_err() {
                        break;
                    }
                }
                Message::Close(_) => break,
                _ => {}
            }
        }
        let _ = wr.shutdown().await;
    };
    let down = async move {
        let mut buf = vec![0u8; READ_BUF];
        loop {
            match rd.read(&mut buf).await {
                Ok(0) | Err(_) => break,
                Ok(n) => {
                    if ws_tx
                        .send(Message::Binary(buf[..n].to_vec().into()))
                        .await
                        .is_err()
                    {
                        return;
                    }
                }
            }
        }
        let _ = ws_tx.send(Message::Close(None)).await;
    };
    tokio::join!(up, down);
}
