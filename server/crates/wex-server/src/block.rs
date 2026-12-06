//! One block: a PTY, its program, and the libghostty-vt engine, run by a dedicated thread.
//!
//! Threads per block:
//!
//! - **actor**: owns the [`Engine`] (libghostty terminals are not `Send`). Feeds output, fans
//!   it out to subscribers with offsets, takes snapshots, applies resizes. Because one thread
//!   does all of this in order, a snapshot and the live stream after it always line up.
//! - **reader**: blocking PTY reads; hands whatever is available to the actor at once (no
//!   timers, no batching delay).
//! - **writer**: blocking PTY writes, so a program that stops reading input can never stall
//!   output processing.
//! - **waiter**: waits for the program to exit.
//!
//! The actor is driven only by [`BlockCmd`] messages: this is the boundary that moves into a
//! separate `wex-ptyd` process later, so programs survive server upgrades.

use std::{
    io::{Read, Write},
    sync::{
        Arc, Mutex,
        atomic::{AtomicUsize, Ordering},
        mpsc,
    },
    thread,
    time::{Duration, Instant},
};

use portable_pty::{CommandBuilder, MasterPty, PtySize, native_pty_system};
use tokio::sync::mpsc as tokio_mpsc;
use wex_protocol::{
    control::{Activity, BlockInfo, BlockState, EventKind},
    data::ServerFrame,
    ids::BlockId,
};
use wex_term::{Engine, EngineConfig};

use crate::events::Events;

/// A subscriber further behind than this (unsent live output) is dropped back to a snapshot.
pub const OVERFLOW_BYTES: usize = 1024 * 1024;
/// ...and gets that snapshot once it has drained below this.
const RESUME_BYTES: usize = 64 * 1024;
const TICK: Duration = Duration::from_millis(50);
const READ_BUF: usize = 64 * 1024;
/// How often the foreground process is looked up.
const PROCESS_POLL: Duration = Duration::from_millis(500);
/// How often listening ports are looked up.
const PORT_POLL: Duration = Duration::from_secs(2);
/// Bell events per block are at most this frequent.
const BELL_INTERVAL: Duration = Duration::from_millis(500);

/// What a data socket receives from its block.
#[derive(Debug)]
pub enum Outbound {
    /// A full snapshot at `offset`; everything after it continues from there.
    Snapshot {
        offset: u64,
        bytes: Arc<Vec<u8>>,
    },
    Frame(ServerFrame),
}

/// A data socket's handle, held by the actor.
pub struct Subscriber {
    pub id: u64,
    pub tx: tokio_mpsc::UnboundedSender<Outbound>,
    /// Bytes of live output queued but not yet written to the socket.
    pub queued: Arc<AtomicUsize>,
}

struct SubState {
    sub: Subscriber,
    overflowed: bool,
}

pub enum BlockCmd {
    Input(Vec<u8>),
    Resize {
        cols: u16,
        rows: u16,
        cell_width_px: u32,
        cell_height_px: u32,
    },
    Attach(Subscriber),
    Resync(u64),
    Detach(u64),
    Rename(String),
    /// Replies with the block's plain text, the last `lines` lines when set.
    Capture {
        lines: Option<u32>,
        reply: tokio::sync::oneshot::Sender<String>,
    },
    /// Emits `block.focus`.
    Focus,
    /// Replies with a snapshot for saving and the output offset it is at, or nothing when
    /// the offset is still `since` (unchanged since the last save).
    Save {
        since: Option<u64>,
        reply: tokio::sync::oneshot::Sender<Option<(u64, Vec<u8>)>>,
    },
    Close,
}

enum Msg {
    Cmd(BlockCmd),
    Output(Vec<u8>),
    Eof,
    Exited(i32),
}

