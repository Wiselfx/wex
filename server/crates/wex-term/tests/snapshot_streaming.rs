//! The guarantees the data channel and the app rely on, checked against real snapshots.

use std::{cell::RefCell, io::Read, rc::Rc};

use libghostty_vt::snapshot::Decoder;
use wex_protocol::{
    data::{Compression, ServerFrame},
    snapshot::{RecordIndex, chunk_ranges},
};
use wex_term::{Engine, EngineConfig, Mirror};

fn busy_engine(lines: usize) -> Engine {
    let mut e = Engine::new(&EngineConfig {
        cols: 100,
        rows: 30,
        ..Default::default()
    })
    .unwrap();
    for i in 0..lines {
        e.feed(format!("\x1b[3{}mline {i}\x1b[0m \u{1f600} \u{4e16}\r\n", i % 8).as_bytes());
        if i % 5000 == 0 {
            // A small RGBA Kitty image now and then, so pixels interleave with history.
            e.feed(b"\x1b_Ga=T,f=32,s=1,v=1,q=2;/wAA/w==\x1b\\\r\n");
        }
    }
    e
}

/// A reader over bytes "received so far" that fails instead of blocking when it runs dry.
struct Arrived {
    buf: Rc<RefCell<Vec<u8>>>,
    pos: usize,
}

impl Read for Arrived {
    fn read(&mut self, out: &mut [u8]) -> std::io::Result<usize> {
        let buf = self.buf.borrow();
        let avail = &buf[self.pos..];
        if avail.is_empty() {
            return Err(std::io::Error::other("decoder would have blocked"));
        }
        let n = avail.len().min(out.len());
        out[..n].copy_from_slice(&avail[..n]);
        self.pos += n;
        Ok(n)
    }
}

#[test]
fn incremental_decode_never_runs_dry_when_gated_by_record_index() {
    let mut engine = busy_engine(30_000);
    let snap = engine.snapshot().unwrap();

    let arrived = Rc::new(RefCell::new(Vec::new()));
    let mut reader = Arrived {
        buf: arrived.clone(),
        pos: 0,
    };
    let mut index = RecordIndex::new();
    let mut decoder = Some(Decoder::new(&mut reader).unwrap());
    let mut incremental = None;
    let mut steps = 0;
    let mut finished = false;

    // Deliver in awkward, record-unaligned pieces.
    let mut sent = 0;
    let mut size = 1;
    while sent < snap.len() {
        let n = size.min(snap.len() - sent);
        arrived
            .borrow_mut()
            .extend_from_slice(&snap[sent..sent + n]);
        sent += n;
        size = (size * 7 + 13) % 9973 + 1;
        index.extend(&arrived.borrow()).unwrap();

        if incremental.is_none() {
            if index.ready_end().is_some_and(|end| end <= sent) {
                incremental = Some(decoder.take().unwrap().ready().unwrap());
            } else {
                continue;
            }
        }
        let inc = incremental.as_mut().unwrap();
        while !finished && index.can_step(inc.decoder().source_offset().unwrap()) {
            match inc.next().unwrap() {
                Some(_) => steps += 1,
                None => finished = true,
            }
        }
    }
    assert!(finished, "decoder reached FINISH");
    assert!(steps > 10, "decoded {steps} incremental steps");
    let restored = incremental.unwrap().into_terminal();
    assert_eq!(
        restored.scrollback_rows().unwrap(),
        // Same history as the source.
        {
            let mut d = Decoder::new_buf(&snap).unwrap();
            d.set_compress_history_enabled(true).unwrap();
            d.decode().unwrap().scrollback_rows().unwrap()
        }
    );
}

#[test]
fn mirror_reproduces_the_server_terminal_from_frames() {
    let mut engine = busy_engine(20_000);
    let offset = engine.offset();
    let snap = engine.snapshot().unwrap();

    // Server side: head first, record-aligned chunks, deflate.
    let mut frames = vec![ServerFrame::SnapshotBegin {
        offset,
        len: snap.len() as u64,
        compression: Compression::Deflate,
    }];
    for r in chunk_ranges(&snap, 64 * 1024).unwrap() {
        let mut z = flate2::write::DeflateEncoder::new(Vec::new(), flate2::Compression::fast());
        std::io::Write::write_all(&mut z, &snap[r]).unwrap();
        frames.push(ServerFrame::SnapshotChunk(z.finish().unwrap()));
    }
    // Live output and a resize arrive while history is still streaming.
    let live = b"\x1b[1mlive after snapshot\x1b[0m\r\n";
    frames.insert(
        3,
        ServerFrame::Output {
            offset,
            bytes: live.to_vec(),
        },
    );
    engine.feed(live);
    frames.insert(
        4,
        ServerFrame::Size {
            offset: engine.offset(),
            cols: 120,
            rows: 40,
        },
    );
    engine.resize(120, 40, 9, 18).unwrap();
    frames.push(ServerFrame::SnapshotEnd);
    let tail = b"tail\r\n";
    frames.push(ServerFrame::Output {
        offset: engine.offset(),
        bytes: tail.to_vec(),
    });
    engine.feed(tail);

    let mut mirror = Mirror::new();
    for f in frames {
        mirror.apply(f).unwrap();
    }
    assert!(mirror.is_live());
    assert_eq!(mirror.offset(), engine.offset());
    assert_eq!(mirror.plain_text().unwrap(), engine.plain_text().unwrap());
    let t = mirror.terminal().unwrap();
    assert_eq!((t.cols().unwrap(), t.rows().unwrap()), (120, 40));
}

#[test]
fn mirror_rejects_gaps() {
    let mut engine = busy_engine(10);
    let offset = engine.offset();
    let snap = engine.snapshot().unwrap();
    let mut mirror = Mirror::new();
    mirror
        .apply(ServerFrame::SnapshotBegin {
            offset,
            len: snap.len() as u64,
            compression: Compression::None,
        })
        .unwrap();
    mirror.apply(ServerFrame::SnapshotChunk(snap)).unwrap();
    mirror.apply(ServerFrame::SnapshotEnd).unwrap();
    let err = mirror
        .apply(ServerFrame::Output {
            offset: offset + 5,
            bytes: b"x".to_vec(),
        })
        .unwrap_err();
    assert!(matches!(err, wex_term::MirrorError::Gap { .. }));
}
