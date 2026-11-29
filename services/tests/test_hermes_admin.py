#!/usr/bin/env python3
"""Tests for the Hermes administration helper (services/hermes_admin.py).

Run: python3 services/tests/test_hermes_admin.py
"""

import glob
import json
import os
import pwd
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest
from pathlib import Path

ADMIN = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "hermes_admin.py")


def _ruamel_path():
    home = pwd.getpwuid(os.getuid()).pw_dir
    for path in glob.glob(os.path.join(home, ".hermes/installs/*/environments/*/venv/lib/*/site-packages")):
        if os.path.isdir(os.path.join(path, "ruamel")):
            return path
    return ""


RUAMEL = _ruamel_path()

CONFIG = textwrap.dedent(
    """\
    # leading comment must survive edits
    model:
      default: "provider/one"  # inline note
    mcp_servers:
      # keep me
      existing:
        command: /bin/true
    """
)


class AdminTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.hermes = self.home / ".hermes"
        (self.hermes / "memories").mkdir(parents=True)
        (self.hermes / "skills" / "demo-skill").mkdir(parents=True)
        (self.hermes / "skills" / "demo-skill" / "SKILL.md").write_text(
            "---\nname: demo-skill\ndescription: Does demo things.\n---\n\nBody.\n",
            encoding="utf-8",
        )
        (self.hermes / "memories" / "MEMORY.md").write_text("first\n§\nsecond\n", encoding="utf-8")
        (self.hermes / "memories" / "USER.md").write_text("", encoding="utf-8")
        (self.hermes / "config.yaml").write_text(CONFIG, encoding="utf-8")
        (self.hermes / "provider_models_cache.json").write_text(json.dumps({
            "custom:http://127.0.0.1:9/v1#abc": {"models": ["m1", "m2"]},
        }), encoding="utf-8")
        bin_dir = self.home / "bin"
        bin_dir.mkdir()
        fake = bin_dir / "hermes"
        fake.write_text("#!/bin/sh\necho fake-hermes \"$@\"\n", encoding="utf-8")
        fake.chmod(0o755)
        self.env = {
            "HOME": str(self.home),
            "HERMES_HOME": str(self.hermes),
            "PATH": str(bin_dir) + os.pathsep + os.environ.get("PATH", ""),
        }
        if RUAMEL:
            self.env["PYTHONPATH"] = RUAMEL

    def tearDown(self):
        self.tmp.cleanup()

    def call(self, **request):
        proc = subprocess.run(
            [sys.executable, ADMIN],
            input=json.dumps(request),
            capture_output=True,
            text=True,
            env={**os.environ, **self.env},
            timeout=60,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        return json.loads(proc.stdout.strip().splitlines()[-1])

    @unittest.skipUnless(RUAMEL, "ruamel.yaml is only installed in Hermes's Python")
    def test_skills_list_and_delete(self):
        result = self.call(cmd="skills.list")
        self.assertTrue(result["ok"])
        self.assertEqual([skill["name"] for skill in result["skills"]], ["demo-skill"])
        self.assertEqual(result["skills"][0]["description"], "Does demo things.")

        read = self.call(cmd="skills.read", path=result["skills"][0]["path"])
        self.assertIn("Body.", read["text"])

        removed = self.call(cmd="skills.delete", path=result["skills"][0]["path"])
        self.assertTrue(removed["ok"])
        self.assertFalse((self.hermes / "skills" / "demo-skill").exists())
        self.assertEqual(self.call(cmd="skills.list")["skills"], [])

    @unittest.skipUnless(RUAMEL, "ruamel.yaml is only installed in Hermes's Python")
    @unittest.skipUnless(RUAMEL, "ruamel.yaml is only installed in Hermes's Python")
    def test_skills_rows_carry_source_and_state(self):
        row = self.call(cmd="skills.list")["skills"][0]
        self.assertEqual(row["name"], "demo-skill")
        self.assertEqual(row["source"], "local")
        self.assertTrue(row["enabled"])
        self.assertEqual(row["category"], "")

    @unittest.skipUnless(RUAMEL, "ruamel.yaml is only installed in Hermes's Python")
    def test_mcp_legacy_disabled_key_wins_and_is_dropped(self):
        config = (self.hermes / "config.yaml").read_text(encoding="utf-8")
        config = config.replace("existing:\n    command: /bin/true",
                                "existing:\n    command: /bin/true\n    disabled: true")
        (self.hermes / "config.yaml").write_text(config, encoding="utf-8")
        row = {r["name"]: r for r in self.call(cmd="mcp.list")["servers"]}["existing"]
        self.assertFalse(row["enabled"])

        toggled = self.call(cmd="mcp.toggle", name="existing", enabled=True)
        self.assertTrue(toggled["server"]["enabled"])
        self.assertNotIn("disabled", (self.hermes / "config.yaml").read_text(encoding="utf-8"))

    def test_skills_cannot_escape_root(self):
        result = self.call(cmd="skills.delete", path=str(self.home))
        self.assertFalse(result["ok"])
        self.assertIn("outside", result["error"])

    @unittest.skipUnless(RUAMEL, "ruamel.yaml is only installed in Hermes's Python")
    def test_mcp_roundtrip_preserves_comments(self):
        added = self.call(cmd="mcp.add", name="demo", command="/bin/echo", args=["hi", "there"])
        self.assertTrue(added["ok"])
        config = (self.hermes / "config.yaml").read_text(encoding="utf-8")
        self.assertIn("# leading comment must survive edits", config)
        self.assertIn("# keep me", config)
        self.assertIn("# inline note", config)

        servers = {row["name"]: row for row in self.call(cmd="mcp.list")["servers"]}
        self.assertEqual(servers["demo"]["args"], ["hi", "there"])
        self.assertTrue(servers["demo"]["enabled"])

        toggled = self.call(cmd="mcp.toggle", name="demo", enabled=False)
        self.assertFalse(toggled["server"]["enabled"])
        self.assertFalse({r["name"]: r for r in self.call(cmd="mcp.list")["servers"]}["demo"]["enabled"])

        removed = self.call(cmd="mcp.remove", name="demo")
        self.assertTrue(removed["ok"])
        self.assertNotIn("demo", {r["name"] for r in self.call(cmd="mcp.list")["servers"]})

    def test_mcp_rejects_bad_names(self):
        self.assertFalse(self.call(cmd="mcp.add", name="../evil", command="/bin/true")["ok"])
        self.assertFalse(self.call(cmd="mcp.add", name="ok", command="")["ok"])

    def test_memory_entries(self):
        result = self.call(cmd="memory.read")
        self.assertTrue(result["ok"])
        memory = {row["file"]: row for row in result["files"]}["MEMORY.md"]
        self.assertEqual([entry["text"] for entry in memory["entries"]], ["first", "second"])

        self.call(cmd="memory.add", file="MEMORY.md", text="third")
        self.call(cmd="memory.delete", file="MEMORY.md", index=0)
        memory = {row["file"]: row for row in self.call(cmd="memory.read")["files"]}["MEMORY.md"]
        self.assertEqual([entry["text"] for entry in memory["entries"]], ["second", "third"])
        self.assertFalse(self.call(cmd="memory.delete", file="MEMORY.md", index=99)["ok"])

    @unittest.skipUnless(RUAMEL, "ruamel.yaml is only installed in Hermes's Python")
    def test_models_list_and_set(self):
        result = self.call(cmd="models.list")
        self.assertTrue(result["ok"])
        self.assertEqual(result["current"]["model"], "provider/one")
        self.assertEqual(result["providers"][0]["models"], ["m1", "m2"])

        # The fake hermes binary always succeeds; the helper reports the value.
        self.assertTrue(self.call(cmd="models.set", model="provider/two")["ok"])

    def test_extract_text_and_missing_file(self):
        doc = self.home / "note.md"
        doc.write_text("# Title\n\nHello.\n", encoding="utf-8")
        result = self.call(cmd="extract", path=str(doc))
        self.assertTrue(result["ok"])
        self.assertIn("Hello.", result["text"])
        self.assertFalse(result["truncated"])
        self.assertFalse(self.call(cmd="extract", path=str(self.home / "nope.txt"))["ok"])

    def test_tasks_lifecycle(self):
        started = self.call(cmd="tasks.start", prompt="say hi")
        self.assertTrue(started["ok"])
        task_id = started["task"]["id"]
        deadline = time.time() + 20
        running = True
        while time.time() < deadline:
            task = self.call(cmd="tasks.list")["tasks"][0]
            if not task["running"] and task["exitCode"] is not None:
                running = False
                break
            time.sleep(0.2)
        self.assertFalse(running, "task never finished")
        self.assertEqual(task["exitCode"], 0)
        self.assertIn("fake-hermes -z say hi", task["output"])

        stopped = self.call(cmd="tasks.stop", id=task_id)
        self.assertTrue(stopped["ok"])
        self.assertTrue(self.call(cmd="tasks.remove", id=task_id)["ok"])
        self.assertEqual(self.call(cmd="tasks.list")["tasks"], [])
        self.assertFalse(self.call(cmd="tasks.remove", id=task_id)["ok"])

    def test_unknown_command_and_empty_prompt(self):
        self.assertFalse(self.call(cmd="nope")["ok"])
        self.assertFalse(self.call(cmd="tasks.start", prompt="   ")["ok"])


if __name__ == "__main__":
    unittest.main()
