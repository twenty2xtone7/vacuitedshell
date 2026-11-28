#!/usr/bin/env python3
"""Unix-socket bridge that supervises the persistent Hermes worker."""

import json
import os
import select
import signal
import socket
import subprocess
import sys
import threading
import time
import traceback
from pathlib import Path

MAX_FRAME = 8 * 1024 * 1024


def log(message):
    print("hermes-bridge: " + message.rstrip(), file=sys.stderr, flush=True)


def read_exact(stream, size):
    data = bytearray()
    while len(data) < size:
        chunk = stream.read(size - len(data))
        if not chunk:
            if not data:
                return None
            raise EOFError("truncated worker frame")
        data.extend(chunk)
    return bytes(data)


def read_frame(stream):
    header = read_exact(stream, 9)
    if header is None:
        return None
    if header[8:9] != b"\n" or any(c not in b"0123456789abcdefABCDEF" for c in header[:8]):
        raise ValueError("bad frame header")
    length = int(header[:8], 16)
    if length < 2 or length > MAX_FRAME:
        raise ValueError("frame length out of range")
    body = read_exact(stream, length)
    if body is None:
        raise EOFError("truncated worker frame")
    return json.loads(body.decode("utf-8"))


def write_frame(stream, value):
    body = json.dumps(value, ensure_ascii=False).encode("utf-8")
    if len(body) > MAX_FRAME:
        raise ValueError("frame too large")
    stream.write(("%08x\n" % len(body)).encode("ascii") + body)
    stream.flush()


def write_line(stream, value):
    stream.sendall((json.dumps(value, ensure_ascii=False) + "\n").encode("utf-8"))


def app_config(home):
    path = Path(home) / ".config/caelestia/hermes.conf.json"
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {"model": "", "base_url": "", "api_key": ""}
    if not isinstance(value, dict):
        return {"model": "", "base_url": "", "api_key": ""}
    return {
        key: value.get(key) if isinstance(value.get(key), str) else ""
        for key in ("model", "base_url", "api_key")
    }


def find_python(home):
    tools = Path(home) / ".hermes/tools"
    try:
        tool_dirs = sorted(tools.iterdir())
    except OSError:
        tool_dirs = []
    for tool_dir in tool_dirs:
        if not tool_dir.name.startswith("python-"):
            continue
        try:
            candidates = sorted((tool_dir / "bin").iterdir())
        except OSError:
            continue
        for candidate in candidates:
            if (candidate.name.startswith("python3") and "config" not in candidate.name
                    and candidate.is_file() and not candidate.is_symlink()):
                return str(candidate)
    return "python3"


def default_pythonpath(home):
    paths = [str(Path(home) / ".hermes/hermes-agent")]
    installs = Path(home) / ".hermes/installs"
    try:
        install_dirs = sorted(installs.iterdir())
    except OSError:
        install_dirs = []
    for install in install_dirs:
        environments = install / "environments"
        try:
            env_dirs = sorted(environments.iterdir())
        except OSError:
            continue
        for env_dir in env_dirs:
            try:
                libs = sorted((env_dir / "venv/lib").iterdir())
            except OSError:
                continue
            for lib in libs:
                site_packages = lib / "site-packages"
                if site_packages.is_dir():
                    paths.append(str(site_packages))
    return os.pathsep.join(paths)


