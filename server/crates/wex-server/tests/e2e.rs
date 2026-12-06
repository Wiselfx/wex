//! End to end: real server, real shells, WebSocket clients, and a libghostty mirror that must
//! end up identical to what the server sees.

use std::{
    collections::VecDeque,
    net::SocketAddr,
    sync::Arc,
    time::{Duration, Instant},
};

use futures_util::{SinkExt, StreamExt};
use serde_json::{Value, json};
use tokio::net::TcpStream;
use tokio_tungstenite::{
    MaybeTlsStream, WebSocketStream, connect_async,
    tungstenite::{Message, client::IntoClientRequest, http::HeaderValue},
};
use wex_protocol::{
    API_REVISION, CONTROL_SUBPROTOCOL, DATA_SUBPROTOCOL, SNAPSHOT_FORMAT,
    data::{ClientFrame, ServerFrame},
};
use wex_server::{App, Config, router};
use wex_term::Mirror;

type Ws = WebSocketStream<MaybeTlsStream<TcpStream>>;

async fn start_server() -> (SocketAddr, Arc<App>) {
    let app = App::new(Config {
        default_command: vec!["/bin/sh".into()],
        ..Config::default()
    });
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let routes = router(app.clone());
    tokio::spawn(async move { axum::serve(listener, routes).await });
    (addr, app)
}

async fn ws(url: String, protocol: &str) -> Ws {
    let mut req = url.into_client_request().unwrap();
    req.headers_mut().insert(
        "Sec-WebSocket-Protocol",
        HeaderValue::from_str(protocol).unwrap(),
    );
    let (ws, resp) = connect_async(req).await.unwrap();
    assert_eq!(
        resp.headers().get("sec-websocket-protocol").unwrap(),
        protocol,
        "server must confirm the subprotocol"
    );
    ws
}

fn tail(text: &str, n: usize) -> String {
    let lines: Vec<&str> = text.lines().collect();
    lines[lines.len().saturating_sub(n)..].join("\n")
}

struct Control {
    ws: Ws,
    next_id: u64,
    events: VecDeque<Value>,
}

impl Control {
    async fn connect(addr: SocketAddr) -> Self {
        Self {
            ws: ws(format!("ws://{addr}/api/control"), CONTROL_SUBPROTOCOL).await,
            next_id: 1,
            events: VecDeque::new(),
        }
    }

    async fn call(&mut self, method: &str, params: Value) -> Result<Value, Value> {
        let id = self.next_id;
        self.next_id += 1;
        let mut req = json!({"id": id, "method": method});
        if !params.is_null() {
            req["params"] = params;
        }
        self.ws
            .send(Message::Text(req.to_string().into()))
            .await
            .unwrap();
        loop {
            let msg = tokio::time::timeout(Duration::from_secs(10), self.ws.next())
                .await
                .expect("control response timed out")
                .unwrap()
                .unwrap();
            let Message::Text(t) = msg else { continue };
            let v: Value = serde_json::from_str(&t).unwrap();
            if v.get("event").is_some() {
                self.events.push_back(v);
                continue;
            }
            assert_eq!(v["id"], id);
            return match v.get("error") {
                Some(e) => Err(e.clone()),
                None => Ok(v["result"].clone()),
            };
        }
    }

    async fn hello(&mut self) -> Value {
        self.call(
            "hello",
            json!({"client": {"name": "e2e", "version": "0"}, "api_revision": API_REVISION, "snapshot_formats": [SNAPSHOT_FORMAT]}),
        )
        .await
        .unwrap()
    }

    async fn wait_event(&mut self, name: &str) -> Value {
        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            if let Some(i) = self.events.iter().position(|e| e["event"] == name) {
                return self.events.remove(i).unwrap();
            }
            let left = deadline.saturating_duration_since(Instant::now());
            let msg = tokio::time::timeout(left, self.ws.next())
                .await
                .unwrap_or_else(|_| panic!("no {name} event"))
                .unwrap()
                .unwrap();
            if let Message::Text(t) = msg {
                self.events.push_back(serde_json::from_str(&t).unwrap());
            }
        }
    }
}

