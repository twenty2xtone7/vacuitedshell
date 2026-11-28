pub mod ipc;
pub mod socket;
pub mod worker;

pub use worker::{Bridge, WorkerConfig};

use serde_json::{json, Value};

/// Run one request against the bridge. Delta frames go to `emit` as they arrive;
/// the returned value is the terminal reply, already carrying `ok` and `id`.
pub fn dispatch(bridge: &Bridge, req: &Value, emit: &mut dyn FnMut(&Value)) -> Value {
    let id = req.get("id").cloned().unwrap_or(Value::Null);
    let kind = req.get("type").and_then(|v| v.as_str()).unwrap_or("");
    let result = match kind {
        "ping" => bridge.ping(),
        "shutdown" => bridge.shutdown().map(|_| json!({"type": "shutdown_ack"})),
        "reset" => bridge.reset(
            req.get("conversation_id")
                .and_then(|v| v.as_str())
                .unwrap_or("default"),
        ),
        "chat" => {
            let conv = req
                .get("conversation_id")
                .and_then(|v| v.as_str())
                .unwrap_or("default");
            let message = req.get("message").and_then(|v| v.as_str()).unwrap_or("");
            let model = req.get("model").and_then(|v| v.as_str()).unwrap_or("");
            let system = req.get("system_message").and_then(|v| v.as_str());
            let history = req.get("history");
            let mut deltas: Vec<String> = Vec::new();
            bridge
                .chat(conv, message, model, system, history, &mut |frame| {
                    if frame.get("type").and_then(|v| v.as_str()) == Some("delta") {
                        if let Some(text) = frame.get("text").and_then(|v| v.as_str()) {
                            deltas.push(text.to_string());
                        }
                        emit(frame);
                    }
                })
                .map(|mut done| {
                    if let Some(obj) = done.as_object_mut() {
                        obj.insert("deltas".into(), json!(deltas));
                    }
                    done
                })
        }
        "kill" => bridge.kill().map(|_| json!({"type": "killed"})),
        other => Err(std::io::Error::new(
            std::io::ErrorKind::InvalidInput,
            format!("unknown type: {other}"),
        )),
    };

    match result {
        Ok(mut body) => {
            if let Some(obj) = body.as_object_mut() {
                obj.insert("ok".into(), json!(true));
                obj.insert("id".into(), id);
            }
            body
        }
        Err(e) => json!({"ok": false, "id": id, "error": e.to_string()}),
    }
}