class Worker:
    def __init__(self, env):
        self.env = env
        self.process = None
        self.writer = None
        self.reader = None
        self.ipc_writer = None
        self.ipc_socket = None
        self.next_id = 1
        self.lock = threading.Lock()

    def _spawn(self):
        log_path = Path(self.env["HERMES_WORKER_LOG"])
        log_path.parent.mkdir(parents=True, exist_ok=True)
        log_file = open(log_path, "ab", buffering=0)
        parent_socket, child_socket = socket.socketpair()
        child_fd = child_socket.fileno()

        child_env = os.environ.copy()
        child_env.update({
            "HERMES_IPC_FD": str(child_fd),
            "HERMES_INTERACTIVE": "1",
            "PYTHONPATH": self.env["HERMES_PYTHONPATH"],
            "PYTHONUNBUFFERED": "1",
        })
        for key in ("HERMES_MODEL", "HERMES_BASE_URL", "HERMES_API_KEY"):
            if self.env[key]:
                child_env[key] = self.env[key]
        try:
            self.process = subprocess.Popen(
                [self.env["HERMES_PYTHON"], self.env["HERMES_WORKER"]],
                cwd=self.env["HERMES_ROOT"],
                env=child_env,
                stdin=subprocess.PIPE,
                stdout=log_file,
                stderr=log_file,
                pass_fds=(child_fd,),
            )
        except Exception:
            parent_socket.close()
            child_socket.close()
            log_file.close()
            raise
        child_socket.close()
        log_file.close()
        self.ipc_socket = parent_socket
        self.reader = parent_socket.makefile("rb", buffering=0)
        self.ipc_writer = parent_socket.makefile("wb", buffering=0)
        self.writer = self.process.stdin
        log("worker started pid=%d" % self.process.pid)

    def _stop(self, force=False):
        process = self.process
        self.process = None
        self.writer = None
        reader, self.reader = self.reader, None
        ipc_writer, self.ipc_writer = self.ipc_writer, None
        ipc_socket, self.ipc_socket = self.ipc_socket, None
        if process is not None and process.poll() is None:
            try:
                if force:
                    process.kill()
                else:
                    process.terminate()
                process.wait(timeout=2)
            except (OSError, subprocess.TimeoutExpired):
                try:
                    process.kill()
                    process.wait(timeout=2)
                except (OSError, subprocess.TimeoutExpired):
                    pass
        if reader is not None:
            reader.close()
        if ipc_writer is not None:
            ipc_writer.close()
        if ipc_socket is not None:
            ipc_socket.close()
        if process is not None and process.stdin is not None:
            try:
                process.stdin.close()
            except OSError:
                pass

    def request(self, kind, extra, on_delta, on_approval=None):
        with self.lock:
            if self.process is None or self.process.poll() is not None:
                self._stop(force=True)
                self._spawn()
            request_id = str(self.next_id)
            self.next_id += 1
            try:
                write_frame(self.writer, {"v": 1, "type": kind, "id": request_id, **extra})
            except OSError:
                self._stop(force=True)
                raise
            while True:
                try:
                    frame = read_frame(self.reader)
                except (OSError, EOFError, ValueError, json.JSONDecodeError):
                    self._stop(force=True)
                    raise
                if frame is None:
                    self._stop(force=True)
                    raise EOFError("worker closed IPC")
                frame_id = frame.get("id", "") if isinstance(frame, dict) else ""
                frame_type = frame.get("type", "") if isinstance(frame, dict) else ""
                if not frame_id and frame_type == "ready":
                    continue
                if frame_id != request_id:
                    continue
                if frame_type in ("delta", "reasoning"):
                    on_delta(frame)
                    continue
                if frame_type == "approval_request":
                    try:
                        choice = on_approval(frame) if on_approval else "deny"
                    except Exception:
                        log("approval request could not reach the desktop client")
                        choice = "deny"
                    write_frame(self.ipc_writer, {
                        "v": 1,
                        "type": "approval_result",
                        "id": request_id,
                        "approval_id": frame.get("approval_id", ""),
                        "choice": choice if choice in ("once", "deny", "timeout") else "deny",
                    })
                    continue
                if frame_type == "error":
                    raise RuntimeError(frame.get("error", "worker error"))
                return frame

    def shutdown(self):
        with self.lock:
            if self.process is not None and self.process.poll() is None:
                try:
                    request_id = str(self.next_id)
                    self.next_id += 1
                    write_frame(self.writer, {"v": 1, "type": "shutdown", "id": request_id})
                    deadline = time.monotonic() + 2
                    while time.monotonic() < deadline:
                        ready, _, _ = select.select(
                            [self.ipc_socket], [], [], max(0, deadline - time.monotonic())
                        )
                        if not ready:
                            break
                        frame = read_frame(self.reader)
                        if frame is None or (
                            isinstance(frame, dict) and frame.get("id") == request_id
                        ):
                            break
                except (OSError, EOFError, ValueError, json.JSONDecodeError):
                    pass
            self._stop(force=False)

    def kill(self):
        with self.lock:
            self._stop(force=True)


def bridge_env():
    home = os.path.expanduser("~")
    config = app_config(home)
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    defaults = {
        "HERMES_PYTHON": find_python(home),
        "HERMES_WORKER": str(Path(home) / "shell/services/hermes_worker.py"),
        "HERMES_ROOT": str(Path(home) / ".hermes/hermes-agent"),
        "HERMES_PYTHONPATH": default_pythonpath(home),
        "HERMES_WORKER_LOG": str(Path(home) / ".local/state/caelestia/hermes-worker.log"),
        "HERMES_MODEL": config["model"],
        "HERMES_BASE_URL": config["base_url"],
        "HERMES_API_KEY": config["api_key"],
        "HERMES_SOCKET": str(Path(runtime_dir) / "hermes-bridge.sock"),
    }
    return {key: os.environ.get(key, default) for key, default in defaults.items()}


