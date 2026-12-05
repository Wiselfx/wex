//! HTTPS on the tailnet: certificates issued through the node (Let's Encrypt, via the
//! tailnet's HTTPS certificate feature), refreshed in the background.

use std::{
    sync::{Arc, RwLock},
    time::Duration,
};

use tokio::sync::watch;
use tokio_rustls::rustls::{
    self,
    crypto::CryptoProvider,
    pki_types::{CertificateDer, PrivateKeyDer, pem::PemObject},
    server::{ClientHello, ResolvesServerCert},
    sign::CertifiedKey,
};
use wex_tailnet::{BackendState, LocalApi, Status};

/// Re-request interval. tsnet serves its cached certificate and renews it on its own.
const REFRESH: Duration = Duration::from_secs(12 * 3600);
const RETRY: Duration = Duration::from_secs(60);

/// The current certificate. Handshakes before the first fetch fail.
#[derive(Debug, Default)]
pub struct Certificates {
    current: RwLock<Option<Arc<CertifiedKey>>>,
}

impl ResolvesServerCert for Certificates {
    fn resolve(&self, _: ClientHello<'_>) -> Option<Arc<CertifiedKey>> {
        self.current
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
    }
}

/// HTTP/1.1 only: WebSocket upgrades are HTTP/1.1 requests. aws-lc-rs: hybrid post-quantum
/// key exchange (X25519MLKEM768) by default.
pub fn server_config(certs: Arc<Certificates>) -> anyhow::Result<rustls::ServerConfig> {
    let mut config = rustls::ServerConfig::builder_with_provider(provider())
        .with_safe_default_protocol_versions()?
        .with_no_client_auth()
        .with_cert_resolver(certs);
    config.alpn_protocols = vec![b"http/1.1".to_vec()];
    Ok(config)
}

fn provider() -> Arc<CryptoProvider> {
    Arc::new(rustls::crypto::aws_lc_rs::default_provider())
}

/// Fetches the certificate for the node's name once the node runs, then every
/// [`REFRESH`]. Logs once if the tailnet does not issue certificates.
pub async fn refresh(
    api: LocalApi,
    certs: Arc<Certificates>,
    mut status: watch::Receiver<Status>,
    url: watch::Sender<Option<String>>,
) {
    let mut reported_off = false;
    let domain = loop {
        let current = status.borrow_and_update().clone();
        if current.backend == BackendState::Running {
            match pick_domain(&current) {
                Some(domain) => break domain,
                None if !reported_off => {
                    tracing::warn!(
                        "tailnet: HTTPS off: the tailnet issues no certificates (enable MagicDNS and HTTPS certificates in the tailnet's DNS settings)"
                    );
                    reported_off = true;
                }
                None => {}
            }
        }
        if status.changed().await.is_err() {
            return;
        }
    };
    let mut first = true;
    loop {
        let wait = match api.cert_pair(&domain).await {
            Ok(pem) => match certified_key(&pem) {
                Ok(key) => {
                    *certs.current.write().unwrap_or_else(|e| e.into_inner()) = Some(key);
                    if first {
                        tracing::info!("tailnet: up at https://{domain}/");
                        url.send_replace(Some(format!("https://{domain}")));
                        first = false;
                    }
                    REFRESH
                }
                Err(e) => {
                    tracing::warn!("tailnet: certificate for {domain}: {e}");
                    RETRY
                }
            },
            Err(e) => {
                tracing::warn!("tailnet: certificate for {domain}: {e}");
                RETRY
            }
        };
        tokio::time::sleep(wait).await;
    }
}

/// The node's own name if it is a certificate domain, else the first domain.
fn pick_domain(status: &Status) -> Option<String> {
    let own = status.dns_name.as_ref();
    status
        .cert_domains
        .iter()
        .find(|d| Some(*d) == own)
        .or(status.cert_domains.first())
        .cloned()
}

/// Parses the LocalAPI `pair` response: private key, then certificate chain.
fn certified_key(pem: &[u8]) -> anyhow::Result<Arc<CertifiedKey>> {
    let key = PrivateKeyDer::from_pem_slice(pem)?;
    let chain = CertificateDer::pem_slice_iter(pem).collect::<Result<Vec<_>, _>>()?;
    anyhow::ensure!(!chain.is_empty(), "no certificate in response");
    let signing = provider().key_provider.load_private_key(key)?;
    Ok(Arc::new(CertifiedKey::new(chain, signing)))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn status(dns: &str, domains: &[&str]) -> Status {
        Status {
            backend: BackendState::Running,
            auth_url: None,
            dns_name: Some(dns.into()),
            ips: vec![],
            owner: None,
            cert_domains: domains.iter().map(|d| d.to_string()).collect(),
        }
    }

    #[test]
    fn picks_the_nodes_own_domain() {
        let s = status("wex.t.ts.net", &["other.t.ts.net", "wex.t.ts.net"]);
        assert_eq!(pick_domain(&s).as_deref(), Some("wex.t.ts.net"));
        assert_eq!(pick_domain(&status("wex.t.ts.net", &[])), None);
    }

    #[test]
    fn rejects_a_response_without_a_certificate() {
        assert!(certified_key(b"not pem").is_err());
    }
}
