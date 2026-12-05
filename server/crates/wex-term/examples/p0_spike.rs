//! P0 spike 1: prove the libghostty-vt features Wex depends on, and measure them.
//!
//! 1. Fill a terminal with a large colored history (64 MiB scrollback budget).
//! 2. Compress the history and report memory before and after.
//! 3. Encode a snapshot; decode the renderable prefix (READY), then the rest incrementally.
//! 4. Verify the restored screen and history match the source.
//! 5. Round-trip a Kitty graphics image through the snapshot.
//!
//! Run: `cargo run --release -p wex-term --example p0_spike [lines]`

use std::time::Instant;

use libghostty_vt::{
    Terminal,
    fmt::{Format, Formatter},
    snapshot::{Decoder, ProgressKind},
    terminal::{CompressionMode, CompressionResult, MemoryUsage},
};

const COLS: u16 = 120;
const ROWS: u16 = 40;
const SCROLLBACK_BYTES: usize = 64 * 1024 * 1024;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let lines: usize = std::env::args()
        .nth(1)
        .map(|s| s.parse())
        .transpose()?
        .unwrap_or(200_000);

    let mut term = Terminal::new(COLS, ROWS)?;
    term.set_scrollback_max_bytes(Some(SCROLLBACK_BYTES))?;
    // Needed so a snapshot can be taken while the parser is mid-sequence.
    term.set_continuation_max_bytes(4096)?;

    // 1. Feed realistic output: truecolor, 256-color, bold, CJK and emoji.
    let mut fed = 0usize;
    let t = Instant::now();
    for i in 0..lines {
        let line = format!(
            "\x1b[38;2;{};{};{}m{i:>7}\x1b[0m \x1b[1;38;5;{}mINFO\x1b[0m request id={:08x} path=/api/v1/items/{} \u{4e16}\u{754c} \u{1f680} took {}ms\r\n",
            i % 256,
            (i * 7) % 256,
            (i * 13) % 256,
            i % 230 + 16,
            i.wrapping_mul(2_654_435_761),
            i % 977,
            i % 500
        );
        fed += line.len();
        term.vt_write(line.as_bytes());
    }
    // Leave the parser mid-sequence to prove continuation handling.
    term.vt_write(b"\x1b[38;2;255;0");
    let feed = t.elapsed();
    println!(
        "fed {lines} lines, {:.1} MiB in {:.0} ms ({:.0} MiB/s)",
        mib(fed),
        ms(feed),
        mib(fed) / feed.as_secs_f64()
    );
    println!(
        "scrollback rows kept: {} (of {lines})",
        term.scrollback_rows()?
    );
    report_memory("before compress", &term.memory_usage()?);

    // 2. Compress history.
    let t = Instant::now();
    let mut result = term.compress(CompressionMode::Full)?;
    while matches!(result, CompressionResult::Pending) {
        result = term.compress(CompressionMode::Full)?;
    }
    println!("compress: {result:?} in {:.0} ms", ms(t.elapsed()));
    report_memory("after compress", &term.memory_usage()?);

    // 5 (setup). A 2x2 RGBA Kitty image, placed on screen.
    term.vt_write(b"m\x1b[0m");
    let rgba = [
        255u8, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255,
    ];
    let kitty = format!("\x1b_Ga=T,f=32,s=2,v=2,i=42,q=2;{}\x1b\\", base64(&rgba));
    term.vt_write(kitty.as_bytes());
    term.vt_write(b"\r\nafter image\r\n");

    // 3. Snapshot encode.
    let t = Instant::now();
    let mut snap = Vec::new();
    term.encode_snapshot(&mut snap)?;
    println!(
        "snapshot encode: {:.1} MiB in {:.0} ms",
        mib(snap.len()),
        ms(t.elapsed())
    );

    // Decode the renderable prefix: this is what the app needs before first paint.
    let t = Instant::now();
    let mut decoder = Decoder::new_buf(&snap)?;
    decoder.set_compress_history_enabled(true)?;
    let mut inc = decoder.ready()?;
    let ready_at = inc.decoder().source_offset()?;
    let ready = t.elapsed();
    println!(
        "decode to READY: {:.2} ms, needed first {:.1} KiB of the snapshot",
        ms(ready),
        ready_at as f64 / 1024.0
    );
    // The formatter prints history too; the visible screen is the last ROWS lines.
    let screen_src = last_lines(&screen_text(&term)?, ROWS.into());
    let screen_dst = last_lines(&screen_text(inc.terminal())?, ROWS.into());
    assert_eq!(screen_src, screen_dst, "screen differs after READY");
    println!("screen matches after READY: yes");

    // Rest of the history and image pixels.
    let t = Instant::now();
    let (mut pages, mut rows, mut image_bytes) = (0usize, 0usize, 0usize);
    while let Some(progress) = inc.next()? {
        match progress.kind()? {
            ProgressKind::Page { rows: r, .. } => {
                pages += 1;
                rows += r;
            }
            ProgressKind::Image { bytes, .. } => image_bytes += bytes,
            _ => {}
        }
    }
    println!(
        "decode history: {pages} pages, {rows} rows, {image_bytes} image bytes in {:.0} ms",
        ms(t.elapsed())
    );
    let mut restored = inc.into_terminal();
    report_memory("restored (compressed on decode)", &restored.memory_usage()?);

    // 4. Verify, including every history row.
    assert!(
        screen_text(&term)? == screen_text(&restored)?,
        "history text differs"
    );
    assert_eq!(term.scrollback_rows()?, restored.scrollback_rows()?);
    assert_eq!(term.cursor_x()?, restored.cursor_x()?);
    assert_eq!(term.cursor_y()?, restored.cursor_y()?);
    println!("full history text, row count and cursor match: yes");

    // The pending "\x1b[38;2;255;0" was completed by "m" after the snapshot point in the
    // source, so check continuation on a fresh mid-sequence snapshot instead.
    let mut probe = Terminal::new(20, 4)?;
    probe.set_continuation_max_bytes(4096)?;
    probe.vt_write(b"\x1b[31");
    let mut probe_snap = Vec::new();
    probe.encode_snapshot(&mut probe_snap)?;
    let mut probe_restored = Decoder::new_buf(&probe_snap)?.decode()?;
    probe.vt_write(b"mred");
    probe_restored.vt_write(b"mred");
    assert_eq!(screen_vt(&probe)?, screen_vt(&probe_restored)?);
    println!("mid-sequence continuation survives snapshot: yes");

    // 5. Kitty image survived.
    let graphics = restored.kitty_graphics()?;
    let image = graphics
        .image(42)
        .ok_or("kitty image 42 missing after restore")?;
    let data = image.data()?.ok_or("kitty image has no pixels")?;
    assert_eq!((image.width()?, image.height()?), (2, 2));
    assert_eq!(data, &rgba[..]);
    println!("kitty image round-trip: yes (2x2 RGBA, pixels identical)");

    restored.vt_write(b"still live\r\n");
    println!("done");
    Ok(())
}

