//! `/api/control`: JSON requests, responses and sequenced events.

use std::{sync::Arc, time::Instant};

use axum::{
    extract::{
        State, WebSocketUpgrade,
        ws::{Message, WebSocket},
    },
    response::Response as HttpResponse,
};
use tokio::sync::broadcast::error::RecvError;
use wex_protocol::{
    API_REVISION, CONTROL_SUBPROTOCOL, DATA_PATH, SNAPSHOT_FORMAT,
    control::{
        AttachResult, BlockListResult, BlockWrite, Call, CaptureResult, Empty, ErrorCode,
        HelloResult, Limits, Request, Response, ServerMessage, Software, UploadResult,
    },
};

use crate::{
    App,
    block::BlockCmd,
    host::{HostError, check_layout},
    layout::LayoutError,
};
use wex_protocol::session::{
    GridSize, NewBlocksResult, NewSplit, NewWindow, SessionCreate, SessionListResult, SessionView,
};

pub async fn upgrade(ws: WebSocketUpgrade, State(app): State<Arc<App>>) -> HttpResponse {
    ws.protocols([CONTROL_SUBPROTOCOL])
        .on_upgrade(move |socket| session(socket, app))
}

async fn session(mut socket: WebSocket, app: Arc<App>) {
    let mut events = None;
    loop {
        tokio::select! {
            incoming = socket.recv() => {
                let text = match incoming {
                    Some(Ok(Message::Text(t))) => t,
                    Some(Ok(Message::Ping(_) | Message::Pong(_) | Message::Binary(_))) => continue,
                    _ => break,
                };
                let response = handle(&app, &text, &mut events).await;
                if send(&mut socket, &ServerMessage::Response(response)).await.is_err() {
                    break;
                }
            }
            event = recv_event(&mut events) => match event {
                Ok(e) => {
                    if send(&mut socket, &ServerMessage::Event(e)).await.is_err() {
                        break;
                    }
                }
                // Too far behind: close; the client reconnects and re-lists.
                Err(RecvError::Lagged(_)) | Err(RecvError::Closed) => break,
            },
        }
    }
}

async fn recv_event(
    events: &mut Option<tokio::sync::broadcast::Receiver<wex_protocol::control::Event>>,
) -> Result<wex_protocol::control::Event, RecvError> {
    match events {
        Some(rx) => rx.recv().await,
        None => std::future::pending().await,
    }
}

async fn send(socket: &mut WebSocket, msg: &ServerMessage) -> Result<(), axum::Error> {
    let text = serde_json::to_string(msg).unwrap_or_default();
    socket.send(Message::Text(text.into())).await
}

