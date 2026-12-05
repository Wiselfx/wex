//! `wex`: list, start, type into, read and wait for blocks of the running wex-server, over
//! its Unix socket. Inside a block, `-b` defaults to that block (`$WEX_BLOCK`).

use std::{collections::BTreeMap, io::Write, path::PathBuf, process::ExitCode, time::Duration};

use anyhow::{Context, bail};
use clap::{Parser, Subcommand};
use wex_protocol::control::{
    BlockCapture, BlockClose, BlockCreate, BlockInfo, BlockRef, BlockRename, BlockState,
    BlockWrite, Call, CaptureResult, EventKind,
};
use wex_server::client::{Client, default_socket, short_id};

#[derive(Parser)]
#[command(
    name = "wex",
    version,
    about = "Control the blocks of a running wex-server"
)]
struct Args {
    /// The server's Unix socket. Default: $WEX_SOCKET, else $XDG_STATE_HOME/wex/server.sock.
    #[arg(long, global = true, value_name = "PATH")]
    socket: Option<PathBuf>,
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// List blocks: ID, state, name, directory, listening ports.
    Ls {
        /// One JSON array of BlockInfo.
        #[arg(long)]
        json: bool,
    },
    /// Start a block running COMMAND (default: the login shell); print its ID.
    New {
        #[arg(long)]
        name: Option<String>,
        /// Working directory. Default: the current directory.
        #[arg(long, value_name = "DIR")]
        cwd: Option<PathBuf>,
        #[arg(long, default_value_t = 120)]
        cols: u16,
        #[arg(long, default_value_t = 40)]
        rows: u16,
        /// Wait for the program to exit and exit with its status.
        #[arg(long)]
        wait: bool,
        /// Show the block on devices showing this server.
        #[arg(long)]
        focus: bool,
        #[arg(last = true, value_name = "COMMAND")]
        command: Vec<String>,
    },
    /// Type TEXT into a block (the words joined by spaces).
    Send {
        #[arg(short, long, value_name = "BLOCK")]
        block: Option<String>,
        /// Press Return after the text.
        #[arg(short = 'r', long = "return")]
        enter: bool,
        #[arg(required = true)]
        text: Vec<String>,
    },
    /// Print a block's text: history and screen, no styles.
    Capture {
        #[arg(short, long, value_name = "BLOCK")]
        block: Option<String>,
        /// Only the last N lines.
        #[arg(short = 'n', long, value_name = "N")]
        lines: Option<u32>,
    },
    /// Wait for a block's program to exit; exit with its status.
    Wait {
        #[arg(short, long, value_name = "BLOCK")]
        block: Option<String>,
        /// Give up after this many seconds (exit status 124).
        #[arg(long, value_name = "SECONDS")]
        timeout: Option<f64>,
    },
    /// Show a block on devices showing this server.
    Focus {
        #[arg(short, long, value_name = "BLOCK")]
        block: Option<String>,
    },
    /// Close a block, ending its program.
    Close {
        #[arg(short, long, value_name = "BLOCK")]
        block: Option<String>,
    },
    /// Name a block; an empty NAME removes the name.
    Rename {
        #[arg(short, long, value_name = "BLOCK")]
        block: Option<String>,
        name: String,
    },
    /// Show a notification on devices following this block (OSC 777, written to the
    /// terminal; no server connection).
    Notify { title: String, body: Option<String> },
    /// Print server events, one JSON object per line, until interrupted.
    Events,
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> ExitCode {
    let args = Args::parse();
    match run(args).await {
        Ok(code) => code,
        Err(e) => {
            eprintln!("wex: {e:#}");
            ExitCode::FAILURE
        }
    }
}

async fn run(args: Args) -> anyhow::Result<ExitCode> {
    if let Command::Notify { title, body } = &args.command {
        notify(title, body.as_deref())?;
        return Ok(ExitCode::SUCCESS);
    }
    let socket = args.socket.unwrap_or_else(default_socket);
    let mut client = Client::connect(&socket).await?;
    match args.command {
        Command::Ls { json } => {
            let blocks = client.blocks().await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&blocks)?);
            } else {
                for b in &blocks {
                    println!("{}", list_line(b));
                }
            }
        }
        Command::New {
            name,
            cwd,
            cols,
            rows,
            wait,
            focus,
            command,
        } => {
            let cwd = match cwd {
                Some(dir) => Some(dir),
                None => std::env::current_dir().ok(),
            };
            let result = client
                .call(Call::BlockCreate(BlockCreate {
                    command,
                    cwd: cwd.map(|d| d.to_string_lossy().into_owned()),
                    env: BTreeMap::new(),
                    cols,
                    rows,
                }))
                .await?;
            let info: BlockInfo = serde_json::from_value(result)?;
            if let Some(name) = name {
                client
                    .call(Call::BlockRename(BlockRename {
                        block: info.id,
                        name,
                    }))
                    .await?;
            }
            println!("{}", info.id);
            if focus {
                client
                    .call(Call::BlockFocus(BlockRef { block: info.id }))
                    .await?;
            }
            if wait {
                return wait_for_exit(&mut client, &info.id.to_string(), None).await;
            }
        }
        Command::Send { block, enter, text } => {
            let info = client.resolve(&target(block)?).await?;
            let mut data = text.join(" ");
            if enter {
                data.push('\r');
            }
            client
                .call(Call::BlockWrite(BlockWrite {
                    block: info.id,
                    data,
                }))
                .await?;
        }
        Command::Capture { block, lines } => {
            let info = client.resolve(&target(block)?).await?;
            let result = client
                .call(Call::BlockCapture(BlockCapture {
                    block: info.id,
                    lines,
                }))
                .await?;
            let capture: CaptureResult = serde_json::from_value(result)?;
            std::io::stdout().write_all(capture.text.as_bytes())?;
        }
        Command::Wait { block, timeout } => {
            return wait_for_exit(&mut client, &target(block)?, timeout).await;
        }
        Command::Focus { block } => {
            let info = client.resolve(&target(block)?).await?;
            client
                .call(Call::BlockFocus(BlockRef { block: info.id }))
                .await?;
        }
        Command::Close { block } => {
            let info = client.resolve(&target(block)?).await?;
            client
                .call(Call::BlockClose(BlockClose {
                    block: info.id,
                    undoable_for_secs: None,
                }))
                .await?;
        }
        Command::Rename { block, name } => {
            let info = client.resolve(&target(block)?).await?;
            client
                .call(Call::BlockRename(BlockRename {
                    block: info.id,
                    name,
                }))
                .await?;
        }
        Command::Events => loop {
            let event = client.event().await?;
            println!("{}", serde_json::to_string(&event)?);
        },
        Command::Notify { .. } => unreachable!(),
    }
    Ok(ExitCode::SUCCESS)
}

