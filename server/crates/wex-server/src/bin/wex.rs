//! `wex`: list, start, type into, read and wait for blocks of the running wex-server, and
//! arrange them in sessions, windows and splits, over its Unix socket. Inside a block, `-b`
//! defaults to that block (`$WEX_BLOCK`) and `-s` to the session showing it.

use std::{collections::BTreeMap, io::Write, path::PathBuf, process::ExitCode, time::Duration};

use anyhow::{Context, bail};
use clap::{Parser, Subcommand};
use wex_protocol::{
    control::{
        BlockCapture, BlockClose, BlockCreate, BlockInfo, BlockRef, BlockRename, BlockState,
        BlockWrite, Call, CaptureResult, EventKind,
    },
    ids::SessionId,
    session::{
        BlockSpec, LayoutInput, LayoutNode, NewBlocksResult, NewSplit, NewWindow, SessionCreate,
        SessionRef, SessionSetLabel, SessionView, Side, SplitDirection, ZoomBlock,
    },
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
    /// Sessions: groups of windows, each a split layout of blocks.
    #[command(subcommand)]
    Session(SessionCommand),
    /// Start a block beside a block, splitting its space; print the new block's ID.
    Split {
        /// The block to split. Default: the block this runs in.
        #[arg(short, long, value_name = "BLOCK")]
        block: Option<String>,
        /// Above or below instead of left or right.
        #[arg(short, long)]
        vertical: bool,
        /// Left or above instead of right or below.
        #[arg(long)]
        before: bool,
        /// The new block's share of the space, above 0 and below 1.
        #[arg(long, default_value_t = 0.5)]
        size: f64,
        /// Focus the new block.
        #[arg(long)]
        focus: bool,
        #[command(flatten)]
        block_spec: NewBlock,
    },
    /// Open a window in a session, running COMMAND; print the new block's ID.
    Window {
        #[arg(short, long, value_name = "SESSION")]
        session: Option<String>,
        #[arg(long, value_name = "LABEL")]
        label: Option<String>,
        /// Leave the active window as it is.
        #[arg(long)]
        background: bool,
        #[command(flatten)]
        block_spec: NewBlock,
    },
    /// Fill a block's window with it, or end the zoom.
    Zoom {
        #[arg(short, long, value_name = "BLOCK")]
        block: Option<String>,
    },
    /// Print a session's windows and layouts.
    Tree {
        #[arg(short, long, value_name = "SESSION")]
        session: Option<String>,
        /// The session's SessionView as JSON.
        #[arg(long)]
        json: bool,
    },
}

#[derive(Subcommand)]
enum SessionCommand {
    /// List sessions: ID, label, windows, blocks.
    Ls,
    /// Start a session with one window running COMMAND; print its ID.
    New {
        #[arg(long, value_name = "LABEL")]
        label: Option<String>,
        #[command(flatten)]
        block_spec: NewBlock,
    },
    /// Close a session's windows and their blocks.
    Rm { session: String },
    /// Label a session; an empty LABEL restores the picked one.
    Rename { session: String, label: String },
}

/// A block to start in a layout.
#[derive(clap::Args)]
struct NewBlock {
    #[arg(long)]
    name: Option<String>,
    /// Working directory. Default: the current directory.
    #[arg(long, value_name = "DIR")]
    cwd: Option<PathBuf>,
    #[arg(last = true, value_name = "COMMAND")]
    command: Vec<String>,
}

impl NewBlock {
    fn layout(self) -> LayoutInput {
        let cwd = self.cwd.or_else(|| std::env::current_dir().ok());
        LayoutInput::Block(BlockSpec {
            command: self.command,
            cwd: cwd.map(|d| d.to_string_lossy().into_owned()),
            env: BTreeMap::new(),
            name: self.name,
        })
    }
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
                    idempotency_key: None,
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
        Command::Session(command) => session_command(&mut client, command).await?,
        Command::Split {
            block,
            vertical,
            before,
            size,
            focus,
            block_spec,
        } => {
            let info = client.resolve(&target(block)?).await?;
            let view = client
                .session_of(info.id)
                .await?
                .with_context(|| format!("block {} is in no window", short_id(&info.id)))?;
            let side = if before { Side::Before } else { Side::After };
            // `ratio` is the before part's share.
            let ratio = if before { size } else { 1.0 - size };
            let result = client
                .call(Call::SessionNewSplit(NewSplit {
                    idempotency_key: None,
                    session: view.id,
                    anchor: Some(info.id.to_string()),
                    window: None,
                    direction: direction(vertical),
                    side,
                    ratio: Some(ratio),
                    layout: block_spec.layout(),
                    focus,
                    size: None,
                }))
                .await?;
            print_new_blocks(result)?;
        }
        Command::Window {
            session,
            label,
            background,
            block_spec,
        } => {
            let session = pick_session(&mut client, session).await?;
            let result = client
                .call(Call::SessionNewWindow(NewWindow {
                    idempotency_key: None,
                    session,
                    label,
                    layout: block_spec.layout(),
                    focus: Some(!background),
                    size: None,
                }))
                .await?;
            print_new_blocks(result)?;
        }
        Command::Zoom { block } => {
            let info = client.resolve(&target(block)?).await?;
            let view = client
                .session_of(info.id)
                .await?
                .with_context(|| format!("block {} is in no window", short_id(&info.id)))?;
            client
                .call(Call::SessionZoomBlock(ZoomBlock {
                    session: view.id,
                    block: Some(info.id),
                    window: None,
                    zoom: None,
                }))
                .await?;
        }
        Command::Tree { session, json } => {
            let session = pick_session(&mut client, session).await?;
            let view = client.view(session).await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&view)?);
            } else {
                let blocks = client.blocks().await?;
                print!("{}", tree(&view, &blocks));
            }
        }
        Command::Notify { .. } => unreachable!(),
    }
    Ok(ExitCode::SUCCESS)
}