pub struct SpawnSpec {
    pub id: BlockId,
    pub command: Vec<String>,
    pub cwd: Option<String>,
    pub env: Vec<(String, String)>,
    pub engine: EngineConfig,
    /// Used for the login shell (empty `command`).
    pub shell_integration: Option<crate::shell::ShellIntegration>,
    /// `WEX_SOCKET` in the block's environment.
    pub socket: Option<std::path::PathBuf>,
    /// A saved snapshot to start from (restore after a server restart).
    pub restore: Option<Vec<u8>>,
}

/// Cheap, cloneable handle to a running block.
#[derive(Clone)]
pub struct BlockHandle {
    pub id: BlockId,
    tx: mpsc::Sender<Msg>,
    info: Arc<Mutex<BlockInfo>>,
}

impl BlockHandle {
    pub fn send(&self, cmd: BlockCmd) -> bool {
        self.tx.send(Msg::Cmd(cmd)).is_ok()
    }

    pub fn info(&self) -> BlockInfo {
        self.info.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }
}

pub fn spawn(spec: SpawnSpec, events: Arc<Events>) -> anyhow::Result<BlockHandle> {
    let size = PtySize {
        rows: spec.engine.rows,
        cols: spec.engine.cols,
        pixel_width: (u32::from(spec.engine.cols) * spec.engine.cell_width_px).min(u16::MAX.into())
            as u16,
        pixel_height: (u32::from(spec.engine.rows) * spec.engine.cell_height_px)
            .min(u16::MAX.into()) as u16,
    };
    let pair = native_pty_system().openpty(size)?;

    let mut cmd = match spec.command.split_first() {
        Some((prog, args)) => {
            let mut c = CommandBuilder::new(prog);
            c.args(args);
            c
        }
        None => spec
            .shell_integration
            .as_ref()
            .and_then(|i| i.command(&crate::shell::login_shell()))
            .unwrap_or_else(CommandBuilder::new_default_prog),
    };
    if let Some(cwd) = &spec.cwd {
        cmd.cwd(cwd);
    } else if let Some(home) = std::env::var_os("HOME") {
        cmd.cwd(home);
    }
    cmd.env("TERM", "xterm-256color");
    cmd.env("COLORTERM", "truecolor");
    cmd.env("TERM_PROGRAM", "wex");
    cmd.env("TERM_PROGRAM_VERSION", env!("CARGO_PKG_VERSION"));
    cmd.env("WEX_BLOCK", spec.id.to_string());
    if let Some(socket) = &spec.socket {
        cmd.env("WEX_SOCKET", socket);
    }
    for (k, v) in &spec.env {
        cmd.env(k, v);
    }

    let mut child = pair.slave.spawn_command(cmd)?;
    drop(pair.slave);
    let mut reader = pair.master.try_clone_reader()?;
    let mut writer = pair.master.take_writer()?;
    let killer = child.clone_killer();
    let session = child.process_id();

    let info = Arc::new(Mutex::new(BlockInfo {
        id: spec.id,
        command: spec.command.clone(),
        name: String::new(),
        title: String::new(),
        pwd: spec.cwd.clone().unwrap_or_default(),
        process: String::new(),
        activity: Default::default(),
        ports: vec![],
        cols: spec.engine.cols,
        rows: spec.engine.rows,
        state: BlockState::Running,
        exit_code: None,
        created_at: unix_ms(),
    }));

    let (tx, rx) = mpsc::channel::<Msg>();
    let (write_tx, write_rx) = mpsc::channel::<Vec<u8>>();
    let name = |what: &str| format!("wex-{what}-{}", &spec.id.uuid().simple().to_string()[24..]);

    thread::Builder::new().name(name("rd")).spawn({
        let tx = tx.clone();
        move || {
            let mut buf = vec![0u8; READ_BUF];
            loop {
                match reader.read(&mut buf) {
                    Ok(0) | Err(_) => break,
                    Ok(n) => {
                        if tx.send(Msg::Output(buf[..n].to_vec())).is_err() {
                            return;
                        }
                    }
                }
            }
            let _ = tx.send(Msg::Eof);
        }
    })?;

    thread::Builder::new().name(name("wr")).spawn(move || {
        while let Ok(bytes) = write_rx.recv() {
            if writer
                .write_all(&bytes)
                .and_then(|()| writer.flush())
                .is_err()
            {
                break;
            }
        }
    })?;

    thread::Builder::new().name(name("wait")).spawn({
        let tx = tx.clone();
        move || {
            let code = child.wait().map(|s| s.exit_code() as i32).unwrap_or(-1);
            let _ = tx.send(Msg::Exited(code));
        }
    })?;

    // libghostty terminals are not `Send`: the engine is created on the actor thread.
    let engine_cfg = spec.engine.clone();
    let restore = spec.restore;
    let (ready_tx, ready_rx) = mpsc::channel::<Result<(), String>>();
    let mut actor = ActorParts {
        id: spec.id,
        master: pair.master,
        write_tx,
        killer,
        info: info.clone(),
        events,
        session,
    };
    thread::Builder::new().name(name("blk")).spawn(move || {
        match restore
            .and_then(|bytes| match Engine::restore(&engine_cfg, &bytes) {
                Ok(engine) => Some(Ok(engine)),
                Err(e) => {
                    tracing::warn!(
                        "block {}: saved screen unreadable ({e:?}); starting empty",
                        actor.id
                    );
                    None
                }
            })
            .unwrap_or_else(|| Engine::new(&engine_cfg))
        {
            Ok(engine) => {
                // From this thread, so it precedes every block.updated the actor emits. The
                // host holds its block table until the block is listed, so a client that
                // reacts with block.get finds it.
                actor
                    .events
                    .emit(EventKind::BlockCreated { block: actor.id });
                let _ = ready_tx.send(Ok(()));
                actor.into_actor(engine).run(rx);
            }
            Err(e) => {
                let _ = actor.killer.kill();
                let _ = ready_tx.send(Err(format!("libghostty: {e:?}")));
            }
        }
    })?;
    ready_rx
        .recv()
        .map_err(|_| anyhow::anyhow!("block thread died during startup"))?
        .map_err(|e| anyhow::anyhow!(e))?;

    Ok(BlockHandle {
        id: spec.id,
        tx,
        info,
    })
}

