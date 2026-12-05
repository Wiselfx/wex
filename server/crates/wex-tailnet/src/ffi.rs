//! Declarations from libtailscale's `tailscale.h`. Handles are ints; listeners and
//! connections are file descriptors (Unix socketpair ends).

use std::ffi::{c_char, c_int};

unsafe extern "C" {
    pub fn tailscale_new() -> c_int;
    pub fn tailscale_start(sd: c_int) -> c_int;
    pub fn tailscale_close(sd: c_int) -> c_int;
    pub fn tailscale_set_dir(sd: c_int, dir: *const c_char) -> c_int;
    pub fn tailscale_set_hostname(sd: c_int, hostname: *const c_char) -> c_int;
    pub fn tailscale_set_authkey(sd: c_int, authkey: *const c_char) -> c_int;
    pub fn tailscale_set_control_url(sd: c_int, url: *const c_char) -> c_int;
    pub fn tailscale_set_ephemeral(sd: c_int, ephemeral: c_int) -> c_int;
    pub fn tailscale_set_logfd(sd: c_int, fd: c_int) -> c_int;
    pub fn tailscale_listen(
        sd: c_int,
        network: *const c_char,
        addr: *const c_char,
        listener_out: *mut c_int,
    ) -> c_int;
    pub fn tailscale_accept(listener: c_int, conn_out: *mut c_int) -> c_int;
    pub fn tailscale_getremoteaddr(
        listener: c_int,
        conn: c_int,
        buf: *mut c_char,
        buflen: usize,
    ) -> c_int;
    pub fn tailscale_loopback(
        sd: c_int,
        addr_out: *mut c_char,
        addrlen: usize,
        proxy_cred_out: *mut c_char,
        local_api_cred_out: *mut c_char,
    ) -> c_int;
    pub fn tailscale_status_json(sd: c_int, json_out: *mut *mut c_char) -> c_int;
    pub fn tailscale_errmsg(sd: c_int, buf: *mut c_char, buflen: usize) -> c_int;
}
