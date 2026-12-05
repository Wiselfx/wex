#[derive(Debug, Clone)]
pub struct Config {
    pub max_blocks: u32,
    /// Scrollback budget per block, counted at uncompressed page size (history is kept
    /// compressed, roughly 8x smaller, so actual memory is far lower).
    pub scrollback_bytes: usize,
    /// Program for blocks created without a command. Empty means the login shell.
    pub default_command: Vec<String>,
    /// Where uploaded files are kept.
    pub uploads_dir: std::path::PathBuf,
    /// Integration scripts for the login shell (prompt marks, working directory, title).
    pub shell_integration: Option<crate::shell::ShellIntegration>,
    /// Size of record-aligned history chunks sent after the snapshot head.
    pub snapshot_chunk_bytes: usize,
    /// The server's Unix socket, given to blocks as `WEX_SOCKET` for the `wex` command.
    pub socket: Option<std::path::PathBuf>,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            max_blocks: 64,
            scrollback_bytes: 64 * 1024 * 1024,
            default_command: Vec::new(),
            shell_integration: None,
            uploads_dir: std::env::temp_dir().join("wex-uploads"),
            snapshot_chunk_bytes: 256 * 1024,
            socket: None,
        }
    }
}
