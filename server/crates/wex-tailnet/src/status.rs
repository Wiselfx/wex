use std::collections::HashMap;

use serde::Deserialize;

use crate::{Error, Result};

/// The tsnet backend state.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BackendState {
    NoState,
    NeedsLogin,
    NeedsMachineAuth,
    Stopped,
    Starting,
    Running,
    Other(String),
}

/// The parts of the node's status that wex-server uses.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Status {
    pub backend: BackendState,
    /// Interactive login URL, while login is pending.
    pub auth_url: Option<String>,
    /// MagicDNS name, without the trailing dot.
    pub dns_name: Option<String>,
    pub ips: Vec<String>,
    /// Login name of the user owning this node; `None` for tagged nodes.
    pub owner: Option<String>,
    /// Domains the node can obtain TLS certificates for. Empty unless the tailnet has HTTPS
    /// certificates enabled.
    pub cert_domains: Vec<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct Raw {
    backend_state: String,
    #[serde(rename = "AuthURL", default)]
    auth_url: String,
    #[serde(rename = "Self")]
    self_: Option<RawPeer>,
    /// Go encodes an empty map as null.
    #[serde(default)]
    user: Option<HashMap<String, RawUser>>,
    #[serde(default)]
    cert_domains: Option<Vec<String>>,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct RawPeer {
    #[serde(rename = "DNSName", default)]
    dns_name: String,
    #[serde(rename = "TailscaleIPs", default)]
    tailscale_ips: Option<Vec<String>>,
    #[serde(rename = "UserID", default)]
    user_id: i64,
    #[serde(default)]
    tags: Option<Vec<String>>,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct RawUser {
    login_name: String,
}

impl Status {
    pub(crate) fn parse(json: &[u8]) -> Result<Status> {
        let raw: Raw = serde_json::from_slice(json).map_err(|e| Error {
            op: "status",
            message: format!("unexpected status JSON: {e}"),
        })?;
        let backend = match raw.backend_state.as_str() {
            "NoState" => BackendState::NoState,
            "NeedsLogin" => BackendState::NeedsLogin,
            "NeedsMachineAuth" => BackendState::NeedsMachineAuth,
            "Stopped" => BackendState::Stopped,
            "Starting" => BackendState::Starting,
            "Running" => BackendState::Running,
            other => BackendState::Other(other.to_owned()),
        };
        let me = raw.self_.as_ref();
        let tagged = me.is_some_and(|p| p.tags.as_ref().is_some_and(|t| !t.is_empty()));
        let owner = me
            .filter(|_| !tagged)
            .and_then(|p| raw.user.as_ref()?.get(&p.user_id.to_string()))
            .map(|u| u.login_name.clone());
        Ok(Status {
            backend,
            auth_url: Some(raw.auth_url).filter(|u| !u.is_empty()),
            dns_name: me
                .map(|p| p.dns_name.trim_end_matches('.').to_owned())
                .filter(|n| !n.is_empty()),
            ips: me.and_then(|p| p.tailscale_ips.clone()).unwrap_or_default(),
            owner,
            cert_domains: raw.cert_domains.unwrap_or_default(),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn running_node_owned_by_a_user() {
        let json = br#"{
            "BackendState": "Running", "AuthURL": "",
            "Self": {"DNSName": "wex.tail1234.ts.net.", "TailscaleIPs": ["100.101.102.103", "fd7a:115c:a1e0::1"], "UserID": 42},
            "User": {"42": {"ID": 42, "LoginName": "someone@example.com", "DisplayName": "Someone"}}
        }"#;
        let status = Status::parse(json).unwrap();
        assert_eq!(status.backend, BackendState::Running);
        assert_eq!(status.auth_url, None);
        assert_eq!(status.dns_name.as_deref(), Some("wex.tail1234.ts.net"));
        assert_eq!(status.ips.len(), 2);
        assert_eq!(status.owner.as_deref(), Some("someone@example.com"));
        assert!(status.cert_domains.is_empty());
    }

    #[test]
    fn cert_domains() {
        let json = br#"{"BackendState": "Running", "CertDomains": ["wex.tail1234.ts.net"]}"#;
        assert_eq!(
            Status::parse(json).unwrap().cert_domains,
            ["wex.tail1234.ts.net"]
        );
    }

    #[test]
    fn login_pending() {
        let json = br#"{"BackendState": "NeedsLogin", "AuthURL": "https://login.tailscale.com/a/abc", "Self": null, "User": null}"#;
        let status = Status::parse(json).unwrap();
        assert_eq!(status.backend, BackendState::NeedsLogin);
        assert_eq!(
            status.auth_url.as_deref(),
            Some("https://login.tailscale.com/a/abc")
        );
        assert_eq!(status.owner, None);
    }

    #[test]
    fn tagged_node_has_no_owner() {
        let json = br#"{"BackendState": "Running",
            "Self": {"DNSName": "wex.ts.net.", "UserID": 7, "Tags": ["tag:server"]},
            "User": {"7": {"LoginName": "tagged-devices"}}}"#;
        assert_eq!(Status::parse(json).unwrap().owner, None);
    }
}
