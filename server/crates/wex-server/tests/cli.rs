//! The `wex` command against a real wex-server on a Unix socket.

use std::{
    path::{Path, PathBuf},
    process::{Child, Command, Output, Stdio},
    time::{Duration, Instant},
};

struct Server {
    child: Child,
    dir: PathBuf,
    socket: PathBuf,
}

impl Server {
    fn start(name: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("wex-cli-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let socket = dir.join("server.sock");
        let child = Self::spawn(&dir, &socket);
        Self { child, dir, socket }
    }

    fn spawn(dir: &Path, socket: &Path) -> Child {
        let child = Command::new(env!("CARGO_BIN_EXE_wex-server"))
            .args(["--listen", &format!("unix://{}", socket.display())])
            .args(["--command", "/bin/sh", "--no-shell-integration"])
            .env("XDG_STATE_HOME", dir.join("state"))
            .env("XDG_CACHE_HOME", dir.join("cache"))
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let deadline = Instant::now() + Duration::from_secs(10);
        while !socket.exists() {
            assert!(Instant::now() < deadline, "server did not start");
            std::thread::sleep(Duration::from_millis(20));
        }
        child
    }

    /// Stops the server as a service manager would (SIGTERM) and starts it again on the
    /// same state directory.
    fn restart(&mut self) {
        let term = Command::new("kill")
            .args(["-TERM", &self.child.id().to_string()])
            .status()
            .unwrap();
        assert!(term.success());
        assert!(self.child.wait().unwrap().success());
        assert!(!self.socket.exists(), "the socket is removed on exit");
        self.child = Self::spawn(&self.dir, &self.socket);
    }

    fn wex(&self, args: &[&str]) -> Output {
        wex(&self.socket, args)
    }
}

impl Drop for Server {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn wex(socket: &Path, args: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_wex"))
        .arg("--socket")
        .arg(socket)
        .args(args)
        .env_remove("WEX_BLOCK")
        .env_remove("WEX_SOCKET")
        .output()
        .unwrap()
}

fn stdout(o: &Output) -> String {
    assert!(
        o.status.success(),
        "{:?}: {}",
        o.status,
        String::from_utf8_lossy(&o.stderr)
    );
    String::from_utf8_lossy(&o.stdout).into_owned()
}

#[test]
fn starts_types_into_reads_and_waits_for_blocks() {
    let server = Server::start("flow");
    let id = stdout(&server.wex(&["new", "--name", "work"]))
        .trim()
        .to_owned();
    assert!(id.starts_with("block:"), "{id}");
    assert!(stdout(&server.wex(&["ls"])).contains("work"));

    stdout(&server.wex(&["send", "-b", "work", "-r", "echo", "cli-$((6*7))"]));
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        let text = stdout(&server.wex(&["capture", "-b", &id[6..14]]));
        if text.contains("cli-42") {
            break;
        }
        assert!(Instant::now() < deadline, "no output in {text:?}");
        std::thread::sleep(Duration::from_millis(50));
    }
    let last = stdout(&server.wex(&["capture", "-b", "work", "-n", "1"]));
    assert_eq!(last.lines().count(), 1, "{last:?}");

    let wait = server.wex(&["wait", "-b", "work", "--timeout", "0.2"]);
    assert_eq!(wait.status.code(), Some(124));
    stdout(&server.wex(&["send", "-b", "work", "-r", "exit 3"]));
    let wait = server.wex(&["wait", "-b", "work", "--timeout", "10"]);
    assert_eq!(wait.status.code(), Some(3));

    stdout(&server.wex(&["close", "-b", "work"]));
    assert!(!stdout(&server.wex(&["ls"])).contains("work"));
    let missing = server.wex(&["capture", "-b", "work"]);
    assert!(!missing.status.success());
    assert!(String::from_utf8_lossy(&missing.stderr).contains("no block"));
}

#[test]
fn missing_directories_are_refused() {
    let server = Server::start("cwd");
    let run = server.wex(&["new", "--cwd", "/nonexistent/wex", "--", "/bin/true"]);
    assert!(!run.status.success());
    assert!(String::from_utf8_lossy(&run.stderr).contains("no such directory"));
}

#[test]
fn new_wait_runs_a_command_to_completion() {
    let server = Server::start("wait");
    let run = server.wex(&["new", "--wait", "--", "/bin/sh", "-c", "exit 7"]);
    assert_eq!(run.status.code(), Some(7));
}

#[test]
fn blocks_know_their_server() {
    let server = Server::start("env");
    let id = stdout(&server.wex(&[
        "new",
        "--",
        "/bin/sh",
        "-c",
        "echo \"$WEX_SOCKET|$WEX_BLOCK\"; sleep 5",
    ]));
    let id = id.trim();
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        let text = stdout(&server.wex(&["capture", "-b", id]));
        if text.contains('|') {
            assert!(
                text.contains(&format!("{}|{id}", server.socket.display())),
                "{text:?}"
            );
            break;
        }
        assert!(Instant::now() < deadline, "no output in {text:?}");
        std::thread::sleep(Duration::from_millis(50));
    }
}

