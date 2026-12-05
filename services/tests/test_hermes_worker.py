#!/usr/bin/env python3
"""Worker protocol tests with a stubbed run_agent — no model, no network.

Run: python3 services/tests/test_hermes_worker.py
"""

# pyright: reportOptionalMemberAccess=false, reportOptionalSubscript=false

import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

WORKER = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "hermes_worker.py")

STUB = textwrap.dedent(
    """
    import os, time

    class _Provider:
        _status_callback = None

    class _MemoryManager:
        providers = [_Provider()]

    class AIAgent:
        def __init__(self, **kwargs):
            self.kwargs = kwargs
            self.history = []
            self._memory_manager = _MemoryManager()
            self._steered = []
            self._stopped = ""

        def steer(self, text):
            self._steered.append(text)
            return True

        def interrupt(self, message):
            self._stopped = message
            return True

        def hard_interrupt(self, message):
            self._stopped = message
            return True

        def run_conversation(self, user_message, system_message=None,
                             conversation_history=None, stream_callback=None):
            content = user_message
            image_count = 0
            if isinstance(content, list):
                image_count = sum(part.get("type") == "image_url" for part in content)
                user_message = "".join(part.get("text", "") for part in content
                                       if part.get("type") == "text")
            if "SLEEP" in user_message:
                time.sleep(30)
            if user_message.startswith("model-check"):
                answer = self.kwargs.get("model")
            elif user_message == "CONTROL":
                deadline = time.time() + 10
                while time.time() < deadline and not self._stopped and not self._steered:
                    time.sleep(0.02)
                answer = self._stopped or ("steered:" + ",".join(self._steered))
            elif user_message == "TOOLS":
                start = self.kwargs.get("tool_start_callback")
                end = self.kwargs.get("tool_complete_callback")
                start("c1", "terminal", {"command": "uname -a"})
                end("c1", "terminal", {"command": "uname -a"}, {"output": "Linux host"})
                answer = "alpha"
            elif user_message == "APPROVAL":
                from tools.terminal_tool import get_approval_callback
                callback = get_approval_callback()
                decision = callback("sudo systemctl restart demo", "service restart", title="Allow restart?")
                toolsets = self.kwargs.get("enabled_toolsets")
                answer = decision + "|" + ("all" if toolsets is None else ",".join(toolsets))
            elif user_message == "STATUS":
                self._memory_manager.providers[0]._status_callback("Hindsight — saving")
                answer = "alpha"
            elif user_message == "MEMORY-CHECK":
                answer = "skip_memory=" + str(self.kwargs.get("skip_memory"))
            elif user_message == "REASON":
                self.reasoning_callback("weighing ")
                self.reasoning_callback("options")
                answer = "alpha"
            elif user_message == "IMAGE-CHECK":
                answer = "images=" + str(image_count)
            else:
                answer = "alpha"
            for chunk in (answer[:2], answer[2:]):
                if stream_callback:
                    stream_callback(chunk)
            history = list(conversation_history or [])
            history.append({"role": "user", "content": content})
            history.append({"role": "assistant", "content": answer})
            return {"final_response": answer, "messages": history}

        def close(self):
            pass
    """
)


def frame(payload):
    body = json.dumps(payload).encode("utf-8")
    return b"%08x\n" % len(body) + body


def read_frame(stream):
    header = stream.read(9)
    if len(header) < 9:
        return None
    length = int(header[:8], 16)
    body = stream.read(length)
    return json.loads(body.decode("utf-8"))


