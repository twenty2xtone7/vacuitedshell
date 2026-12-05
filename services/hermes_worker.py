#!/usr/bin/env python3
"""Persistent Hermes worker. One request at a time. One AIAgent per conversation.

IPC is a framed JSON stream on HERMES_IPC_FD (default 3). stdout/stderr stay logs.
Official page documents chat() and run_conversation() only. This checkout also
accepts stream_callback on both; deltas are emitted when that callback fires.
The Python bridge supervises this worker and exposes the shell's Unix socket API.
"""

import base64
import binascii
import json
import os
import sys
import threading
import time
import traceback
import uuid

_ipc_fd = int(os.environ.get("HERMES_IPC_FD", "3"))
_control_fd = int(os.environ.get("HERMES_CONTROL_FD", "-1"))
_write_lock = threading.Lock()
_agent_lock = threading.Lock()
_approval_request_lock = threading.Lock()
_agents = {}  # conversation_id -> (AIAgent, messages, model)
TURN_TIMEOUT = float(os.environ.get("HERMES_TURN_TIMEOUT", "240"))
MODEL = os.environ.get("HERMES_MODEL", "")
BASE_URL = os.environ.get("HERMES_BASE_URL", "")
API_KEY = os.environ.get("HERMES_API_KEY", "")
_active_request_id = ""
_last_request_id = ""
_active_watchdog = None
_watchdog_lock = threading.Lock()
_current_agent = None
_turn_lock = threading.Lock()
_tool_calls = {}
_tool_lock = threading.Lock()


def _raw_write(obj):
    data = (json.dumps(obj, ensure_ascii=False) + "\n").encode("utf-8")
    header = f"{len(data):08x}\n".encode("ascii")
    frame = memoryview(header + data)
    with _write_lock:
        while frame:
            written = os.write(_ipc_fd, frame)
            if written == 0:
                raise BrokenPipeError("worker IPC closed")
            frame = frame[written:]


def emit(msg_type, req_id, **fields):
    payload = {"v": 1, "type": msg_type, "id": req_id}
    payload.update(fields)
    _raw_write(payload)


def _status_emit(text):
    """Forward a memory-provider status line to the shell as a chat notice.

    Retain runs on a background thread after the turn returns, so the request
    id is taken from the last turn when no turn is in flight.
    """
    req_id = _active_request_id or _last_request_id
    if text and req_id:
        emit("status", req_id, text=text)


def log(text):
    sys.stderr.write(text.rstrip() + "\n")
    sys.stderr.flush()


def _preview(value, limit=600):
    if isinstance(value, str):
        text = value
    else:
        try:
            text = json.dumps(value, ensure_ascii=False)
        except (TypeError, ValueError):
            text = str(value)
    text = text.replace("\n", " ").strip()
    return text[:limit] + ("…" if len(text) > limit else "")


def _tool_start(call_id, name, args):
    req_id = _active_request_id or _last_request_id
    if not req_id:
        return
    with _tool_lock:
        _tool_calls[str(call_id)] = (time.monotonic(), str(name or ""), _preview(args))
    emit("tool_start", req_id, call_id=str(call_id), name=str(name or ""), args=_preview(args))


def _tool_end(call_id, name, args, result):
    req_id = _active_request_id or _last_request_id
    if not req_id:
        return
    key = str(call_id)
    with _tool_lock:
        started, _name, arg_preview = _tool_calls.pop(key, (None, str(name or ""), _preview(args)))
    elapsed = int((time.monotonic() - started) * 1000) if started is not None else 0
    ok = True
    detail = _preview(result, 1200)
    if isinstance(result, dict):
        ok = not result.get("error")
        if result.get("error"):
            detail = _preview(result.get("error"), 1200)
    elif isinstance(result, str):
        head = result.strip()[:120].lower()
        ok = not (head.startswith("error") or head.startswith("traceback"))
    emit(
        "tool_end",
        req_id,
        call_id=key,
        name=str(name or ""),
        args=arg_preview,
        result=detail,
        ok=bool(ok),
        duration_ms=elapsed,
    )


