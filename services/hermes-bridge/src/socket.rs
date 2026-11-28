//! Unix-socket transport. One persistent bridge process, many turns.
//!
//! Requests and replies are newline-delimited JSON. Chat replies stream: any
//! number of `delta` lines, then one `done` or `error` line with the same id.

use crate::worker::Bridge;
use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::Arc;

pub fn serve(bridge: Arc<Bridge>, path: &Path) -> std::io::Result<()> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    // One bridge per socket. A second copy would unlink the live one's path and
    // then both would feed frames to their own workers, corrupting turns.
    if UnixStream::connect(path).is_ok() {
        return Ok(());
    }
    // A crashed bridge leaves the socket file behind; rebinding fails until it goes.
    if path.exists() {
        std::fs::remove_file(path)?;
    }
    let listener = UnixListener::bind(path)?;
    // Only the owner removes the path; a later bridge never deletes a live socket.
    let _guard = SocketPathGuard(path.to_path_buf());
    for stream in listener.incoming() {
        let Ok(stream) = stream else { continue };
        let bridge = Arc::clone(&bridge);
        std::thread::spawn(move || {
            let _ = handle_client(&bridge, stream);
        });
    }
    Ok(())
}

struct SocketPathGuard(PathBuf);

impl Drop for SocketPathGuard {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0);
    }
}

fn handle_client(bridge: &Bridge, stream: UnixStream) -> std::io::Result<()> {
    let mut writer = stream.try_clone()?;
    for line in BufReader::new(stream).lines() {
        let line = line?;
        if line.trim().is_empty() {
            continue;
        }
        let req: Value = match serde_json::from_str(&line) {
            Ok(v) => v,
            Err(e) => {
                write_line(&mut writer, &json!({"ok": false, "error": e.to_string()}))?;
                continue;
            }
        };
        let mut emit = |frame: &Value| {
            let _ = write_line(&mut writer, frame);
        };
        let reply = crate::dispatch(bridge, &req, &mut emit);
        write_line(&mut writer, &reply)?;
    }
    Ok(())
}

pub fn write_line(out: &mut impl Write, value: &Value) -> std::io::Result<()> {
    serde_json::to_writer(&mut *out, value).map_err(std::io::Error::other)?;
    out.write_all(b"\n")?;
    out.flush()
}
