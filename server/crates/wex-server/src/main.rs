use std::path::PathBuf;

use anyhow::{Context, bail};
use axum::serve::ListenerExt;
use clap::Parser;
use tokio::net::{TcpListener, UnixListener};
use tracing_subscriber::EnvFilter;
use wex_server::{App, Config, router};

mod pair;

/// Wex terminal server.
///
/// Serves terminal blocks over HTTP and WebSocket. Local listeners: loopback TCP and a Unix
/// socket. Remote access: --tailnet only, which joins the tailnet as a separate device and
/// admits connections from the node owner's login and --tailnet-allow logins. There is no
/// other authentication. Any client that connects can run commands as this user.
#[derive(Parser, Debug)]
#[command(version, about)]
struct Args {
    #[command(subcommand)]
    action: Option<Action>,

    /// Local listener: `tcp://127.0.0.1:7650` or `unix:///path/to/sock`. Repeatable.
    /// Loopback addresses only.
    #[arg(long = "listen")]
    listen: Vec<String>,

    /// Join the tailnet as device HOSTNAME and serve on it. Login: --tailnet-auth-key-file, or
    /// the URL printed at startup.
    #[arg(long, value_name = "HOSTNAME")]
    tailnet: Option<String>,

    /// Tailnet port.
    #[arg(long, default_value_t = 80)]
    tailnet_port: u16,

    /// Tailnet node state directory. Default: $XDG_STATE_HOME/wex/tailnet/HOSTNAME.
    #[arg(long, value_name = "DIR")]
    tailnet_dir: Option<PathBuf>,

    /// Tailnet login admitted in addition to the node owner, e.g. `someone@example.com`.
    /// Repeatable. Required for tagged nodes, which have no owner.
    #[arg(long, value_name = "LOGIN")]
    tailnet_allow: Vec<String>,

    /// Admit every tailnet member the tailnet's access rules let through, not only the owner.
    #[arg(long)]
    tailnet_allow_members: bool,

    /// One-time auth key for the node's first enrollment, read from FILE (`-`: stdin). Not
    /// accepted on the command line or in the environment, where other processes can read it.
    #[arg(long, value_name = "FILE")]
    tailnet_auth_key_file: Option<PathBuf>,

    /// Scrollback budget per block in MiB (uncompressed page size; history is kept compressed).
    #[arg(long, default_value_t = 64)]
    scrollback_mib: usize,

    /// Maximum number of blocks.
    #[arg(long, default_value_t = 64)]
    max_blocks: u32,

    /// Start the login shell without prompt marks, working directory and title reports.
    #[arg(long)]
    no_shell_integration: bool,

    /// Program for new blocks instead of the login shell, e.g. `--command /bin/bash`.
    #[arg(long, num_args = 1..)]
    command: Vec<String>,

    /// Start without the sessions saved by the last run (they are replaced at the next save).
    /// Sessions, layouts, labels, screens and history are saved under
    /// $XDG_STATE_HOME/wex/sessions and restored at start; programs start anew.
    #[arg(long)]
    no_restore: bool,
}

#[derive(clap::Subcommand, Debug)]
enum Action {
    /// Print a QR code that adds the running server to the Wex app. The code holds the
    /// server's tailnet address and a name, no credential: the device must also be admitted
    /// on the tailnet (node owner, --tailnet-allow, --tailnet-allow-members).
    Pair {
        /// Name the app saves the server under. Default: the server's host name.
        #[arg(long)]
        name: Option<String>,
        /// The running server's Unix socket. Default: $XDG_STATE_HOME/wex/server.sock.
        #[arg(long, value_name = "PATH")]
        socket: Option<PathBuf>,
    },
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
            bail!("refusing to listen on {addr}: not loopback; remote access is --tailnet only");
        }
        Ok(Listen::Tcp(addr.to_owned()))
    } else if let Some(path) = s.strip_prefix("unix://") {
        Ok(Listen::Unix(PathBuf::from(path)))
    } else {
        bail!("unknown listen address {s:?} (use tcp://host:port or unix:///path)")
    }
}

fn state_dir() -> PathBuf {
    std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".local/state")))
        .unwrap_or_else(|| PathBuf::from("/tmp"))
        .join("wex")
}

fn cache_dir() -> PathBuf {
    std::env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".cache")))
        .unwrap_or_else(std::env::temp_dir)
        .join("wex")
}

