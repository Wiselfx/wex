//! Golden wire fixtures in `protocol/fixtures/`, shared with the Swift tests.
//!
//! The test fails if encoding changes without the fixtures being regenerated:
//! `WEX_UPDATE_FIXTURES=1 cargo test -p wex-protocol --test fixtures`.

use std::{collections::BTreeMap, path::PathBuf};

use serde_json::Value;
use uuid::Uuid;
use wex_protocol::{
    API_REVISION, SNAPSHOT_FORMAT,
    control::*,
    data::{ClientFrame, Compression, ServerFrame},
    ids::BlockId,
};

fn dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../protocol/fixtures")
}

fn block() -> BlockId {
    BlockId::from_uuid(Uuid::parse_str("0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e2f").unwrap())
}

fn info() -> BlockInfo {
    BlockInfo {
        id: block(),
        command: vec!["/bin/bash".into(), "-l".into()],
        name: "notes".into(),
        title: "vim notes.md".into(),
        pwd: "/home/me/src".into(),
        process: "vim".into(),
        activity: Activity {
            state: Some(ActivityState::Blocked),
            need: Some(ActivityNeed::Permission),
            app: "claude-code".into(),
            message: "Approve edit?".into(),
            progress: Some(40),
            busy: false,
            failed: false,
        },
        ports: vec![5173, 8080],
        cols: 120,
        rows: 40,
        state: BlockState::Exited,
        exit_code: Some(0),
        created_at: 1_764_936_000_000,
    }
}

