//! Persistent Python worker. One chat in flight. Restart after crash.
//!
//! Requests use child stdin; framed replies use a dedicated inherited descriptor.
//! Child stdout and stderr are redirected to the worker log.

use crate::ipc::{self, read_frame, write_frame};
use serde_json::{json, Value};
use std::fs::OpenOptions;
use std::io::BufReader;
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixStream;
use std::os::unix::process::CommandExt;
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;
use std::time::Duration;

pub struct WorkerConfig {
    pub python: PathBuf,
    pub worker_script: PathBuf,
    pub hermes_root: PathBuf,
    pub pythonpath: String,
    pub log_path: PathBuf,
    pub model: String,
    pub base_url: String,
    pub api_key: String,
}

struct Handle {
    child: Child,
    to_worker: ChildStdin,
    from_worker: BufReader<UnixStream>,
    alive: bool,
}

pub struct Bridge {
    cfg: WorkerConfig,
    worker: Mutex<Option<Handle>>,
    next_id: AtomicU64,
}

impl Bridge {
    pub fn new(cfg: WorkerConfig) -> Self {
        Self {
            cfg,
            worker: Mutex::new(None),
            next_id: AtomicU64::new(1),
        }
    }

    pub fn ensure(&self) -> std::io::Result<()> {
        let mut slot = self.worker.lock().expect("worker lock");
        if let Some(handle) = slot.as_mut() {
            if handle.alive {
                match handle.child.try_wait() {
                    Ok(None) => return Ok(()),
                    _ => handle.alive = false,
                }
            }
        }
        *slot = Some(self.spawn_handle()?);
        Ok(())
    }

    fn spawn_handle(&self) -> std::io::Result<Handle> {
        if let Some(parent) = self.cfg.log_path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let log_file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(&self.cfg.log_path)?;
        let stdout_log = log_file.try_clone()?;
        let (from_worker, worker_ipc) = UnixStream::pair()?;
        let worker_ipc_fd = worker_ipc.as_raw_fd();
        let mut cmd = Command::new(&self.cfg.python);
        cmd.arg(&self.cfg.worker_script)
            .env("HERMES_IPC_FD", "3")
            .env("PYTHONPATH", &self.cfg.pythonpath)
            .env("PYTHONUNBUFFERED", "1")
            .current_dir(&self.cfg.hermes_root)
            .stdin(Stdio::piped())
            .stdout(Stdio::from(stdout_log))
            .stderr(Stdio::from(log_file));
        // App-owned config wins over whatever the shell happened to inherit.
        if !self.cfg.model.is_empty() {
            cmd.env("HERMES_MODEL", &self.cfg.model);
        }
        if !self.cfg.base_url.is_empty() {
            cmd.env("HERMES_BASE_URL", &self.cfg.base_url);
        }
        if !self.cfg.api_key.is_empty() {
            cmd.env("HERMES_API_KEY", &self.cfg.api_key);
        }
        // Keep IPC off stdout so normal Python/library output cannot corrupt frames.
        // SAFETY: dup2 is async-signal-safe and the captured descriptor stays open
        // until spawn completes.
        unsafe {
            cmd.pre_exec(move || {
                if dup2(worker_ipc_fd, 3) == -1 {
                    return Err(std::io::Error::last_os_error());
                }
                Ok(())
            });
        }
        let mut child = cmd.spawn()?;
        drop(worker_ipc);
        let to_worker = child.stdin.take().expect("stdin");
        let from_worker = BufReader::new(from_worker);
        Ok(Handle {
            child,
            to_worker,
            from_worker,
            alive: true,
        })
    }

    pub fn ping(&self) -> std::io::Result<Value> {
        self.round_trip("ping", json!({}), &mut |_| {})
    }

    pub fn chat(
        &self,
        conversation_id: &str,
        message: &str,
        model: &str,
        system_message: Option<&str>,
        history: Option<&Value>,
        on_event: &mut dyn FnMut(&Value),
    ) -> std::io::Result<Value> {
        let mut extra = json!({
            "conversation_id": conversation_id,
            "message": message,
            "model": model,
        });
        if let Some(sys) = system_message {
            extra["system_message"] = json!(sys);
        }
        if let Some(history) = history {
            extra["history"] = history.clone();
        }
        self.round_trip("chat", extra, on_event)
    }

    pub fn reset(&self, conversation_id: &str) -> std::io::Result<Value> {
        self.round_trip(
            "reset",
            json!({"conversation_id": conversation_id}),
            &mut |_| {},
        )
    }

    pub fn shutdown(&self) -> std::io::Result<()> {
        let mut slot = self.worker.lock().expect("worker lock");
        let Some(handle) = slot.as_mut() else {
            return Ok(());
        };
        if handle.alive {
            let id = self.alloc_id();
            let _ = write_frame(
                &mut handle.to_worker,
                &ipc::request("shutdown", &id, json!({})),
            );
            let _ = wait_child(&mut handle.child, Duration::from_secs(2));
            if handle.child.try_wait()?.is_none() {
                let _ = handle.child.kill();
                let _ = handle.child.wait();
            }
            handle.alive = false;
        }
        *slot = None;
        Ok(())
    }

    /// Kill the worker. Next request starts a new one.
    pub fn kill(&self) -> std::io::Result<()> {
        let mut slot = self.worker.lock().expect("worker lock");
        if let Some(handle) = slot.as_mut() {
            let _ = handle.child.kill();
            let _ = handle.child.wait();
            handle.alive = false;
        }
        *slot = None;
        Ok(())
    }

    fn round_trip(
        &self,
        kind: &str,
        extra: Value,
        on_event: &mut dyn FnMut(&Value),
    ) -> std::io::Result<Value> {
        self.ensure()?;
        let id = self.alloc_id();
        let mut slot = self.worker.lock().expect("worker lock");
        let handle = slot.as_mut().expect("spawned");
        if let Err(e) = write_frame(&mut handle.to_worker, &ipc::request(kind, &id, extra)) {
            handle.alive = false;
            return Err(e);
        }
        loop {
            let frame = match read_frame(&mut handle.from_worker) {
                Ok(Some(v)) => v,
                Ok(None) => {
                    handle.alive = false;
                    return Err(std::io::Error::new(
                        std::io::ErrorKind::UnexpectedEof,
                        "worker closed IPC",
                    ));
                }
                Err(e) => {
                    handle.alive = false;
                    return Err(e);
                }
            };
            let frame_id = frame.get("id").and_then(|v| v.as_str()).unwrap_or("");
            let frame_type = frame.get("type").and_then(|v| v.as_str()).unwrap_or("");
            if frame_id.is_empty() && frame_type == "ready" {
                continue;
            }
            if frame_id != id {
                continue;
            }
            on_event(&frame);
            if frame_type == "delta" {
                continue;
            }
            if frame_type == "error" {
                return Err(std::io::Error::other(
                    frame
                        .get("error")
                        .and_then(|v| v.as_str())
                        .unwrap_or("worker error")
                        .to_string(),
                ));
            }
            return Ok(frame);
        }
    }

    fn alloc_id(&self) -> String {
        self.next_id.fetch_add(1, Ordering::Relaxed).to_string()
    }
}

impl Drop for Bridge {
    fn drop(&mut self) {
        let _ = self.shutdown();
    }
}

fn wait_child(child: &mut Child, timeout: Duration) -> bool {
    let start = std::time::Instant::now();
    loop {
        if child.try_wait().ok().flatten().is_some() {
            return true;
        }
        if start.elapsed() > timeout {
            return false;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
}

extern "C" {
    fn dup2(oldfd: i32, newfd: i32) -> i32;
}
