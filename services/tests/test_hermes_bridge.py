#!/usr/bin/env python3
"""Socket bridge tests with a fake Hermes worker and no model or network."""

import json
import os
import socket
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

SERVICES = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRIDGE = os.path.join(SERVICES, "hermes_bridge.py")

FAKE_WORKER = textwrap.dedent(
    """
    import json, os, sys

    fd = int(os.environ["HERMES_IPC_FD"])
    history = {}

    def emit(value):
        body = (json.dumps(value) + "\\n").encode()
        os.write(fd, ("%08x\\n" % len(body)).encode() + body)

    def read_exact(count):
        data = b""
        while len(data) < count:
            chunk = sys.stdin.buffer.read(count - len(data))
            if not chunk:
                return None
            data += chunk
        return data

    def read_ipc_exact(count):
        data = b""
        while len(data) < count:
            chunk = os.read(fd, count - len(data))
            if not chunk:
                return None
            data += chunk
        return data

    print("fake worker stdout noise", flush=True)
    emit({"v": 1, "type": "ready", "id": "", "pid": os.getpid()})
    while True:
        header = read_exact(9)
        if not header:
            break
        req = json.loads(read_exact(int(header[:8], 16)))
        req_id = req.get("id") or ""
        kind = req.get("type")
        if kind == "ping":
            emit({"v": 1, "type": "pong", "id": req_id})
        elif kind == "shutdown":
            emit({"v": 1, "type": "shutdown_ack", "id": req_id})
            break
        elif kind == "reset":
            history.pop(req.get("conversation_id") or "default", None)
            emit({"v": 1, "type": "reset_ok", "id": req_id})
        elif kind == "chat":
            message = req.get("message") or ""
            if message == "CRASH":
                os._exit(70)
            if message == "APPROVAL":
                emit({"v": 1, "type": "approval_request", "id": req_id,
                      "approval_id": "approval-1", "command": "sudo systemctl restart demo",
                      "description": "service restart", "title": "Allow restart?",
                      "timeout_seconds": 10})
                header = read_ipc_exact(9)
                response = json.loads(read_ipc_exact(int(header[:8], 16)))
                assert response["type"] == "approval_result"
                assert response["approval_id"] == "approval-1"
                answer = "approval:" + response["choice"]
            else:
                if message == "REASON":
                    emit({"v": 1, "type": "reasoning", "id": req_id, "text": "pondering"})
                if message == "STATUS":
                    emit({"v": 1, "type": "status", "id": req_id, "text": "Hindsight — saving"})
                if message == "LATE":
                    emit({"v": 1, "type": "delta", "id": req_id, "text": "late"})
                    emit({"v": 1, "type": "done", "id": req_id, "text": "late", "messages": []})
                    emit({"v": 1, "type": "status", "id": req_id, "text": "Hindsight — saving"})
                    continue
                answer = "echo:" + message
            if message == "IMAGE-CHECK":
                answer = json.dumps({
                    "present": "image_data_url" in req,
                    "image_data_url": req.get("image_data_url"),
                })
            conv = req.get("conversation_id") or "default"
            emit({"v": 1, "type": "delta", "id": req_id, "text": answer})
            messages = list(history.get(conv) or req.get("history") or [])
            messages.extend([
                {"role": "user", "content": message},
                {"role": "assistant", "content": answer},
            ])
            history[conv] = messages
            emit({"v": 1, "type": "done", "id": req_id, "text": answer, "messages": messages})
        else:
            emit({"v": 1, "type": "error", "id": req_id, "error": "unknown"})
    """
)