/// Everything the actor needs except the engine, which must be built on its own thread.
struct ActorParts {
    id: BlockId,
    master: Box<dyn MasterPty + Send>,
    write_tx: mpsc::Sender<Vec<u8>>,
    killer: Box<dyn portable_pty::ChildKiller + Send + Sync>,
    info: Arc<Mutex<BlockInfo>>,
    events: Arc<Events>,
    session: Option<u32>,
}

impl ActorParts {
    fn into_actor(self, engine: Engine) -> Actor {
        Actor {
            id: self.id,
            engine,
            master: self.master,
            write_tx: self.write_tx,
            killer: self.killer,
            info: self.info,
            events: self.events,
            subs: Vec::new(),
            eof: false,
            exit_code: None,
            exited_reported: false,
            closing: false,
            process_checked: None,
            session: self.session,
            ports_checked: None,
            last_bell: None,
        }
    }
}

struct Actor {
    id: BlockId,
    engine: Engine,
    master: Box<dyn MasterPty + Send>,
    write_tx: mpsc::Sender<Vec<u8>>,
    killer: Box<dyn portable_pty::ChildKiller + Send + Sync>,
    info: Arc<Mutex<BlockInfo>>,
    events: Arc<Events>,
    subs: Vec<SubState>,
    eof: bool,
    exit_code: Option<i32>,
    exited_reported: bool,
    closing: bool,
    /// When the foreground process was last looked up; `None` forces a lookup.
    process_checked: Option<Instant>,
    /// The shell's session ID (its PID): its programs' listening ports are the block's.
    session: Option<u32>,
    ports_checked: Option<Instant>,
    last_bell: Option<Instant>,
}