async fn handle(
    app: &App,
    text: &str,
    events: &mut Option<tokio::sync::broadcast::Receiver<wex_protocol::control::Event>>,
) -> Response {
    let req: Request = match serde_json::from_str(text) {
        Ok(r) => r,
        Err(e) => {
            let id = serde_json::from_str::<serde_json::Value>(text)
                .ok()
                .and_then(|v| v.get("id").and_then(serde_json::Value::as_u64))
                .unwrap_or(0);
            return Response::err(id, ErrorCode::BadRequest, e.to_string());
        }
    };
    let id = req.id;
    if events.is_none() && !matches!(req.call, Call::Hello(_)) {
        return Response::err(id, ErrorCode::BadRequest, "send hello first");
    }
    let started = Instant::now();
    let method = req.call.method();
    let response = match req.call {
        Call::Hello(h) => {
            if h.api_revision == 0 || h.api_revision > API_REVISION {
                return Response::err(
                    id,
                    ErrorCode::UnsupportedRevision,
                    format!(
                        "client revision {} is newer than server revision {API_REVISION}",
                        h.api_revision
                    ),
                );
            }
            if !h.snapshot_formats.contains(&SNAPSHOT_FORMAT) {
                return Response::err(
                    id,
                    ErrorCode::UnsupportedRevision,
                    format!("server sends snapshot format {SNAPSHOT_FORMAT}; client lacks it"),
                );
            }
            // Subscribe before reading seq: the client drops events with seq <= this one.
            *events = Some(app.events.subscribe());
            Response::ok(
                id,
                &HelloResult {
                    server: Software {
                        name: "wex-server".into(),
                        version: env!("CARGO_PKG_VERSION").into(),
                    },
                    api_revision: API_REVISION,
                    snapshot_format: SNAPSHOT_FORMAT,
                    hostname: app.hostname.clone(),
                    instance: app.instance.clone(),
                    seq: app.events.current_seq(),
                    limits: Limits {
                        max_blocks: app.config.max_blocks,
                        scrollback_bytes: app.config.scrollback_bytes as u64,
                    },
                },
            )
        }
        Call::BlockList => Response::ok(
            id,
            &BlockListResult {
                blocks: app.host.list(),
            },
        ),
        Call::BlockGet(r) => match app.host.get(r.block) {
            Ok(h) => Response::ok(id, &h.info()),
            Err(e) => host_error(id, e),
        },
        Call::BlockCreate(c) => {
            let key = c.idempotency_key.clone();
            app.idempotency
                .run(method, key, id, || match app.host.create(c) {
                    Ok(info) => Response::ok(id, &info),
                    Err(e) => host_error(id, e),
                })
        }
        Call::BlockClose(r) => match app.host.close(
            r.block,
            std::time::Duration::from_secs(r.undoable_for_secs.unwrap_or(0).into()),
        ) {
            Ok(()) => Response::ok(id, &Empty {}),
            Err(e) => host_error(id, e),
        },
        Call::BlockUndoClose => match app.host.undo_close() {
            Ok(info) => Response::ok(id, &info),
            Err(e) => host_error(id, e),
        },
        Call::BlockRename(r) => match app.host.get(r.block) {
            Ok(h) => {
                let name: String = r
                    .name
                    .chars()
                    .filter(|c| !c.is_control())
                    .take(100)
                    .collect();
                h.send(BlockCmd::Rename(name));
                Response::ok(id, &Empty {})
            }
            Err(e) => host_error(id, e),
        },
        Call::BlockWrite(r) => match app.host.get(r.block) {
            Ok(_) if r.data.len() > BlockWrite::MAX => Response::err(
                id,
                ErrorCode::BadRequest,
                format!("data is larger than {} bytes", BlockWrite::MAX),
            ),
            Ok(h) => {
                h.send(BlockCmd::Input(r.data.into_bytes()));
                Response::ok(id, &Empty {})
            }
            Err(e) => host_error(id, e),
        },
        Call::SessionList => Response::ok(
            id,
            &SessionListResult {
                sessions: app.host.sessions(|s| Ok(s.list())).unwrap_or_default(),
            },
        ),
        Call::SessionCreate(r) => {
            let key = r.idempotency_key.clone();
            app.idempotency
                .run(method, key, id, || reply(id, session_create(app, r)))
        }
        Call::SessionDestroy(r) => reply(
            id,
            app.host.sessions(|s| s.destroy(r.session)).map(|blocks| {
                app.host.close_blocks(&blocks);
                Empty {}
            }),
        ),
        Call::SessionView(r) => reply(id, app.host.sessions(|s| s.view(r.session))),
        Call::SessionSetLabel(r) => {
            done(id, app.host.sessions(|s| s.set_label(r.session, &r.label)))
        }
        Call::SessionNewWindow(r) => {
            let key = r.idempotency_key.clone();
            app.idempotency
                .run(method, key, id, || reply(id, new_window(app, r)))
        }
        Call::SessionNewSplit(r) => {
            let key = r.idempotency_key.clone();
            app.idempotency
                .run(method, key, id, || reply(id, new_split(app, r)))
        }
        Call::SessionCloseWindow(r) => reply(
            id,
            app.host
                .sessions(|s| s.close_window(r.session, r.window))
                .map(|blocks| {
                    app.host.close_blocks(&blocks);
                    Empty {}
                }),
        ),
        Call::SessionSetWindowLabel(r) => done(
            id,
            app.host
                .sessions(|s| s.set_window_label(r.session, r.window, &r.label)),
        ),
        Call::SessionMoveWindow(r) => done(
            id,
            app.host
                .sessions(|s| s.move_window(r.session, r.window, r.before_window)),
        ),
        Call::SessionFocusWindow(r) => match r.window {
            Some(window) => done(id, app.host.sessions(|s| s.focus_window(r.session, window))),
            None => Response::err(id, ErrorCode::BadRequest, "window is required"),
        },
        Call::SessionFocusBlock(r) => {
            done(id, app.host.sessions(|s| s.focus_block(r.session, r.block)))
        }
        Call::SessionFocusDirection(r) => done(
            id,
            app.host
                .sessions(|s| s.focus_direction(r.session, r.direction, r.wrap)),
        ),
        Call::SessionFocusNextPane(r) => done(
            id,
            app.host.sessions(|s| s.focus_pane(r.session, 1, r.wrap)),
        ),
        Call::SessionFocusPreviousPane(r) => done(
            id,
            app.host.sessions(|s| s.focus_pane(r.session, -1, r.wrap)),
        ),
        Call::SessionFocusNextWindow(r) => done(
            id,
            app.host
                .sessions(|s| s.focus_window_step(r.session, 1, r.wrap)),
        ),
        Call::SessionFocusPreviousWindow(r) => done(
            id,
            app.host
                .sessions(|s| s.focus_window_step(r.session, -1, r.wrap)),
        ),
        Call::SessionZoomBlock(r) => done(
            id,
            app.host
                .sessions(|s| s.zoom(r.session, r.block, r.window, r.zoom)),
        ),
        Call::SessionResizePane(r) => done(
            id,
            app.host.sessions(|s| {
                s.resize(
                    r.session,
                    r.direction,
                    r.before_block,
                    r.after_block,
                    r.ratio,
                )
            }),
        ),
        Call::SessionBalanceWindow(r) => done(
            id,
            app.host
                .sessions(|s| s.balance(r.session, r.window, r.keep_resized)),
        ),
        Call::SessionSwapBlocks(r) => done(
            id,
            app.host
                .sessions(|s| s.swap(r.session, r.block, r.other_block)),
        ),
        Call::SessionMoveBlock(r) => match app.host.get(r.block) {
            Ok(_) => done(
                id,
                app.host.sessions(|s| {
                    s.move_block(r.session, r.block, r.anchor, r.direction, r.side, r.ratio)
                }),
            ),
            Err(e) => host_error(id, e),
        },
        Call::SessionDetachBlock(r) => {
            done(id, app.host.sessions(|s| s.detach(r.session, r.block)))
        }
        Call::BlockFocus(r) => match app.host.get(r.block) {
            Ok(h) => {
                h.send(BlockCmd::Focus);
                Response::ok(id, &Empty {})
            }
            Err(e) => host_error(id, e),
        },
        Call::BlockCapture(r) => match app.host.get(r.block) {
            Ok(h) => {
                let (reply, text) = tokio::sync::oneshot::channel();
                h.send(BlockCmd::Capture {
                    lines: r.lines,
                    reply,
                });
                match text.await {
                    Ok(text) => Response::ok(id, &CaptureResult { text }),
                    Err(_) => Response::err(id, ErrorCode::NotFound, "block closed"),
                }
            }
            Err(e) => host_error(id, e),
        },
        Call::BlockUpload(r) => match app.host.get(r.block) {
            Ok(_) => match app.uploads.reserve(&r.name, r.size) {
                Ok((ticket, path)) => Response::ok(
                    id,
                    &UploadResult {
                        ticket,
                        url: crate::UPLOAD_PATH.into(),
                        path: path.to_string_lossy().into_owned(),
                    },
                ),
                Err(e @ crate::upload::UploadError::TooMany) => {
                    Response::err(id, ErrorCode::LimitReached, e.to_string())
                }
                Err(e @ crate::upload::UploadError::TooLarge) => {
                    Response::err(id, ErrorCode::BadRequest, e.to_string())
                }
                Err(e) => Response::err(id, ErrorCode::Internal, e.to_string()),
            },
            Err(e) => host_error(id, e),
        },
        Call::BlockDownload(r) => match app.host.get(r.block) {
            Ok(h) => {
                use crate::download::DownloadError as E;
                match app
                    .downloads
                    .reserve(&r.path, &h.info().pwd, r.if_none_match.as_deref())
                {
                    Ok(result) => Response::ok(id, &result),
                    Err(e @ E::NotFound(_)) => {
                        Response::err(id, ErrorCode::NotFound, e.to_string())
                    }
                    Err(e @ E::TooMany) => {
                        Response::err(id, ErrorCode::LimitReached, e.to_string())
                    }
                    Err(e @ (E::NotAFile(_) | E::TooLarge(_))) => {
                        Response::err(id, ErrorCode::BadRequest, e.to_string())
                    }
                    Err(e @ E::Unreadable(..)) => {
                        Response::err(id, ErrorCode::Internal, e.to_string())
                    }
                }
            }
            Err(e) => host_error(id, e),
        },
        Call::BlockAttach(r) => match app.host.get(r.block) {
            Ok(h) => {
                if let Some(size) = r.size {
                    if size.cols == 0 || size.rows == 0 {
                        return Response::err(id, ErrorCode::BadRequest, "size must be nonzero");
                    }
                    // Queued ahead of the data socket's attach, so the snapshot has this size.
                    h.send(BlockCmd::Resize {
                        cols: size.cols,
                        rows: size.rows,
                        cell_width_px: size.cell_width_px,
                        cell_height_px: size.cell_height_px,
                    });
                }
                Response::ok(
                    id,
                    &AttachResult {
                        ticket: app.tickets.issue(h.id),
                        path: DATA_PATH.into(),
                    },
                )
            }
            Err(e) => host_error(id, e),
        },
    };
    tracing::debug!(
        method,
        elapsed_us = started.elapsed().as_micros() as u64,
        "control"
    );
    response
}