struct Data {
    ws: Ws,
    mirror: Mirror,
    snapshots: usize,
}

impl Data {
    async fn attach(addr: SocketAddr, control: &mut Control, block: &str) -> Self {
        Self::attach_with(addr, control, json!({"block": block})).await
    }

    async fn attach_with(addr: SocketAddr, control: &mut Control, params: Value) -> Self {
        let r = control.call("block.attach", params).await.unwrap();
        let url = format!(
            "ws://{addr}{}?ticket={}",
            r["path"].as_str().unwrap(),
            r["ticket"].as_str().unwrap()
        );
        Self {
            ws: ws(url, DATA_SUBPROTOCOL).await,
            mirror: Mirror::new(),
            snapshots: 0,
        }
    }

    async fn send(&mut self, f: ClientFrame) {
        self.ws
            .send(Message::Binary(f.encode().into()))
            .await
            .unwrap();
    }

    /// Apply frames until `done` holds. The (expensive) check runs at most every 50 ms, or
    /// whenever the socket goes quiet, and the deadline is enforced even mid-flood.
    async fn until(
        &mut self,
        what: &str,
        timeout: Duration,
        mut done: impl FnMut(&Mirror) -> bool,
    ) {
        let deadline = Instant::now() + timeout;
        let mut last_check = Instant::now() - Duration::from_secs(1);
        loop {
            let now = Instant::now();
            if self.mirror.is_live() && now - last_check >= Duration::from_millis(50) {
                last_check = now;
                if done(&self.mirror) {
                    return;
                }
            }
            if now >= deadline {
                panic!(
                    "timed out waiting for {what}; screen tail:\n{}",
                    tail(&self.mirror.plain_text().unwrap_or_default(), 10)
                );
            }
            match tokio::time::timeout(Duration::from_millis(50), self.ws.next()).await {
                Ok(Some(Ok(Message::Binary(b)))) => {
                    let frame = ServerFrame::decode(&b).unwrap();
                    if matches!(frame, ServerFrame::SnapshotBegin { .. }) {
                        self.snapshots += 1;
                    }
                    self.mirror.apply(frame).unwrap();
                }
                Ok(Some(Ok(_))) => {}
                Ok(other) => panic!("data socket ended while waiting for {what}: {other:?}"),
                // Quiet: check now.
                Err(_) => last_check = Instant::now() - Duration::from_secs(1),
            }
        }
    }