class HermesBridge(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="hermes-bridge-test-")
        self.addCleanup(self.tmp.cleanup)
        self.home = self.tmp.name
        self.socket_path = os.path.join(self.home, "run", "bridge.sock")
        self.worker_path = os.path.join(self.home, "fake_worker.py")
        with open(self.worker_path, "w", encoding="utf-8") as worker:
            worker.write(FAKE_WORKER)
        env = dict(os.environ)
        env.update({
            "HOME": self.home,
            "XDG_RUNTIME_DIR": os.path.join(self.home, "run"),
            "HERMES_PYTHON": sys.executable,
            "HERMES_WORKER": self.worker_path,
            "HERMES_ROOT": self.home,
            "HERMES_PYTHONPATH": "",
            "HERMES_WORKER_LOG": os.path.join(self.home, "worker.log"),
        })
        self.process = subprocess.Popen(
            [sys.executable, BRIDGE, "--socket", self.socket_path],
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )
        assert self.process.stderr is not None
        self.addCleanup(self.process.stderr.close)
        self.addCleanup(self.stop_bridge)
        self.stream = self.connect()
        self.addCleanup(self.stream.close)
        self.reader = self.stream.makefile("rb")
        self.addCleanup(self.reader.close)

    def connect(self):
        for _ in range(100):
            if self.process.poll() is not None:
                self.fail("bridge exited before accepting connections")
            try:
                stream = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                stream.connect(self.socket_path)
                return stream
            except OSError:
                stream.close()
                time.sleep(0.03)
        self.fail("bridge did not create its socket")

    def stop_bridge(self):
        if self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(timeout=5)

    def send(self, request):
        self.stream.sendall((json.dumps(request) + "\n").encode())

    def receive(self):
        line = self.reader.readline()
        self.assertTrue(line, "bridge closed the socket without a response")
        return json.loads(line.decode())

    def exchange(self, request):
        self.send(request)
        deltas = []
        while True:
            response = self.receive()
            if response.get("type") == "delta":
                deltas.append(response.get("text", ""))
                continue
            return response, deltas

    def test_ping_streaming_context_reset_and_worker_log(self):
        pong, _ = self.exchange({"type": "ping", "id": "p"})
        self.assertEqual((pong["type"], pong["ok"], pong["id"]), ("pong", True, "p"))

        first, deltas = self.exchange({
            "type": "chat", "id": "1", "conversation_id": "c", "message": "one",
        })
        self.assertEqual(first["text"], "echo:one")
        self.assertEqual(deltas, ["echo:one"])
        self.assertEqual(len(first["messages"]), 2)

        second, _ = self.exchange({
            "type": "chat", "id": "2", "conversation_id": "c", "message": "two",
        })
        self.assertEqual(len(second["messages"]), 4)

        reset, _ = self.exchange({"type": "reset", "id": "r", "conversation_id": "c"})
        self.assertEqual(reset["type"], "reset_ok")
        after_reset, _ = self.exchange({
            "type": "chat", "id": "3", "conversation_id": "c", "message": "fresh",
        })
        self.assertEqual(len(after_reset["messages"]), 2)

        shutdown, _ = self.exchange({"type": "shutdown", "id": "s"})
        self.assertEqual(shutdown["type"], "shutdown_ack")
        restarted, _ = self.exchange({"type": "ping", "id": "after-shutdown"})
        self.assertEqual(restarted["type"], "pong")

        with open(os.path.join(self.home, "worker.log"), encoding="utf-8") as log:
            self.assertIn("fake worker stdout noise", log.read())

    def test_image_data_url_reaches_worker_unchanged(self):
        image = "data:image/png;base64,iVBORw0KGgo="
        response, _ = self.exchange({
            "type": "chat", "id": "image", "message": "IMAGE-CHECK",
            "image_data_url": image,
        })
        self.assertTrue(response.get("ok"), response)
        self.assertEqual(json.loads(response["text"]), {
            "present": True, "image_data_url": image,
        })

    def test_chat_without_image_does_not_add_attachment_field(self):
        response, _ = self.exchange({
            "type": "chat", "id": "text", "message": "IMAGE-CHECK",
        })
        self.assertEqual(json.loads(response["text"]), {
            "present": False, "image_data_url": None,
        })

    def test_real_worker_receives_image_through_bridge(self):
        sys.path.insert(0, SERVICES)
        import hermes_bridge

        stub = os.path.join(self.home, "stub")
        os.mkdir(stub)
        with open(os.path.join(stub, "run_agent.py"), "w", encoding="utf-8") as source:
            source.write(textwrap.dedent("""
                class AIAgent:
                    def __init__(self, **kwargs):
                        pass
                    def run_conversation(self, user_message, system_message=None,
                                         conversation_history=None, stream_callback=None):
                        stream_callback("attached")
                        return {"final_response": "attached", "messages": [
                            {"role": "user", "content": user_message},
                            {"role": "assistant", "content": "attached"},
                        ]}
            """))
        bridge = hermes_bridge.Bridge({
            "HERMES_PYTHON": sys.executable,
            "HERMES_WORKER": os.path.join(SERVICES, "hermes_worker.py"),
            "HERMES_ROOT": self.home, "HERMES_PYTHONPATH": stub,
            "HERMES_WORKER_LOG": os.path.join(self.home, "integration.log"),
            "HERMES_MODEL": "", "HERMES_BASE_URL": "", "HERMES_API_KEY": "",
        })
        self.addCleanup(bridge.worker.kill)
        image = "data:image/png;base64,aW1hZ2U="
        class Client:
            def __init__(self):
                self.frames = []
            def sendall(self, data):
                self.frames.append(json.loads(data))
        client = Client()
        bridge.dispatch({
            "type": "chat", "id": "integration-image", "message": "Describe this",
            "image_data_url": image,
        }, client)
        self.assertEqual([item["type"] for item in client.frames], ["delta", "done"])
        self.assertTrue(client.frames[-1]["ok"])
        self.assertEqual(client.frames[-1]["messages"][0]["content"], [
            {"type": "text", "text": "Describe this"},
            {"type": "image_url", "image_url": {"url": image}},
        ])

    def test_chat_survives_closed_launcher_log_pipe(self):
        assert self.process.stderr is not None
        self.process.stderr.close()
        self.stream.settimeout(5)
        response, deltas = self.exchange({
            "type": "chat", "id": "orphan-chat", "message": "hello",
        })
        self.assertTrue(response.get("ok"), response)
        self.assertEqual(response["text"], "echo:hello")
        self.assertEqual(deltas, ["echo:hello"])

    def test_reasoning_streams_as_its_own_frame(self):
        self.send({"type": "chat", "id": "reason-chat", "message": "REASON"})
        first = self.receive()
        self.assertEqual((first["type"], first["text"]), ("reasoning", "pondering"))
        self.assertEqual(self.receive()["type"], "delta")

    def test_status_frames_reach_the_client(self):
        self.send({"type": "chat", "id": "status-chat", "message": "STATUS"})
        first = self.receive()
        self.assertEqual((first["type"], first["text"]), ("status", "Hindsight — saving"))

    def test_status_after_done_still_reaches_the_client(self):
        self.send({"type": "chat", "id": "late-chat", "message": "LATE"})
        seen = {}
        for _ in range(10):
            response = self.receive()
            seen[response.get("type")] = response.get("text")
            if "done" in seen and "status" in seen:
                break
        self.assertEqual(seen.get("done"), "late")
        self.assertEqual(seen.get("status"), "Hindsight — saving")

    def test_worker_crash_is_reported_and_next_request_respawns_it(self):
        failed, _ = self.exchange({
            "type": "chat", "id": "bad", "conversation_id": "c", "message": "CRASH",
        })
        self.assertFalse(failed["ok"])
        self.assertIn("worker closed IPC", failed["error"])

        pong, _ = self.exchange({"type": "ping", "id": "after-crash"})
        self.assertEqual((pong["type"], pong["ok"]), ("pong", True))

    def test_approval_request_round_trip_on_same_socket(self):
        self.send({"type": "chat", "id": "approval-chat", "message": "APPROVAL"})
        approval = self.receive()
        self.assertEqual(approval["type"], "approval_request")
        self.assertEqual(approval["command"], "sudo systemctl restart demo")
        self.assertEqual(approval["title"], "Allow restart?")

        self.send({
            "type": "approval_result", "id": "approval-answer",
            "approval_id": approval["approval_id"], "choice": "once",
        })
        ack = self.receive()
        self.assertEqual(ack["type"], "approval_result_ack")
        self.assertTrue(ack["resolved"])

        frames = []
        while True:
            response = self.receive()
            frames.append(response)
            if response.get("type") == "done":
                break
        self.assertEqual([frame["type"] for frame in frames], ["delta", "done"])
        self.assertEqual(frames[-1]["text"], "approval:once")


class AdminEnvelope(unittest.TestCase):
    def test_nested_args_keep_an_arg_named_id(self):
        sys.path.insert(0, SERVICES)
        import hermes_bridge

        payload = hermes_bridge.admin_payload({"type": "admin", "id": "adm1",
                                               "cmd": "tasks.stop",
                                               "args": {"id": "task_9"}})
        self.assertEqual(payload, {"cmd": "tasks.stop", "id": "task_9"})
        flat = hermes_bridge.admin_payload({"type": "admin", "id": "adm1",
                                            "cmd": "mcp.list", "name": "x"})
        self.assertEqual(flat, {"cmd": "mcp.list", "name": "x"})


if __name__ == "__main__":
    unittest.main(verbosity=2)
