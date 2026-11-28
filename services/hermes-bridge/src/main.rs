use hermes_bridge::{socket, Bridge, WorkerConfig};
use serde_json::Value;
use std::io::{self, BufRead, BufReader};
use std::path::PathBuf;
use std::sync::Arc;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("--once") => run_once(args.get(1).map(String::as_str).unwrap_or("")),
        Some("--socket") => run_socket(args.get(1).map(String::as_str).unwrap_or("")),
        _ => run_stdin(),
    };
    if let Err(err) = result {
        let _ = io::Write::write_all(
            &mut io::stderr(),
            format!("hermes-bridge: {err}\n").as_bytes(),
        );
        std::process::exit(1);
    }
}

fn run_socket(path: &str) -> io::Result<()> {
    let path = if path.is_empty() {
        default_socket()
    } else {
        PathBuf::from(path)
    };
    let bridge = Arc::new(Bridge::new(worker_config()));
    socket::serve(bridge, &path)
}

fn run_once(path: &str) -> io::Result<()> {
    let text = std::fs::read_to_string(path)?;
    let req: Value = serde_json::from_str(&text).map_err(|e| io::Error::other(e.to_string()))?;
    let bridge = Bridge::new(worker_config());
    let reply = hermes_bridge::dispatch(&bridge, &req, &mut |_| {});
    socket::write_line(&mut io::stdout().lock(), &reply)?;
    bridge.shutdown()?;
    Ok(())
}

fn run_stdin() -> io::Result<()> {
    let bridge = Bridge::new(worker_config());
    let stdin = io::stdin();
    let mut stdout = io::stdout().lock();
    for line in BufReader::new(stdin.lock()).lines() {
        let line = line?;
        if line.trim().is_empty() {
            continue;
        }
        let req: Value = match serde_json::from_str(&line) {
            Ok(v) => v,
            Err(e) => {
                let reply = serde_json::json!({"ok": false, "error": e.to_string()});
                socket::write_line(&mut stdout, &reply)?;
                continue;
            }
        };
        let reply = hermes_bridge::dispatch(&bridge, &req, &mut |_| {});
        socket::write_line(&mut stdout, &reply)?;
    }
    bridge.shutdown()?;
    Ok(())
}

fn default_socket() -> PathBuf {
    let base = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(format!("{base}/hermes-bridge.sock"))
}

fn worker_config() -> WorkerConfig {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
    let app = app_config(&home);
    WorkerConfig {
        python: env_path("HERMES_PYTHON", &find_python(&home)),
        worker_script: env_path(
            "HERMES_WORKER",
            &format!("{home}/shell/services/hermes_worker.py"),
        ),
        hermes_root: env_path("HERMES_ROOT", &format!("{home}/.hermes/hermes-agent")),
        pythonpath: std::env::var("HERMES_PYTHONPATH")
            .unwrap_or_else(|_| default_pythonpath(&home)),
        log_path: env_path(
            "HERMES_WORKER_LOG",
            &format!("{home}/.local/state/caelestia/hermes-worker.log"),
        ),
        model: std::env::var("HERMES_MODEL").unwrap_or(app.0),
        base_url: std::env::var("HERMES_BASE_URL").unwrap_or(app.1),
        api_key: std::env::var("HERMES_API_KEY").unwrap_or(app.2),
    }
}

/// `~/.config/caelestia/hermes.conf.json`: the shell's own Hermes settings.
/// Absent file means "use the Hermes config", which stays the fallback.
fn app_config(home: &str) -> (String, String, String) {
    let path = format!("{home}/.config/caelestia/hermes.conf.json");
    let Ok(text) = std::fs::read_to_string(&path) else {
        return (String::new(), String::new(), String::new());
    };
    let Ok(value) = serde_json::from_str::<Value>(&text) else {
        return (String::new(), String::new(), String::new());
    };
    let get = |key: &str| {
        value
            .get(key)
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string()
    };
    (get("model"), get("base_url"), get("api_key"))
}

/// The venv's `bin/python3` is reached through a Hermes site hook that re-launches
/// every script with `runpy`. Point at the real interpreter so the worker is not
/// started twice, and hand it the paths on PYTHONPATH.
fn find_python(home: &str) -> String {
    let tools = format!("{home}/.hermes/tools");
    if let Ok(entries) = std::fs::read_dir(&tools) {
        for entry in entries.flatten() {
            let name = entry.file_name().to_string_lossy().to_string();
            if !name.starts_with("python-") {
                continue;
            }
            let bin = entry.path().join("bin");
            if let Ok(bins) = std::fs::read_dir(&bin) {
                for candidate in bins.flatten() {
                    let fname = candidate.file_name().to_string_lossy().to_string();
                    let path = candidate.path();
                    if fname.starts_with("python3")
                        && !fname.contains("config")
                        && path.is_file()
                        && !path.is_symlink()
                    {
                        return path.to_string_lossy().to_string();
                    }
                }
            }
        }
    }
    "python3".into()
}

fn default_pythonpath(home: &str) -> String {
    let mut paths = vec![format!("{home}/.hermes/hermes-agent")];
    let installs = format!("{home}/.hermes/installs");
    if let Ok(envs) = std::fs::read_dir(&installs) {
        for install in envs.flatten() {
            let envs_dir = install.path().join("environments");
            let Ok(entries) = std::fs::read_dir(&envs_dir) else {
                continue;
            };
            for env_entry in entries.flatten() {
                let Ok(libs) = std::fs::read_dir(env_entry.path().join("venv/lib")) else {
                    continue;
                };
                for lib in libs.flatten() {
                    let sp = lib.path().join("site-packages");
                    if sp.is_dir() {
                        paths.push(sp.to_string_lossy().to_string());
                    }
                }
            }
        }
    }
    paths.join(":")
}

fn env_path(key: &str, default: &str) -> PathBuf {
    PathBuf::from(std::env::var(key).unwrap_or_else(|_| default.to_string()))
}
