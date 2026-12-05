use std::{
    ffi::{CStr, CString, c_char, c_int},
    os::unix::fs::DirBuilderExt,
    path::PathBuf,
};

use crate::{Error, Listener, LocalApi, Result, Status, ffi};

/// Node configuration.
#[derive(Debug, Clone)]
pub struct Options {
    /// State directory (node key, certificates). Created with mode 0700.
    pub dir: PathBuf,
    /// Device name on the tailnet; also the MagicDNS name.
    pub hostname: String,
    /// Auth key for unattended login. Without one, login is interactive: see
    /// [`Status::auth_url`].
    pub auth_key: Option<String>,
    /// Coordination server; `None` is Tailscale's.
    pub control_url: Option<String>,
    /// Remove the device from the tailnet when it goes offline.
    pub ephemeral: bool,
    /// Write tsnet's own log to stderr instead of discarding it.
    pub log: bool,
}

/// A running tailnet node. Dropping it leaves the tailnet.
pub struct Node {
    sd: c_int,
}

// SAFETY: the handle is an integer naming Go-side state; libtailscale serializes access.
unsafe impl Send for Node {}
unsafe impl Sync for Node {}

impl Node {
    /// Configures a node and starts it in the background. Returns before login completes;
    /// poll [`Node::status`] for the backend state.
    pub fn start(options: &Options) -> Result<Node> {
        std::fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(&options.dir)
            .map_err(|e| Error {
                op: "state dir",
                message: format!("{}: {e}", options.dir.display()),
            })?;
        // SAFETY: no preconditions.
        let sd = unsafe { ffi::tailscale_new() };
        let node = Node { sd };
        let dir = cstring(&options.dir.to_string_lossy())?;
        node.check("set_dir", unsafe {
            ffi::tailscale_set_dir(sd, dir.as_ptr())
        })?;
        let hostname = cstring(&options.hostname)?;
        node.check("set_hostname", unsafe {
            ffi::tailscale_set_hostname(sd, hostname.as_ptr())
        })?;
        if let Some(key) = &options.auth_key {
            let key = cstring(key)?;
            node.check("set_authkey", unsafe {
                ffi::tailscale_set_authkey(sd, key.as_ptr())
            })?;
        }
        if let Some(url) = &options.control_url {
            let url = cstring(url)?;
            node.check("set_control_url", unsafe {
                ffi::tailscale_set_control_url(sd, url.as_ptr())
            })?;
        }
        node.check("set_ephemeral", unsafe {
            ffi::tailscale_set_ephemeral(sd, c_int::from(options.ephemeral))
        })?;
        let log_fd = if options.log { 2 } else { -1 };
        node.check("set_logfd", unsafe { ffi::tailscale_set_logfd(sd, log_fd) })?;
        node.check("start", unsafe { ffi::tailscale_start(sd) })?;
        Ok(node)
    }

    /// Backend state, login URL and own identity. Blocks for up to 10 s.
    pub fn status(&self) -> Result<Status> {
        let mut json: *mut c_char = std::ptr::null_mut();
        self.check("status", unsafe {
            ffi::tailscale_status_json(self.sd, &mut json)
        })?;
        if json.is_null() {
            return Err(Error {
                op: "status",
                message: "no status".into(),
            });
        }
        // SAFETY: libtailscale returns a malloc'd, NUL-terminated string owned by the caller.
        let bytes = unsafe { CStr::from_ptr(json) }.to_bytes().to_vec();
        unsafe { libc::free(json.cast()) };
        Status::parse(&bytes)
    }

    /// Listens on a tailnet TCP port.
    pub fn listen(&self, port: u16) -> Result<Listener> {
        let network = cstring("tcp")?;
        let addr = cstring(&format!(":{port}"))?;
        let mut fd: c_int = -1;
        self.check("listen", unsafe {
            ffi::tailscale_listen(self.sd, network.as_ptr(), addr.as_ptr(), &mut fd)
        })?;
        Ok(Listener::spawn(self.sd, fd))
    }

    /// The node's LocalAPI, served on a loopback port with a per-process credential.
    pub fn local_api(&self) -> Result<LocalApi> {
        let mut addr = [0 as c_char; 64];
        let mut proxy_cred = [0 as c_char; 33];
        let mut local_cred = [0 as c_char; 33];
        self.check("loopback", unsafe {
            ffi::tailscale_loopback(
                self.sd,
                addr.as_mut_ptr(),
                addr.len(),
                proxy_cred.as_mut_ptr(),
                local_cred.as_mut_ptr(),
            )
        })?;
        // SAFETY: libtailscale NUL-terminates both outputs within the given lengths.
        let addr = unsafe { CStr::from_ptr(addr.as_ptr()) }
            .to_string_lossy()
            .into_owned();
        let cred = unsafe { CStr::from_ptr(local_cred.as_ptr()) }
            .to_string_lossy()
            .into_owned();
        Ok(LocalApi::new(addr, &cred))
    }

    fn check(&self, op: &'static str, rc: c_int) -> Result<()> {
        if rc == 0 {
            return Ok(());
        }
        Err(Error {
            op,
            message: error_message(self.sd, rc),
        })
    }
}

impl Drop for Node {
    fn drop(&mut self) {
        // SAFETY: the handle came from tailscale_new and is closed once.
        unsafe { ffi::tailscale_close(self.sd) };
    }
}

pub(crate) fn error_message(sd: c_int, rc: c_int) -> String {
    if rc == libc::EBADF {
        return "bad handle".into();
    }
    let mut buf = [0 as c_char; 512];
    // SAFETY: buf is writable for its length; errmsg NUL-terminates.
    if unsafe { ffi::tailscale_errmsg(sd, buf.as_mut_ptr(), buf.len()) } != 0 {
        return format!("error {rc}");
    }
    unsafe { CStr::from_ptr(buf.as_ptr()) }
        .to_string_lossy()
        .into_owned()
}

fn cstring(s: &str) -> Result<CString> {
    CString::new(s).map_err(|_| Error {
        op: "argument",
        message: format!("{s:?} contains NUL"),
    })
}