impl Actor {
    fn run(mut self, rx: mpsc::Receiver<Msg>) {
        let mut last_compress = Instant::now();
        loop {
            let msg = match rx.recv_timeout(TICK) {
                Ok(m) => Some(m),
                Err(mpsc::RecvTimeoutError::Timeout) => None,
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
            };
            let idle = msg.is_none();
            match msg {
                Some(Msg::Output(bytes)) => self.output(bytes, &rx),
                Some(Msg::Eof) => self.eof = true,
                Some(Msg::Exited(code)) => self.exit_code = Some(code),
                Some(Msg::Cmd(cmd)) => self.command(cmd),
                None => {}
            }
            if self.closing {
                break;
            }
            self.maybe_report_exit();
            self.resume_overflowed();
            self.check_process();
            self.check_ports();
            // Compress history while idle, in small steps.
            if idle && last_compress.elapsed() >= Duration::from_secs(1) {
                let _ = self.engine.compress_step();
                last_compress = Instant::now();
            }
        }
        self.subs.clear();
        self.events.emit(EventKind::BlockClosed { block: self.id });
    }

    fn output(&mut self, mut bytes: Vec<u8>, rx: &mpsc::Receiver<Msg>) {
        // Coalesce output that is already queued (never wait for more).
        while bytes.len() < 4 * READ_BUF {
            match rx.try_recv() {
                Ok(Msg::Output(more)) => bytes.extend_from_slice(&more),
                Ok(other) => {
                    self.feed(bytes);
                    self.handle_deferred(other);
                    return;
                }
                Err(_) => break,
            }
        }
        self.feed(bytes);
    }

    fn handle_deferred(&mut self, msg: Msg) {
        match msg {
            Msg::Output(bytes) => self.feed(bytes),
            Msg::Eof => self.eof = true,
            Msg::Exited(code) => self.exit_code = Some(code),
            Msg::Cmd(cmd) => self.command(cmd),
        }
    }

    fn feed(&mut self, bytes: Vec<u8>) {
        let offset = self.engine.offset();
        let fx = self.engine.feed(&bytes);
        if !fx.replies.is_empty() {
            let _ = self.write_tx.send(fx.replies);
        }
        if fx.metadata_changed || fx.activity_changed {
            self.update_info();
            self.events.emit(EventKind::BlockUpdated { block: self.id });
        }
        for n in fx.notifications {
            self.events.emit(EventKind::BlockNotification {
                block: self.id,
                title: n.title,
                body: n.body,
            });
        }
        if fx.bell && self.last_bell.is_none_or(|t| t.elapsed() >= BELL_INTERVAL) {
            self.last_bell = Some(Instant::now());
            self.events.emit(EventKind::BlockBell { block: self.id });
        }
        let frame = ServerFrame::Output { offset, bytes };
        self.broadcast(&frame);
    }

    fn command(&mut self, cmd: BlockCmd) {
        match cmd {
            BlockCmd::Input(bytes) => {
                if self.exit_code.is_none() {
                    let _ = self.write_tx.send(bytes);
                }
                // Typing often starts or ends a program.
                self.process_checked = None;
            }
            BlockCmd::Rename(name) => {
                self.info.lock().unwrap_or_else(|e| e.into_inner()).name = name;
                self.events.emit(EventKind::BlockUpdated { block: self.id });
            }
            BlockCmd::Resize {
                cols,
                rows,
                cell_width_px,
                cell_height_px,
            } => self.resize(cols, rows, cell_width_px, cell_height_px),
            BlockCmd::Attach(sub) => {
                let mut state = SubState {
                    sub,
                    overflowed: false,
                };
                if self.send_snapshot(&mut state) {
                    if let Some(code) = self.exit_code.filter(|_| self.eof) {
                        let _ = state
                            .sub
                            .tx
                            .send(Outbound::Frame(ServerFrame::Exited { code }));
                    }
                    self.subs.push(state);
                }
            }
            BlockCmd::Resync(id) => {
                if let Some(i) = self.subs.iter().position(|s| s.sub.id == id) {
                    let mut state = self.subs.swap_remove(i);
                    if self.send_snapshot(&mut state) {
                        self.subs.push(state);
                    }
                }
            }
            BlockCmd::Detach(id) => self.subs.retain(|s| s.sub.id != id),
            BlockCmd::Focus => self.events.emit(EventKind::BlockFocus { block: self.id }),
            BlockCmd::Capture { lines, reply } => {
                let text = self.engine.plain_text().unwrap_or_default();
                let _ = reply.send(last_lines(&text, lines));
            }
            BlockCmd::Save { since, reply } => {
                let offset = self.engine.offset();
                let saved = (since != Some(offset))
                    .then(|| self.engine.snapshot().ok().map(|bytes| (offset, bytes)))
                    .flatten();
                let _ = reply.send(saved);
            }
            BlockCmd::Close => {
                let _ = self.killer.kill();
                self.closing = true;
            }
        }
    }