const DEFAULT_SIZE: GridSize = GridSize { cols: 80, rows: 24 };

fn reply<T: serde::Serialize>(id: u64, result: Result<T, HostError>) -> Response {
    match result {
        Ok(value) => Response::ok(id, &value),
        Err(e) => host_error(id, e),
    }
}

fn done(id: u64, result: Result<(), HostError>) -> Response {
    reply(id, result.map(|()| Empty {}))
}

fn session_create(app: &App, r: SessionCreate) -> Result<SessionView, HostError> {
    app.host.sessions(|s| s.check_can_create())?;
    let Some(layout) = &r.layout else {
        return app.host.sessions(|s| {
            let session = s.create(r.label.as_deref())?;
            s.view(session)
        });
    };
    let node = app
        .host
        .spawn_layout(layout, r.size.unwrap_or(DEFAULT_SIZE))?;
    let blocks = node.leaves();
    let result = app.host.sessions(|s| {
        let session = s.create(r.label.as_deref())?;
        s.add_window(session, None, node, true)?;
        s.view(session)
    });
    if result.is_err() {
        app.host.close_blocks(&blocks);
    }
    result
}

fn new_window(app: &App, r: NewWindow) -> Result<NewBlocksResult, HostError> {
    let count = check_layout(&r.layout)?;
    app.host
        .sessions(|s| s.check_new_window(r.session, count))?;
    let node = app
        .host
        .spawn_layout(&r.layout, r.size.unwrap_or(DEFAULT_SIZE))?;
    let blocks = node.leaves();
    let result = app
        .host
        .sessions(|s| s.add_window(r.session, r.label.as_deref(), node, r.focus.unwrap_or(true)));
    match result {
        Ok(window) => Ok(NewBlocksResult { window, blocks }),
        Err(e) => {
            app.host.close_blocks(&blocks);
            Err(e)
        }
    }
}

