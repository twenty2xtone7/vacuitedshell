"""Slice B (TDD): Dropped imports, Emojis frequency persistence, and parse_keybinds v2 entries."""
from __future__ import annotations

import re
import sys
import tempfile
from pathlib import Path

from qs_harness import SHELL_V2, run_qml


def main() -> int:
    # 1. Static seam: zero missing qs.services imports
    service_singletons = sorted(p.stem for p in (SHELL_V2 / "services").glob("*.qml"))
    svc_rx = re.compile(r"(?<!\.)\b(" + "|".join(service_singletons) + r")\.")
    missing_svc = []
    for p in sorted(SHELL_V2.rglob("*.qml")):
        rel = str(p.relative_to(SHELL_V2))
        if rel.startswith(("build/", "plugin/", "tests/", "services/")):
            continue
        txt = p.read_text(encoding="utf-8")
        code = re.sub(r"//.*", "", txt)
        hits = sorted(set(m.group(1) for m in svc_rx.finditer(code)))
        if hits and not re.search(r'^\s*import\s+(qs\.services|"(\.\./)+services")', txt, re.M):
            missing_svc.append((rel, hits))

    if missing_svc:
        print("FAIL [missing qs.services]:")
        for r, h in missing_svc:
            print(f"  {r}: {h}")
        return 1

    # 2. Static seam: zero missing Caelestia.Services imports
    cs_rx = re.compile(r"(?<!\.)\b(Recorder|SessionManager)\.")
    missing_cs = []
    for p in sorted(SHELL_V2.rglob("*.qml")):
        rel = str(p.relative_to(SHELL_V2))
        if rel.startswith(("build/", "plugin/", "tests/")):
            continue
        txt = p.read_text(encoding="utf-8")
        code = re.sub(r"//.*", "", txt)
        hits = sorted(set(m.group(1) for m in cs_rx.finditer(code)))
        if hits and not re.search(r"^\s*import\s+Caelestia\.Services\b", txt, re.M):
            missing_cs.append((rel, hits))

    if missing_cs:
        print("FAIL [missing Caelestia.Services]:")
        for r, h in missing_cs:
            print(f"  {r}: {h}")
        return 1

    # 3. Static seam: parse_keybinds.lua has v2 command labels
    pk = (SHELL_V2 / "assets/scripts/parse_keybinds.lua").read_text(encoding="utf-8")
    required_labels = [
        "exec pkill fuzzel || caelestia clipboard pick",
        "exec pkill fuzzel || caelestia emoji pick",
        "exec caelestia record toggle",
        "exec caelestia screenshot region",
    ]
    missing_labels = [x for x in required_labels if x not in pk]
    if missing_labels:
        print(f"FAIL [parse_keybinds.lua]: missing v2 entries: {missing_labels}")
        return 1

    # 4. Behavioral seam: Emojis.recordUsage persists emoji-frequencies.json cleanly
    with tempfile.TemporaryDirectory(prefix="vacuited-cfg-") as cfg_dir:
        qml = """
import QtQuick
import Quickshell
import qs.modules.launcher.services

ShellRoot {
    Component.onCompleted: {
        Emojis.recordUsage("🔥");
        Emojis.loadFrequencies();
        const ok = (Emojis.frequencies["🔥"] || 0) >= 1;
        console.log(ok ? "TEST_PASS: emoji_freq_saved" : "TEST_FAIL: emoji_freq_missing");
        Qt.quit();
    }
}
"""
        rc, out = run_qml(qml, timeout=8, extra_env={"XDG_CONFIG_HOME": cfg_dir})
        print(out.strip())
        if "Cannot assign to non-existent property \"arguments\"" in out:
            print("FAIL [emojis]: broken Process.arguments error still present")
            return 1
        if "TEST_PASS:" not in out:
            print(f"FAIL [emojis] (rc={rc}): expected TEST_PASS")
            return 1
        freq_file = Path(cfg_dir) / "caelestia" / "emoji-frequencies.json"
        if not freq_file.is_file() or "🔥" not in freq_file.read_text(encoding="utf-8"):
            print(f"FAIL [emojis]: {freq_file} missing or invalid")
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
