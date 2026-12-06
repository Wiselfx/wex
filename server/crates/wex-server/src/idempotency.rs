//! Remembers the responses of successful create calls by method and key, so a client that
//! does not know whether a create arrived (a dropped connection, a timeout) can send it
//! again without creating twice.
//!
//! Only successes are kept; a failed call runs again on retry. The lock is held while the
//! create runs, so a duplicate that arrives meanwhile waits and gets the first response.
//! Keys live in memory for [`TTL`], at most [`CAPACITY`] of them, and are forgotten when
//! the server restarts.

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use wex_protocol::control::{ErrorCode, Outcome, Response};

pub const MAX_KEY_BYTES: usize = 128;
const TTL: Duration = Duration::from_secs(10 * 60);
const CAPACITY: usize = 1024;

/// Method and key.
type Key = (&'static str, String);
/// When the call succeeded, and its result.
type Entry = (Instant, serde_json::Value);

#[derive(Default)]
pub struct Idempotency {
    entries: Mutex<HashMap<Key, Entry>>,
}

impl Idempotency {
    /// Runs `create` unless a call to `method` with `key` already succeeded, in which case
    /// that call's result is returned under `id`. No key, or an empty one: just runs.
    pub fn run(
        &self,
        method: &'static str,
        key: Option<String>,
        id: u64,
        create: impl FnOnce() -> Response,
    ) -> Response {
        let Some(key) = key.filter(|k| !k.is_empty()) else {
            return create();
        };
        if key.len() > MAX_KEY_BYTES {
            return Response::err(
                id,
                ErrorCode::BadRequest,
                format!("idempotency_key is longer than {MAX_KEY_BYTES} bytes"),
            );
        }
        let mut entries = self.entries.lock().unwrap_or_else(|e| e.into_inner());
        let now = Instant::now();
        entries.retain(|_, (at, _)| now.duration_since(*at) < TTL);
        if let Some((_, result)) = entries.get(&(method, key.clone())) {
            return Response {
                id,
                outcome: Outcome::Result(result.clone()),
            };
        }
        let response = create();
        if let Outcome::Result(result) = &response.outcome {
            if entries.len() >= CAPACITY
                && let Some(oldest) = entries
                    .iter()
                    .min_by_key(|(_, (at, _))| *at)
                    .map(|(k, _)| k.clone())
            {
                entries.remove(&oldest);
            }
            entries.insert((method, key), (now, result.clone()));
        }
        response
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ok(n: u64) -> Response {
        Response {
            id: 0,
            outcome: Outcome::Result(serde_json::json!({ "n": n })),
        }
    }

    #[test]
    fn a_retry_gets_the_first_result_and_creates_nothing() {
        let cache = Idempotency::default();
        let mut runs = 0;
        let first = cache.run("block.create", Some("k".into()), 1, || {
            runs += 1;
            ok(1)
        });
        let again = cache.run("block.create", Some("k".into()), 2, || {
            runs += 1;
            ok(2)
        });
        assert_eq!(runs, 1);
        assert_eq!(again.id, 2);
        assert_eq!(again.outcome, first.outcome);
        // Another method, or no key: runs.
        cache.run("session.create", Some("k".into()), 3, || {
            runs += 1;
            ok(3)
        });
        cache.run("block.create", None, 4, || {
            runs += 1;
            ok(4)
        });
        assert_eq!(runs, 3);
    }

    #[test]
    fn failures_are_not_remembered_and_long_keys_are_refused() {
        let cache = Idempotency::default();
        let failed = cache.run("block.create", Some("k".into()), 1, || {
            Response::err(1, ErrorCode::Internal, "no")
        });
        assert!(matches!(failed.outcome, Outcome::Error(_)));
        let retried = cache.run("block.create", Some("k".into()), 2, || ok(2));
        assert!(matches!(retried.outcome, Outcome::Result(_)));
        let long = cache.run("block.create", Some("x".repeat(129)), 3, || ok(3));
        assert!(matches!(long.outcome, Outcome::Error(_)));
    }
}
