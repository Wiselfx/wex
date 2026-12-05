//! The name of a PTY's foreground process.

/// Name of the process `pid` (the executable's short name), or empty if it is gone.
pub fn name(pid: libc::pid_t) -> String {
    imp::name(pid)
}

#[cfg(target_os = "linux")]
mod imp {
    pub fn name(pid: libc::pid_t) -> String {
        std::fs::read_to_string(format!("/proc/{pid}/comm"))
            .map(|s| s.trim_end().to_owned())
            .unwrap_or_default()
    }
}

#[cfg(target_os = "macos")]
mod imp {
    pub fn name(pid: libc::pid_t) -> String {
        let mut buf = [0u8; 256];
        // SAFETY: the buffer outlives the call and its length is passed.
        let n = unsafe { libc::proc_name(pid, buf.as_mut_ptr().cast(), buf.len() as u32) };
        if n <= 0 {
            return String::new();
        }
        String::from_utf8_lossy(&buf[..n as usize]).into_owned()
    }
}

#[cfg(not(any(target_os = "linux", target_os = "macos")))]
mod imp {
    pub fn name(_pid: libc::pid_t) -> String {
        String::new()
    }
}

#[cfg(test)]
mod tests {
    #[test]
    #[cfg(any(target_os = "linux", target_os = "macos"))]
    fn names_this_process() {
        let name = super::name(std::process::id() as libc::pid_t);
        assert!(!name.is_empty());
    }
}
