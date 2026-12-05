use std::path::PathBuf;

use anyhow::{Context, bail};
use axum::serve::ListenerExt;
use clap::Parser;
use tokio::net::{TcpListener, UnixListener};
use tracing_subscriber::EnvFilter;
use wex_server::{App, Config, router};

/// Wex terminal server.
///
/// Listens on localhost and a Unix socket only. To reach it from your phone, put it on your
/// tailnet with `tailscale serve --bg 7650` (tailnet-only HTTPS). Never expose it with Funnel:
/// anyone who can reach it can run commands as you.
#[derive(Parser, Debug)]
#[command(version, about)]
struct Args {
    /// Where to listen: `tcp://127.0.0.1:7650` or `unix:///path/to/sock`. Repeatable.
    #[arg(long = "listen")]
    listen: Vec<String>,

    /// Scrollback budget per block in MiB (uncompressed page size; history is kept compressed).
    #[arg(long, default_value_t = 64)]
    scrollback_mib: usize,

    /// Maximum number of blocks.
    #[arg(long, default_value_t = 64)]
    max_blocks: u32,

    /// Program for new blocks instead of the login shell, e.g. `--command /bin/bash`.
    #[arg(long, num_args = 1..)]
    command: Vec<String>,
}

enum Listen {
    Tcp(String),
    Unix(PathBuf),
}

fn parse_listen(s: &str) -> anyhow::Result<Listen> {
    if let Some(addr) = s.strip_prefix("tcp://") {
        let host = addr.rsplit_once(':').map_or(addr, |(h, _)| h);
        let host = host.trim_start_matches('[').trim_end_matches(']');
        let loopback = host == "localhost"
            || host
                .parse::<std::net::IpAddr>()
                .is_ok_and(|ip| ip.is_loopback());
        if !loopback {
            bail!(
                "refusing to listen on {addr}: wex-server has no authentication of its own yet; \
                 listen on loopback and use `tailscale serve` to reach it from your tailnet"
            );
        }
        Ok(Listen::Tcp(addr.to_owned()))
    } else if let Some(path) = s.strip_prefix("unix://") {
        Ok(Listen::Unix(PathBuf::from(path)))
    } else {
        bail!("unknown listen address {s:?} (use tcp://host:port or unix:///path)")
    }
}

fn default_socket() -> PathBuf {
    let base = std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".local/state")))
        .unwrap_or_else(|| PathBuf::from("/tmp"));
    base.join("wex/server.sock")
}

fn main() -> anyhow::Result<()> {
    // Before any thread exists, so every runtime thread and every PTY child inherits it.
    unblock_signals();
    tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()?
        .block_on(run())
}

/// Clears an inherited signal mask. Some launchers (e.g. Foundation's `Process`) start
/// children with signals blocked; then SIGTERM would never stop the server, and shells in
/// its blocks would ignore Ctrl-C.
fn unblock_signals() {
    // SAFETY: plain libc calls on a locally owned, initialized sigset.
    unsafe {
        let mut set: libc::sigset_t = std::mem::zeroed();
        libc::sigemptyset(&mut set);
        libc::pthread_sigmask(libc::SIG_SETMASK, &set, std::ptr::null_mut());
    }
}

async fn run() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();
    let args = Args::parse();

    let listen: Vec<Listen> = if args.listen.is_empty() {
        vec![
            Listen::Tcp("127.0.0.1:7650".into()),
            Listen::Unix(default_socket()),
        ]
    } else {
        args.listen
            .iter()
            .map(|s| parse_listen(s))
            .collect::<Result<_, _>>()?
    };

    let app = App::new(Config {
        max_blocks: args.max_blocks,
        scrollback_bytes: args.scrollback_mib * 1024 * 1024,
        default_command: args.command,
        ..Config::default()
    });
    let routes = router(app.clone());

    let mut servers = tokio::task::JoinSet::new();
    let mut sockets = Vec::new();
    for l in listen {
        let routes = routes.clone();
        match l {
            Listen::Tcp(addr) => {
                let listener = TcpListener::bind(&addr)
                    .await
                    .with_context(|| format!("listen on {addr}"))?;
                tracing::info!("listening on tcp://{}", listener.local_addr()?);
                // Keystrokes and echoes are tiny; never let Nagle hold them back.
                let listener = listener.tap_io(|tcp| {
                    let _ = tcp.set_nodelay(true);
                });
                servers.spawn(async move { axum::serve(listener, routes).await });
            }
            Listen::Unix(path) => {
                if let Some(dir) = path.parent() {
                    std::fs::create_dir_all(dir)?;
                }
                if path.exists() {
                    // Remove only a stale socket, never a live server's.
                    if std::os::unix::net::UnixStream::connect(&path).is_ok() {
                        bail!("another server is already listening on {}", path.display());
                    }
                    std::fs::remove_file(&path)?;
                }
                let listener = UnixListener::bind(&path)
                    .with_context(|| format!("listen on {}", path.display()))?;
                tracing::info!("listening on unix://{}", path.display());
                sockets.push(path);
                servers.spawn(async move { axum::serve(listener, routes).await });
            }
        }
    }

    let mut sigterm = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    let result = tokio::select! {
        _ = tokio::signal::ctrl_c() => Ok(()),
        _ = sigterm.recv() => Ok(()),
        Some(res) = servers.join_next() => res.map_err(anyhow::Error::from).and_then(|r| r.map_err(Into::into)),
    };
    tracing::info!("shutting down; ending all programs");
    app.host.close_all();
    for path in sockets {
        let _ = std::fs::remove_file(path);
    }
    result
}
