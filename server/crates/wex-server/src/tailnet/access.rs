//! Admission policy for tailnet peers.

use std::sync::RwLock;

use wex_tailnet::Peer;

/// Who may connect: the owner of the node (once known), an explicit allow-list, or, with
/// `members`, every peer the tailnet identifies (its access rules already admitted them).
#[derive(Debug, Default)]
pub struct Access {
    owner: RwLock<Option<String>>,
    allow: Vec<String>,
    members: bool,
}

impl Access {
    pub fn new(allow: Vec<String>, members: bool) -> Access {
        Access {
            owner: RwLock::new(None),
            allow,
            members,
        }
    }

    pub fn set_owner(&self, owner: Option<String>) {
        *self.owner.write().unwrap_or_else(|e| e.into_inner()) = owner;
    }

    pub fn permits(&self, peer: &Peer) -> bool {
        if self.members {
            return true;
        }
        let owner = self.owner.read().unwrap_or_else(|e| e.into_inner());
        owner.as_deref() == Some(peer.login.as_str()) || self.allow.contains(&peer.login)
    }

    pub fn describe(&self) -> String {
        if self.members {
            return "every tailnet member".into();
        }
        let owner = self.owner.read().unwrap_or_else(|e| e.into_inner());
        let mut logins: Vec<&str> = owner.iter().map(String::as_str).collect();
        logins.extend(self.allow.iter().map(String::as_str));
        if logins.is_empty() {
            "nobody (tagged node, empty --tailnet-allow)".into()
        } else {
            logins.join(", ")
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn peer(login: &str) -> Peer {
        Peer {
            login: login.into(),
            device: "phone".into(),
        }
    }

    #[test]
    fn owner_and_allow_list() {
        let access = Access::new(vec!["friend@example.com".into()], false);
        assert!(
            !access.permits(&peer("me@example.com")),
            "owner unknown yet"
        );
        access.set_owner(Some("me@example.com".into()));
        assert!(access.permits(&peer("me@example.com")));
        assert!(access.permits(&peer("friend@example.com")));
        assert!(!access.permits(&peer("other@example.com")));
        assert!(!access.permits(&peer("tagged-devices")));
    }

    #[test]
    fn tagged_node_allows_only_the_list() {
        let access = Access::new(vec![], false);
        access.set_owner(None);
        assert!(!access.permits(&peer("me@example.com")));
        assert_eq!(
            access.describe(),
            "nobody (tagged node, empty --tailnet-allow)"
        );
    }

    #[test]
    fn members_admits_every_identified_peer() {
        let access = Access::new(vec![], true);
        assert!(access.permits(&peer("anyone@example.com")));
        assert_eq!(access.describe(), "every tailnet member");
    }
}
