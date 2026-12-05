//! TCP ports a block's programs listen on: sockets in LISTEN state owned by processes in
//! the block's session (the shell and everything it started, unless it left the session).
//!
//! Linux only (`/proc`); elsewhere no ports are reported.

/// Listening ports of processes in session `sid`, sorted and unique.
pub fn listening(sid: u32) -> Vec<u16> {
    imp::listening(sid)
}

#[cfg(target_os = "linux")]
mod imp {
    use std::collections::{HashMap, HashSet};

    pub fn listening(sid: u32) -> Vec<u16> {
        let sockets = listening_sockets();
        if sockets.is_empty() {
            return vec![];
        }
        let mut ports = HashSet::new();
        let Ok(entries) = std::fs::read_dir("/proc") else {
            return vec![];
        };
        for entry in entries.flatten() {
            let Some(pid) = entry
                .file_name()
                .to_str()
                .and_then(|s| s.parse::<u32>().ok())
            else {
                continue;
            };
            if session(pid) != Some(sid) {
                continue;
            }
            let Ok(fds) = std::fs::read_dir(format!("/proc/{pid}/fd")) else {
                continue;
            };
            for fd in fds.flatten() {
                let Ok(target) = std::fs::read_link(fd.path()) else {
                    continue;
                };
                let inode = target
                    .to_str()
                    .and_then(|t| t.strip_prefix("socket:["))
                    .and_then(|t| t.strip_suffix(']'))
                    .and_then(|t| t.parse::<u64>().ok());
                if let Some(port) = inode.and_then(|i| sockets.get(&i)) {
                    ports.insert(*port);
                }
            }
        }
        let mut ports: Vec<u16> = ports.into_iter().collect();
        ports.sort_unstable();
        ports
    }

    /// Session ID: field 6 of `/proc/PID/stat`, counted after the parenthesized name.
    fn session(pid: u32) -> Option<u32> {
        let stat = std::fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
        let rest = &stat[stat.rfind(')')? + 1..];
        rest.split_whitespace().nth(3)?.parse().ok()
    }

    /// Inode to port, for every TCP socket in LISTEN state.
    fn listening_sockets() -> HashMap<u64, u16> {
        let mut map = HashMap::new();
        for table in ["/proc/net/tcp", "/proc/net/tcp6"] {
            let Ok(text) = std::fs::read_to_string(table) else {
                continue;
            };
            for line in text.lines().skip(1) {
                if let Some((inode, port)) = parse_line(line) {
                    map.insert(inode, port);
                }
            }
        }
        map
    }

    /// `sl local_address rem_address st ... inode`: the inode and local port of a LISTEN
    /// (`0A`) socket.
    pub(super) fn parse_line(line: &str) -> Option<(u64, u16)> {
        let fields: Vec<&str> = line.split_whitespace().collect();
        if fields.get(3) != Some(&"0A") {
            return None;
        }
        let port = u16::from_str_radix(fields.get(1)?.rsplit(':').next()?, 16).ok()?;
        let inode = fields.get(9)?.parse().ok()?;
        (inode != 0).then_some((inode, port))
    }
}

#[cfg(not(target_os = "linux"))]
mod imp {
    pub fn listening(_sid: u32) -> Vec<u16> {
        vec![]
    }
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    use super::*;

    #[test]
    fn parses_listen_lines() {
        let line = "   0: 0100007F:1F90 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 123456 1 0000000000000000 100 0 0 10 0";
        assert_eq!(imp::parse_line(line), Some((123456, 8080)));
        let established = "   1: 0100007F:1F90 0100007F:D431 01 00000000:00000000 00:00000000 00000000  1000        0 654321 1";
        assert_eq!(imp::parse_line(established), None);
    }

    #[test]
    fn finds_this_process_listening() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        // SAFETY: getsid(0) only reads the calling process's session ID.
        let sid = unsafe { libc::getsid(0) } as u32;
        assert!(
            listening(sid).contains(&port),
            "{port} not in {:?}",
            listening(sid)
        );
    }
}