#[test]
fn sessions_split_and_zoom_blocks() {
    let server = Server::start("sessions");
    let session = stdout(&server.wex(&["session", "new", "--label", "api", "--name", "editor"]));
    let session = session.trim();
    assert!(session.starts_with("session:"), "{session:?}");
    let ls = stdout(&server.wex(&["ls", "--json"]));
    let blocks: serde_json::Value = serde_json::from_str(&ls).unwrap();
    let editor = blocks[0]["id"].as_str().unwrap().to_owned();
    let below = stdout(&server.wex(&["split", "-b", "editor", "-v", "--name", "tests"]));
    let below = below.trim();
    assert!(below.starts_with("block:"), "{below:?}");
    stdout(&server.wex(&["zoom", "-b", "tests"]));
    let tree = stdout(&server.wex(&["tree", "-s", "api"]));
    assert!(tree.contains("api"), "{tree}");
    assert!(tree.contains("- stacked 50%"), "{tree}");
    assert!(tree.contains("Z "), "{tree}");
    assert!(tree.contains("editor") && tree.contains("tests"), "{tree}");
    let json = stdout(&server.wex(&["tree", "--json"]));
    let view: serde_json::Value = serde_json::from_str(&json).unwrap();
    assert_eq!(view["windows"][0]["zoomed_block"], below);
    assert_eq!(
        view["windows"][0]["layout"]["split"]["before"]["block"],
        editor.as_str()
    );
    stdout(&server.wex(&["window", "--label", "logs"]));
    let ls = stdout(&server.wex(&["session", "ls"]));
    assert!(ls.contains("api  2 windows  3 blocks"), "{ls}");
    // Short IDs are the UUID's end.
    let short = &session[session.len() - 8..];
    stdout(&server.wex(&["session", "rm", short]));
    assert_eq!(stdout(&server.wex(&["ls"])), "");
}

#[test]
fn sessions_come_back_after_a_restart() {
    let mut server = Server::start("restore");
    stdout(&server.wex(&["session", "new", "--label", "api", "--name", "editor"]));
    let below = stdout(&server.wex(&["split", "-b", "editor", "-v", "--name", "tests"]));
    let below = below.trim().to_owned();
    stdout(&server.wex(&["window", "--label", "logs"]));
    stdout(&server.wex(&["send", "-b", "editor", "-r", "echo before-$((6*7))"]));
    let deadline = Instant::now() + Duration::from_secs(10);
    while !stdout(&server.wex(&["capture", "-b", "editor"])).contains("before-42") {
        assert!(Instant::now() < deadline, "no output");
        std::thread::sleep(Duration::from_millis(50));
    }
    let before: serde_json::Value =
        serde_json::from_str(&stdout(&server.wex(&["tree", "--json"]))).unwrap();

    server.restart();

    let after: serde_json::Value =
        serde_json::from_str(&stdout(&server.wex(&["tree", "--json"]))).unwrap();
    assert_eq!(after["id"], before["id"]);
    assert_eq!(after["label"], "api");
    assert_eq!(after["windows"].as_array().unwrap().len(), 2);
    assert_eq!(after["windows"][1]["label"], "logs");
    assert_eq!(
        after["windows"][0]["layout"],
        before["windows"][0]["layout"]
    );
    assert_eq!(
        after["windows"][0]["focused_block"],
        before["windows"][0]["focused_block"]
    );
    assert_eq!(
        after["windows"][0]["layout"]["split"]["after"]["block"],
        below.as_str()
    );
    let ls = stdout(&server.wex(&["ls"]));
    assert!(ls.contains("editor") && ls.contains("tests"), "{ls}");
    let text = stdout(&server.wex(&["capture", "-b", "editor"]));
    assert!(text.contains("before-42"), "history kept: {text}");
    assert!(text.contains("[restored after server restart]"), "{text}");
    // The restored shell runs.
    stdout(&server.wex(&["send", "-b", "editor", "-r", "echo after-$((6*7))"]));
    let deadline = Instant::now() + Duration::from_secs(10);
    while !stdout(&server.wex(&["capture", "-b", "editor"])).contains("after-42") {
        assert!(Instant::now() < deadline, "restored shell does not answer");
        std::thread::sleep(Duration::from_millis(50));
    }
}
