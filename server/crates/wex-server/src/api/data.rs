//! `/api/data?ticket=…`: one socket per attached block, binary frames.
//!
//! Send order per subscriber: on a snapshot, `SnapshotBegin` and the head (through READY)
//! go out immediately; live frames then take priority, and history chunks fill the gaps
//! until `SnapshotEnd`. Live output never waits behind history.

use std::{
    collections::HashMap,
    io::Write,
    ops::Range,
    sync::{
        Arc,
        atomic::{AtomicUsize, Ordering},
    },
};

use axum::{
    extract::{
        Query, State, WebSocketUpgrade,
        ws::{Message, WebSocket},
    },
    http::StatusCode,
    response::{IntoResponse, Response as HttpResponse},
};
use flate2::{Compression as Level, write::DeflateEncoder};
use tokio::sync::mpsc;
use wex_protocol::{
    DATA_SUBPROTOCOL,
    data::{ClientFrame, Compression, ServerFrame},
    snapshot::chunk_ranges,
};

use crate::{
    App,
    block::{BlockCmd, BlockHandle, Outbound, Subscriber},
};

pub async fn upgrade(
    ws: WebSocketUpgrade,
    Query(params): Query<HashMap<String, String>>,
    State(app): State<Arc<App>>,
) -> HttpResponse {
    let Some(block_id) = params.get("ticket").and_then(|t| app.tickets.redeem(t)) else {
        return (StatusCode::UNAUTHORIZED, "invalid or expired ticket").into_response();
    };
    let Ok(block) = app.host.get(block_id) else {
        return (StatusCode::NOT_FOUND, "no such block").into_response();
    };
    ws.protocols([DATA_SUBPROTOCOL])
        .on_upgrade(move |socket| session(socket, app, block))
}

struct History {
    bytes: Arc<Vec<u8>>,
    ranges: Vec<Range<usize>>,
    next: usize,
}

async fn session(mut socket: WebSocket, app: Arc<App>, block: BlockHandle) {
    let (tx, mut rx) = mpsc::unbounded_channel();
    let queued = Arc::new(AtomicUsize::new(0));
    let sub_id = app.host.next_subscriber_id();
    if !block.send(BlockCmd::Attach(Subscriber {
        id: sub_id,
        tx,
        queued: queued.clone(),
    })) {
        return;
    }
    let chunk_bytes = app.config.snapshot_chunk_bytes;
    let mut history: Option<History> = None;

    loop {
        tokio::select! {
            biased;
            out = rx.recv() => match out {
                Some(Outbound::Snapshot { offset, bytes }) => {
                    match start_snapshot(&mut socket, offset, bytes, chunk_bytes).await {
                        Ok(h) => history = h,
                        Err(()) => break,
                    }
                }
                Some(Outbound::Frame(frame)) => {
                    let n = match &frame { ServerFrame::Output { bytes, .. } => bytes.len(), _ => 0 };
                    let sent = send(&mut socket, &frame).await;
                    queued.fetch_sub(n, Ordering::AcqRel);
                    if sent.is_err() { break; }
                }
                None => break,
            },
            incoming = socket.recv() => match incoming {
                Some(Ok(Message::Binary(b))) => match ClientFrame::decode(&b) {
                    Ok(ClientFrame::Input(bytes)) => { block.send(BlockCmd::Input(bytes)); }
                    Ok(ClientFrame::Resize { cols, rows, cell_width_px, cell_height_px }) => {
                        block.send(BlockCmd::Resize { cols, rows, cell_width_px, cell_height_px });
                    }
                    Ok(ClientFrame::Resync) => { history = None; block.send(BlockCmd::Resync(sub_id)); }
                    Err(e) => tracing::debug!("bad client frame: {e}"),
                },
                Some(Ok(Message::Ping(_) | Message::Pong(_) | Message::Text(_))) => {}
                _ => break,
            },
            () = std::future::ready(()), if history.is_some() => {
                if let Some(h) = history.as_mut() {
                    let r = h.ranges[h.next].clone();
                    h.next += 1;
                    let done = h.next == h.ranges.len();
                    if send(&mut socket, &ServerFrame::SnapshotChunk(deflate(&h.bytes[r]))).await.is_err() {
                        break;
                    }
                    if done {
                        history = None;
                        if send(&mut socket, &ServerFrame::SnapshotEnd).await.is_err() { break; }
                    }
                }
            }
        }
    }
    block.send(BlockCmd::Detach(sub_id));
}

/// Send `SnapshotBegin` and the renderable head; return the history still to stream, if any.
async fn start_snapshot(
    socket: &mut WebSocket,
    offset: u64,
    bytes: Arc<Vec<u8>>,
    chunk_bytes: usize,
) -> Result<Option<History>, ()> {
    let ranges = chunk_ranges(&bytes, chunk_bytes).map_err(|e| {
        tracing::error!("snapshot framing: {e}");
    })?;
    let begin = ServerFrame::SnapshotBegin {
        offset,
        len: bytes.len() as u64,
        compression: Compression::Deflate,
    };
    send(socket, &begin).await.map_err(|_| ())?;
    let head = ServerFrame::SnapshotChunk(deflate(&bytes[ranges[0].clone()]));
    send(socket, &head).await.map_err(|_| ())?;
    if ranges.len() == 1 {
        send(socket, &ServerFrame::SnapshotEnd)
            .await
            .map_err(|_| ())?;
        return Ok(None);
    }
    Ok(Some(History {
        bytes,
        next: 1,
        ranges,
    }))
}

async fn send(socket: &mut WebSocket, frame: &ServerFrame) -> Result<(), axum::Error> {
    socket.send(Message::Binary(frame.encode().into())).await
}

/// Compresses one snapshot chunk as a standalone raw DEFLATE stream (`Compression::Deflate`).
pub fn deflate(bytes: &[u8]) -> Vec<u8> {
    let mut z = DeflateEncoder::new(Vec::with_capacity(bytes.len() / 4), Level::fast());
    // Writing to a Vec cannot fail.
    let _ = z.write_all(bytes);
    z.finish().unwrap_or_default()
}
