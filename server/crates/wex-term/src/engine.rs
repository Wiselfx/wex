//! The server-side terminal for one block.
//!
//! Owns a libghostty-vt [`Terminal`] and the block's output offset. It is the only terminal
//! that answers programs' queries (device attributes, cursor and size reports): clients
//! mirror state but never reply, so programs get exactly one answer and never hang when no
//! client is attached.
//!
//! `Terminal` is not `Send`; an `Engine` lives on its block's thread.

use libghostty_vt::{
    Terminal,
    effect::{
        DeviceAttributes, OnDeviceAttributes, OnPtyWrite, OnPwdChanged, OnSize, OnTitleChanged,
    },
    error::Error,
    fmt::{Format, Formatter},
    report::SizeReportSize,
    terminal::{CompressionMode, MemoryUsage},
};

/// Bytes kept to reconstruct an escape sequence cut off at a snapshot point.
const CONTINUATION_MAX_BYTES: usize = 64 * 1024;

#[derive(Debug, Clone)]
pub struct EngineConfig {
    pub cols: u16,
    pub rows: u16,
    /// Scrollback budget, counted at uncompressed page size.
    pub scrollback_bytes: usize,
    pub cell_width_px: u32,
    pub cell_height_px: u32,
}

impl Default for EngineConfig {
    fn default() -> Self {
        Self {
            cols: 80,
            rows: 24,
            scrollback_bytes: 64 * 1024 * 1024,
            cell_width_px: 9,
            cell_height_px: 18,
        }
    }
}

/// What feeding bytes produced, for the block to act on.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Effects {
    /// Replies to write back to the PTY (query responses).
    pub replies: Vec<u8>,
    /// Title or working directory changed.
    pub metadata_changed: bool,
}

struct Handler {
    replies: Vec<u8>,
    metadata_changed: bool,
    cell: (u32, u32),
}

impl OnPtyWrite for Handler {
    fn on_pty_write<'t>(&mut self, _terminal: &'t Terminal<'_>, data: &'t [u8]) {
        self.replies.extend_from_slice(data);
    }
}

impl OnTitleChanged for Handler {
    fn on_title_changed(&mut self, _terminal: &Terminal<'_>) {
        self.metadata_changed = true;
    }
}

impl OnPwdChanged for Handler {
    fn on_pwd_changed(&mut self, _terminal: &Terminal<'_>) {
        self.metadata_changed = true;
    }
}

impl OnSize for Handler {
    fn on_size(&mut self, terminal: &Terminal<'_>) -> Option<SizeReportSize> {
        Some(SizeReportSize {
            rows: terminal.rows().ok()?,
            columns: terminal.cols().ok()?,
            cell_width: self.cell.0,
            cell_height: self.cell.1,
        })
    }
}

impl OnDeviceAttributes for Handler {
    fn on_device_attributes(&mut self, _terminal: &Terminal<'_>) -> Option<DeviceAttributes> {
        // libghostty's defaults.
        None
    }
}

pub struct Engine {
    term: Terminal<'static>,
    offset: u64,
}

impl Engine {
    pub fn new(cfg: &EngineConfig) -> Result<Self, Error> {
        let mut term = Terminal::new(cfg.cols, cfg.rows)?;
        term.set_scrollback_max_bytes(Some(cfg.scrollback_bytes))?;
        term.set_continuation_max_bytes(CONTINUATION_MAX_BYTES)?;
        term.resize(cfg.cols, cfg.rows, cfg.cell_width_px, cfg.cell_height_px)?;
        term.register_effects(Handler {
            replies: Vec::new(),
            metadata_changed: false,
            cell: (cfg.cell_width_px, cfg.cell_height_px),
        })?
        .with_on_pty_write()?
        .with_on_title_changed()?
        .with_on_pwd_changed()?
        .with_on_size()?
        .with_on_device_attributes()?;
        Ok(Self { term, offset: 0 })
    }

    /// Output offset: PTY bytes fed since the block started.
    pub fn offset(&self) -> u64 {
        self.offset
    }

    /// Feed PTY output.
    pub fn feed(&mut self, bytes: &[u8]) -> Effects {
        self.term.vt_write(bytes);
        self.offset += bytes.len() as u64;
        self.take_effects()
    }

    pub fn resize(
        &mut self,
        cols: u16,
        rows: u16,
        cell_width_px: u32,
        cell_height_px: u32,
    ) -> Result<Effects, Error> {
        if let Ok(h) = self.term.effect_handler_mut::<Handler>() {
            h.cell = (cell_width_px, cell_height_px);
        }
        self.term
            .resize(cols, rows, cell_width_px, cell_height_px)?;
        Ok(self.take_effects())
    }

