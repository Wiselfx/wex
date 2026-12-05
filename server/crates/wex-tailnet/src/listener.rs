use std::{
    ffi::{CStr, c_char, c_int},
    io,
    os::fd::{FromRawFd, OwnedFd},
};

use tokio::sync::mpsc;

use crate::{ffi, node::error_message};

/// One accepted tailnet connection.
#[derive(Debug)]
pub struct Conn {
    pub stream: tokio::net::UnixStream,
    /// The peer's tailnet address, `ip:port`.
    pub remote: String,
}

/// Incoming connections on a tailnet port.
///
/// `tailscale_accept` blocks, so a dedicated thread accepts and hands sockets over.
pub struct Listener {
    incoming: mpsc::Receiver<io::Result<(std::os::unix::net::UnixStream, String)>>,
}

impl Listener {
    pub(crate) fn spawn(sd: c_int, listener: c_int) -> Listener {
        let (tx, incoming) = mpsc::channel(16);
        std::thread::Builder::new()
            .name("tailnet-accept".into())
            .spawn(move || accept_loop(sd, listener, &tx))
            .expect("spawn tailnet accept thread");
        Listener { incoming }
    }

    /// Waits for the next connection. Fails once the listener has closed.
    pub async fn accept(&mut self) -> io::Result<Conn> {
        let (stream, remote) = self
            .incoming
            .recv()
            .await
            .unwrap_or_else(|| Err(io::Error::other("tailnet listener closed")))?;
        Ok(Conn {
            stream: tokio::net::UnixStream::from_std(stream)?,
            remote,
        })
    }
}

type Accepted = io::Result<(std::os::unix::net::UnixStream, String)>;

fn accept_loop(sd: c_int, listener: c_int, tx: &mpsc::Sender<Accepted>) {
    loop {
        let mut conn: c_int = -1;
        // SAFETY: listener came from tailscale_listen; conn is a valid out pointer.
        let rc = unsafe { ffi::tailscale_accept(listener, &mut conn) };
        if rc != 0 {
            let _ = tx.blocking_send(Err(io::Error::other(error_message(sd, rc))));
            return;
        }
        let mut buf = [0 as c_char; 128];
        // SAFETY: buf is writable for its length and NUL-terminated on success.
        let remote =
            if unsafe { ffi::tailscale_getremoteaddr(listener, conn, buf.as_mut_ptr(), buf.len()) }
                == 0
            {
                unsafe { CStr::from_ptr(buf.as_ptr()) }
                    .to_string_lossy()
                    .into_owned()
            } else {
                String::new()
            };
        // SAFETY: tailscale_accept transferred ownership of a fresh socket fd.
        let stream = std::os::unix::net::UnixStream::from(unsafe { OwnedFd::from_raw_fd(conn) });
        let accepted = stream.set_nonblocking(true).map(|()| (stream, remote));
        if tx.blocking_send(accepted).is_err() {
            return;
        }
    }
}