fn default_socket() -> PathBuf {
    state_dir().join("server.sock")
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
    if let Some(Action::Pair { name, socket }) = &args.action {
        return pair::run(socket.clone().unwrap_or_else(default_socket), name.clone()).await;
    }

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

    let shell_integration = if args.no_shell_integration {
        None
    } else {
        match wex_server::shell::ShellIntegration::install(&state_dir().join("shell")) {
            Ok(i) => Some(i),
            Err(e) => {
                tracing::warn!("shell integration off: {e}");
                None
            }
        }
    };
    let app = App::new(Config {
        shell_integration,
        uploads_dir: cache_dir().join("uploads"),
        max_blocks: args.max_blocks,
        scrollback_bytes: args.scrollback_mib * 1024 * 1024,
        default_command: args.command.clone(),
        socket: listen.iter().find_map(|l| match l {
            Listen::Unix(path) => Some(path.clone()),
            Listen::Tcp(_) => None,
        }),
        ..Config::default()
    });
    let saver = std::sync::Arc::new(tokio::sync::Mutex::new(wex_server::persist::Saver::new(
        state_dir().join("sessions"),
    )));
    if !args.no_restore {
        match saver.lock().await.restore(&app.host) {
            Ok(0) => {}
            Ok(n) => tracing::info!("restored {n} blocks from the last run"),
            Err(e) => tracing::warn!("saved sessions not restored: {e:#}"),
        }
    }
    tokio::spawn({
        let (saver, app) = (saver.clone(), app.clone());
        async move {
            loop {
                tokio::time::sleep(wex_server::persist::SAVE_INTERVAL).await;
                if let Err(e) = saver.lock().await.save(&app.host, false).await {
                    tracing::warn!("saving sessions failed: {e:#}");
                }
            }
        }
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

    if let Some(hostname) = &args.tailnet {
        serve_tailnet(&args, hostname, &routes, &app, &mut servers)?;
    }

    let mut sigterm = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    let result = tokio::select! {
        _ = tokio::signal::ctrl_c() => Ok(()),
        _ = sigterm.recv() => Ok(()),
        Some(res) = servers.join_next() => res.map_err(anyhow::Error::from).and_then(|r| r.map_err(Into::into)),
    };
    tracing::info!("shutting down; saving sessions and ending all programs");
    if let Err(e) = saver.lock().await.save(&app.host, true).await {
        tracing::warn!("saving sessions failed: {e:#}");
    }
    app.host.close_all();
    for path in sockets {
        let _ = std::fs::remove_file(path);
    }
    result
}

#[cfg(feature = "tailnet")]
fn serve_tailnet(
    args: &Args,
    hostname: &str,
    routes: &axum::Router,
    app: &std::sync::Arc<App>,
    servers: &mut tokio::task::JoinSet<std::io::Result<()>>,
) -> anyhow::Result<()> {
    let config = wex_server::tailnet::TailnetConfig {
        hostname: hostname.to_owned(),
        dir: args
            .tailnet_dir
            .clone()
            .unwrap_or_else(|| state_dir().join("tailnet").join(hostname)),
        port: args.tailnet_port,
        allow: args.tailnet_allow.clone(),
        allow_members: args.tailnet_allow_members,
        auth_key: args
            .tailnet_auth_key_file
            .as_deref()
            .map(read_auth_key)
            .transpose()?,
    };
    let tailnet = wex_server::tailnet::start(&config)?;
    let mut url = tailnet.url;
    let app = app.clone();
    tokio::spawn(async move {
        while url.changed().await.is_ok() {
            *app.url.write().unwrap_or_else(|e| e.into_inner()) = url.borrow().clone();
        }
    });
    let (http, https) = (routes.clone(), routes.clone());
    servers.spawn(async move { axum::serve(tailnet.http, http).await });
    servers.spawn(async move { axum::serve(tailnet.https, https).await });
    Ok(())
}

#[cfg(feature = "tailnet")]
fn read_auth_key(path: &std::path::Path) -> anyhow::Result<String> {
    use std::io::Read;
    let mut key = String::new();
    if path == std::path::Path::new("-") {
        std::io::stdin().read_to_string(&mut key)?;
    } else {
        key = std::fs::read_to_string(path)
            .with_context(|| format!("--tailnet-auth-key-file {}", path.display()))?;
    }
    let key = key.trim().to_owned();
    if key.is_empty() {
        bail!("--tailnet-auth-key-file: empty key");
    }
    Ok(key)
}

#[cfg(not(feature = "tailnet"))]
fn serve_tailnet(
    _: &Args,
    _: &str,
    _: &axum::Router,
    _: &std::sync::Arc<App>,
    _: &mut tokio::task::JoinSet<std::io::Result<()>>,
) -> anyhow::Result<()> {
    bail!("--tailnet: built without the `tailnet` feature")
}
