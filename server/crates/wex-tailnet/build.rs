//! Builds and links libtailscale (Go, c-archive) from the commit pinned in `tailscale.pin`.
//!
//! `WEX_LIBTAILSCALE_DIR` names a directory holding a prebuilt `libtailscale.a`; without it,
//! `scripts/build-libtailscale.sh` builds one into `server/target/libtailscale` (requires Go).

use std::{env, fs, path::PathBuf, process::Command};

fn main() {
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap());
    let root = manifest.join("../../..");
    let pin_file = root.join("tailscale.pin");
    println!("cargo:rerun-if-env-changed=WEX_LIBTAILSCALE_DIR");
    println!("cargo:rerun-if-changed={}", pin_file.display());

    let dir = match env::var_os("WEX_LIBTAILSCALE_DIR") {
        Some(dir) => PathBuf::from(dir),
        None => {
            let dir = root.join("server/target/libtailscale");
            let pin = fs::read_to_string(&pin_file).expect("read tailscale.pin");
            let stamp = dir.join("built.pin");
            let current = fs::read_to_string(&stamp).unwrap_or_default();
            if current.trim() != pin.trim() || !dir.join("libtailscale.a").exists() {
                let status = Command::new(root.join("scripts/build-libtailscale.sh"))
                    .arg("c-archive")
                    .arg(&dir)
                    .status()
                    .expect("run scripts/build-libtailscale.sh");
                assert!(
                    status.success(),
                    "libtailscale build failed; Go is required (or build wex-server with --no-default-features)"
                );
                fs::write(&stamp, pin).expect("write built.pin");
            }
            dir
        }
    };

    println!("cargo:rustc-link-search=native={}", dir.display());
    println!("cargo:rustc-link-lib=static=tailscale");
    match env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => {
            for framework in ["CoreFoundation", "Security", "IOKit", "SystemConfiguration"] {
                println!("cargo:rustc-link-lib=framework={framework}");
            }
            println!("cargo:rustc-link-lib=resolv");
        }
        _ => {
            println!("cargo:rustc-link-lib=pthread");
            println!("cargo:rustc-link-lib=resolv");
        }
    }
}
