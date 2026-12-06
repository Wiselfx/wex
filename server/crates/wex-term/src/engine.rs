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
        DesktopNotification, DeviceAttributes, OnBell, OnDesktopNotification, OnDeviceAttributes,
        OnProgramStatus, OnProgressReport, OnPtyWrite, OnPwdChanged, OnReset, OnSemanticPrompt,
        OnSize, OnTitleChanged, ProgramStatus, ProgramStatusKind, ProgramStatusState,
        ProgressReport, ProgressState, SemanticPrompt, SemanticPromptKind,
    },
    error::Error,
    fmt::{Format, Formatter},
    report::SizeReportSize,
    screen::Screen,
    snapshot::Decoder,
    terminal::{CompressionMode, MemoryUsage},
};

use wex_protocol::control::{Activity, ActivityNeed, ActivityState};

use crate::activity::{Progress, Records, Report};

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
    /// Program status or progress changed; read [`Engine::activity`].
    pub activity_changed: bool,
    /// Desktop notifications the program asked for, cleaned of control and formatting
    /// characters.
    pub notifications: Vec<Notification>,
    pub bell: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Notification {
    pub title: String,
    pub body: String,
}

#[derive(Default)]
struct Handler {
    replies: Vec<u8>,
    metadata_changed: bool,
    cell: (u32, u32),
    records: Records,
    activity_changed: bool,
    notifications: Vec<Notification>,
    bell: bool,
}

/// Longest untrusted program text kept, in characters.
const TEXT_MAX: usize = 300;

/// Program text for display outside the terminal: no control or invisible formatting
/// characters (a program must not reorder or hide text in a notification), bounded length.
pub fn clean_text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes)
        .chars()
        .filter(|&c| {
            !c.is_control()
                && !matches!(c, '\u{200B}'..='\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2060}'..='\u{2069}' | '\u{FEFF}')
        })
        .take(TEXT_MAX)
        .collect()
}

impl OnBell for Handler {
    fn on_bell(&mut self, _terminal: &Terminal<'_>) {
        self.bell = true;
    }
}

impl OnDesktopNotification for Handler {
    fn on_desktop_notification<'t>(
        &mut self,
        _terminal: &'t Terminal<'_>,
        notif: DesktopNotification<'t>,
    ) {
        if self.notifications.len() < 16 {
            self.notifications.push(Notification {
                title: clean_text(notif.title()),
                body: clean_text(notif.body()),
            });
        }
    }
}

impl OnProgramStatus for Handler {
    fn on_program_status<'t>(&mut self, _terminal: &'t Terminal<'_>, report: ProgramStatus<'t>) {
        // Unknown states (newer libghostty) are ignored rather than guessed.
        let Ok(state) = report.state() else { return };
        let state = match state {
            ProgramStatusState::Idle => Some(ActivityState::Idle),
            ProgramStatusState::Working => Some(ActivityState::Working),
            ProgramStatusState::Done => Some(ActivityState::Done),
            ProgramStatusState::Blocked => Some(ActivityState::Blocked),
            ProgramStatusState::Error => Some(ActivityState::Error),
            ProgramStatusState::Clear => None,
            _ => return,
        };
        let need = match report.kind() {
            Ok(ProgramStatusKind::Permission) => Some(ActivityNeed::Permission),
            Ok(ProgramStatusKind::Question) => Some(ActivityNeed::Question),
            Ok(ProgramStatusKind::Auth) => Some(ActivityNeed::Auth),
            _ => None,
        };
        self.records.report(Report {
            state,
            need,
            progress: report.progress(),
            id: clean_text(report.id()),
            app: clean_text(report.app()),
            message: clean_text(report.message()),
        });
        self.activity_changed = true;
    }
}

impl OnProgressReport for Handler {
    fn on_progress_report<'t>(&mut self, _terminal: &'t Terminal<'_>, notif: ProgressReport<'t>) {
        let progress = match notif.state() {
            Ok(ProgressState::Remove) => Progress::None,
            Ok(ProgressState::Set) => Progress::Set(notif.progress().unwrap_or(0)),
            Ok(ProgressState::Error) => Progress::Failed(notif.progress()),
            Ok(ProgressState::Indeterminate) => Progress::Busy,
            Ok(ProgressState::Pause) => Progress::Paused(notif.progress()),
            _ => return,
        };
        self.records.set_progress(progress);
        self.activity_changed = true;
    }
}

impl OnSemanticPrompt for Handler {
    fn on_semantic_prompt<'t>(&mut self, _terminal: &'t Terminal<'_>, report: SemanticPrompt<'t>) {
        if matches!(report.kind(), Ok(SemanticPromptKind::PromptStart)) {
            self.records.prompt_started();
            self.activity_changed = true;
        }
    }
}

impl OnReset for Handler {
    fn on_reset(&mut self, _terminal: &Terminal<'_>) {
        self.records.reset();
        self.activity_changed = true;
        self.metadata_changed = true;
    }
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

/// Leaves a full-screen program's screen for the main one, restoring its cursor.
const LEAVE_ALTERNATE: &[u8] = b"\x1b[?1049l";
/// Written after a restored screen: modes a program set back to their defaults (the shell
/// that follows did not set them), then a dim note on a line of its own.
const RESTORED_NOTE: &[u8] = b"\x1b[!p\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l\x1b[?2004l\x1b[?25h\x1b[<u\r\n\x1b[2m[restored after server restart]\x1b[0m\r\n";

impl Engine {
    pub fn new(cfg: &EngineConfig) -> Result<Self, Error> {
        Self::with_terminal(Terminal::new(cfg.cols, cfg.rows)?, cfg)
    }

