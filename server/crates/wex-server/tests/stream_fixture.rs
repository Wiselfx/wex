//! A recorded attach stream for the Swift client: snapshot chunks deflated by the server's
//! own code, with live output, a height change and an exit interleaved mid-history, plus
//! the text a correct mirror ends up with. (A width change mid-history drops the remaining
//! history pages, so clients resync instead; see `BlockAttach`.) Regenerate with
//! `WEX_UPDATE_FIXTURES=1 cargo test -p wex-server --test stream_fixture`.
//!
//! `attach.bin` is a sequence of `[u32 LE length][server frame]`.

use std::path::PathBuf;

use wex_protocol::{
    data::{Compression, ServerFrame},
    snapshot::chunk_ranges,
};
use wex_server::api::data::deflate;
use wex_term::{Engine, EngineConfig, Mirror};

struct Recording {
    frames: Vec<ServerFrame>,
    text: String,
    cols: u16,
    rows: u16,
    offset: u64,
}

fn record() -> Recording {
    let mut e = Engine::new(&EngineConfig {
        cols: 60,
        rows: 12,
        ..Default::default()
    })
    .unwrap();
    for i in 0..3000 {
        e.feed(
            format!(
                "\x1b[38;5;{}mhistory {i:04}\x1b[0m 終端 ✨\r\n",
                i % 216 + 16
            )
            .as_bytes(),
        );
    }
    e.feed(b"\x1b]2;stream fixture\x07$ ");
    let snapshot = e.snapshot().unwrap();
    let start = e.offset();
    let ranges = chunk_ranges(&snapshot, 16 * 1024).unwrap();
    assert!(ranges.len() > 4, "history spans several chunks");

    let mut frames = vec![ServerFrame::SnapshotBegin {
        offset: start,
        len: snapshot.len() as u64,
        compression: Compression::Deflate,
    }];
    let live = |e: &mut Engine, frames: &mut Vec<ServerFrame>, bytes: &[u8]| {
        frames.push(ServerFrame::Output {
            offset: e.offset(),
            bytes: bytes.to_vec(),
        });
        e.feed(bytes);
    };
    for (i, r) in ranges.iter().enumerate() {
        frames.push(ServerFrame::SnapshotChunk(deflate(&snapshot[r.clone()])));
        match i {
            0 => live(
                &mut e,
                &mut frames,
                b"ls\r\n\x1b[1;34mdir\x1b[0m  file.txt\r\n$ ",
            ),
            1 => {
                frames.push(ServerFrame::Size {
                    offset: e.offset(),
                    cols: 60,
                    rows: 16,
                });
                e.resize(60, 16, 9, 18).unwrap();
            }
            2 => live(
                &mut e,
                &mut frames,
                "echo 終わり\r\n終わり\r\n$ ".as_bytes(),
            ),
            _ => {}
        }
    }
    frames.push(ServerFrame::SnapshotEnd);
    live(&mut e, &mut frames, b"exit\r\n");
    frames.push(ServerFrame::Exited { code: 7 });

    Recording {
        frames,
        text: e.plain_text().unwrap(),
        cols: e.cols(),
        rows: e.rows(),
        offset: e.offset(),
    }
}

#[test]
fn stream_fixture_is_current() {
    let rec = record();

    // The reference mirror agrees before we hand this to Swift.
    let mut mirror = Mirror::new();
    for f in &rec.frames {
        mirror.apply(f.clone()).unwrap();
    }
    assert_eq!(mirror.plain_text().unwrap(), rec.text);
    assert_eq!(mirror.offset(), rec.offset);
    assert_eq!(mirror.exit_code(), Some(7));

    let mut bin = Vec::new();
    for f in &rec.frames {
        let bytes = f.encode();
        bin.extend_from_slice(&(bytes.len() as u32).to_le_bytes());
        bin.extend_from_slice(&bytes);
    }
    let meta = format!(
        "{{\n  \"cols\": {},\n  \"rows\": {},\n  \"offset\": {},\n  \"exit_code\": 7,\n  \"title\": \"stream fixture\"\n}}\n",
        rec.cols, rec.rows, rec.offset
    );
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../protocol/fixtures/stream");
    if std::env::var_os("WEX_UPDATE_FIXTURES").is_some() {
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("attach.bin"), &bin).unwrap();
        std::fs::write(dir.join("attach.txt"), &rec.text).unwrap();
        std::fs::write(dir.join("attach.json"), &meta).unwrap();
    }
    // Deflate output is deterministic for a given flate2 backend, but compare what matters:
    // the frames decode to the same stream and the expected text and metadata match.
    let stored = std::fs::read(dir.join("attach.bin")).expect("run with WEX_UPDATE_FIXTURES=1");
    let mut mirror = Mirror::new();
    let mut rest = &stored[..];
    while !rest.is_empty() {
        let n = u32::from_le_bytes(rest[..4].try_into().unwrap()) as usize;
        mirror
            .apply(ServerFrame::decode(&rest[4..4 + n]).unwrap())
            .unwrap();
        rest = &rest[4 + n..];
    }
    assert_eq!(mirror.plain_text().unwrap(), rec.text);
    assert_eq!(
        std::fs::read_to_string(dir.join("attach.txt")).unwrap(),
        rec.text
    );
    assert_eq!(
        std::fs::read_to_string(dir.join("attach.json")).unwrap(),
        meta
    );
}
