#!/usr/bin/env python3
"""Worker protocol tests with a stubbed run_agent — no model, no network.

Run: python3 services/tests/test_hermes_worker.py
"""

# pyright: reportOptionalMemberAccess=false, reportOptionalSubscript=false

import json
import os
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

    class AIAgent:
        def __init__(self, **kwargs):
            self.kwargs = kwargs
            self.history = []

        def run_conversation(self, user_message, system_message=None,
                             conversation_history=None, stream_callback=None):
            if "SLEEP" in user_message:
                time.sleep(30)
            for chunk in ("al", "pha"):
                if stream_callback:
                    stream_callback(chunk)
            history = list(conversation_history or [])
            history.append({"role": "user", "content": user_message})
            history.append({"role": "assistant", "content": "alpha"})
            return {"final_response": "alpha", "messages": history}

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
            if proc.poll() is None:
                proc.kill()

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
            if proc.poll() is None:
                proc.kill()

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
            if proc.poll() is None:
                proc.kill()


if __name__ == "__main__":
    unittest.main(verbosity=2)