    /// A terminal holding a saved snapshot's screen and history, ready for a new program
    /// below a note that marks the restart.
    pub fn restore(cfg: &EngineConfig, snapshot: &[u8]) -> Result<Self, Error> {
        let mut decoder = Decoder::new_buf(snapshot)?;
        decoder.set_compress_history_enabled(true)?;
        let mut engine = Self::with_terminal(decoder.decode()?, cfg)?;
        if engine
            .term
            .active_screen()
            .is_ok_and(|s| s == Screen::Alternate)
        {
            engine.term.vt_write(LEAVE_ALTERNATE);
        }
        engine.term.vt_write(RESTORED_NOTE);
        engine.take_effects();
        Ok(engine)
    }

    fn with_terminal(mut term: Terminal<'static>, cfg: &EngineConfig) -> Result<Self, Error> {
        term.set_scrollback_max_bytes(Some(cfg.scrollback_bytes))?;
        term.set_continuation_max_bytes(CONTINUATION_MAX_BYTES)?;
        term.resize(cfg.cols, cfg.rows, cfg.cell_width_px, cfg.cell_height_px)?;
        term.register_effects(Handler {
            cell: (cfg.cell_width_px, cfg.cell_height_px),
            ..Handler::default()
        })?
        .with_on_pty_write()?
        .with_on_title_changed()?
        .with_on_pwd_changed()?
        .with_on_size()?
        .with_on_device_attributes()?
        .with_on_bell()?
        .with_on_desktop_notification()?
        .with_on_program_status()?
        .with_on_progress_report()?
        .with_on_semantic_prompt()?
        .with_on_reset()?;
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
                activity_changed: std::mem::take(&mut h.activity_changed),
                notifications: std::mem::take(&mut h.notifications),
                bell: std::mem::take(&mut h.bell),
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

    /// What the program reports about its work.
    pub fn activity(&self) -> Activity {
        self.term
            .effect_handler::<Handler>()
            .map(|h| h.records.activity())
            .unwrap_or_default()
    }

    /// The program exited: nothing is working or blocked any more.
    pub fn program_exited(&mut self) {
        if let Ok(h) = self.term.effect_handler_mut::<Handler>() {
            h.records.prompt_started();
        }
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
    fn restores_screen_and_history_below_a_note() {
        let mut e = Engine::new(&EngineConfig::default()).unwrap();
        for i in 0..100 {
            e.feed(format!("line {i}\r\n").as_bytes());
        }
        e.feed(b"\x1b[?1049h\x1b[?1000hfull screen");
        let snapshot = e.snapshot().unwrap();
        let restored = Engine::restore(&EngineConfig::default(), &snapshot).unwrap();
        assert_eq!(restored.offset(), 0);
        let text = restored.plain_text().unwrap();
        assert!(text.contains("line 0\n"), "history kept: {text}");
        assert!(text.contains("line 99\n"));
        assert!(!text.contains("full screen"), "back on the main screen");
        assert!(
            text.trim_end().ends_with("[restored after server restart]"),
            "{text}"
        );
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
    fn reports_activity_notifications_and_bell() {
        let mut e = Engine::new(&EngineConfig::default()).unwrap();
        // Programs such as Claude Code report status only when the query is answered.
        let fx = e.feed(b"\x1b]7501;?\x1b\\");
        assert!(
            fx.replies
                .starts_with(b"\x1b]7501;?:states=idle,working,done,blocked,error"),
            "{:?}",
            String::from_utf8_lossy(&fx.replies)
        );
        // "V2FpdGluZw==" is "Waiting".
        let fx = e.feed(
            b"\x1b]7501;state=blocked:kind=permission:app=claude-code:msg=V2FpdGluZw==\x1b\\",
        );
        assert!(fx.activity_changed);
        let a = e.activity();
        assert_eq!(a.state, Some(ActivityState::Blocked));
        assert_eq!(a.need, Some(ActivityNeed::Permission));
        assert_eq!(a.app, "claude-code");
        assert_eq!(a.message, "Waiting");

        let fx = e.feed(b"\x1b]9;4;1;42\x07");
        assert!(fx.activity_changed);
        let fx = e.feed(b"\x1b]9;done\xe2\x80\xaeevil\x07\x07");
        assert_eq!(
            fx.notifications,
            [Notification {
                title: String::new(),
                body: "doneevil".into()
            }]
        );
        assert!(fx.bell);

        // A new prompt (OSC 133;A) ends the blocked record.
        e.feed(b"\x1b]133;A\x07");
        assert_eq!(e.activity().state, None);
    }

    #[test]
    fn resize_changes_geometry() {
        let mut e = Engine::new(&EngineConfig::default()).unwrap();
        e.resize(100, 30, 9, 18).unwrap();
        assert_eq!((e.cols(), e.rows()), (100, 30));
    }
}
