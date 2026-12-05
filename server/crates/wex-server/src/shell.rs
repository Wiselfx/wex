//! Shell integration for the login shell: prompt marks (OSC 133), working directory
//! (OSC 7) and title (OSC 2), from scripts under `shell/` written to a state directory at
//! startup.
//!
//! - zsh: `ZDOTDIR` points at the scripts; their `.zshenv` restores the user's `ZDOTDIR`.
//! - bash: `bash --rcfile wex.bash -i`; the script reads the login startup files.
//! - fish: the scripts' directory is prepended to `XDG_DATA_DIRS` (`vendor_conf.d`).
//!
//! Other shells, and blocks with an explicit command, start unchanged.

use std::ffi::{CStr, OsString};
use std::io;
use std::path::{Path, PathBuf};

use portable_pty::CommandBuilder;

const FILES: &[(&str, &str)] = &[
    ("zsh/.zshenv", include_str!("../shell/zsh/.zshenv")),
    ("zsh/wex.zsh", include_str!("../shell/zsh/wex.zsh")),
    ("bash/wex.bash", include_str!("../shell/bash/wex.bash")),
    (
        "fish/fish/vendor_conf.d/wex.fish",
        include_str!("../shell/fish/fish/vendor_conf.d/wex.fish"),
    ),
];

#[derive(Debug, Clone)]
pub struct ShellIntegration {
    dir: PathBuf,
}

impl ShellIntegration {
    /// Writes the scripts under `dir`, replacing older copies.
    pub fn install(dir: &Path) -> io::Result<Self> {
        for (name, text) in FILES {
            let path = dir.join(name);
            if let Some(parent) = path.parent() {
                std::fs::create_dir_all(parent)?;
            }
            std::fs::write(&path, text)?;
        }
        Ok(Self { dir: dir.into() })
    }

    /// The login shell `shell` with integration, or `None` when the shell has none.
    pub fn command(&self, shell: &Path) -> Option<CommandBuilder> {
        let name = shell.file_name()?.to_str()?;
        let mut cmd = CommandBuilder::new(shell);
        match name {
            "zsh" => {
                cmd.arg("-l");
                if let Some(zdotdir) = std::env::var_os("ZDOTDIR") {
                    cmd.env("WEX_ZSH_ZDOTDIR", zdotdir);
                }
                cmd.env("ZDOTDIR", self.dir.join("zsh"));
            }
            "bash" => {
                cmd.arg("--rcfile");
                cmd.arg(self.dir.join("bash/wex.bash"));
                cmd.arg("-i");
                cmd.env("WEX_BASH_LOGIN", "1");
            }
            "fish" => {
                cmd.arg("-l");
                let data = self.dir.join("fish");
                let rest = std::env::var_os("XDG_DATA_DIRS")
                    .filter(|v| !v.is_empty())
                    .unwrap_or_else(|| "/usr/local/share:/usr/share".into());
                let mut dirs = OsString::from(&data);
                dirs.push(":");
                dirs.push(rest);
                cmd.env("XDG_DATA_DIRS", dirs);
                cmd.env("WEX_FISH_DATA", data);
            }
            _ => return None,
        }
        Some(cmd)
    }
}

/// The user's login shell: `$SHELL`, else the password database, else `/bin/sh`.
pub fn login_shell() -> PathBuf {
    if let Some(shell) = std::env::var_os("SHELL").filter(|s| !s.is_empty()) {
        return shell.into();
    }
    // SAFETY: getpwuid returns a pointer into static storage or null; the string is copied
    // before any other call can overwrite it.
    unsafe {
        let pw = libc::getpwuid(libc::getuid());
        if !pw.is_null() && !(*pw).pw_shell.is_null() {
            let shell = CStr::from_ptr((*pw).pw_shell)
                .to_string_lossy()
                .into_owned();
            if !shell.is_empty() {
                return shell.into();
            }
        }
    }
    "/bin/sh".into()
}

#[cfg(test)]
mod tests {
    use super::*;
    use portable_pty::{PtySize, native_pty_system};
    use std::io::{Read, Write};
    use std::time::{Duration, Instant};

