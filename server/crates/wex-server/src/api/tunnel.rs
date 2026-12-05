//! `/api/tunnel?port=N`: one TCP connection to the server's loopback port N, carried as
//! binary WebSocket frames, for the ports a block's programs listen on (`BlockInfo.ports`).
//! Clients can already run commands, so any loopback port is allowed. The TCP connection is
//! made before the upgrade: a closed port answers 502.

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
}

pub async fn upgrade(ws: WebSocketUpgrade, Query(q): Query<TunnelQuery>) -> Response {
    if q.port == 0 {
        return (StatusCode::BAD_REQUEST, "port must be 1 to 65535").into_response();
    }
    let tcp = match TcpStream::connect((Ipv4Addr::LOCALHOST, q.port)).await {
        Ok(tcp) => tcp,
        Err(_) => match TcpStream::connect((Ipv6Addr::LOCALHOST, q.port)).await {
            Ok(tcp) => tcp,
            Err(e) => {
                return (StatusCode::BAD_GATEWAY, format!("port {}: {e}", q.port)).into_response();
            }
        },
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