class Bridge:
    def __init__(self, env):
        self.worker = Worker(env)
        self._approval_lock = threading.Lock()
        self._pending_approvals = {}

    def request_approval(self, frame, request_id, stream):
        approval_id = frame.get("approval_id") or ""
        if not approval_id:
            return "deny"
        pending = {"event": threading.Event(), "choice": "timeout"}
        with self._approval_lock:
            self._pending_approvals[approval_id] = pending
        try:
            write_line(stream, {
                "type": "approval_request",
                "id": request_id,
                "approval_id": approval_id,
                "command": frame.get("command", ""),
                "description": frame.get("description", ""),
                "title": frame.get("title", "Run this command?"),
                "allow_permanent": False,
            })
            timeout = frame.get("timeout_seconds", 300)
            try:
                timeout = max(1, float(timeout))
            except (TypeError, ValueError):
                timeout = 300
            pending["event"].wait(timeout)
            return pending["choice"]
        finally:
            with self._approval_lock:
                self._pending_approvals.pop(approval_id, None)

    def resolve_approval(self, request):
        approval_id = request.get("approval_id") or ""
        choice = request.get("choice")
        if choice not in ("once", "deny"):
            choice = "deny"
        with self._approval_lock:
            pending = self._pending_approvals.get(approval_id)
            if pending is None:
                return False
            pending["choice"] = choice
            pending["event"].set()
            return True

    def dispatch(self, request, stream):
        request_id = request.get("id")
        kind = request.get("type", "")
        try:
            if kind == "ping":
                result = self.worker.request("ping", {}, lambda _frame: None)
            elif kind == "approval_result":
                result = {
                    "type": "approval_result_ack",
                    "resolved": self.resolve_approval(request),
                }
            elif kind == "chat":
                extra = {
                    "conversation_id": request.get("conversation_id") or "default",
                    "message": request.get("message") or "",
                    "model": request.get("model") or "",
                }
                for key in ("system_message", "history"):
                    if key in request:
                        extra[key] = request[key]
                deltas = []

                def on_delta(frame):
                    frame_type = frame.get("type", "delta")
                    delta = frame.get("text", "")
                    if isinstance(delta, str) and frame_type == "delta":
                        deltas.append(delta)
                    write_line(stream, {"type": frame_type, "id": request_id, "text": delta})

                result = self.worker.request(
                    "chat",
                    extra,
                    on_delta,
                    lambda frame: self.request_approval(frame, request_id, stream),
                )
                result["deltas"] = deltas
            elif kind == "reset":
                result = self.worker.request(
                    "reset", {"conversation_id": request.get("conversation_id") or "default"},
                    lambda _frame: None,
                )
            elif kind == "shutdown":
                self.worker.shutdown()
                result = {"type": "shutdown_ack"}
            elif kind == "kill":
                self.worker.kill()
                result = {"type": "killed"}
            else:
                raise ValueError("unknown type: %s" % kind)
            result["ok"] = True
            result["id"] = request_id
            write_line(stream, result)
        except Exception as error:
            write_line(stream, {"ok": False, "id": request_id, "error": str(error)})

    def close(self):
        self.worker.shutdown()


class LockedClient:
    """Serialize newline JSON writes from chat and approval-response handlers."""

    def __init__(self, client):
        self.client = client
        self.write_lock = threading.Lock()

    def sendall(self, data):
        with self.write_lock:
            self.client.sendall(data)


def handle_client(bridge, client):
    reader = client.makefile("rb")
    writer = LockedClient(client)
    try:
        while True:
            line = reader.readline(MAX_FRAME + 1)
            if not line:
                return
            if len(line) > MAX_FRAME:
                write_line(writer, {"ok": False, "error": "request line too large"})
                return
            if not line.strip():
                continue
            try:
                request = json.loads(line.decode("utf-8"))
                if not isinstance(request, dict):
                    raise ValueError("request must be a JSON object")
            except (UnicodeDecodeError, json.JSONDecodeError, ValueError) as error:
                write_line(writer, {"ok": False, "error": str(error)})
                continue
            if request.get("type") == "chat":
                threading.Thread(
                    target=bridge.dispatch,
                    args=(request, writer),
                    daemon=True,
                ).start()
            else:
                bridge.dispatch(request, writer)
    except (BrokenPipeError, ConnectionResetError, OSError):
        pass
    finally:
        reader.close()
        client.close()


def serve(bridge, path):
    socket_path = Path(path)
    socket_path.parent.mkdir(parents=True, exist_ok=True)
    probe = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        probe.connect(str(socket_path))
        log("another bridge already owns %s" % socket_path)
        return
    except OSError:
        pass
    finally:
        probe.close()
    if socket_path.exists():
        socket_path.unlink()

    listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    listener.bind(str(socket_path))
    listener.listen()
    log("listening on %s" % socket_path)
    try:
        while True:
            client, _ = listener.accept()
            threading.Thread(target=handle_client, args=(bridge, client), daemon=True).start()
    finally:
        listener.close()
        try:
            socket_path.unlink()
        except FileNotFoundError:
            pass


def main():
    env = bridge_env()
    args = sys.argv[1:]
    if args and args[0] == "--socket":
        path = args[1] if len(args) > 1 else env["HERMES_SOCKET"]
    else:
        path = env["HERMES_SOCKET"]
    bridge = Bridge(env)

    def stop(_signum, _frame):
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    try:
        serve(bridge, path)
    finally:
        bridge.close()


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception:
        log(traceback.format_exc())
        sys.exit(1)
