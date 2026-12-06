//! The terminal host: owns blocks and their programs.
//!
//! The API layer talks to blocks only through [`Host`] and [`BlockCmd`] messages, never by
//! touching terminals directly. That is the `TerminalHost` boundary: in P4 this moves into a
//! separate `wex-ptyd` process so programs keep running while the server restarts.

use std::{
    collections::HashMap,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, Instant},
};

use wex_protocol::{
    control::{BlockCreate, BlockInfo, EventKind},
    ids::BlockId,
    session::{GridSize, LayoutInput},
};
use wex_term::EngineConfig;

use crate::{
    block::{self, BlockCmd, BlockHandle, SpawnSpec},
    config::Config,
    events::Events,
    layout::{self, Change, LayoutError, Node, Placement, Sessions},
};

#[derive(Debug, thiserror::Error)]
pub enum HostError {
    #[error("no such block: {0}")]
    NotFound(BlockId),
    #[error("block limit reached ({0})")]
    LimitReached(u32),
    #[error("terminal size must be at least 1x1")]
    BadSize,
    #[error("could not start program: {0}")]
    Spawn(#[from] anyhow::Error),
    #[error("no closed block to reopen")]
    NothingToReopen,
    #[error("no such directory: {0}")]
    NoDirectory(String),
    #[error(transparent)]
    Layout(#[from] LayoutError),
}

/// Longest hold for an undoable close.
pub const MAX_HOLD: Duration = Duration::from_secs(600);
/// Held blocks at once; the oldest closes for good beyond this.
const MAX_HELD: usize = 16;

/// A closed block kept running, unlisted, until `until`.
struct Held {
    handle: BlockHandle,
    until: Instant,
    /// Where it was shown, to put it back.
    placement: Option<Placement>,
}

pub struct Host {
    config: Arc<Config>,
    events: Arc<Events>,
    blocks: Mutex<HashMap<BlockId, BlockHandle>>,
    /// Undoable closes, oldest first.
    held: Arc<Mutex<Vec<Held>>>,
    sessions: Mutex<Sessions>,
    next_sub: AtomicU64,
}

impl Host {
    pub fn new(config: Arc<Config>, events: Arc<Events>) -> Self {
        Self {
            config,
            events,
            blocks: Mutex::new(HashMap::new()),
            held: Arc::default(),
            sessions: Mutex::default(),
            next_sub: AtomicU64::new(1),
        }
    }

    pub fn create(&self, req: BlockCreate) -> Result<BlockInfo, HostError> {
        if req.cols == 0 || req.rows == 0 {
            return Err(HostError::BadSize);
        }
        let mut blocks = self.blocks.lock().unwrap_or_else(|e| e.into_inner());
        if blocks.len() >= self.config.max_blocks as usize {
            return Err(HostError::LimitReached(self.config.max_blocks));
        }
        let cwd = match req.cwd.as_deref().map(expand_home) {
            Some(dir) if !std::path::Path::new(&dir).is_dir() => {
                return Err(HostError::NoDirectory(dir));
            }
            other => other,
        };
        let command = if req.command.is_empty() {
            self.config.default_command.clone()
        } else {
            req.command
        };
        let handle = self.spawn(
            BlockId::new(),
            command,
            cwd,
            req.env.into_iter().collect(),
            (req.cols, req.rows),
            None,
        )?;
        let info = handle.info();
        blocks.insert(info.id, handle);
        // block::spawn emitted block.created.
        drop(blocks);
        Ok(info)
    }

    /// Starts a saved block again under its ID: the default program in its last working
    /// directory (else the home directory), below its saved screen and history.
    pub fn restore_block(
        &self,
        id: BlockId,
        name: &str,
        cwd: &str,
        size: (u16, u16),
        snapshot: Option<Vec<u8>>,
    ) -> Result<BlockInfo, HostError> {
        let mut blocks = self.blocks.lock().unwrap_or_else(|e| e.into_inner());
        if blocks.len() >= self.config.max_blocks as usize {
            return Err(HostError::LimitReached(self.config.max_blocks));
        }
        let cwd = (!cwd.is_empty() && std::path::Path::new(cwd).is_dir()).then(|| cwd.to_owned());
        let size = (size.0.max(1), size.1.max(1));
        let handle = self.spawn(
            id,
            self.config.default_command.clone(),
            cwd,
            Vec::new(),
            size,
            snapshot,
        )?;
        if !name.is_empty() {
            handle.send(BlockCmd::Rename(name.to_owned()));
        }
        let info = handle.info();
        blocks.insert(id, handle);
        Ok(info)
    }

    fn spawn(
        &self,
        id: BlockId,
        command: Vec<String>,
        cwd: Option<String>,
        env: Vec<(String, String)>,
        (cols, rows): (u16, u16),
        restore: Option<Vec<u8>>,
    ) -> Result<BlockHandle, HostError> {
        Ok(block::spawn(
            SpawnSpec {
                id,
                command,
                cwd,
                env,
                engine: EngineConfig {
                    cols,
                    rows,
                    scrollback_bytes: self.config.scrollback_bytes,
                    ..Default::default()
                },
                shell_integration: self.config.shell_integration.clone(),
                socket: self.config.socket.clone(),
                restore,
            },
            self.events.clone(),
        )?)
    }

    pub fn get(&self, id: BlockId) -> Result<BlockHandle, HostError> {
        self.blocks
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(&id)
            .cloned()
            .ok_or(HostError::NotFound(id))
    }

    pub fn list(&self) -> Vec<BlockInfo> {
        let mut v: Vec<BlockInfo> = self
            .blocks
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .values()
            .map(BlockHandle::info)
            .collect();
        v.sort_by_key(|b| b.id);
        v
    }

    /// Closes the block. With a nonzero `hold` (capped at [`MAX_HOLD`]) the program keeps
    /// running, unlisted, and `block.closed` goes out now; [`Host::undo_close`] brings it
    /// back until the hold ends.
    pub fn close(&self, id: BlockId, hold: Duration) -> Result<(), HostError> {
        let handle = self
            .blocks
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(&id)
            .ok_or(HostError::NotFound(id))?;
        let placement = self.sessions(|s| Ok(s.remove_block(id)))?;
        if hold.is_zero() {
            handle.send(BlockCmd::Close);
            return Ok(());
        }
        let hold = hold.min(MAX_HOLD);
        self.events.emit(EventKind::BlockClosed { block: id });
        {
            let mut held = self.held.lock().unwrap_or_else(|e| e.into_inner());
            expire(&mut held);
            if held.len() >= MAX_HELD {
                held.remove(0).handle.send(BlockCmd::Close);
            }
            held.push(Held {
                handle,
                until: Instant::now() + hold,
                placement,
            });
        }
        if let Ok(runtime) = tokio::runtime::Handle::try_current() {
            let held = self.held.clone();
            runtime.spawn(async move {
                tokio::time::sleep(hold).await;
                expire(&mut held.lock().unwrap_or_else(|e| e.into_inner()));
            });
        }
        Ok(())
    }

    /// Lists the most recently held block again.
    pub fn undo_close(&self) -> Result<BlockInfo, HostError> {
        let mut held = self.held.lock().unwrap_or_else(|e| e.into_inner());
        expire(&mut held);
        let mut blocks = self.blocks.lock().unwrap_or_else(|e| e.into_inner());
        if held.is_empty() {
            return Err(HostError::NothingToReopen);
        }
        if blocks.len() >= self.config.max_blocks as usize {
            return Err(HostError::LimitReached(self.config.max_blocks));
        }
        let Held {
            handle, placement, ..
        } = held.pop().ok_or(HostError::NothingToReopen)?;
        let info = handle.info();
        blocks.insert(info.id, handle);
        drop(blocks);
        drop(held);
        self.events.emit(EventKind::BlockCreated { block: info.id });
        if let Some(placement) = placement {
            self.sessions(|s| Ok(s.restore(info.id, &placement)))?;
        }
        Ok(info)
    }

    pub fn close_all(&self) {
        let blocks: Vec<BlockHandle> = self
            .blocks
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .drain()
            .map(|(_, h)| h)
            .collect();
        let held: Vec<Held> = self
            .held
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .drain(..)
            .collect();
        for h in blocks.into_iter().chain(held.into_iter().map(|h| h.handle)) {
            h.send(BlockCmd::Close);
        }
    }

    pub fn next_subscriber_id(&self) -> u64 {
        self.next_sub.fetch_add(1, Ordering::Relaxed)
    }
}

/// Closes held blocks whose hold ended.
impl Host {
    /// Runs `f` on the sessions, then sends the events for what it changed.
    pub fn sessions<T>(
        &self,
        f: impl FnOnce(&mut Sessions) -> Result<T, LayoutError>,
    ) -> Result<T, HostError> {
        let mut sessions = self.sessions.lock().unwrap_or_else(|e| e.into_inner());
        let result = f(&mut sessions);
        let changes = sessions.take_changes();
        drop(sessions);
        for change in changes {
            self.events.emit(match change {
                Change::Created(session) => EventKind::SessionCreated { session },
                Change::Destroyed(session) => EventKind::SessionDestroyed { session },
                Change::View(session, revision) => {
                    EventKind::SessionViewChanged { session, revision }
                }
            });
        }
        Ok(result?)
    }

    /// Every session, to save for a restart.
    pub fn saved_sessions(&self) -> Vec<layout::Session> {
        self.sessions
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .saved()
    }

    /// Starts every block of `input`, or none: a failure closes those already started.
    pub fn spawn_layout(&self, input: &LayoutInput, size: GridSize) -> Result<Node, HostError> {
        check_layout(input)?;
        let mut started = Vec::new();
        match self.build(input, size, &mut started) {
            Ok(node) => Ok(node),
            Err(e) => {
                self.close_blocks(&started);
                Err(e)
            }
        }
    }

    fn build(
        &self,
        input: &LayoutInput,
        size: GridSize,
        started: &mut Vec<BlockId>,
    ) -> Result<Node, HostError> {
        match input {
            LayoutInput::Block(spec) => {
                let info = self.create(BlockCreate {
                    idempotency_key: None,
                    command: spec.command.clone(),
                    cwd: spec.cwd.clone(),
                    env: spec.env.clone(),
                    cols: size.cols,
                    rows: size.rows,
                })?;
                started.push(info.id);
                if let Some(name) = &spec.name {
                    let name: String = name.chars().filter(|c| !c.is_control()).take(100).collect();
                    if let Ok(h) = self.get(info.id) {
                        h.send(BlockCmd::Rename(name));
                    }
                }
                Ok(Node::Leaf(info.id))
            }
            LayoutInput::Split(split) => {
                let ratio = layout::check_ratio(split.ratio)?;
                let before = self.build(&split.before, size, started)?;
                let after = self.build(&split.after, size, started)?;
                Ok(Node::split(split.direction, ratio, before, after))
            }
        }
    }

    /// Closes blocks now, ignoring those already gone.
    pub fn close_blocks(&self, blocks: &[BlockId]) {
        for block in blocks {
            let _ = self.close(*block, Duration::ZERO);
        }
    }
}

/// The number of blocks in `input`, after checking its ratios.
pub fn check_layout(input: &LayoutInput) -> Result<usize, LayoutError> {
    match input {
        LayoutInput::Block(_) => Ok(1),
        LayoutInput::Split(split) => {
            layout::check_ratio(split.ratio)?;
            Ok(check_layout(&split.before)? + check_layout(&split.after)?)
        }
    }
}

fn expire(held: &mut Vec<Held>) {
    let now = Instant::now();
    held.retain(|h| {
        let keep = h.until > now;
        if !keep {
            h.handle.send(BlockCmd::Close);
        }
        keep
    });
}
/// `~` and `~/…` against `$HOME`; other paths unchanged.
fn expand_home(path: &str) -> String {
    let home = std::env::var("HOME").unwrap_or_default();
    match path.strip_prefix('~') {
        Some("") if !home.is_empty() => home,
        Some(rest) if rest.starts_with('/') && !home.is_empty() => format!("{home}{rest}"),
        _ => path.to_owned(),
    }
}

#[cfg(test)]
mod tests {
    use super::expand_home;

    #[test]
    fn home_is_expanded_only_at_the_start() {
        let home = std::env::var("HOME").unwrap();
        assert_eq!(expand_home("~"), home);
        assert_eq!(expand_home("~/src"), format!("{home}/src"));
        assert_eq!(expand_home("~other/src"), "~other/src");
        assert_eq!(expand_home("/tmp/~"), "/tmp/~");
    }
}
