//! File uploads, for paths a client types into a terminal (photos, screenshots, files).
//!
//! `block.upload` reserves an upload: name and exact size in, a one-time ticket and the
//! file's final path out. The client then sends the bytes with `PUT /api/upload?ticket=…`.
//! The file is written beside its final path and renamed into place only when exactly
//! `size` bytes arrived, so a path never names a partial file.
//!
//! Layout: `DIR/<id>/<name>`, directories mode 0700, files 0600. Uploads older than
//! `KEEP` are removed when new ones are reserved.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::Mutex,
    time::{Duration, Instant, SystemTime},
};

use axum::{
    body::Body,
    extract::{Query, State},
    http::StatusCode,
};
use futures_util::StreamExt;
use tokio::io::AsyncWriteExt;

use crate::App;

/// Largest file accepted.
pub const MAX_SIZE: u64 = 1024 * 1024 * 1024;
/// Reservations waiting for their bytes.
const MAX_PENDING: usize = 32;
/// A reservation's lifetime before its bytes start.
const TTL: Duration = Duration::from_secs(120);
/// Uploads are kept this long.
const KEEP: Duration = Duration::from_secs(7 * 24 * 3600);
const NAME_MAX: usize = 200;

#[derive(Debug, thiserror::Error, PartialEq, Eq)]
pub enum UploadError {
    #[error("file is larger than {} MiB", MAX_SIZE / (1024 * 1024))]
    TooLarge,
    #[error("too many uploads waiting")]
    TooMany,
    #[error("cannot create the upload directory: {0}")]
    Io(String),
}

struct Pending {
    path: PathBuf,
    size: u64,
    at: Instant,
}

pub struct Uploads {
    dir: PathBuf,
    pending: Mutex<HashMap<String, Pending>>,
}

impl Uploads {
    pub fn new(dir: PathBuf) -> Self {
        Self {
            dir,
            pending: Mutex::default(),
        }
    }

    /// Reserves an upload of exactly `size` bytes named after the last component of `name`.
    /// Returns the ticket and the absolute path the file will have.
    pub fn reserve(&self, name: &str, size: u64) -> Result<(String, PathBuf), UploadError> {
        if size > MAX_SIZE {
            return Err(UploadError::TooLarge);
        }
        let mut pending = self.pending.lock().unwrap_or_else(|e| e.into_inner());
        pending.retain(|_, p| p.at.elapsed() < TTL);
        if pending.len() >= MAX_PENDING {
            return Err(UploadError::TooMany);
        }
        self.prune();
        let id = uuid::Uuid::new_v4().simple().to_string();
        let folder = self.dir.join(&id[..12]);
        create_private_dir(&folder).map_err(|e| UploadError::Io(e.to_string()))?;
        let path = folder.join(clean_name(name));
        pending.insert(
            id.clone(),
            Pending {
                path: path.clone(),
                size,
                at: Instant::now(),
            },
        );
        Ok((id, path))
    }

    fn take(&self, ticket: &str) -> Option<Pending> {
        let p = self
            .pending
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(ticket)?;
        (p.at.elapsed() < TTL).then_some(p)
    }

    /// Removes upload folders older than `KEEP`.
    fn prune(&self) {
        let Ok(entries) = std::fs::read_dir(&self.dir) else {
            return;
        };
        let now = SystemTime::now();
        for entry in entries.flatten() {
            let old = entry
                .metadata()
                .and_then(|m| m.modified())
                .is_ok_and(|t| now.duration_since(t).unwrap_or_default() > KEEP);
            if old {
                let _ = std::fs::remove_dir_all(entry.path());
            }
        }
    }
}

/// The last path component, without control characters; `file` when nothing is left.
fn clean_name(name: &str) -> String {
    let last = name.rsplit(['/', '\\']).next().unwrap_or("");
    let mut out: String = last.chars().filter(|c| !c.is_control()).collect();
    while out.len() > NAME_MAX {
        out.pop();
    }
    match out.trim() {
        "" | "." | ".." => "file".into(),
        _ => out,
    }
}

