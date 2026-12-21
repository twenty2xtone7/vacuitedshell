"""Shared Quickshell test harness using an isolated temp symlink farm."""
from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
from pathlib import Path

SHELL_V2 = Path("/home/retro/retroistickx/projects/vacuited/shell-v2")
LINK_DIRS = ("assets", "components", "daemons", "modules", "services", "utils")


def run_qml(qml_source: str, timeout: int = 10, extra_env: dict[str, str] | None = None) -> tuple[int, str]:
    tmp = Path(tempfile.mkdtemp(prefix="vacuited-qs-test-"))
    try:
        for name in LINK_DIRS:
            src = SHELL_V2 / name
            if src.exists():
                os.symlink(src, tmp / name)
        test_qml = tmp / "test.qml"
        test_qml.write_text(qml_source, encoding="utf-8")

        env = os.environ.copy()
        env.setdefault("QT_FFMPEG_DECODING_HW_DEVICE_TYPES", ",")
        env.setdefault("DISABLE_MANGOHUD", "1")
        if extra_env:
            env.update(extra_env)

        proc = subprocess.run(
            ["quickshell", "-n", "-p", str(test_qml)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout,
            env=env,
        )
        return proc.returncode, proc.stdout
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
        return 124, out
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