class WorkerProtocol(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="hermes-worker-test-")
        os.makedirs(os.path.join(self.tmp, "stub"))
        with open(os.path.join(self.tmp, "stub", "run_agent.py"), "w") as fh:
            fh.write(STUB)
        tools_dir = os.path.join(self.tmp, "stub", "tools")
        os.makedirs(tools_dir)
        with open(os.path.join(tools_dir, "__init__.py"), "w") as fh:
            fh.write("")
        with open(os.path.join(tools_dir, "terminal_tool.py"), "w") as fh:
            fh.write(
                "_callback = None\n"
                "def set_approval_callback(callback):\n"
                "    global _callback\n"
                "    _callback = callback\n"
                "def get_approval_callback():\n"
                "    return _callback\n"
            )
    def start(self, timeout="60"):
        env = dict(os.environ)
        env.update(
            {
                "HERMES_IPC_FD": "1",
                "PYTHONPATH": os.path.join(self.tmp, "stub"),
                "HERMES_TURN_TIMEOUT": timeout,
            }
        )
        return subprocess.Popen(
            [sys.executable, WORKER],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            env=env,
        )

    def stop(self, proc):
        if proc.poll() is None:
            proc.kill()
        proc.wait()
        for stream in (proc.stdin, proc.stdout, proc.stderr):
            if stream is not None:
                stream.close()

    def start_duplex(self):
        proc, ipc, control = self.start_duplex_with_control()
        self.addCleanup(control.close)
        return proc, ipc

    def start_duplex_with_control(self):
        parent, child = socket.socketpair()
        control_parent, control_child = socket.socketpair()
        env = dict(os.environ)
        env.update({
            "HERMES_IPC_FD": str(child.fileno()),
            "HERMES_CONTROL_FD": str(control_child.fileno()),
            "PYTHONPATH": os.path.join(self.tmp, "stub"),
            "HERMES_TURN_TIMEOUT": "30",
        })
        proc = subprocess.Popen(
            [sys.executable, WORKER],
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            env=env,
            pass_fds=(child.fileno(), control_child.fileno()),
        )
        child.close()
        control_child.close()
        return proc, parent, control_parent

    def test_ping_chat_context_and_shutdown(self):
        proc = self.start()
        try:
            ready = read_frame(proc.stdout)
            self.assertEqual(ready["type"], "ready")

            proc.stdin.write(frame({"v": 1, "type": "ping", "id": "p"}))
            proc.stdin.flush()
            self.assertEqual(read_frame(proc.stdout)["type"], "pong")

            proc.stdin.write(frame({"v": 1, "type": "chat", "id": "1", "conversation_id": "c", "message": "hi"}))
            proc.stdin.flush()
            deltas = []
            while True:
                msg = read_frame(proc.stdout)
                if msg["type"] == "delta":
                    deltas.append(msg["text"])
                    continue
                break
            self.assertEqual(msg["type"], "done")
            self.assertEqual(msg["text"], "alpha")
            self.assertEqual("".join(deltas), "alpha")
            self.assertEqual(len(msg["messages"]), 2)

            proc.stdin.write(frame({"v": 1, "type": "chat", "id": "2", "conversation_id": "c", "message": "again"}))
            proc.stdin.flush()
            while True:
                msg = read_frame(proc.stdout)
                if msg["type"] != "delta":
                    break
            self.assertEqual(len(msg["messages"]), 4, "worker must keep per-conversation history")

            proc.stdin.write(frame({"v": 1, "type": "reset", "id": "3", "conversation_id": "c"}))
            proc.stdin.flush()
            self.assertEqual(read_frame(proc.stdout)["type"], "reset_ok")

            proc.stdin.write(frame({"v": 1, "type": "shutdown", "id": "4"}))
            proc.stdin.flush()
            self.assertEqual(read_frame(proc.stdout)["type"], "shutdown_ack")
            self.assertEqual(proc.wait(timeout=10), 0)
        finally:
            self.stop(proc)

    def test_image_data_url_becomes_native_multimodal_content(self):
        proc = self.start()
        try:
            self.assertEqual(read_frame(proc.stdout)["type"], "ready")
            previous = None
            for index, mime in enumerate(("png", "jpeg", "webp", "gif")):
                with self.subTest(mime=mime):
                    image = "data:image/" + mime + ";base64,aW1hZ2U="
                    proc.stdin.write(frame({
                        "type": "chat", "id": str(index), "conversation_id": "images",
                        "message": "IMAGE-CHECK", "image_data_url": image,
                    }))
                    proc.stdin.flush()
                    deltas = []
                    while True:
                        response = read_frame(proc.stdout)
                        if response["type"] != "delta":
                            break
                        deltas.append(response["text"])
                    self.assertEqual(response["type"], "done", response)
                    self.assertEqual("".join(deltas), "images=1")
                    content = [
                        {"type": "text", "text": "IMAGE-CHECK"},
                        {"type": "image_url", "image_url": {"url": image}},
                    ]
                    self.assertEqual(response["messages"][-2]["content"], content)
                    if previous is not None:
                        self.assertEqual(response["messages"][:-2], previous)
                    previous = response["messages"]
        finally:
            self.stop(proc)

    def test_invalid_image_data_url_is_rejected_before_agent_turn(self):
        proc = self.start()
        try:
            self.assertEqual(read_frame(proc.stdout)["type"], "ready")
            for image in (42, {"url": "secret"}, "https://example.test/a.png",
                          "data:text/html;base64,aGk=", "data:image/png;base64,%%%",
                          "data:image/png;base64,"):
                with self.subTest(image=image):
                    proc.stdin.write(frame({
                        "type": "chat", "id": "bad-image", "message": "IMAGE-CHECK",
                        "image_data_url": image,
                    }))
                    proc.stdin.flush()
                    while True:
                        response = read_frame(proc.stdout)
                        if response["type"] != "delta":
                            break
                    self.assertEqual(response["type"], "error", response)
                    self.assertIn("image_data_url", response["error"])
                    self.assertNotIn(str(image), response["error"])
        finally:
            self.stop(proc)

    def test_image_only_turn_and_empty_optional_attachment(self):
        proc = self.start()
        try:
            self.assertEqual(read_frame(proc.stdout)["type"], "ready")
            image = "data:image/png;base64,aW1hZ2U="
            for attachment in (image, None, ""):
                with self.subTest(attachment=attachment):
                    proc.stdin.write(frame({
                        "type": "chat", "id": "image-only", "message": "",
                        "image_data_url": attachment,
                    }))
                    proc.stdin.flush()
                    while True:
                        response = read_frame(proc.stdout)
                        if response["type"] != "delta":
                            break
                    self.assertEqual(response["type"], "done", response)
                    expected = [
                        {"type": "text", "text": ""},
                        {"type": "image_url", "image_url": {"url": image}},
                    ] if attachment else ""
                    self.assertEqual(response["messages"][-2]["content"], expected)
        finally:
            self.stop(proc)

    def test_turn_timeout_kills_worker(self):
        proc = self.start(timeout="1")
        try:
            read_frame(proc.stdout)
            proc.stdin.write(frame({"v": 1, "type": "chat", "id": "t", "conversation_id": "slow", "message": "SLEEP"}))
            proc.stdin.flush()
            started = time.time()
            msg = read_frame(proc.stdout)
            self.assertEqual(msg["type"], "error")
            self.assertIn("timed out", msg["error"])
            self.assertLess(time.time() - started, 20)
            self.assertEqual(proc.wait(timeout=15), 70, "watchdog exits non-zero so the bridge respawns")
        finally:
            self.stop(proc)

    def test_model_switch_rebuilds_agent_and_keeps_history(self):
        proc = self.start()
        try:
            read_frame(proc.stdout)
            proc.stdin.write(frame({"v": 1, "type": "chat", "id": "1", "conversation_id": "m", "message": "model-check first", "model": "vendor/alpha"}))
            proc.stdin.flush()
            while True:
                msg = read_frame(proc.stdout)
                if msg["type"] != "delta":
                    break
            self.assertEqual(msg["text"], "vendor/alpha")
            self.assertEqual(len(msg["messages"]), 2)

            proc.stdin.write(frame({"v": 1, "type": "chat", "id": "2", "conversation_id": "m", "message": "model-check second", "model": "vendor/beta"}))
            proc.stdin.flush()
            while True:
                msg = read_frame(proc.stdout)
                if msg["type"] != "delta":
                    break
            self.assertEqual(msg["type"], "done")
            self.assertEqual(msg["text"], "vendor/beta")
            self.assertEqual(len(msg["messages"]), 4, "model switch must keep the transcript")
        finally:
            self.stop(proc)

    def test_native_terminal_approval_uses_desktop_callback(self):
        proc, ipc = self.start_duplex()
        reader = ipc.makefile("rb")
        try:
            self.assertEqual(read_frame(reader)["type"], "ready")
            proc.stdin.write(frame({
                "v": 1, "type": "chat", "id": "approval", "conversation_id": "c",
                "message": "APPROVAL",
            }))
            proc.stdin.flush()
            request = read_frame(reader)
            self.assertEqual(request["type"], "approval_request")
            self.assertEqual(request["command"], "sudo systemctl restart demo")
            self.assertEqual(request["title"], "Allow restart?")

            ipc.sendall(frame({
                "v": 1, "type": "approval_result", "id": "approval",
                "approval_id": request["approval_id"], "choice": "once",
            }))
            while True:
                response = read_frame(reader)
                if response["type"] != "delta":
                    break
            self.assertEqual(response["type"], "done")
            self.assertEqual(response["text"], "once|all")
        finally:
            reader.close()
            ipc.close()
            self.stop(proc)

    def test_provider_status_reaches_the_shell(self):
        proc = self.start()
        try:
            self.assertEqual(read_frame(proc.stdout)["type"], "ready")
            proc.stdin.write(frame({
                "v": 1, "type": "chat", "id": "s", "conversation_id": "c",
                "message": "STATUS",
            }))
            proc.stdin.flush()
            first = read_frame(proc.stdout)
            self.assertEqual((first["type"], first["text"]), ("status", "Hindsight — saving"))
        finally:
            self.stop(proc)

    def test_memory_provider_stays_enabled(self):
        proc = self.start()
        try:
            self.assertEqual(read_frame(proc.stdout)["type"], "ready")
            proc.stdin.write(frame({
                "v": 1, "type": "chat", "id": "m", "conversation_id": "c",
                "message": "MEMORY-CHECK",
            }))
            proc.stdin.flush()
            while True:
                msg = read_frame(proc.stdout)
                if msg["type"] != "delta":
                    break
            self.assertEqual(msg["text"], "skip_memory=False")
        finally:
            self.stop(proc)

    def test_reasoning_streams_before_the_answer(self):
        proc = self.start()
        try:
            self.assertEqual(read_frame(proc.stdout)["type"], "ready")
            proc.stdin.write(frame({
                "v": 1, "type": "chat", "id": "r", "conversation_id": "c",
                "message": "REASON",
            }))
            proc.stdin.flush()
            first = read_frame(proc.stdout)
            self.assertEqual((first["type"], first["text"]), ("reasoning", "weighing "))
            self.assertEqual(read_frame(proc.stdout)["text"], "options")
        finally:
            self.stop(proc)

    def test_bad_frame_is_reported(self):
        proc = self.start()
        try:
            read_frame(proc.stdout)
            proc.stdin.write(b"zzzzzzzz\n{}")
            proc.stdin.flush()
            msg = read_frame(proc.stdout)
            self.assertEqual(msg["type"], "error")
            self.assertIn("bad frame length", msg["error"])
        finally:
            self.stop(proc)

    def _control_turn(self, control, payload):
        proc, ipc, control_sock = self.start_duplex_with_control()
        reader = ipc.makefile("rb")
        try:
            self.assertEqual(read_frame(reader)["type"], "ready")
            proc.stdin.write(frame({
                "v": 1, "type": "chat", "id": "ctl", "conversation_id": "c",
                "message": "CONTROL",
            }))
            proc.stdin.flush()
            time.sleep(0.5)
            control_sock.sendall(payload)
            while True:
                msg = read_frame(reader)
                if msg["type"] == "done":
                    return msg["text"]
        finally:
            reader.close()
            ipc.close()
            control_sock.close()
            self.stop(proc)

    def test_cancel_reaches_the_running_turn(self):
        text = self._control_turn(None, b'{"type": "cancel", "message": "stopped by test"}\n')
        self.assertEqual(text, "stopped by test")

    def test_steer_reaches_the_running_turn(self):
        text = self._control_turn(None, b'{"type": "steer", "text": "prefer rsync"}\n')
        self.assertEqual(text, "steered:prefer rsync")

    def test_tool_callbacks_stream_to_the_shell(self):
        proc = self.start()
        try:
            self.assertEqual(read_frame(proc.stdout)["type"], "ready")
            proc.stdin.write(frame({
                "v": 1, "type": "chat", "id": "tools", "conversation_id": "c",
                "message": "TOOLS",
            }))
            proc.stdin.flush()
            frames = []
            while True:
                msg = read_frame(proc.stdout)
                frames.append(msg)
                if msg["type"] == "done":
                    break
            started = next(f for f in frames if f["type"] == "tool_start")
            ended = next(f for f in frames if f["type"] == "tool_end")
            self.assertEqual(started["name"], "terminal")
            self.assertIn("uname -a", started["args"])
            self.assertEqual(ended["call_id"], "c1")
            self.assertTrue(ended["ok"])
            self.assertIn("Linux host", ended["result"])
        finally:
            self.stop(proc)


if __name__ == "__main__":
    unittest.main(verbosity=2)