    fn resize(&mut self, cols: u16, rows: u16, cw: u32, ch: u32) {
        if cols == 0 || rows == 0 {
            return;
        }
        if (cols, rows) == (self.engine.cols(), self.engine.rows()) {
            return;
        }
        let _ = self.master.resize(PtySize {
            rows,
            cols,
            pixel_width: (u32::from(cols) * cw).min(u16::MAX.into()) as u16,
            pixel_height: (u32::from(rows) * ch).min(u16::MAX.into()) as u16,
        });
        if let Ok(fx) = self.engine.resize(cols, rows, cw, ch)
            && !fx.replies.is_empty()
        {
            let _ = self.write_tx.send(fx.replies);
        }
        let frame = ServerFrame::Size {
            offset: self.engine.offset(),
            cols,
            rows,
        };
        self.broadcast(&frame);
        self.update_info();
        self.events.emit(EventKind::BlockUpdated { block: self.id });
    }

    /// Send a fresh snapshot to one subscriber. Returns false if it is gone.
    fn send_snapshot(&mut self, state: &mut SubState) -> bool {
        let bytes = match self.engine.snapshot() {
            Ok(b) => Arc::new(b),
            Err(e) => {
                tracing::error!(block = %self.id, "snapshot failed: {e:?}");
                return false;
            }
        };
        state.overflowed = false;
        state
            .sub
            .tx
            .send(Outbound::Snapshot {
                offset: self.engine.offset(),
                bytes,
            })
            .is_ok()
    }

    fn broadcast(&mut self, frame: &ServerFrame) {
        let len = match frame {
            ServerFrame::Output { bytes, .. } => bytes.len(),
            _ => 0,
        };
        self.subs.retain_mut(|s| {
            if s.overflowed {
                return !s.sub.tx.is_closed();
            }
            if s.sub.queued.load(Ordering::Acquire) > OVERFLOW_BYTES {
                // Too far behind: stop queueing; it gets a snapshot once drained.
                s.overflowed = true;
                tracing::debug!(sub = s.sub.id, "subscriber overflowed; will resync");
                return !s.sub.tx.is_closed();
            }
            s.sub.queued.fetch_add(len, Ordering::AcqRel);
            s.sub.tx.send(Outbound::Frame(frame.clone())).is_ok()
        });
    }

    fn resume_overflowed(&mut self) {
        if !self.subs.iter().any(|s| s.overflowed) {
            return;
        }
        let mut subs = std::mem::take(&mut self.subs);
        subs.retain_mut(|s| {
            if s.overflowed && s.sub.queued.load(Ordering::Acquire) < RESUME_BYTES {
                return self.send_snapshot(s);
            }
            !s.sub.tx.is_closed()
        });
        self.subs = subs;
    }

    fn maybe_report_exit(&mut self) {
        if self.exited_reported || !self.eof {
            return;
        }
        let Some(code) = self.exit_code else { return };
        self.exited_reported = true;
        self.engine.program_exited();
        {
            let mut info = self.info.lock().unwrap_or_else(|e| e.into_inner());
            info.state = BlockState::Exited;
            info.exit_code = Some(code);
            info.process.clear();
            info.activity = stamped(self.engine.activity(), &info.activity);
        }
        self.broadcast(&ServerFrame::Exited { code });
        self.events.emit(EventKind::BlockExited {
            block: self.id,
            exit_code: code,
        });
    }

