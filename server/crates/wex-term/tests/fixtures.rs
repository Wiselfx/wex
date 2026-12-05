//! A real snapshot fixture for the Swift tests: the app must decode what the server encodes
//! (same pinned Ghostty on both sides). Regenerate with
//! `WEX_UPDATE_FIXTURES=1 cargo test -p wex-term --test fixtures`.

use std::path::PathBuf;

use wex_term::{Engine, EngineConfig};

fn build() -> (Vec<u8>, String, u64) {
    let mut e = Engine::new(&EngineConfig {
        cols: 60,
        rows: 12,
        ..Default::default()
    })
    .unwrap();
    for i in 0..4000 {
        e.feed(
            format!(
                "\x1b[38;5;{}mline {i:04}\x1b[0m \u{4e16}\u{754c} \u{1f680}\r\n",
                i % 200 + 16
            )
            .as_bytes(),
        );
    }
    e.feed(b"\x1b]2;fixture title\x07");
    e.feed(b"\x1b_Ga=T,f=32,s=1,v=1,i=9,q=2;/wAA/w==\x1b\\");
    e.feed(b"\r\n\x1b[1;32m$\x1b[0m echo done");
    let text = e.plain_text().unwrap();
    (e.snapshot().unwrap(), text, e.offset())
}

#[test]
fn snapshot_fixture_is_current() {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../protocol/fixtures/snapshot");
    let (snap, text, offset) = build();
    let meta = format!(
        "{{\n  \"cols\": 60,\n  \"rows\": 12,\n  \"offset\": {offset},\n  \"title\": \"fixture title\"\n}}\n"
    );
    if std::env::var_os("WEX_UPDATE_FIXTURES").is_some() {
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("small.snap"), &snap).unwrap();
        std::fs::write(dir.join("small.txt"), &text).unwrap();
        std::fs::write(dir.join("small.json"), &meta).unwrap();
        return;
    }
    // The snapshot bytes may legitimately change with a Ghostty bump; the decoded text must not.
    let committed = std::fs::read(dir.join("small.snap")).expect("run with WEX_UPDATE_FIXTURES=1");
    let mut d = wex_term::libghostty_vt::snapshot::Decoder::new_buf(&committed).unwrap();
    d.set_compress_history_enabled(true).unwrap();
    let restored = d.decode().unwrap();
    assert_eq!(restored.cols().unwrap(), 60);
    assert_eq!(
        std::fs::read_to_string(dir.join("small.txt")).unwrap(),
        text
    );
}
