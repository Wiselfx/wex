//! Sessions survive a server restart. Layouts, labels and every block's screen and history
//! are saved under the state directory and put back when the server starts. Programs do
//! not survive (the server owns their terminals): each restored block starts the default
//! program in its last working directory, below its saved screen and a note.
//!
//! Files: `state.json` (sessions; blocks with ID, name, working directory and size) and
//! `blocks/UUID.snap` (a libghostty snapshot per block). Each file is written whole to a
//! temporary name, then renamed, so a crash leaves the previous complete save.

use std::{
    collections::{HashMap, HashSet},
    path::{Path, PathBuf},
    time::Duration,
};

use anyhow::Context;
use serde::{Deserialize, Serialize};
use wex_protocol::ids::BlockId;

use crate::{block::BlockCmd, host::Host, layout::Session};

/// How often changes are saved while running.
pub const SAVE_INTERVAL: Duration = Duration::from_secs(10);
const VERSION: u32 = 1;
/// Longest wait for a block's snapshot.
const SNAPSHOT_TIMEOUT: Duration = Duration::from_secs(5);

#[derive(Serialize, Deserialize)]
struct State {
    version: u32,
    blocks: Vec<SavedBlock>,
    sessions: Vec<Session>,
}

#[derive(Serialize, Deserialize)]
struct SavedBlock {
    id: BlockId,
    name: String,
    cwd: String,
    cols: u16,
    rows: u16,
}

pub struct Saver {
    dir: PathBuf,
    /// Output offset of each block's last saved snapshot.
    offsets: HashMap<BlockId, u64>,
    last_state: String,
}

impl Saver {
    pub fn new(dir: PathBuf) -> Self {
        Self {
            dir,
            offsets: HashMap::new(),
            last_state: String::new(),
        }
    }

    /// Starts the saved blocks again and puts back the saved sessions. Returns the number
    /// of blocks started; nothing saved is not an error.
    pub fn restore(&mut self, host: &Host) -> anyhow::Result<usize> {
        let path = self.dir.join("state.json");
        let text = match std::fs::read_to_string(&path) {
            Ok(text) => text,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(0),
            Err(e) => return Err(e).with_context(|| format!("read {}", path.display())),
        };
        let state: State =
            serde_json::from_str(&text).with_context(|| format!("parse {}", path.display()))?;
        if state.version != VERSION {
            tracing::warn!(
                "saved sessions are format {}, not {VERSION}; not restored",
                state.version
            );
            return Ok(0);
        }
        let mut started = HashSet::new();
        for block in state.blocks {
            let snapshot = std::fs::read(self.snapshot_path(block.id)).ok();
            match host.restore_block(
                block.id,
                &block.name,
                &block.cwd,
                (block.cols, block.rows),
                snapshot,
            ) {
                Ok(_) => {
                    started.insert(block.id);
                }
                Err(e) => tracing::warn!("block {} not restored: {e}", block.id),
            }
        }
        host.sessions(|s| {
            s.restore_saved(state.sessions, |b| started.contains(&b));
            Ok(())
        })?;
        Ok(started.len())
    }

    /// Saves what changed since the last save; `everything` takes every block's snapshot
    /// even when its output has not moved (at shutdown).
    pub async fn save(&mut self, host: &Host, everything: bool) -> anyhow::Result<()> {
        let blocks_dir = self.dir.join("blocks");
        std::fs::create_dir_all(&blocks_dir)
            .with_context(|| format!("create {}", blocks_dir.display()))?;
        let infos = host.list();
        for info in &infos {
            let Ok(handle) = host.get(info.id) else {
                continue;
            };
            let since = if everything {
                None
            } else {
                self.offsets.get(&info.id).copied()
            };
            let (reply, answer) = tokio::sync::oneshot::channel();
            if !handle.send(BlockCmd::Save { since, reply }) {
                continue;
            }
            if let Ok(Ok(Some((offset, bytes)))) =
                tokio::time::timeout(SNAPSHOT_TIMEOUT, answer).await
            {
                write_whole(self.snapshot_path(info.id), bytes).await?;
                self.offsets.insert(info.id, offset);
            }
        }
        let live: HashSet<BlockId> = infos.iter().map(|b| b.id).collect();
        self.offsets.retain(|id, _| live.contains(id));
        let keep: HashSet<String> = live.iter().map(|id| snapshot_name(*id)).collect();
        for entry in std::fs::read_dir(&blocks_dir)?.flatten() {
            let name = entry.file_name().to_string_lossy().into_owned();
            if !keep.contains(&name) {
                let _ = std::fs::remove_file(entry.path());
            }
        }
        let state = State {
            version: VERSION,
            blocks: infos
                .iter()
                .map(|b| SavedBlock {
                    id: b.id,
                    name: b.name.clone(),
                    cwd: b.pwd.clone(),
                    cols: b.cols,
                    rows: b.rows,
                })
                .collect(),
            sessions: host.saved_sessions(),
        };
        let text = serde_json::to_string(&state)?;
        if everything || text != self.last_state {
            write_whole(self.dir.join("state.json"), text.clone().into_bytes()).await?;
            self.last_state = text;
        }
        Ok(())
    }

    fn snapshot_path(&self, id: BlockId) -> PathBuf {
        self.dir.join("blocks").join(snapshot_name(id))
    }
}

fn snapshot_name(id: BlockId) -> String {
    format!("{}.snap", id.uuid().simple())
}

/// Writes `bytes` to a temporary file beside `path`, then renames it over `path`.
async fn write_whole(path: PathBuf, bytes: Vec<u8>) -> anyhow::Result<()> {
    tokio::task::spawn_blocking(move || -> anyhow::Result<()> {
        let tmp = with_suffix(&path, ".tmp");
        std::fs::write(&tmp, &bytes).with_context(|| format!("write {}", tmp.display()))?;
        std::fs::rename(&tmp, &path).with_context(|| format!("rename to {}", path.display()))?;
        Ok(())
    })
    .await?
}

fn with_suffix(path: &Path, suffix: &str) -> PathBuf {
    let mut name = path.file_name().unwrap_or_default().to_os_string();
    name.push(suffix);
    path.with_file_name(name)
}