async fn session_command(client: &mut Client, command: SessionCommand) -> anyhow::Result<()> {
    match command {
        SessionCommand::Ls => {
            for s in client.sessions().await? {
                println!(
                    "{}  {}  {} windows  {} blocks",
                    short_id(&s.id),
                    s.label,
                    s.windows,
                    s.blocks
                );
            }
        }
        SessionCommand::New { label, block_spec } => {
            let result = client
                .call(Call::SessionCreate(SessionCreate {
                    idempotency_key: None,
                    label,
                    layout: Some(block_spec.layout()),
                    size: None,
                }))
                .await?;
            let view: SessionView = serde_json::from_value(result)?;
            println!("{}", view.id);
        }
        SessionCommand::Rm { session } => {
            let s = client.resolve_session(&session).await?;
            client
                .call(Call::SessionDestroy(SessionRef { session: s.id }))
                .await?;
        }
        SessionCommand::Rename { session, label } => {
            let s = client.resolve_session(&session).await?;
            client
                .call(Call::SessionSetLabel(SessionSetLabel {
                    session: s.id,
                    label,
                }))
                .await?;
        }
    }
    Ok(())
}

fn direction(vertical: bool) -> SplitDirection {
    if vertical {
        SplitDirection::Vertical
    } else {
        SplitDirection::Horizontal
    }
}

fn print_new_blocks(result: serde_json::Value) -> anyhow::Result<()> {
    let made: NewBlocksResult = serde_json::from_value(result)?;
    for block in made.blocks {
        println!("{block}");
    }
    Ok(())
}

/// `-s SESSION`, else the session showing the block this runs in, else the only session.
async fn pick_session(client: &mut Client, session: Option<String>) -> anyhow::Result<SessionId> {
    if let Some(name) = session {
        return Ok(client.resolve_session(&name).await?.id);
    }
    if let Some(block) = std::env::var("WEX_BLOCK").ok().filter(|b| !b.is_empty()) {
        let info = client.resolve(&block).await?;
        if let Some(view) = client.session_of(info.id).await? {
            return Ok(view.id);
        }
    }
    match client.sessions().await?.as_slice() {
        [one] => Ok(one.id),
        [] => bail!("no sessions; start one with `wex session new`"),
        _ => bail!("several sessions: give -s SESSION"),
    }
}

/// Windows, then each layout indented: `-` for a split, `*` marking focus, `Z` a zoom.
fn tree(view: &SessionView, blocks: &[BlockInfo]) -> String {
    let mut out = format!("{}  {}\n", short_id(&view.id), view.label);
    for w in &view.windows {
        let active = if w.is_active { " (active)" } else { "" };
        out.push_str(&format!("  {}{active}\n", w.label));
        node(&mut out, &w.layout, 2, w, blocks);
    }
    out
}

fn node(
    out: &mut String,
    n: &LayoutNode,
    depth: usize,
    w: &wex_protocol::session::WindowView,
    blocks: &[BlockInfo],
) {
    let pad = "  ".repeat(depth);
    if let Some(id) = n.block {
        let mark = match (w.focused_block == id, w.zoomed_block == Some(id)) {
            (_, true) => "Z",
            (true, false) => "*",
            _ => " ",
        };
        let name = blocks
            .iter()
            .find(|b| b.id == id)
            .map(|b| {
                [&b.name, &b.title, &b.process]
                    .into_iter()
                    .find(|s| !s.is_empty())
                    .cloned()
                    .unwrap_or_default()
            })
            .unwrap_or_default();
        out.push_str(&format!("{pad}{mark} {}  {name}\n", short_id(&id)));
    }
    if let Some(s) = &n.split {
        let kind = match s.direction {
            SplitDirection::Horizontal => "side by side",
            SplitDirection::Vertical => "stacked",
        };
        out.push_str(&format!("{pad}- {kind} {:.0}%\n", s.ratio * 100.0));
        node(out, &s.before, depth + 1, w, blocks);
        node(out, &s.after, depth + 1, w, blocks);
    }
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
