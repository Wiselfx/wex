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
};

use wex_protocol::{
    control::{BlockCreate, BlockInfo, EventKind},
    ids::BlockId,
};
use wex_term::EngineConfig;

use crate::{
    block::{self, BlockCmd, BlockHandle, SpawnSpec},
    config::Config,
    events::Events,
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
}

pub struct Host {
    config: Arc<Config>,
    events: Arc<Events>,
    blocks: Mutex<HashMap<BlockId, BlockHandle>>,
    next_sub: AtomicU64,
}

impl Host {
    pub fn new(config: Arc<Config>, events: Arc<Events>) -> Self {
        Self {
            config,
            events,
            blocks: Mutex::new(HashMap::new()),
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
        let id = BlockId::new();
        let command = if req.command.is_empty() {
            self.config.default_command.clone()
        } else {
            req.command
        };
        let handle = block::spawn(
            SpawnSpec {
                id,
                command,
                cwd: req.cwd,
                env: req.env.into_iter().collect(),
                engine: EngineConfig {
                    cols: req.cols,
                    rows: req.rows,
                    scrollback_bytes: self.config.scrollback_bytes,
                    ..Default::default()
                },
                shell_integration: self.config.shell_integration.clone(),
            },
            self.events.clone(),
        )?;
        let info = handle.info();
        blocks.insert(id, handle);
        drop(blocks);
        self.events.emit(EventKind::BlockCreated { block: id });
        Ok(info)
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

    pub fn close(&self, id: BlockId) -> Result<(), HostError> {
        let handle = self
            .blocks
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(&id)
            .ok_or(HostError::NotFound(id))?;
        handle.send(BlockCmd::Close);
        Ok(())
    }

    pub fn close_all(&self) {
        let blocks: Vec<BlockHandle> = self
            .blocks
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .drain()
            .map(|(_, h)| h)
            .collect();
        for h in blocks {
            h.send(BlockCmd::Close);
        }
    }

    pub fn next_subscriber_id(&self) -> u64 {
        self.next_sub.fetch_add(1, Ordering::Relaxed)
    }
}
