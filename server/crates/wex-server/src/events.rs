//! Sequenced control-channel events.

use std::sync::Mutex;

use tokio::sync::broadcast;
use wex_protocol::control::{Event, EventKind};

/// Events a slow control client can fall behind by before it is told to re-list.
const BACKLOG: usize = 1024;

pub struct Events {
    // Assigning `seq` and sending under one lock keeps events in seq order for every receiver.
    seq: Mutex<u64>,
    tx: broadcast::Sender<Event>,
}

impl Default for Events {
    fn default() -> Self {
        Self {
            seq: Mutex::new(0),
            tx: broadcast::channel(BACKLOG).0,
        }
    }
}

impl Events {
    pub fn emit(&self, kind: EventKind) {
        let mut seq = self.seq.lock().unwrap_or_else(|e| e.into_inner());
        *seq += 1;
        // No receivers is fine.
        let _ = self.tx.send(Event { seq: *seq, kind });
    }

    pub fn current_seq(&self) -> u64 {
        *self.seq.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub fn subscribe(&self) -> broadcast::Receiver<Event> {
        self.tx.subscribe()
    }
}
