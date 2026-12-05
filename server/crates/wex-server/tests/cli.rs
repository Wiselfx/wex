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
        Self { child, dir, socket }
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