    #[test]
    fn bash_reports_prompts_commands_and_directory() {
        check_shell("bash", true);
    }

    #[test]
    fn zsh_reports_prompts_commands_and_directory() {
        check_shell("zsh", true);
    }

    #[test]
    fn fish_reports_prompts_commands_and_directory() {
        check_shell("fish", false);
    }

    /// Runs an integrated shell with an empty home, types a failing command, and checks the
    /// marks and working directory arrive in order. Skipped when the shell is not installed.
    fn check_shell(name: &str, input_mark: bool) {
        let Ok(shell) = which(name) else { return };
        let tmp = std::env::temp_dir().join(format!("wex-shell-{name}-{}", std::process::id()));
        let home = tmp.join("home dir");
        std::fs::create_dir_all(&home).unwrap();
        // No first-run wizard.
        std::fs::write(home.join(".zshrc"), "").unwrap();
        let integration = ShellIntegration::install(&tmp.join("shell")).unwrap();
        let mut cmd = integration.command(&shell).unwrap();
        cmd.env("HOME", &home);
        cmd.env("XDG_CONFIG_HOME", home.join(".config"));
        cmd.env("PS1", "$ ");
        cmd.cwd(&home);
        let pair = native_pty_system()
            .openpty(PtySize {
                rows: 24,
                cols: 80,
                pixel_width: 0,
                pixel_height: 0,
            })
            .unwrap();
        let mut child = pair.slave.spawn_command(cmd).unwrap();
        drop(pair.slave);
        let mut reader = pair.master.try_clone_reader().unwrap();
        let mut writer = pair.master.take_writer().unwrap();
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let mut buf = [0u8; 4096];
            while let Ok(n) = reader.read(&mut buf) {
                if n == 0 || tx.send(buf[..n].to_vec()).is_err() {
                    break;
                }
            }
        });
        let mut out = Vec::new();
        let wait_for = |needle: &[u8], out: &mut Vec<u8>| {
            let deadline = Instant::now() + Duration::from_secs(10);
            while !out.windows(needle.len()).any(|w| w == needle) {
                let left = deadline.saturating_duration_since(Instant::now());
                match rx.recv_timeout(left) {
                    Ok(chunk) => out.extend(chunk),
                    Err(_) => panic!(
                        "{name}: no {:?} in {:?}",
                        String::from_utf8_lossy(needle),
                        String::from_utf8_lossy(out)
                    ),
                }
            }
        };
        wait_for(b"\x1b]133;A", &mut out);
        // Answer any terminal queries the shell sends at startup with silence; type.
        std::thread::sleep(Duration::from_millis(300));
        writer.write_all(b"false\r").unwrap();
        wait_for(b"\x1b]133;D;1", &mut out);
        writer.write_all(b"exit\r").unwrap();
        let _ = child.wait();
        let text = String::from_utf8_lossy(&out);
        let at = |s: &str| {
            text.find(s)
                .unwrap_or_else(|| panic!("{name}: no {s:?} in {text:?}"))
        };
        assert!(text.contains("/home%20dir\x1b\\"), "{name}: {text:?}");
        let c = at("\x1b]133;C");
        assert!(c > at("\x1b]133;A"));
        if input_mark {
            assert!(at("\x1b]133;B") < c);
        }
        assert!(at("\x1b]133;D;1") > c);
        let _ = std::fs::remove_dir_all(&tmp);
    }

    fn which(name: &str) -> Result<PathBuf, ()> {
        std::env::var_os("PATH")
            .and_then(|p| {
                std::env::split_paths(&p)
                    .map(|d| d.join(name))
                    .find(|p| p.is_file())
            })
            .ok_or(())
    }

    #[test]
    fn unknown_shells_start_unchanged() {
        let integration = ShellIntegration {
            dir: "/nonexistent".into(),
        };
        assert!(integration.command(Path::new("/bin/dash")).is_none());
        assert!(integration.command(Path::new("/usr/bin/zsh")).is_some());
    }
}
