//! One-time, short-lived tickets that authorize opening a block's data socket.

use std::{
    collections::HashMap,
    sync::Mutex,
    time::{Duration, Instant},
};

use wex_protocol::ids::BlockId;

const TTL: Duration = Duration::from_secs(30);

#[derive(Default)]
pub struct Tickets {
    issued: Mutex<HashMap<String, (BlockId, Instant)>>,
}

impl Tickets {
    pub fn issue(&self, block: BlockId) -> String {
        let ticket = uuid::Uuid::new_v4().simple().to_string();
        let mut issued = self.issued.lock().unwrap_or_else(|e| e.into_inner());
        issued.retain(|_, (_, at)| at.elapsed() < TTL);
        issued.insert(ticket.clone(), (block, Instant::now()));
        ticket
    }

    /// Consume a ticket. Each ticket works once, within its lifetime.
    pub fn redeem(&self, ticket: &str) -> Option<BlockId> {
        let (block, at) = self
            .issued
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(ticket)?;
        (at.elapsed() < TTL).then_some(block)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tickets_work_once() {
        let t = Tickets::default();
        let id = BlockId::new();
        let ticket = t.issue(id);
        assert_eq!(t.redeem(&ticket), Some(id));
        assert_eq!(t.redeem(&ticket), None);
        assert_eq!(t.redeem("made-up"), None);
    }
}