fn control_fixtures() -> Vec<(&'static str, Value)> {
    let v = |x: &dyn erased::Ser| x.value();
    let mut env = BTreeMap::new();
    env.insert("LANG".to_owned(), "en_US.UTF-8".to_owned());
    vec![
        (
            "request-hello",
            v(&Request {
                id: 1,
                call: Call::Hello(Hello {
                    client: Software {
                        name: "wex-ios".into(),
                        version: "0.1.0".into(),
                    },
                    api_revision: API_REVISION,
                    snapshot_formats: vec![SNAPSHOT_FORMAT],
                }),
            }),
        ),
        (
            "request-block-list",
            v(&Request {
                id: 2,
                call: Call::BlockList,
            }),
        ),
        (
            "request-block-create",
            v(&Request {
                id: 3,
                call: Call::BlockCreate(BlockCreate {
                    command: vec![],
                    cwd: Some("/home/me".into()),
                    env,
                    cols: 80,
                    rows: 24,
                }),
            }),
        ),
        (
            "request-block-attach",
            v(&Request {
                id: 4,
                call: Call::BlockAttach(BlockAttach {
                    block: block(),
                    size: Some(TerminalSize {
                        cols: 46,
                        rows: 30,
                        cell_width_px: 17,
                        cell_height_px: 36,
                    }),
                }),
            }),
        ),
        (
            "response-hello",
            v(&ServerMessage::Response(Response::ok(
                1,
                &HelloResult {
                    server: Software {
                        name: "wex-server".into(),
                        version: "0.1.0".into(),
                    },
                    api_revision: API_REVISION,
                    snapshot_format: SNAPSHOT_FORMAT,
                    hostname: "devbox".into(),
                    seq: 17,
                    limits: Limits {
                        max_blocks: 64,
                        scrollback_bytes: 67_108_864,
                    },
                },
            ))),
        ),
        (
            "response-block-info",
            v(&ServerMessage::Response(Response::ok(5, &info()))),
        ),
        (
            "response-block-list",
            v(&ServerMessage::Response(Response::ok(
                2,
                &BlockListResult {
                    blocks: vec![info()],
                },
            ))),
        ),
        (
            "response-attach",
            v(&ServerMessage::Response(Response::ok(
                4,
                &AttachResult {
                    ticket: "5f0c7e9a1b2d4c6e8f0a1b2c3d4e5f60".into(),
                    path: "/api/data".into(),
                },
            ))),
        ),
        (
            "response-error",
            v(&ServerMessage::Response(Response::err(
                6,
                ErrorCode::NotFound,
                "no such block",
            ))),
        ),
        (
            "event-block-exited",
            v(&ServerMessage::Event(Event {
                seq: 18,
                kind: EventKind::BlockExited {
                    block: block(),
                    exit_code: 130,
                },
            })),
        ),
        (
            "event-block-notification",
            v(&ServerMessage::Event(Event {
                seq: 20,
                kind: EventKind::BlockNotification {
                    block: block(),
                    title: "Claude Code".into(),
                    body: "Waiting for input".into(),
                },
            })),
        ),
        (
            "event-block-bell",
            v(&ServerMessage::Event(Event {
                seq: 21,
                kind: EventKind::BlockBell { block: block() },
            })),
        ),
        (
            "request-block-rename",
            v(&Request {
                id: 9,
                call: Call::BlockRename(BlockRename {
                    block: block(),
                    name: "build".into(),
                }),
            }),
        ),
        (
            "request-block-upload",
            v(&Request {
                id: 10,
                call: Call::BlockUpload(BlockUpload {
                    block: block(),
                    name: "shot.png".into(),
                    size: 48213,
                }),
            }),
        ),
        (
            "response-block-upload",
            v(&ServerMessage::Response(Response::ok(
                10,
                &UploadResult {
                    ticket: "9a1b2c3d4e5f60718293a4b5c6d7e8f9".into(),
                    url: "/api/upload".into(),
                    path: "/home/user/.cache/wex/uploads/0193a5e27c4f/shot.png".into(),
                },
            ))),
        ),
        (
            "request-block-download",
            v(&Request {
                id: 11,
                call: Call::BlockDownload(BlockDownload {
                    block: block(),
                    path: "src/main.rs".into(),
                    if_none_match: None,
                }),
            }),
        ),
        (
            "response-block-download",
            v(&ServerMessage::Response(Response::ok(
                11,
                &DownloadResult {
                    path: "/home/user/project/src/main.rs".into(),
                    name: "main.rs".into(),
                    size: 2048,
                    modified_ms: 1764950400000,
                    version: "2048-1764950400000".into(),
                    not_modified: false,
                    ticket: Some("0f1e2d3c4b5a69788796a5b4c3d2e1f0".into()),
                    url: Some("/api/download".into()),
                },
            ))),
        ),
        (
            "response-block-download-not-modified",
            v(&ServerMessage::Response(Response::ok(
                12,
                &DownloadResult {
                    path: "/home/user/project/src/main.rs".into(),
                    name: "main.rs".into(),
                    size: 2048,
                    modified_ms: 1764950400000,
                    version: "2048-1764950400000".into(),
                    not_modified: true,
                    ticket: None,
                    url: None,
                },
            ))),
        ),
        (
            "request-block-close-undoable",
            v(&Request {
                id: 13,
                call: Call::BlockClose(BlockClose {
                    block: block(),
                    undoable_for_secs: Some(60),
                }),
            }),
        ),
        (
            "request-block-undo-close",
            v(&Request {
                id: 14,
                call: Call::BlockUndoClose,
            }),
        ),
        (
            "request-block-write",
            v(&Request {
                id: 15,
                call: Call::BlockWrite(BlockWrite {
                    block: block(),
                    data: "make test\r".into(),
                }),
            }),
        ),
        (
            "request-block-capture",
            v(&Request {
                id: 16,
                call: Call::BlockCapture(BlockCapture {
                    block: block(),
                    lines: Some(50),
                }),
            }),
        ),
        (
            "request-block-focus",
            v(&Request {
                id: 17,
                call: Call::BlockFocus(BlockRef { block: block() }),
            }),
        ),
        (
            "event-block-focus",
            v(&ServerMessage::Event(Event {
                seq: 23,
                kind: EventKind::BlockFocus { block: block() },
            })),
        ),
        (
            "response-block-capture",
            v(&ServerMessage::Response(Response::ok(
                16,
                &CaptureResult {
                    text: "$ make test\nok\n$\n".into(),
                },
            ))),
        ),
        (
            "event-block-updated",
            v(&ServerMessage::Event(Event {
                seq: 19,
                kind: EventKind::BlockUpdated { block: block() },
            })),
        ),
    ]
}