def _control_loop():
    """Accept cancel/steer while a turn is running.

    The IPC reader is busy inside handle() during a turn, so control frames get
    their own pipe and thread. Both agent methods are documented as safe to
    call from another thread.
    """
    if _control_fd < 0:
        return
    stream = os.fdopen(_control_fd, "rb", buffering=0)
    while True:
        try:
            line = stream.readline()
        except OSError:
            return
        if not line:
            return
        if not line.strip():
            continue
        try:
            request = json.loads(line.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            continue
        kind = request.get("type")
        with _turn_lock:
            agent = _current_agent
        try:
            if agent is None:
                log("control %s ignored: no active turn" % kind)
            elif kind == "cancel":
                hard = getattr(agent, "hard_interrupt", None)
                if callable(hard):
                    hard(request.get("message") or "Stopped by user")
                else:
                    agent.interrupt(request.get("message") or "Stopped by user")
                log("control cancel accepted")
            elif kind == "steer":
                text = request.get("text") or ""
                accepted = agent.steer(text) if text.strip() else False
                log("control steer accepted=%s" % bool(accepted))
            else:
                log("control unknown type: %s" % kind)
        except Exception:
            log("control %s failed: %s" % (kind, traceback.format_exc()))


_AIAgent = None


def _preload():
    """Import Hermes before the first frame is read.

    `import run_agent` re-execs this process once (venv_sync marks the child with
    sys._hermes_relaunched). If that happens after a request was consumed, the
    child starts with an empty pipe and the turn is lost, so warm it up first.
    """
    global _AIAgent
    try:
        from run_agent import AIAgent

        _AIAgent = AIAgent
    except Exception:
        log(traceback.format_exc())


def _fd_read_exact(size):
    data = bytearray()
    while len(data) < size:
        chunk = os.read(_ipc_fd, size - len(data))
        if not chunk:
            raise EOFError("desktop bridge closed tool IPC")
        data.extend(chunk)
    return bytes(data)


def _read_approval_result(approval_id):
    while True:
        header = _fd_read_exact(9)
        if (header[8:9] != b"\n"
                or any(c not in b"0123456789abcdefABCDEF" for c in header[:8])):
            raise ValueError("bad tool response frame header")
        length = int(header[:8], 16)
        if length < 2 or length > 8 * 1024 * 1024:
            raise ValueError("tool response frame length out of range")
        response = json.loads(_fd_read_exact(length).decode("utf-8"))
        if (isinstance(response, dict) and response.get("type") == "approval_result"
                and response.get("approval_id") == approval_id):
            choice = response.get("choice")
            return choice if choice in ("once", "deny", "timeout") else "deny"


def _approval_callback(command, description, **kwargs):
    """Bridge Hermes's native command approval prompt to Quickshell's Allow/Deny card."""
    approval_id = uuid.uuid4().hex
    try:
        from tools.approval_context import _get_approval_timeout
        timeout_seconds = _get_approval_timeout()
    except Exception:
        timeout_seconds = 300

    with _approval_request_lock:
        _pause_turn_watchdog()
        try:
            emit(
                "approval_request",
                _active_request_id,
                approval_id=approval_id,
                tool_name=kwargs.get("tool_name") or "",
                command=command,
                description=description,
                title=kwargs.get("title") or "Run this command?",
                timeout_seconds=timeout_seconds,
                allow_permanent=False,
            )
            return _read_approval_result(approval_id)
        except Exception as exc:
            log("desktop command approval failed: %s" % exc)
            return "deny"
        finally:
            _resume_turn_watchdog()


def _pause_turn_watchdog():
    with _watchdog_lock:
        if _active_watchdog is not None and _active_watchdog["timer"] is not None:
            _active_watchdog["timer"].cancel()
            _active_watchdog["timer"] = None
            _active_watchdog["paused"] = True


def _resume_turn_watchdog():
    with _watchdog_lock:
        state = _active_watchdog
        if state is None or not state["paused"]:
            return
        timer = threading.Timer(
            TURN_TIMEOUT,
            _abort_turn,
            args=(state["req_id"], state["conversation_id"]),
        )
        timer.daemon = True
        state["timer"] = timer
        state["paused"] = False
        timer.start()


def _start_turn_watchdog(req_id, conversation_id):
    global _active_watchdog
    state = {"req_id": req_id, "conversation_id": conversation_id, "timer": None, "paused": False}
    timer = threading.Timer(TURN_TIMEOUT, _abort_turn, args=(req_id, conversation_id))
    timer.daemon = True
    state["timer"] = timer
    with _watchdog_lock:
        _active_watchdog = state
        timer.start()
    return state


def _stop_turn_watchdog(state):
    global _active_watchdog
    with _watchdog_lock:
        if _active_watchdog is state:
            _active_watchdog = None
        timer = state.get("timer")
        state["timer"] = None
        if timer is not None:
            timer.cancel()


def _agent_for(conversation_id, model):
    # Official constraint: never share one AIAgent across concurrent calls.
    # The worker is single-flight, and each conversation gets its own instance.
    with _agent_lock:
        wanted = model or MODEL or ""
        slot = _agents.get(conversation_id)
        if slot is not None and slot[0] is not None and slot[2] == wanted:
            return slot
        kept = []
        if slot is not None:
            # AIAgent binds its model at construction, so a new selection needs a
            # new agent. The transcript survives the swap.
            kept = slot[1] or []
            log("model changed conv=%s %s -> %s" % (conversation_id, slot[2], wanted))
            _agents.pop(conversation_id, None)
            if slot[0] is not None and hasattr(slot[0], "close"):
                try:
                    slot[0].close()
                except Exception:
                    log(traceback.format_exc())
        log("pid=%d importing run_agent" % os.getpid())
        if _AIAgent is None:
            _preload()
        AIAgent = _AIAgent
        if AIAgent is None:
            raise RuntimeError("run_agent import failed; see worker log")
        log("imported run_agent")

        kwargs = {
            "model": wanted,
            "quiet_mode": True,
            # Keep Hermes's memory stack on: the hindsight provider registers
            # hindsight_recall/reflect/retain as native tools.
            "skip_memory": False,
            "skip_context_files": True,
            "max_iterations": 16,
            # None = Hermes's full toolset, resolved from its own registry.
            "enabled_toolsets": None,
            # Live tool activity for the chat's execution cards.
            "tool_start_callback": _tool_start,
            "tool_complete_callback": _tool_end,
        }
        # Only override the provider when the app supplies one. Otherwise the
        # agent resolves it from the Hermes config, which stays the source of truth.
        if BASE_URL:
            kwargs["base_url"] = BASE_URL
        if API_KEY:
            kwargs["api_key"] = API_KEY
        agent = AIAgent(**kwargs)
        # Providers only get a status channel when Hermes thinks it is the CLI,
        # so hand the hindsight provider ours directly.
        manager = getattr(agent, "_memory_manager", None)
        for provider in (getattr(manager, "providers", None) or []):
            if hasattr(provider, "_status_callback"):
                provider._status_callback = _status_emit
        log("constructed agent")
        _agents[conversation_id] = (agent, kept, wanted)
        return _agents[conversation_id]


def _stored_reasoning(messages):
    """Reasoning Hermes kept on the reply when the provider sent no stream."""
    for message in reversed(messages or []):
        if not isinstance(message, dict) or message.get("role") != "assistant":
            continue
        for key in ("reasoning_content", "reasoning", "thinking"):
            value = message.get(key)
            if isinstance(value, str) and value.strip():
                return value
        return ""
    return ""


def _close_conversation(conversation_id):
    with _agent_lock:
        slot = _agents.pop(conversation_id, None)
    if slot and slot[0] is not None and hasattr(slot[0], "close"):
        try:
            slot[0].close()
        except Exception:
            log(traceback.format_exc())


def _abort_turn(req_id, conversation_id):
    try:
        emit(
            "error",
            req_id,
            error="turn timed out after %ds (conversation %s)" % (int(TURN_TIMEOUT), conversation_id),
        )
    finally:
        sys.stderr.write("hermes_worker: turn timeout, exiting\n")
        sys.stderr.flush()
        os._exit(70)


def handle(req):
    req_id = req.get("id") or ""
    kind = req.get("type")
    if kind == "ping":
        emit("pong", req_id)
        return
    if kind == "shutdown":
        emit("shutdown_ack", req_id)
        raise SystemExit(0)
    if kind == "reset":
        _close_conversation(req.get("conversation_id") or "default")
        emit("reset_ok", req_id)
        return
    if kind != "chat":
        emit("error", req_id, error="unknown type: %s" % kind)
        return

    conversation_id = req.get("conversation_id") or "default"
    user_message = req.get("message") or ""
    model = req.get("model") or ""
    system_message = req.get("system_message")
    history = req.get("history")
    log("turn start conv=%s chars=%d" % (conversation_id, len(user_message)))
    image_data_url = req.get("image_data_url")
    if image_data_url is not None and image_data_url != "":
        error = "image_data_url must be a base64 PNG, JPEG, WebP, or GIF data URL"
        if not isinstance(image_data_url, str):
            raise ValueError(error)
        header, _, payload = image_data_url.partition(",")
        if header not in ("data:image/png;base64", "data:image/jpeg;base64",
                          "data:image/webp;base64", "data:image/gif;base64") or not payload:
            raise ValueError(error)
        try:
            base64.b64decode(payload, validate=True)
        except (binascii.Error, ValueError):
            raise ValueError(error) from None
        # run_conversation accepts OpenAI-style content parts, not an images kwarg.
        user_message = [
            {"type": "text", "text": user_message},
            {"type": "image_url", "image_url": {"url": image_data_url}},
        ]

    agent, stored, _ = _agent_for(conversation_id, model)
    log("agent ready conv=%s" % conversation_id)
    conversation_history = history if isinstance(history, list) else stored

    def on_delta(text):
        if text:
            emit("delta", req_id, text=text)

    streamed_reasoning = []

    def on_reasoning(text):
        if text:
            streamed_reasoning.append(text)
            emit("reasoning", req_id, text=text)

    # Hermes has no request timeout of its own. A dead upstream would hang the
    # turn forever, so the worker bounds it and exits; the Python bridge respawns.
    global _active_request_id, _last_request_id, _current_agent
    _active_request_id = req_id
    _last_request_id = req_id
    watchdog = _start_turn_watchdog(req_id, conversation_id)
    set_approval_callback = None
    turn_started = time.monotonic()
    try:
        from tools.terminal_tool import set_approval_callback

        set_approval_callback(_approval_callback)
    except Exception:
        log("no Hermes approval callback available: %s" % traceback.format_exc())
        set_approval_callback = None
    agent.reasoning_callback = on_reasoning
    with _turn_lock:
        _current_agent = agent
    try:
        result = agent.run_conversation(
            user_message=user_message,
            system_message=system_message,
            conversation_history=conversation_history,
            stream_callback=on_delta,
        )
    finally:
        with _turn_lock:
            _current_agent = None
        agent.reasoning_callback = None
        if set_approval_callback is not None:
            set_approval_callback(None)
        _active_request_id = ""
        _stop_turn_watchdog(watchdog)
    log("turn done conv=%s" % conversation_id)
    messages = result.get("messages") if isinstance(result, dict) else None
    if not isinstance(messages, list):
        messages = list(conversation_history) + [
            {"role": "user", "content": user_message},
            {"role": "assistant", "content": (result or {}).get("final_response", "")},
        ]
    final = ""
    if isinstance(result, dict):
        final = result.get("final_response") or ""
    if not streamed_reasoning:
        late = _stored_reasoning(messages)
        if late:
            emit("reasoning", req_id, text=late)
    with _agent_lock:
        current = _agents.get(conversation_id)
        if current is not None and current[0] is agent:
            _agents[conversation_id] = (agent, messages, current[2])
    emit("done", req_id, text=final, messages=messages,
         elapsed_ms=int((time.monotonic() - turn_started) * 1000))


def read_exact(stream, n):
    buf = bytearray()
    while len(buf) < n:
        chunk = stream.read(n - len(buf))
        if not chunk:
            return None
        buf += chunk
    return bytes(buf)


def serve(stream):
    emit("ready", "", pid=os.getpid())
    while True:
        header = read_exact(stream, 9)
        if header is None:
            return
        if len(header) != 9 or header[8:9] != b"\n":
            emit("error", "", error="bad frame header")
            return
        try:
            length = int(header[:8].decode("ascii"), 16)
        except ValueError:
            emit("error", "", error="bad frame length")
            return
        if length < 2 or length > 8 * 1024 * 1024:
            emit("error", "", error="frame length out of range")
            return
        body = read_exact(stream, length)
        if body is None:
            return
        try:
            req = json.loads(body.decode("utf-8"))
        except json.JSONDecodeError as exc:
            emit("error", "", error="bad json: %s" % exc)
            continue
        try:
            handle(req)
        except SystemExit:
            raise
        except Exception as exc:
            log(traceback.format_exc())
            emit("error", req.get("id") or "", error="%s: %s" % (type(exc).__name__, exc))


def main():
    _preload()
    if _control_fd >= 0:
        threading.Thread(target=_control_loop, daemon=True).start()
    serve(sys.stdin.buffer)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception:
        log(traceback.format_exc())
        sys.exit(1)
