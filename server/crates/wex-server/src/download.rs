//! File downloads, for files a terminal names (a tapped path or `file://` link).
//!
//! `block.download` resolves the path against the block's working directory and reserves a
//! one-time ticket; the client then reads the bytes with `GET /api/download?ticket=…`. A
//! client holding a copy passes its `version` and gets `not_modified` instead of a ticket.
//! Clients may already run any command, so any regular file the server user can read is
//! served.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::Mutex,
    time::{Duration, Instant, UNIX_EPOCH},
};

use axum::{
    body::Body,
    extract::{Query, State},
    http::{StatusCode, header},
    response::{IntoResponse, Response},
};
use wex_protocol::control::DownloadResult;

use crate::App;

/// Largest file served.
pub const MAX_SIZE: u64 = 1024 * 1024 * 1024;
const MAX_PENDING: usize = 32;
const TTL: Duration = Duration::from_secs(120);

#[derive(Debug, thiserror::Error, PartialEq, Eq)]
pub enum DownloadError {
    #[error("{0}: no such file")]
    NotFound(String),
    #[error("{0}: not a regular file")]
    NotAFile(String),
    #[error("{0}: larger than {max} MiB", max = MAX_SIZE / (1024 * 1024))]
    TooLarge(String),
    #[error("{0}: {1}")]
    Unreadable(String, String),
    #[error("too many downloads waiting")]
    TooMany,
}

struct Pending {
    path: PathBuf,
    at: Instant,
}

#[derive(Default)]
pub struct Downloads {
    pending: Mutex<HashMap<String, Pending>>,
}

impl Downloads {
    /// Describes the file at `path` (resolved against `cwd`) and, unless the client's copy
    /// is current, reserves a ticket for it.
    pub fn reserve(
        &self,
        path: &str,
        cwd: &str,
        if_none_match: Option<&str>,
    ) -> Result<DownloadResult, DownloadError> {
        let path = resolve(path, cwd, home().as_deref());
        let shown = path.to_string_lossy().into_owned();
        let meta = std::fs::metadata(&path).map_err(|e| match e.kind() {
            std::io::ErrorKind::NotFound => DownloadError::NotFound(shown.clone()),
            _ => DownloadError::Unreadable(shown.clone(), e.to_string()),
        })?;
        if !meta.is_file() {
            return Err(DownloadError::NotAFile(shown));
        }
        if meta.len() > MAX_SIZE {
            return Err(DownloadError::TooLarge(shown));
        }
        let modified_ms = meta
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map_or(0, |d| d.as_millis() as u64);
        let version = format!("{}-{modified_ms}", meta.len());
        let mut result = DownloadResult {
            name: path
                .file_name()
                .map_or_else(|| shown.clone(), |n| n.to_string_lossy().into_owned()),
            path: shown,
            size: meta.len(),
            modified_ms,
            not_modified: if_none_match == Some(version.as_str()),
            version,
            ticket: None,
            url: None,
        };
        if result.not_modified {
            return Ok(result);
        }
        let mut pending = self.pending.lock().unwrap_or_else(|e| e.into_inner());
        pending.retain(|_, p| p.at.elapsed() < TTL);
        if pending.len() >= MAX_PENDING {
            return Err(DownloadError::TooMany);
        }
        let ticket = uuid::Uuid::new_v4().simple().to_string();
        pending.insert(
            ticket.clone(),
            Pending {
                path,
                at: Instant::now(),
            },
        );
        result.ticket = Some(ticket);
        result.url = Some(crate::DOWNLOAD_PATH.into());
        Ok(result)
    }

    fn take(&self, ticket: &str) -> Option<PathBuf> {
        let p = self
            .pending
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(ticket)?;
        (p.at.elapsed() < TTL).then_some(p.path)
    }
}

fn home() -> Option<PathBuf> {
    std::env::var_os("HOME")
        .filter(|h| !h.is_empty())
        .map(PathBuf::from)
}

