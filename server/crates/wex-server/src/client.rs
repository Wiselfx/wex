//! A control-socket client over the server's Unix socket, for the `wex` command.

use std::path::{Path, PathBuf};

use anyhow::{Context, bail};
use futures_util::{SinkExt, StreamExt};
use tokio::net::UnixStream;
use tokio_tungstenite::{
    WebSocketStream, client_async,
    tungstenite::{Message, client::IntoClientRequest, http::HeaderValue},
};
use wex_protocol::{
    API_REVISION, CONTROL_PATH, CONTROL_SUBPROTOCOL, SNAPSHOT_FORMAT,
    control::{
        BlockInfo, BlockListResult, Call, Event, Hello, Outcome, Request, ServerMessage, Software,
    },
    ids::BlockId,
};

/// `$WEX_SOCKET` (set in blocks), else `$XDG_STATE_HOME/wex/server.sock`.
pub fn default_socket() -> PathBuf {
    if let Some(socket) = std::env::var_os("WEX_SOCKET").filter(|s| !s.is_empty()) {
        return socket.into();
    }
    std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".local/state")))
        .unwrap_or_else(|| PathBuf::from("/tmp"))
        .join("wex/server.sock")
}

pub struct Client {
    ws: WebSocketStream<UnixStream>,
    next_id: u64,
    /// Events that arrived while waiting for a response.
    pending: std::collections::VecDeque<Event>,
}

impl Client {
    /// Connects and sends `hello`; events follow from then on.
    pub async fn connect(socket: &Path) -> anyhow::Result<Self> {
        let stream = UnixStream::connect(socket).await.with_context(|| {
            format!(
                "connect to the server at {} (is it running?)",
                socket.display()
            )
        })?;
        let mut request = format!("ws://localhost{CONTROL_PATH}").into_client_request()?;
        request.headers_mut().insert(
            "Sec-WebSocket-Protocol",
            HeaderValue::from_static(CONTROL_SUBPROTOCOL),
        );
        let (ws, _) = client_async(request, stream)
            .await
            .context("open the control socket")?;
        let mut client = Self {
            ws,
            next_id: 1,
            pending: Default::default(),
        };
        client
            .call(Call::Hello(Hello {
                client: Software {
                    name: "wex-cli".into(),
                    version: env!("CARGO_PKG_VERSION").into(),
                },
                api_revision: API_REVISION,
                snapshot_formats: vec![SNAPSHOT_FORMAT],
            }))
            .await?;
        Ok(client)
    }

    /// Sends `call` and returns its result; a server error becomes an error.
    pub async fn call(&mut self, call: Call) -> anyhow::Result<serde_json::Value> {
        let id = self.next_id;
        self.next_id += 1;
        let text = serde_json::to_string(&Request { id, call })?;
        self.ws.send(Message::Text(text.into())).await?;
        loop {
            match self.receive().await? {
                ServerMessage::Response(r) if r.id == id => {
                    return match r.outcome {
                        Outcome::Result(value) => Ok(value),
                        Outcome::Error(e) => bail!("{}", e.message),
                    };
                }
                ServerMessage::Response(_) => {}
                ServerMessage::Event(e) => self.pending.push_back(e),
            }
        }
    }

    /// The next server event.
    pub async fn event(&mut self) -> anyhow::Result<Event> {
        if let Some(e) = self.pending.pop_front() {
            return Ok(e);
        }
        loop {
            if let ServerMessage::Event(e) = self.receive().await? {
                return Ok(e);
            }
        }
    }

    pub async fn blocks(&mut self) -> anyhow::Result<Vec<BlockInfo>> {
        let list: BlockListResult = serde_json::from_value(self.call(Call::BlockList).await?)?;
        Ok(list.blocks)
    }

    /// The block `name` names: a full ID, the start of one, or a name (case ignored).
    pub async fn resolve(&mut self, name: &str) -> anyhow::Result<BlockInfo> {
        let blocks = self.blocks().await?;
        resolve(&blocks, name)
    }

    async fn receive(&mut self) -> anyhow::Result<ServerMessage> {
        loop {
            match self.ws.next().await {
                Some(Ok(Message::Text(text))) => return Ok(serde_json::from_str(&text)?),
                Some(Ok(Message::Close(_))) | None => bail!("the server closed the connection"),
                Some(Ok(_)) => {}
                Some(Err(e)) => return Err(e.into()),
            }
        }
    }
}

/// Matches in order: full ID, name (case ignored), the start of an ID (4 or more
/// characters, with or without `block:`).
pub fn resolve(blocks: &[BlockInfo], name: &str) -> anyhow::Result<BlockInfo> {
    if let Ok(id) = name.parse::<BlockId>()
        && let Some(b) = blocks.iter().find(|b| b.id == id)
    {
        return Ok(b.clone());
    }
    let named: Vec<_> = blocks
        .iter()
        .filter(|b| !b.name.is_empty() && b.name.eq_ignore_ascii_case(name))
        .collect();
    let candidates = if named.is_empty() && name.len() >= 4 {
        blocks
            .iter()
            .filter(|b| {
                let id = b.id.to_string();
                let uuid = id.split_once(':').map_or(id.as_str(), |(_, u)| u);
                let name = name.to_ascii_lowercase();
                id.starts_with(&name) || uuid.starts_with(&name)
            })
            .collect()
    } else {
        named
    };
    match candidates.as_slice() {
        [one] => Ok((*one).clone()),
        [] => bail!("no block {name:?}"),
        _ => bail!("{name:?} names {} blocks", candidates.len()),
    }
}

/// The first 8 characters of the ID's UUID, as `wex ls` shows it.
pub fn short_id(id: &BlockId) -> String {
    let id = id.to_string();
    let uuid = id.split_once(':').map_or(id.as_str(), |(_, u)| u);
    uuid.chars().take(8).collect()
}
