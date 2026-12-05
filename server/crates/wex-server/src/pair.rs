//! `wex-server pair`: a QR code with a `wex://add` link for the running server.

use std::path::PathBuf;

use anyhow::{Context, bail};
use qrcode::{QrCode, render::unicode::Dense1x2};
use tokio::io::{AsyncReadExt, AsyncWriteExt};

pub async fn run(socket: PathBuf, name: Option<String>) -> anyhow::Result<()> {
    let health = health(&socket).await?;
    let Some(url) = health["url"].as_str() else {
        bail!(
            "the server has no tailnet HTTPS address yet: start it with --tailnet, and enable MagicDNS and HTTPS certificates in the tailnet's DNS settings"
        );
    };
    let name = name
        .or_else(|| health["hostname"].as_str().map(str::to_owned))
        .unwrap_or_else(|| "Wex".into());
    let link = add_link(url, &name);
    let code =
        QrCode::new(link.as_bytes()).map_err(|e| anyhow::anyhow!("encode QR code: {e:?}"))?;
    let image = code
        .render::<Dense1x2>()
        .dark_color(Dense1x2::Light)
        .light_color(Dense1x2::Dark)
        .build();
    println!("{image}");
    println!("{url} as \"{name}\"");
    println!("{link}");
    println!();
    println!("Scan with the iPhone camera, or in Wex: Add Host, Scan QR Code.");
    println!("The device must be admitted on the tailnet. The code holds no credential.");
    Ok(())
}

/// `GET /api/health` over the server's Unix socket.
async fn health(socket: &std::path::Path) -> anyhow::Result<serde_json::Value> {
    let mut stream = tokio::net::UnixStream::connect(socket)
        .await
        .with_context(|| {
            format!(
                "connect to the server at {} (is it running?)",
                socket.display()
            )
        })?;
    stream
        .write_all(b"GET /api/health HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
        .await?;
    let mut response = Vec::new();
    stream.read_to_end(&mut response).await?;
    let text = String::from_utf8_lossy(&response);
    let body = text
        .split_once("\r\n\r\n")
        .map(|(_, body)| body)
        .context("malformed health response")?;
    serde_json::from_str(body).context("malformed health response")
}

/// `wex://add?url=…&name=…`, percent-encoded.
pub fn add_link(url: &str, name: &str) -> String {
    format!("wex://add?url={}&name={}", encode(url), encode(name))
}

fn encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => {
                out.push(b as char)
            }
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn links_are_percent_encoded() {
        assert_eq!(
            add_link("https://wex.tail1234.ts.net", "Studio Mac"),
            "wex://add?url=https%3A%2F%2Fwex.tail1234.ts.net&name=Studio%20Mac"
        );
    }
}