fn new_split(app: &App, r: NewSplit) -> Result<NewBlocksResult, HostError> {
    let count = check_layout(&r.layout)?;
    let ratio = crate::layout::check_ratio(r.ratio)?;
    // The anchor is chosen before the blocks start, so a focus change meanwhile does not
    // move the split.
    let (window, anchor) = app
        .host
        .sessions(|s| s.split_target(r.session, r.anchor.as_deref(), r.window, count))?;
    let node = app
        .host
        .spawn_layout(&r.layout, r.size.unwrap_or(DEFAULT_SIZE))?;
    let blocks = node.leaves();
    let result = app.host.sessions(|s| {
        s.insert(
            r.session,
            window,
            anchor,
            node,
            r.direction,
            r.side,
            ratio,
            r.focus,
        )
    });
    match result {
        Ok(()) => Ok(NewBlocksResult { window, blocks }),
        Err(e) => {
            app.host.close_blocks(&blocks);
            Err(e)
        }
    }
}

fn host_error(id: u64, e: HostError) -> Response {
    let code = match e {
        HostError::NotFound(_) => ErrorCode::NotFound,
        HostError::LimitReached(_) => ErrorCode::LimitReached,
        HostError::BadSize => ErrorCode::BadRequest,
        HostError::Spawn(_) => ErrorCode::Internal,
        HostError::NothingToReopen => ErrorCode::NotFound,
        HostError::NoDirectory(_) => ErrorCode::BadRequest,
        HostError::Layout(ref l) => match l {
            LayoutError::SessionNotFound(_) | LayoutError::NotFound(_) => ErrorCode::NotFound,
            LayoutError::BadRequest(_) => ErrorCode::BadRequest,
            LayoutError::Limit(_) => ErrorCode::LimitReached,
        },
    };
    Response::err(id, code, e.to_string())
}