fn screen_text(t: &Terminal<'_>) -> Result<String, Box<dyn std::error::Error>> {
    let mut f = Formatter::new(t)?;
    f.set_format(Format::Plain)?;
    let mut buf = vec![0u8; f.format_len()?];
    let n = f.format_buf(&mut buf)?;
    buf.truncate(n);
    Ok(String::from_utf8(buf)?)
}

fn last_lines(text: &str, n: usize) -> String {
    let lines: Vec<&str> = text.lines().collect();
    lines[lines.len().saturating_sub(n)..].join("\n")
}

fn screen_vt(t: &Terminal<'_>) -> Result<Vec<u8>, Box<dyn std::error::Error>> {
    let mut f = Formatter::new(t)?;
    f.set_format(Format::Vt)?;
    let mut buf = vec![0u8; f.format_len()?];
    let n = f.format_buf(&mut buf)?;
    buf.truncate(n);
    Ok(buf)
}

fn report_memory(label: &str, m: &MemoryUsage) {
    let p = &m.primary;
    println!(
        "  [{label}] resident {:.1} MiB, pages {}, compressed pages {} ({:.1} MiB), images {:.1} KiB",
        mib(p.resident_bytes as usize),
        p.pages,
        p.compressed_pages,
        mib(p.compressed_bytes as usize),
        p.image_bytes as f64 / 1024.0
    );
}

fn mib(n: usize) -> f64 {
    n as f64 / (1024.0 * 1024.0)
}

fn ms(d: std::time::Duration) -> f64 {
    d.as_secs_f64() * 1000.0
}

fn base64(data: &[u8]) -> String {
    const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::new();
    for c in data.chunks(3) {
        let n = (u32::from(c[0]) << 16)
            | (u32::from(*c.get(1).unwrap_or(&0)) << 8)
            | u32::from(*c.get(2).unwrap_or(&0));
        for i in 0..4 {
            if i <= c.len() {
                out.push(T[(n >> (18 - 6 * i)) as usize & 63] as char);
            } else {
                out.push('=');
            }
        }
    }
    out
}