fn data_fixtures() -> Vec<(&'static str, Vec<u8>)> {
    vec![
        (
            "server-snapshot-begin",
            ServerFrame::SnapshotBegin {
                offset: 1_234_567_890_123,
                len: 39_217_152,
                compression: Compression::Deflate,
            }
            .encode(),
        ),
        (
            "server-snapshot-chunk",
            ServerFrame::SnapshotChunk(vec![0xde, 0xad, 0xbe, 0xef]).encode(),
        ),
        ("server-snapshot-end", ServerFrame::SnapshotEnd.encode()),
        (
            "server-output",
            ServerFrame::Output {
                offset: 4096,
                bytes: "\x1b[1mhi\x1b[0m \u{1f680}\r\n".as_bytes().to_vec(),
            }
            .encode(),
        ),
        (
            "server-size",
            ServerFrame::Size {
                offset: 8192,
                cols: 120,
                rows: 40,
            }
            .encode(),
        ),
        ("server-exited", ServerFrame::Exited { code: -2 }.encode()),
        (
            "client-input",
            ClientFrame::Input(b"ls -la\r".to_vec()).encode(),
        ),
        (
            "client-resize",
            ClientFrame::Resize {
                cols: 100,
                rows: 30,
                cell_width_px: 18,
                cell_height_px: 36,
            }
            .encode(),
        ),
        ("client-resync", ClientFrame::Resync.encode()),
    ]
}

/// Tiny object-safe serialization helper so fixtures can be listed in one table.
mod erased {
    pub trait Ser {
        fn value(&self) -> serde_json::Value;
    }
    impl<T: serde::Serialize> Ser for T {
        fn value(&self) -> serde_json::Value {
            serde_json::to_value(self).unwrap()
        }
    }
}

#[test]
fn fixtures_match_encoding() {
    let update = std::env::var_os("WEX_UPDATE_FIXTURES").is_some();
    let root = dir();
    let mut stale = Vec::new();
    for (name, value) in control_fixtures() {
        // serde_json's default map is sorted, so files are canonical.
        let text = serde_json::to_string_pretty(&value).unwrap() + "\n";
        let path = root.join("control").join(format!("{name}.json"));
        check(&path, text.as_bytes(), update, &mut stale);
        // Decoding the fixture gives back the same message.
        let parsed: Value = serde_json::from_str(&text).unwrap();
        if name.starts_with("request") {
            let r: Request = serde_json::from_value(parsed.clone()).unwrap();
            assert_eq!(serde_json::to_value(r).unwrap(), parsed);
        } else {
            let m: ServerMessage = serde_json::from_value(parsed.clone()).unwrap();
            assert_eq!(serde_json::to_value(m).unwrap(), parsed);
        }
    }
    for (name, bytes) in data_fixtures() {
        let path = root.join("data").join(format!("{name}.bin"));
        check(&path, &bytes, update, &mut stale);
    }
    assert!(
        stale.is_empty(),
        "fixtures out of date: {stale:?}\nrun: WEX_UPDATE_FIXTURES=1 cargo test -p wex-protocol --test fixtures"
    );
}

fn check(path: &PathBuf, bytes: &[u8], update: bool, stale: &mut Vec<String>) {
    if update {
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, bytes).unwrap();
    } else if std::fs::read(path).ok().as_deref() != Some(bytes) {
        stale.push(path.display().to_string());
    }
}