fn create_private_dir(dir: &Path) -> std::io::Result<()> {
    let mut builder = std::fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        builder.mode(0o700);
    }
    builder.create(dir)
}

#[derive(serde::Deserialize)]
pub struct UploadQuery {
    ticket: String,
}

/// `PUT /api/upload?ticket=…`: 204 once the file is in place; 403 for an unknown or used
/// ticket; 400 when fewer bytes arrived than reserved; 413 when more did.
pub async fn put(
    State(app): State<std::sync::Arc<App>>,
    Query(q): Query<UploadQuery>,
    body: Body,
) -> StatusCode {
    let Some(p) = app.uploads.take(&q.ticket) else {
        return StatusCode::FORBIDDEN;
    };
    let part = p.path.with_file_name(format!(
        ".{}.part",
        p.path
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("file")
    ));
    let status = receive(body, &part, p.size).await;
    if status == StatusCode::NO_CONTENT {
        if let Err(e) = tokio::fs::rename(&part, &p.path).await {
            tracing::warn!("upload: rename {}: {e}", p.path.display());
            let _ = tokio::fs::remove_file(&part).await;
            return StatusCode::INTERNAL_SERVER_ERROR;
        }
        tracing::info!("upload: {} ({} bytes)", p.path.display(), p.size);
    } else {
        let _ = tokio::fs::remove_file(&part).await;
        if let Some(folder) = p.path.parent() {
            let _ = tokio::fs::remove_dir(folder).await;
        }
    }
    status
}

async fn receive(body: Body, part: &Path, size: u64) -> StatusCode {
    let mut options = tokio::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    options.mode(0o600);
    let mut file = match options.open(part).await {
        Ok(f) => f,
        Err(e) => {
            tracing::warn!("upload: create {}: {e}", part.display());
            return StatusCode::INTERNAL_SERVER_ERROR;
        }
    };
    let mut stream = body.into_data_stream();
    let mut received: u64 = 0;
    while let Some(chunk) = stream.next().await {
        let Ok(chunk) = chunk else {
            return StatusCode::BAD_REQUEST;
        };
        received += chunk.len() as u64;
        if received > size {
            return StatusCode::PAYLOAD_TOO_LARGE;
        }
        if let Err(e) = file.write_all(&chunk).await {
            tracing::warn!("upload: write {}: {e}", part.display());
            return StatusCode::INSUFFICIENT_STORAGE;
        }
    }
    if received != size {
        return StatusCode::BAD_REQUEST;
    }
    match file.sync_all().await {
        Ok(()) => StatusCode::NO_CONTENT,
        Err(_) => StatusCode::INTERNAL_SERVER_ERROR,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_keep_only_the_last_component() {
        assert_eq!(clean_name("../../etc/passwd"), "passwd");
        assert_eq!(clean_name("C:\\Users\\a\\shot.png"), "shot.png");
        assert_eq!(clean_name("a\u{1b}[31mb.txt"), "a[31mb.txt");
        assert_eq!(clean_name(".."), "file");
        assert_eq!(clean_name(""), "file");
        assert_eq!(clean_name("photo 1.heic"), "photo 1.heic");
    }

    #[test]
    fn reservations_are_checked_and_used_once() {
        let dir = std::env::temp_dir().join(format!("wex-up-{}", std::process::id()));
        let uploads = Uploads::new(dir.clone());
        assert_eq!(
            uploads.reserve("x", MAX_SIZE + 1),
            Err(UploadError::TooLarge)
        );
        let (ticket, path) = uploads.reserve("../shot.png", 3).unwrap();
        assert!(path.starts_with(&dir));
        assert_eq!(path.file_name().unwrap(), "shot.png");
        assert!(uploads.take(&ticket).is_some());
        assert!(uploads.take(&ticket).is_none());
        let _ = std::fs::remove_dir_all(dir);
    }
}
