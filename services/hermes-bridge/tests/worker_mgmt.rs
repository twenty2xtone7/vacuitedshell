//! Worker-management tests. Fake worker speaks the same frame protocol.
//! No Hermes import. Crash recovery is the point.

use hermes_bridge::{Bridge, WorkerConfig};
use std::io::{BufRead, Write};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

fn scratch() -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = PathBuf::from(format!("/tmp/hermes-bridge-test-{nanos}"));
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

fn write_fake(dir: &PathBuf) -> PathBuf {
    let path = dir.join("fake_worker.py");
    std::fs::write(
        &path,
        r#"
import json, os, sys
fd = int(os.environ.get("HERMES_IPC_FD", "1"))
out = os.fdopen(fd, "wb", buffering=0)
print("unrelated worker stdout", flush=True)

def emit(obj):
    data = (json.dumps(obj) + "\n").encode()
    os.write(fd, f"{len(data):08x}\n".encode() + data)

def read_exact(n):
    buf = b""
    while len(buf) < n:
        chunk = sys.stdin.buffer.read(n - len(buf))
        if not chunk:
            return None
        buf += chunk
    return buf

emit({"v": 1, "type": "ready", "id": "", "pid": os.getpid()})
history = {}
while True:
    header = read_exact(9)
    if not header:
        break
    length = int(header[:8], 16)
    body = json.loads(read_exact(length))
    kind = body.get("type")
    rid = body.get("id") or ""
    if kind == "ping":
        emit({"v": 1, "type": "pong", "id": rid})
    elif kind == "shutdown":
        emit({"v": 1, "type": "shutdown_ack", "id": rid})
        break
    elif kind == "reset":
        history.pop(body.get("conversation_id") or "default", None)
        emit({"v": 1, "type": "reset_ok", "id": rid})
    elif kind == "chat":
        cid = body.get("conversation_id") or "default"
        text = "echo:" + (body.get("message") or "")
        emit({"v": 1, "type": "delta", "id": rid, "text": text})
        msgs = list(history.get(cid) or [])
        msgs.append({"role": "user", "content": body.get("message") or ""})
        msgs.append({"role": "assistant", "content": text})
        history[cid] = msgs
        emit({"v": 1, "type": "done", "id": rid, "text": text, "messages": msgs})
    elif kind == "crash":
        os._exit(99)
    else:
        emit({"v": 1, "type": "error", "id": rid, "error": "unknown"})
"#,
    )
    .unwrap();
    path
}

#[test]
fn ping_chat_context_and_crash_recovery() {
    let dir = scratch();
    let script = write_fake(&dir);
    let bridge = Bridge::new(hermes_bridge::WorkerConfig {
        python: PathBuf::from("python3"),
        worker_script: script,
        hermes_root: dir.clone(),
        pythonpath: String::new(),
        log_path: dir.join("worker.log"),
        model: String::new(),
        base_url: String::new(),
        api_key: String::new(),
    });

    let pong = bridge.ping().expect("ping");
    assert_eq!(pong["type"], "pong");

    let mut deltas = Vec::new();
    let done = bridge
        .chat(
            "c1",
            "one",
            "model",
            None,
            None,
            &mut |f| deltas.push(f["text"].as_str().unwrap().to_string()),
        )
        .expect("chat");
    assert_eq!(done["text"], "echo:one");
    assert_eq!(deltas, vec!["echo:one".to_string(), "echo:one".to_string()]);
    assert_eq!(done["messages"].as_array().unwrap().len(), 2);

    let done2 = bridge
        .chat("c1", "two", "model", None, None, &mut |_| {})
        .expect("second turn");
    assert_eq!(done2["messages"].as_array().unwrap().len(), 4);

    bridge.kill().unwrap();
    let after = bridge.ping().expect("respawn");
    assert_eq!(after["type"], "pong");

    let fresh = bridge
        .chat("c1", "three", "model", None, None, &mut |_| {})
        .expect("after crash");
    assert_eq!(fresh["messages"].as_array().unwrap().len(), 2);
    bridge.shutdown().unwrap();
    let log = std::fs::read_to_string(dir.join("worker.log")).unwrap();
    assert!(log.contains("unrelated worker stdout"));
}

#[test]
fn cli_round_trip_against_fake_worker() {
    let dir = scratch();
    let script = write_fake(&dir);
    let bin = env!("CARGO_BIN_EXE_hermes-bridge");
    let mut child = Command::new(bin)
        .env("HERMES_PYTHON", "python3")
        .env("HERMES_WORKER", &script)
        .env("HERMES_ROOT", &dir)
        .env("HERMES_PYTHONPATH", "")
        .env("HERMES_WORKER_LOG", dir.join("worker.log"))
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let mut stdin = child.stdin.take().unwrap();
    let stdout = child.stdout.take().unwrap();
    let mut lines = std::io::BufReader::new(stdout).lines();
    stdin
        .write_all(br#"{"type":"ping","id":"p"}"#)
        .unwrap();
    stdin.write_all(b"\n").unwrap();
    stdin.flush().unwrap();
    let line = lines.next().unwrap().unwrap();
    let v: serde_json::Value = serde_json::from_str(line.trim()).unwrap();
    assert_eq!(v["ok"], true);
    assert_eq!(v["type"], "pong");
    stdin
        .write_all(br#"{"type":"shutdown","id":"s"}"#)
        .unwrap();
    stdin.write_all(b"\n").unwrap();
    drop(stdin);
    let _ = child.wait();
}