/// `file://HOST/p` → `/p` (percent-decoded); `~/p` → `HOME/p`; relative → `cwd/p`.
fn resolve(path: &str, cwd: &str, home: Option<&Path>) -> PathBuf {
    let path = match path.strip_prefix("file://") {
        Some(rest) => {
            let start = rest.find('/').unwrap_or(rest.len());
            percent_decode(&rest[start..])
        }
        None => path.to_owned(),
    };
    if let (Some(rest), Some(home)) = (path.strip_prefix("~/"), home) {
        return home.join(rest);
    }
    if path == "~"
        && let Some(home) = home
    {
        return home.into();
    }
    let path = PathBuf::from(path);
    if path.is_absolute() || cwd.is_empty() {
        path
    } else {
        Path::new(cwd).join(path)
    }
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%'
            && i + 2 < bytes.len()
            && let Some(b) = std::str::from_utf8(&bytes[i + 1..i + 3])
                .ok()
                .and_then(|h| u8::from_str_radix(h, 16).ok())
        {
            out.push(b);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[derive(serde::Deserialize)]
pub struct DownloadQuery {
    ticket: String,
}

/// `GET /api/download?ticket=…`: the file's bytes; 403 for an unknown or used ticket.
pub async fn get(
    State(app): State<std::sync::Arc<App>>,
    Query(q): Query<DownloadQuery>,
) -> Response {
    let Some(path) = app.downloads.take(&q.ticket) else {
        return StatusCode::FORBIDDEN.into_response();
    };
    let file = match tokio::fs::File::open(&path).await {
        Ok(f) => f,
        Err(e) => {
            tracing::warn!("download: {}: {e}", path.display());
            return StatusCode::NOT_FOUND.into_response();
        }
    };
    let len = match file.metadata().await {
        Ok(m) => m.len(),
        Err(_) => return StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    };
    let body = Body::from_stream(tokio_util::io::ReaderStream::new(file));
    (
        [
            (header::CONTENT_TYPE, "application/octet-stream".to_owned()),
            (header::CONTENT_LENGTH, len.to_string()),
        ],
        body,
    )
        .into_response()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn paths_resolve_against_cwd_and_home() {
        let home = Some(Path::new("/home/me"));
        assert_eq!(
            resolve("a/b.rs", "/src", home),
            PathBuf::from("/src/a/b.rs")
        );
        assert_eq!(
            resolve("/etc/hosts", "/src", home),
            PathBuf::from("/etc/hosts")
        );
        assert_eq!(
            resolve("~/n.txt", "/src", home),
            PathBuf::from("/home/me/n.txt")
        );
        assert_eq!(
            resolve("file://box/home/me/a%20b.txt", "/src", home),
            PathBuf::from("/home/me/a b.txt")
        );
        assert_eq!(resolve("file:///x", "", home), PathBuf::from("/x"));
    }

    #[test]
    fn files_are_described_and_ticketed_once() {
        let dir = std::env::temp_dir().join(format!("wex-down-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("f.txt"), "hello").unwrap();
        let downloads = Downloads::default();
        let cwd = dir.to_str().unwrap();
        let r = downloads.reserve("f.txt", cwd, None).unwrap();
        assert_eq!((r.name.as_str(), r.size), ("f.txt", 5));
        let ticket = r.ticket.clone().unwrap();
        assert!(downloads.take(&ticket).is_some());
        assert!(downloads.take(&ticket).is_none());
        let again = downloads.reserve("f.txt", cwd, Some(&r.version)).unwrap();
        assert!(again.not_modified && again.ticket.is_none());
        assert!(matches!(
            downloads.reserve(".", cwd, None),
            Err(DownloadError::NotAFile(_))
        ));
        assert!(matches!(
            downloads.reserve("nope", cwd, None),
            Err(DownloadError::NotFound(_))
        ));
        let _ = std::fs::remove_dir_all(dir);
    }
}
