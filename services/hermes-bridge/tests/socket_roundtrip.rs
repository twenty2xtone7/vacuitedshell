//! Socket transport tests against a fake worker (no Hermes, no model).
//! Covers: persistent bridge, streaming deltas, per-conversation context.

use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::{Child, Command};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn scratch() -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = std::env::temp_dir().join(format!("hermes-bridge-socket-{nanos}"));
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
    body = json.loads(read_exact(int(header[:8], 16)))
    kind, rid = body.get("type"), body.get("id") or ""
    if kind == "ping":
        emit({"v": 1, "type": "pong", "id": rid})
    elif kind == "shutdown":
        emit({"v": 1, "type": "shutdown_ack", "id": rid})
        break
    elif kind == "chat":
        cid = body.get("conversation_id") or "default"
        text = "echo:" + (body.get("message") or "")
        emit({"v": 1, "type": "delta", "id": rid, "text": text})
        msgs = list(history.get(cid) or []) + [
            {"role": "user", "content": body.get("message") or ""},
            {"role": "assistant", "content": text},
        ]
        history[cid] = msgs
        emit({"v": 1, "type": "done", "id": rid, "text": text, "messages": msgs})
    else:
        emit({"v": 1, "type": "error", "id": rid, "error": "unknown"})
"#,
    )
    .unwrap();
    path
}

fn start_bridge(dir: &PathBuf, sock: &PathBuf) -> Child {
    Command::new(env!("CARGO_BIN_EXE_hermes-bridge"))
        .arg("--socket")
        .arg(sock)
        .env("HERMES_PYTHON", "python3")
        .env("HERMES_WORKER", write_fake(dir))
        .env("HERMES_ROOT", dir)
        .env("HERMES_PYTHONPATH", "")
        .env("HERMES_WORKER_LOG", dir.join("worker.log"))
        .spawn()
        .unwrap()
}

fn connect(sock: &PathBuf) -> UnixStream {
    for _ in 0..100 {
        if let Ok(stream) = UnixStream::connect(sock) {
            return stream;
        }
        std::thread::sleep(Duration::from_millis(50));
    }
    panic!("bridge never accepted on {}", sock.display());
}

fn send(stream: &mut UnixStream, value: Value) {
    stream.write_all(value.to_string().as_bytes()).unwrap();
    stream.write_all(b"\n").unwrap();
    stream.flush().unwrap();
}

#[test]
fn socket_ping_streams_and_keeps_context() {
    let dir = scratch();
    let sock = dir.join("bridge.sock");
    let mut child = start_bridge(&dir, &sock);
    let mut stream = connect(&sock);
    let reader_stream = stream.try_clone().unwrap();
    let mut lines = BufReader::new(reader_stream).lines();

    send(&mut stream, json!({"type": "ping", "id": "p"}));
    let pong: Value = serde_json::from_str(&lines.next().unwrap().unwrap()).unwrap();
    assert_eq!(pong["type"], "pong");

    send(
        &mut stream,
        json!({"type": "chat", "id": "1", "conversation_id": "c1", "message": "one"}),
    );
    let mut deltas = Vec::new();
    let done = loop {
        let frame: Value = serde_json::from_str(&lines.next().unwrap().unwrap()).unwrap();
        if frame["type"] == "delta" {
            deltas.push(frame["text"].as_str().unwrap().to_string());
            continue;
        }
        break frame;
    };
    assert_eq!(done["type"], "done");
    assert_eq!(done["text"], "echo:one");
    assert_eq!(deltas, vec!["echo:one".to_string()], "deltas stream before done");
    assert_eq!(done["messages"].as_array().unwrap().len(), 2);

    send(
        &mut stream,
        json!({"type": "chat", "id": "2", "conversation_id": "c1", "message": "two"}),
    );
    let second = loop {
        let frame: Value = serde_json::from_str(&lines.next().unwrap().unwrap()).unwrap();
        if frame["type"] != "delta" {
            break frame;
        }
    };
    assert_eq!(
        second["messages"].as_array().unwrap().len(),
        4,
        "same connection keeps conversation context"
    );

    send(&mut stream, json!({"type": "shutdown", "id": "s"}));
    drop(lines);
    drop(stream);
    child.kill();
    let _ = child.wait();
}
