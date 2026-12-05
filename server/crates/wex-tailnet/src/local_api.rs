use std::time::Duration;

use serde::Deserialize;
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpStream,
};

use crate::{Error, Result};

/// The node's LocalAPI on its loopback listener.
#[derive(Clone)]
pub struct LocalApi {
    addr: String,
    authorization: String,
}

/// Who is on the other end of a tailnet connection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Peer {
    /// Owner's login name, e.g. `someone@example.com`; for tagged devices, `tagged-devices`.
    pub login: String,
    /// Device name (MagicDNS), without the trailing dot.
    pub device: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct WhoIs {
    node: WhoIsNode,
    user_profile: WhoIsUser,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct WhoIsNode {
    #[serde(default)]
    name: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct WhoIsUser {
    login_name: String,
}

const TIMEOUT: Duration = Duration::from_secs(5);
/// Certificate issuance runs an ACME exchange when no valid certificate is cached.
const CERT_TIMEOUT: Duration = Duration::from_secs(180);

impl LocalApi {
    pub(crate) fn new(addr: String, credential: &str) -> LocalApi {
        LocalApi {
            addr,
            authorization: format!("Basic {}", base64(format!(":{credential}").as_bytes())),
        }
    }

    /// Identifies the peer at a tailnet `ip:port`.
    pub async fn whois(&self, remote: &str) -> Result<Peer> {
        let body = self
            .get(
                &format!("/localapi/v0/whois?addr={}", percent_encode(remote)),
                TIMEOUT,
            )
            .await?;
        parse_whois(&body)
    }

    /// TLS certificate for `domain`, one of [`Status::cert_domains`](crate::Status). PEM:
    /// private key, then certificate chain. tsnet caches the certificate and renews it when a
    /// third of its lifetime remains.
    pub async fn cert_pair(&self, domain: &str) -> Result<Vec<u8>> {
        self.get(
            &format!("/localapi/v0/cert/{}?type=pair", percent_encode(domain)),
            CERT_TIMEOUT,
        )
        .await
    }

    /// HTTP/1.0 GET: the response body is delimited by connection close, never chunked.
    async fn get(&self, path: &str, timeout: Duration) -> Result<Vec<u8>> {
        let fail = |message: String| Error {
            op: "localapi",
            message,
        };
        let exchange = async {
            let mut stream = TcpStream::connect(&self.addr).await?;
            let request = format!(
                "GET {path} HTTP/1.0\r\nHost: local-tailscaled.sock\r\nAuthorization: {}\r\nSec-Tailscale: localapi\r\n\r\n",
                self.authorization
            );
            stream.write_all(request.as_bytes()).await?;
            let mut response = Vec::new();
            stream.read_to_end(&mut response).await?;
            std::io::Result::Ok(response)
        };
        let response = tokio::time::timeout(timeout, exchange)
            .await
            .map_err(|_| fail("timed out".into()))?
            .map_err(|e| fail(e.to_string()))?;
        split_response(&response).map_err(fail)
    }
}

fn parse_whois(body: &[u8]) -> Result<Peer> {
    let whois: WhoIs = serde_json::from_slice(body).map_err(|e| Error {
        op: "whois",
        message: format!("unexpected response: {e}"),
    })?;
    Ok(Peer {
        login: whois.user_profile.login_name,
        device: whois.node.name.trim_end_matches('.').to_owned(),
    })
}

/// Returns the body of a 200 response.
fn split_response(response: &[u8]) -> std::result::Result<Vec<u8>, String> {
    let split = response
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .ok_or("malformed HTTP response")?;
    let head = String::from_utf8_lossy(&response[..split]);
    let status = head.lines().next().unwrap_or_default();
    if status.split_whitespace().nth(1) != Some("200") {
        let body = String::from_utf8_lossy(&response[split + 4..]);
        return Err(format!("{status}: {}", body.trim()));
    }
    Ok(response[split + 4..].to_vec())
}

fn percent_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || b"-._~".contains(&b) {
            out.push(char::from(b));
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

fn base64(bytes: &[u8]) -> String {
    const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let n = chunk
            .iter()
            .enumerate()
            .fold(0u32, |n, (i, &b)| n | (u32::from(b) << (16 - 8 * i)));
        for i in 0..4 {
            if i <= chunk.len() {
                out.push(char::from(ALPHABET[(n >> (18 - 6 * i) & 63) as usize]));
            } else {
                out.push('=');
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base64_matches_rfc4648() {
        for (input, expected) in [
            ("", ""),
            ("f", "Zg=="),
            ("fo", "Zm8="),
            ("foo", "Zm9v"),
            ("foobar", "Zm9vYmFy"),
        ] {
            assert_eq!(base64(input.as_bytes()), expected);
        }
    }

    #[test]
    fn escapes_addresses() {
        assert_eq!(percent_encode("100.64.0.1:4242"), "100.64.0.1%3A4242");
        assert_eq!(percent_encode("[fd7a::1]:80"), "%5Bfd7a%3A%3A1%5D%3A80");
    }

    #[test]
    fn whois_response() {
        let response = b"HTTP/1.0 200 OK\r\nContent-Type: application/json\r\n\r\n{\"Node\":{\"ID\":1,\"Name\":\"phone.tail1234.ts.net.\"},\"UserProfile\":{\"ID\":42,\"LoginName\":\"someone@example.com\",\"DisplayName\":\"Someone\"},\"CapMap\":{}}";
        let peer = parse_whois(&split_response(response).unwrap()).unwrap();
        assert_eq!(
            peer,
            Peer {
                login: "someone@example.com".into(),
                device: "phone.tail1234.ts.net".into()
            }
        );
    }

    #[test]
    fn error_responses() {
        let err = split_response(b"HTTP/1.0 403 Forbidden\r\n\r\nno access\n").unwrap_err();
        assert_eq!(err, "HTTP/1.0 403 Forbidden: no access");
        assert!(split_response(b"garbage").is_err());
    }
}