    fn update_info(&mut self) {
        let mut info = self.info.lock().unwrap_or_else(|e| e.into_inner());
        info.title = self.engine.title();
        let pwd = self.engine.pwd();
        if !pwd.is_empty() {
            info.pwd = pwd;
        }
        info.cols = self.engine.cols();
        info.rows = self.engine.rows();
        info.activity = stamped(self.engine.activity(), &info.activity);
    }

    /// Looks up the foreground process at most every [`PROCESS_POLL`] (at once after input)
    /// and reports a change.
    fn check_process(&mut self) {
        if self.exit_code.is_some()
            || self
                .process_checked
                .is_some_and(|t| t.elapsed() < PROCESS_POLL)
        {
            return;
        }
        self.process_checked = Some(Instant::now());
        let name = self
            .master
            .process_group_leader()
            .map(crate::process::name)
            .unwrap_or_default();
        let mut info = self.info.lock().unwrap_or_else(|e| e.into_inner());
        if info.process != name {
            info.process = name;
            drop(info);
            self.events.emit(EventKind::BlockUpdated { block: self.id });
        }
    }
}

impl Actor {
    /// Looks up listening ports at most every [`PORT_POLL`] and reports a change.
    fn check_ports(&mut self) {
        let Some(session) = self.session else { return };
        if self.ports_checked.is_some_and(|t| t.elapsed() < PORT_POLL) {
            return;
        }
        self.ports_checked = Some(Instant::now());
        let ports = if self.exit_code.is_some() {
            vec![]
        } else {
            crate::ports::listening(session)
        };
        let mut info = self.info.lock().unwrap_or_else(|e| e.into_inner());
        if info.ports != ports {
            info.ports = ports;
            drop(info);
            self.events.emit(EventKind::BlockUpdated { block: self.id });
        }
    }
}

fn unix_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}
/// `text` with a trailing newline, cut to its last `lines` lines when set.
fn last_lines(text: &str, lines: Option<u32>) -> String {
    let text = text.trim_end_matches('\n');
    if text.is_empty() {
        return String::new();
    }
    let start = match lines {
        Some(n) => text
            .rmatch_indices('\n')
            .nth(n.saturating_sub(1) as usize)
            .map_or(0, |(i, _)| i + 1),
        None => 0,
    };
    let start = if lines == Some(0) { text.len() } else { start };
    let mut out = text[start..].to_owned();
    if !out.is_empty() {
        out.push('\n');
    }
    out
}

/// `new` with the time its state began: now when the state differs from `old`'s, else
/// `old`'s time.
fn stamped(mut new: Activity, old: &Activity) -> Activity {
    new.since = match new.state {
        None => None,
        state if state == old.state => old.since,
        _ => Some(unix_ms()),
    };
    new
}

#[cfg(test)]
mod tests {
    use super::last_lines;

    #[test]
    fn captures_keep_the_last_lines() {
        let text = "a\nb\nc\n\n";
        assert_eq!(last_lines(text, None), "a\nb\nc\n");
        assert_eq!(last_lines(text, Some(2)), "b\nc\n");
        assert_eq!(last_lines(text, Some(1)), "c\n");
        assert_eq!(last_lines(text, Some(9)), "a\nb\nc\n");
        assert_eq!(last_lines(text, Some(0)), "");
        assert_eq!(last_lines("", Some(3)), "");
    }

    #[test]
    fn activity_keeps_its_start_while_the_state_holds() {
        use super::stamped;
        use wex_protocol::control::Activity;
        let working = |since| Activity {
            state: Some(wex_protocol::control::ActivityState::Working),
            since,
            ..Activity::default()
        };
        let first = stamped(working(None), &Activity::default());
        assert!(first.since.is_some());
        assert_eq!(stamped(working(None), &first).since, first.since);
        assert_eq!(stamped(Activity::default(), &first).since, None);
    }
}