    fn text(&self) -> String {
        self.mirror.plain_text().unwrap()
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn hello_is_required_and_revisions_are_checked() {
    let (addr, _app) = start_server().await;
    let mut c = Control::connect(addr).await;
    let err = c.call("block.list", Value::Null).await.unwrap_err();
    assert_eq!(err["code"], "bad_request");
    let err = c
        .call(
            "hello",
            json!({"client": {"name": "x", "version": "0"}, "api_revision": API_REVISION + 1, "snapshot_formats": [SNAPSHOT_FORMAT]}),
        )
        .await
        .unwrap_err();
    assert_eq!(err["code"], "unsupported_revision");
    let hello = c.hello().await;
    assert_eq!(hello["api_revision"], API_REVISION);
    assert_eq!(hello["snapshot_format"], SNAPSHOT_FORMAT);
    let err = c
        .call(
            "block.get",
            json!({"block": "block:00000000-0000-7000-8000-000000000000"}),
        )
        .await
        .unwrap_err();
    assert_eq!(err["code"], "not_found");
    let err = c
        .call("block.create", json!({"cols": 0, "rows": 24}))
        .await
        .unwrap_err();
    assert_eq!(err["code"], "bad_request");
}

/// Plain HTTP/1.1 PUT; returns the status code.
async fn http_put(addr: SocketAddr, target: &str, body: &[u8]) -> u16 {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    let mut tcp = TcpStream::connect(addr).await.unwrap();
    let head = format!(
        "PUT {target} HTTP/1.1\r\nHost: {addr}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    tcp.write_all(head.as_bytes()).await.unwrap();
    tcp.write_all(body).await.unwrap();
    let mut response = Vec::new();
    let _ = tcp.read_to_end(&mut response).await;
    let text = String::from_utf8_lossy(&response);
    text.split(' ')
        .nth(1)
        .and_then(|c| c.parse().ok())
        .unwrap_or(0)
}

#[tokio::test(flavor = "multi_thread")]
async fn uploads_land_whole_at_the_returned_path() {
    let (addr, _app) = start_server().await;
    let mut c = Control::connect(addr).await;
    c.hello().await;
    let info = c
        .call("block.create", json!({"cols": 80, "rows": 24}))
        .await
        .unwrap();
    let block = info["id"].as_str().unwrap().to_owned();

    let r = c
        .call(
            "block.upload",
            json!({"block": block, "name": "../shot 1.png", "size": 5}),
        )
        .await
        .unwrap();
    let path = std::path::PathBuf::from(r["path"].as_str().unwrap());
    assert_eq!(path.file_name().unwrap(), "shot 1.png");
    assert!(!path.exists(), "no file before its bytes arrive");
    let target = format!(
        "{}?ticket={}",
        r["url"].as_str().unwrap(),
        r["ticket"].as_str().unwrap()
    );
    assert_eq!(http_put(addr, &target, b"hello").await, 204);
    assert_eq!(std::fs::read(&path).unwrap(), b"hello");
    // Tickets work once.
    assert_eq!(http_put(addr, &target, b"hello").await, 403);

    // Short and long bodies leave nothing behind.
    for body in [&b"hi"[..], &b"hello world"[..]] {
        let r = c
            .call(
                "block.upload",
                json!({"block": block, "name": "x.txt", "size": 5}),
            )
            .await
            .unwrap();
        let target = format!(
            "{}?ticket={}",
            r["url"].as_str().unwrap(),
            r["ticket"].as_str().unwrap()
        );
        let status = http_put(addr, &target, body).await;
        assert!(status == 400 || status == 413, "{status}");
        let path = std::path::PathBuf::from(r["path"].as_str().unwrap());
        assert!(!path.parent().unwrap().exists());
    }

    let r = c
        .call(
            "block.upload",
            json!({"block": block, "name": "big", "size": u64::MAX}),
        )
        .await;
    assert_eq!(r.unwrap_err()["code"], "bad_request");
}

/// Plain HTTP/1.1 GET; returns the status code and body.
async fn http_get(addr: SocketAddr, target: &str) -> (u16, Vec<u8>) {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    let mut tcp = TcpStream::connect(addr).await.unwrap();
    let head = format!("GET {target} HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\n\r\n");
    tcp.write_all(head.as_bytes()).await.unwrap();
    let mut response = Vec::new();
    let _ = tcp.read_to_end(&mut response).await;
    let split = response
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .map_or(response.len(), |i| i + 4);
    let status = String::from_utf8_lossy(&response[..split])
        .split(' ')
        .nth(1)
        .and_then(|c| c.parse().ok())
        .unwrap_or(0);
    (status, response[split..].to_vec())
}

#[tokio::test(flavor = "multi_thread")]
async fn downloads_resolve_against_the_block_directory() {
    let (addr, _app) = start_server().await;
    let dir = std::env::temp_dir().join(format!("wex-e2e-down-{}", std::process::id()));
    std::fs::create_dir_all(dir.join("src")).unwrap();
    std::fs::write(dir.join("src/main.rs"), "fn main() {}\n").unwrap();
    let mut c = Control::connect(addr).await;
    c.hello().await;
    let info = c
        .call(
            "block.create",
            json!({"cols": 80, "rows": 24, "cwd": dir.to_str().unwrap()}),
        )
        .await
        .unwrap();
    let block = info["id"].as_str().unwrap().to_owned();

    let r = c
        .call(
            "block.download",
            json!({"block": block, "path": "src/main.rs"}),
        )
        .await
        .unwrap();
    assert_eq!(r["name"], "main.rs");
    assert_eq!(r["size"], 13);
    let target = format!(
        "{}?ticket={}",
        r["url"].as_str().unwrap(),
        r["ticket"].as_str().unwrap()
    );
    assert_eq!(
        http_get(addr, &target).await,
        (200, b"fn main() {}\n".to_vec())
    );
    assert_eq!(http_get(addr, &target).await.0, 403);

    let same = c
        .call(
            "block.download",
            json!({"block": block, "path": "src/main.rs", "if_none_match": r["version"]}),
        )
        .await
        .unwrap();
    assert_eq!(same["not_modified"], true);
    assert!(same.get("ticket").is_none());

    let missing = c
        .call(
            "block.download",
            json!({"block": block, "path": "nope.txt"}),
        )
        .await;
    assert_eq!(missing.unwrap_err()["code"], "not_found");
    let folder = c
        .call("block.download", json!({"block": block, "path": "src"}))
        .await;
    assert_eq!(folder.unwrap_err()["code"], "bad_request");
    let _ = std::fs::remove_dir_all(dir);
}

#[tokio::test(flavor = "multi_thread")]
async fn attach_with_size_snapshots_at_that_size() {
    let (addr, _app) = start_server().await;
    let mut c = Control::connect(addr).await;
    c.hello().await;
    let info = c
        .call("block.create", json!({"cols": 80, "rows": 24}))
        .await
        .unwrap();
    let block = info["id"].as_str().unwrap().to_owned();
    let size = json!({"cols": 50, "rows": 20, "cell_width_px": 17, "cell_height_px": 36});
    let mut d = Data::attach_with(addr, &mut c, json!({"block": block, "size": size})).await;
    d.until("first snapshot", Duration::from_secs(10), |_| true)
        .await;
    // The very first snapshot already has the client's width, so history streams intact.
    let term = d.mirror.terminal().unwrap();
    assert_eq!((term.cols().unwrap(), term.rows().unwrap()), (50, 20));
    assert_eq!(d.snapshots, 1);
    let r = c
        .call("block.attach", json!({"block": block, "size": {"cols": 0, "rows": 20, "cell_width_px": 1, "cell_height_px": 1}}))
        .await;
    assert_eq!(r.unwrap_err()["code"], "bad_request");
}

#[tokio::test]
async fn shell_session_round_trip() {
    let (addr, app) = start_server().await;
    let mut c = Control::connect(addr).await;
    c.hello().await;
    let info = c
        .call("block.create", json!({"cols": 80, "rows": 24}))
        .await
        .unwrap();
    let block = info["id"].as_str().unwrap().to_owned();
    assert_eq!(info["state"], "running");
    c.wait_event("block.created").await;

    let mut d = Data::attach(addr, &mut c, &block).await;
    d.until("first snapshot", Duration::from_secs(10), |_| true)
        .await;

    // Keystroke to echo, measured through the whole stack.
    let t = Instant::now();
    d.send(ClientFrame::Input(b"echo wex-$((6*7))\r".to_vec()))
        .await;
    d.until("command output", Duration::from_secs(10), |m| {
        m.plain_text().unwrap().contains("wex-42")
    })
    .await;
    eprintln!(
        "input -> output through server and mirror: {:?}",
        t.elapsed()
    );

    // Tickets are single-use.
    let r = c
        .call("block.attach", json!({"block": block}))
        .await
        .unwrap();
    let url = format!(
        "ws://{addr}/api/data?ticket={}",
        r["ticket"].as_str().unwrap()
    );
    let mut ok = url.clone().into_client_request().unwrap();
    ok.headers_mut().insert(
        "Sec-WebSocket-Protocol",
        HeaderValue::from_static(DATA_SUBPROTOCOL),
    );
    let first = connect_async(ok).await;
    assert!(first.is_ok());
    let mut again = url.into_client_request().unwrap();
    again.headers_mut().insert(
        "Sec-WebSocket-Protocol",
        HeaderValue::from_static(DATA_SUBPROTOCOL),
    );
    assert!(
        connect_async(again).await.is_err(),
        "reused ticket must be refused"
    );

    // Resize reaches the PTY (the shell sees it) and every mirror.
    d.send(ClientFrame::Resize {
        cols: 100,
        rows: 30,
        cell_width_px: 9,
        cell_height_px: 18,
    })
    .await;
    d.send(ClientFrame::Input(b"stty size\r".to_vec())).await;
    d.until("new size and prompt", Duration::from_secs(10), |m| {
        // The prompt is `#` as root and `$` otherwise (CI runs unprivileged).
        let t = m.plain_text().unwrap();
        t.ends_with("30 100\n#") || t.ends_with("30 100\n$")
    })
    .await;
    let t = d.mirror.terminal().unwrap();
    assert_eq!((t.cols().unwrap(), t.rows().unwrap()), (100, 30));

    // A second client attaching now sees exactly the same terminal.
    let mut d2 = Data::attach(addr, &mut c, &block).await;
    let expected = d.text();
    d2.until("second client snapshot", Duration::from_secs(10), |_| true)
        .await;
    assert_eq!(d2.text(), expected);

    // Title changes are announced.
    d.send(ClientFrame::Input(
        b"printf '\\033]2;wex title\\007'\r".to_vec(),
    ))
    .await;
    // Notify-then-fetch: each block.updated means "look again"; earlier ones (the resize)
    // may still be queued, so fetch until the title shows up.
    let mut title = Value::Null;
    for _ in 0..10 {
        c.wait_event("block.updated").await;
        title = c.call("block.get", json!({"block": block})).await.unwrap()["title"].clone();
        if title == "wex title" {
            break;
        }
    }
    assert_eq!(title, "wex title");
    assert_eq!(app.host.list().len(), 1);

    // Exit is reported on both channels.
    d.send(ClientFrame::Input(b"exit 3\r".to_vec())).await;
    d.until("exit", Duration::from_secs(10), |m| m.exit_code().is_some())
        .await;
    assert_eq!(d.mirror.exit_code(), Some(3));
    let ev = c.wait_event("block.exited").await;
    assert_eq!(ev["data"]["exit_code"], 3);
    let got = c.call("block.get", json!({"block": block})).await.unwrap();
    assert_eq!(got["state"], "exited");

    c.call("block.close", json!({"block": block}))
        .await
        .unwrap();
    c.wait_event("block.closed").await;
    assert!(app.host.list().is_empty());
}

#[tokio::test(flavor = "multi_thread")]
#[cfg(target_os = "linux")]
async fn blocks_report_ports_their_programs_listen_on() {
    if std::process::Command::new("python3")
        .arg("-V")
        .output()
        .is_err()
    {
        return;
    }
    let (addr, _app) = start_server().await;
    let mut c = Control::connect(addr).await;
    c.hello().await;
    let script = "import socket,time\ns=socket.socket()\ns.bind(('127.0.0.1',0))\ns.listen()\nprint('port',s.getsockname()[1],flush=True)\ntime.sleep(60)";
    let info = c
        .call(
            "block.create",
            json!({"cols": 80, "rows": 24, "command": ["python3", "-c", script]}),
        )
        .await
        .unwrap();
    let block = info["id"].as_str().unwrap().to_owned();
    let deadline = tokio::time::Instant::now() + Duration::from_secs(10);
    loop {
        let got = c.call("block.get", json!({"block": block})).await.unwrap();
        if let Some(ports) = got["ports"].as_array().filter(|p| !p.is_empty()) {
            assert!(ports[0].as_u64().unwrap() > 0);
            break;
        }
        assert!(tokio::time::Instant::now() < deadline, "no ports in {got}");
        tokio::time::sleep(Duration::from_millis(200)).await;
    }
    c.call("block.close", json!({"block": block}))
        .await
        .unwrap();
}

#[tokio::test(flavor = "multi_thread")]
async fn focus_requests_reach_every_client() {
    let (addr, _app) = start_server().await;
    let mut asker = Control::connect(addr).await;
    asker.hello().await;
    let mut viewer = Control::connect(addr).await;
    viewer.hello().await;
    let info = asker
        .call("block.create", json!({"cols": 80, "rows": 24}))
        .await
        .unwrap();
    let block = info["id"].clone();
    asker
        .call("block.focus", json!({"block": block}))
        .await
        .unwrap();
    let event = viewer.wait_event("block.focus").await;
    assert_eq!(event["data"]["block"], block);
    let missing = asker
        .call(
            "block.focus",
            json!({"block": "block:00000000-0000-0000-0000-000000000000"}),
        )
        .await
        .unwrap_err();
    assert_eq!(missing["code"], "not_found");
}

#[tokio::test(flavor = "multi_thread")]
async fn tunnels_carry_tcp_to_loopback_ports() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    let (addr, _app) = start_server().await;
    // An upper-casing echo server.
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = listener.local_addr().unwrap().port();
    tokio::spawn(async move {
        let (mut tcp, _) = listener.accept().await.unwrap();
        let mut buf = [0u8; 64];
        loop {
            let n = tcp.read(&mut buf).await.unwrap();
            if n == 0 {
                break;
            }
            tcp.write_all(&buf[..n].to_ascii_uppercase()).await.unwrap();
        }
    });
    let mut tunnel = ws(
        format!("ws://{addr}/api/tunnel?port={port}"),
        wex_protocol::TUNNEL_SUBPROTOCOL,
    )
    .await;
    tunnel
        .send(Message::Binary(b"hello".to_vec().into()))
        .await
        .unwrap();
    let reply = tokio::time::timeout(Duration::from_secs(5), tunnel.next())
        .await
        .unwrap()
        .unwrap()
        .unwrap();
    assert_eq!(reply.into_data().as_ref(), b"HELLO");
    tunnel.send(Message::Close(None)).await.unwrap();

    // A peer that answers and hangs up: every byte arrives before the close. Named by host,
    // as a machine on the server's network would be.
    let mut own = ws(
        format!("ws://{addr}/api/tunnel?port={}&host=localhost", addr.port()),
        wex_protocol::TUNNEL_SUBPROTOCOL,
    )
    .await;
    own.send(Message::Binary(
        b"GET /api/health HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
            .to_vec()
            .into(),
    ))
    .await
    .unwrap();
    let mut response = Vec::new();
    while let Ok(Some(Ok(message))) = tokio::time::timeout(Duration::from_secs(5), own.next()).await
    {
        match message {
            Message::Binary(bytes) => response.extend_from_slice(&bytes),
            Message::Close(_) => break,
            _ => {}
        }
    }
    let text = String::from_utf8_lossy(&response);
    assert!(text.starts_with("HTTP/1.1 200"), "{text}");

    // A closed port answers 502 before any upgrade.
    let closed = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let dead = closed.local_addr().unwrap().port();
    drop(closed);
    let mut req = format!("ws://{addr}/api/tunnel?port={dead}")
        .into_client_request()
        .unwrap();
    req.headers_mut().insert(
        "Sec-WebSocket-Protocol",
        HeaderValue::from_static(wex_protocol::TUNNEL_SUBPROTOCOL),
    );
    match connect_async(req).await {
        Err(tokio_tungstenite::tungstenite::Error::Http(resp)) => assert_eq!(resp.status(), 502),
        other => panic!("expected 502, got {:?}", other.map(|(_, r)| r.status())),
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn browser_requests_are_refused() {
    let (addr, _app) = start_server().await;
    let mut req = format!("ws://{addr}/api/control")
        .into_client_request()
        .unwrap();
    req.headers_mut().insert(
        "Sec-WebSocket-Protocol",
        HeaderValue::from_static(CONTROL_SUBPROTOCOL),
    );
    req.headers_mut()
        .insert("Origin", HeaderValue::from_static("https://example.com"));
    match connect_async(req).await {
        Err(tokio_tungstenite::tungstenite::Error::Http(resp)) => assert_eq!(resp.status(), 403),
        other => panic!("expected 403, got {:?}", other.map(|(_, r)| r.status())),
    }
    // The same handshake without Origin works.
    let mut c = Control::connect(addr).await;
    c.hello().await;
}

#[tokio::test(flavor = "multi_thread")]
async fn undoable_closes_hold_the_block_until_reopened() {
    let (addr, app) = start_server().await;
    let mut c = Control::connect(addr).await;
    c.hello().await;
    let info = c
        .call("block.create", json!({"cols": 80, "rows": 24}))
        .await
        .unwrap();
    let block = info["id"].as_str().unwrap().to_owned();
    c.wait_event("block.created").await;

    let err = c.call("block.undo_close", json!(null)).await.unwrap_err();
    assert_eq!(err["code"], "not_found");

    c.call(
        "block.close",
        json!({"block": block, "undoable_for_secs": 60}),
    )
    .await
    .unwrap();
    c.wait_event("block.closed").await;
    assert!(app.host.list().is_empty());
    let err = c
        .call("block.get", json!({"block": block}))
        .await
        .unwrap_err();
    assert_eq!(err["code"], "not_found");

    let back = c.call("block.undo_close", json!(null)).await.unwrap();
    assert_eq!(back["id"], block.as_str());
    assert_eq!(back["state"], "running");
    let ev = c.wait_event("block.created").await;
    assert_eq!(ev["data"]["block"], block.as_str());
    assert_eq!(app.host.list().len(), 1);

    // Plain closes are final.
    c.call("block.close", json!({"block": block}))
        .await
        .unwrap();
    c.wait_event("block.closed").await;
    let err = c.call("block.undo_close", json!(null)).await.unwrap_err();
    assert_eq!(err["code"], "not_found");
}

#[tokio::test(flavor = "multi_thread")]
async fn flood_streams_exactly_and_slow_clients_resync() {
    let (addr, _app) = start_server().await;
    let mut c = Control::connect(addr).await;
    c.hello().await;
    let info = c
        .call(
            "block.create",
            json!({"cols": 120, "rows": 40, "command": ["/bin/sh", "-c", "read go; seq 1 2000000; echo FLOOD-DONE; sleep 60"]}),
        )
        .await
        .unwrap();
    let block = info["id"].as_str().unwrap().to_owned();

    let mut fast = Data::attach(addr, &mut c, &block).await;
    let mut slow = Data::attach(addr, &mut c, &block).await;
    fast.until("snapshot", Duration::from_secs(10), |_| true)
        .await;
    slow.until("snapshot", Duration::from_secs(10), |_| true)
        .await;

    let t = Instant::now();
    fast.send(ClientFrame::Input(b"go\r".to_vec())).await;
    // `slow` reads nothing while the flood runs; the server must not buffer without bound.
    fast.until("flood end", Duration::from_secs(60), |m| {
        m.plain_text().unwrap().contains("FLOOD-DONE")
    })
    .await;
    let elapsed = t.elapsed();
    eprintln!(
        "flood: {:.1} MB in {elapsed:?} ({:.0} MB/s through server + mirror)",
        fast.mirror.offset() as f64 / 1e6,
        fast.mirror.offset() as f64 / 1e6 / elapsed.as_secs_f64()
    );

    let expected = fast.text();
    slow.until("slow client to converge", Duration::from_secs(60), |m| {
        m.plain_text().unwrap() == expected
    })
    .await;
    eprintln!("slow client snapshots: {}", slow.snapshots);
    assert!(
        slow.snapshots >= 2,
        "slow client was resynced with a fresh snapshot"
    );

    // A fresh client attaching after the flood matches too.
    let mut late = Data::attach(addr, &mut c, &block).await;
    late.until("late snapshot", Duration::from_secs(30), |m| {
        m.plain_text().unwrap() == expected
    })
    .await;
    assert_eq!(late.mirror.offset(), fast.mirror.offset());
}

/// Blocks of a layout node, in layout order.
fn layout_blocks(node: &Value, out: &mut Vec<String>) {
    if let Some(b) = node["block"].as_str() {
        out.push(b.to_owned());
    } else {
        layout_blocks(&node["split"]["before"], out);
        layout_blocks(&node["split"]["after"], out);
    }
}

fn window_blocks(view: &Value, index: usize) -> Vec<String> {
    let mut out = Vec::new();
    layout_blocks(&view["windows"][index]["layout"], &mut out);
    out
}

#[tokio::test(flavor = "multi_thread")]
async fn sessions_arrange_blocks_in_windows() {
    let (addr, app) = start_server().await;
    let mut c = Control::connect(addr).await;
    c.hello().await;
    let view = c
        .call(
            "session.create",
            json!({
                "label": "api",
                "layout": {"split": {
                    "direction": "horizontal",
                    "ratio": 0.6,
                    "before": {"block": {"name": "editor"}},
                    "after": {"block": {}},
                }},
                "size": {"cols": 100, "rows": 30},
            }),
        )
        .await
        .unwrap();
    let session = view["id"].as_str().unwrap().to_owned();
    assert_eq!(view["label"], "api");
    assert!(c.wait_event("session.created").await["data"]["session"] == session.as_str());
    let [left, right]: [String; 2] = window_blocks(&view, 0).try_into().unwrap();
    assert_eq!(view["windows"][0]["focused_block"], left.as_str());
    assert_eq!(view["windows"][0]["layout"]["split"]["ratio"], 0.6);
    assert_eq!(
        view["windows"][0]["layout"]["split"]["after"]["rect"]["x"],
        0.6
    );
    assert_eq!(app.host.list().len(), 2);

    // A split below the right block takes focus.
    let made = c
        .call(
            "session.new_split",
            json!({
                "session": session, "anchor": right, "direction": "vertical",
                "layout": {"block": {}}, "focus": true,
            }),
        )
        .await
        .unwrap();
    let below = made["blocks"][0].as_str().unwrap().to_owned();
    let view = c
        .call("session.view", json!({"session": session}))
        .await
        .unwrap();
    assert_eq!(
        window_blocks(&view, 0),
        vec![left.clone(), right.clone(), below.clone()]
    );
    assert_eq!(view["windows"][0]["focused_block"], below.as_str());
    let revision = view["revision"].as_u64().unwrap();

    c.call(
        "session.focus_direction",
        json!({"session": session, "direction": "left"}),
    )
    .await
    .unwrap();
    // Events for earlier changes may come first.
    while c.wait_event("session.view_changed").await["data"]["revision"]
        .as_u64()
        .unwrap()
        <= revision
    {}
    let view = c
        .call("session.view", json!({"session": session}))
        .await
        .unwrap();
    assert_eq!(view["windows"][0]["focused_block"], left.as_str());

    // A closed block leaves its layout; undo puts it back where it was.
    c.call(
        "block.close",
        json!({"block": right, "undoable_for_secs": 60}),
    )
    .await
    .unwrap();
    let view = c
        .call("session.view", json!({"session": session}))
        .await
        .unwrap();
    assert_eq!(window_blocks(&view, 0), vec![left.clone(), below.clone()]);
    c.call("block.undo_close", json!(null)).await.unwrap();
    let view = c
        .call("session.view", json!({"session": session}))
        .await
        .unwrap();
    assert_eq!(
        window_blocks(&view, 0),
        vec![left.clone(), right.clone(), below.clone()]
    );

    // Bad layouts start nothing.
    let err = c
        .call(
            "session.new_window",
            json!({"session": session, "layout": {"split": {
                "direction": "vertical", "ratio": 2.0,
                "before": {"block": {}}, "after": {"block": {}},
            }}}),
        )
        .await
        .unwrap_err();
    assert_eq!(err["code"], "bad_request");
    let err = c
        .call(
            "session.new_window",
            json!({"session": session, "layout": {"split": {
                "direction": "vertical",
                "before": {"block": {}}, "after": {"block": {"cwd": "/no/such/dir"}},
            }}}),
        )
        .await
        .unwrap_err();
    assert_eq!(err["code"], "bad_request");
    assert_eq!(app.host.list().len(), 3);

    // A second window; closing it closes its block.
    let made = c
        .call(
            "session.new_window",
            json!({"session": session, "label": "logs", "layout": {"block": {}}}),
        )
        .await
        .unwrap();
    let list = c.call("session.list", json!(null)).await.unwrap();
    assert_eq!(list["sessions"][0]["windows"], 2);
    assert_eq!(list["sessions"][0]["blocks"], 4);
    c.call(
        "session.close_window",
        json!({"session": session, "window": made["window"]}),
    )
    .await
    .unwrap();
    assert_eq!(app.host.list().len(), 3);

    c.call("session.destroy", json!({"session": session}))
        .await
        .unwrap();
    c.wait_event("session.destroyed").await;
    assert!(app.host.list().is_empty());
    let err = c
        .call("session.view", json!({"session": session}))
        .await
        .unwrap_err();
    assert_eq!(err["code"], "not_found");
}