    fn take_effects(&mut self) -> Effects {
        match self.term.effect_handler_mut::<Handler>() {
            Ok(h) => Effects {
                replies: std::mem::take(&mut h.replies),
                metadata_changed: std::mem::take(&mut h.metadata_changed),
            },
            Err(_) => Effects::default(),
        }
    }

    /// A complete snapshot at the current offset.
    pub fn snapshot(&mut self) -> Result<Vec<u8>, Error> {
        let mut out = Vec::new();
        self.term.encode_snapshot(&mut out)?;
        Ok(out)
    }

    /// One bounded step of background history compression.
    pub fn compress_step(&mut self) -> Result<(), Error> {
        self.term.compress(CompressionMode::Incremental).map(|_| ())
    }

    pub fn cols(&self) -> u16 {
        self.term.cols().unwrap_or(0)
    }

    pub fn rows(&self) -> u16 {
        self.term.rows().unwrap_or(0)
    }

    pub fn title(&self) -> String {
        self.term
            .title()
            .map(|t| String::from_utf8_lossy(t).into_owned())
            .unwrap_or_default()
    }

    /// Working directory reported by the shell (OSC 7 URIs are reduced to their path).
    pub fn pwd(&self) -> String {
        let raw = self
            .term
            .pwd()
            .map(|t| String::from_utf8_lossy(t).into_owned())
            .unwrap_or_default();
        pwd_from_report(&raw)
    }

    pub fn memory(&self) -> Result<MemoryUsage, Error> {
        self.term.memory_usage()
    }

    /// The whole terminal (history and screen) as plain text.
    pub fn plain_text(&self) -> Result<String, Error> {
        plain_text(&self.term)
    }
}

pub(crate) fn plain_text(term: &Terminal<'_>) -> Result<String, Error> {
    let mut f = Formatter::new(term)?;
    f.set_format(Format::Plain)?.set_trim(true)?;
    let mut buf = vec![0u8; f.format_len()?];
    let n = f.format_buf(&mut buf)?;
    buf.truncate(n);
    Ok(String::from_utf8_lossy(&buf).into_owned())
}

/// `file://host/path%20x` → `/path x`; bare paths pass through.
fn pwd_from_report(raw: &str) -> String {
    let Some(rest) = raw.strip_prefix("file://") else {
        return raw.to_owned();
    };
    let path = rest.find('/').map_or("", |i| &rest[i..]);
    percent_decode(path)
}

fn percent_decode(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%'
            && let Some(v) = b
                .get(i + 1..i + 3)
                .and_then(|h| std::str::from_utf8(h).ok())
                .and_then(|h| u8::from_str_radix(h, 16).ok())
        {
            out.push(v);
            i += 3;
            continue;
        }
        out.push(b[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn answers_device_attributes_and_cursor_queries() {
        let mut e = Engine::new(&EngineConfig::default()).unwrap();
        let fx = e.feed(b"\x1b[c");
        assert!(
            fx.replies.starts_with(b"\x1b[?"),
            "DA1 reply: {:?}",
            fx.replies
        );
        let fx = e.feed(b"ab\x1b[6n");
        assert_eq!(fx.replies, b"\x1b[1;3R");
    }

    #[test]
    fn reports_cell_size() {
        let mut e = Engine::new(&EngineConfig {
            cell_width_px: 10,
            cell_height_px: 20,
            ..Default::default()
        })
        .unwrap();
        // XTWINOPS 16: report cell size in pixels.
        assert_eq!(e.feed(b"\x1b[16t").replies, b"\x1b[6;20;10t");
    }

    #[test]
    fn tracks_offset_title_and_pwd() {
        let mut e = Engine::new(&EngineConfig::default()).unwrap();
        assert!(!e.feed(b"hello").metadata_changed);
        assert!(e.feed(b"\x1b]2;my title\x07").metadata_changed);
        assert!(
            e.feed(b"\x1b]7;file://box/home/me/a%20b\x07")
                .metadata_changed
        );
        assert_eq!(e.title(), "my title");
        assert_eq!(e.pwd(), "/home/me/a b");
        assert_eq!(e.offset(), 5 + 13 + 29);
    }

    #[test]
    fn resize_changes_geometry() {
        let mut e = Engine::new(&EngineConfig::default()).unwrap();
        e.resize(100, 30, 9, 18).unwrap();
        assert_eq!((e.cols(), e.rows()), (100, 30));
    }
}