/// `-b BLOCK`, else the block this runs in.
fn target(block: Option<String>) -> anyhow::Result<String> {
    block
        .or_else(|| std::env::var("WEX_BLOCK").ok().filter(|b| !b.is_empty()))
        .context("no block: give -b BLOCK, or run inside a Wex block")
}

fn list_line(b: &BlockInfo) -> String {
    let state = match (b.state, b.exit_code) {
        (BlockState::Running, _) => "running".to_owned(),
        (BlockState::Exited, Some(code)) => format!("exited {code}"),
        (BlockState::Exited, None) => "exited".to_owned(),
    };
    let name = [&b.name, &b.title, &b.process]
        .into_iter()
        .find(|s| !s.is_empty())
        .cloned()
        .unwrap_or_default();
    let mut line = format!("{}  {state:<9}  {name}", short_id(&b.id));
    if !b.pwd.is_empty() {
        line.push_str(&format!("  {}", b.pwd));
    }
    if !b.ports.is_empty() {
        let ports: Vec<_> = b.ports.iter().map(|p| format!(":{p}")).collect();
        line.push_str(&format!("  {}", ports.join(" ")));
    }
    line
}

async fn wait_for_exit(
    client: &mut Client,
    name: &str,
    timeout: Option<f64>,
) -> anyhow::Result<ExitCode> {
    let info = client.resolve(name).await?;
    let wait = async {
        // Events start at hello, so an exit after the list above is not missed.
        if let (BlockState::Exited, Some(code)) = (info.state, info.exit_code) {
            return Ok(code);
        }
        loop {
            match client.event().await?.kind {
                EventKind::BlockExited { block, exit_code } if block == info.id => {
                    return Ok(exit_code);
                }
                EventKind::BlockClosed { block } if block == info.id => {
                    bail!("the block was closed before its program exited")
                }
                _ => {}
            }
        }
    };
    let code: i32 = match timeout {
        Some(secs) => {
            match tokio::time::timeout(Duration::from_secs_f64(secs.max(0.0)), wait).await {
                Ok(result) => result?,
                Err(_) => return Ok(ExitCode::from(124)),
            }
        }
        None => wait.await?,
    };
    // A signal's status, 128 + N, as shells report it.
    Ok(ExitCode::from(u8::try_from(code).unwrap_or(1)))
}

/// OSC 777 notify, to the controlling terminal: wex-server turns it into a notification.
fn notify(title: &str, body: Option<&str>) -> anyhow::Result<()> {
    let clean =
        |s: &str| -> String { s.chars().filter(|c| !c.is_control() && *c != ';').collect() };
    let sequence = format!(
        "\x1b]777;notify;{};{}\x1b\\",
        clean(title),
        clean(body.unwrap_or(""))
    );
    let mut tty = std::fs::OpenOptions::new()
        .write(true)
        .open("/dev/tty")
        .context("no terminal to notify through")?;
    tty.write_all(sequence.as_bytes())?;
    Ok(())
}
