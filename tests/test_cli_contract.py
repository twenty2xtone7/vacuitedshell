"""Slice 3 (TDD): v2 CLI command contract across shell-v2 QML."""
from __future__ import annotations

import re
import subprocess
import sys

from qs_harness import SHELL_V2, run_qml

FORBIDDEN = [
    r'"emoji",\s*"-p"',
    r"caelestia\s+emoji\s+-p\b",
    r"caelestia\s+shell\s+-d\b",
    r"caelestia\s+shell\s+-k\b",
    r"caelestia\s+shell\s+-r\b",
    r'"shell",\s*"lock",\s*"lock"',
    r'"wallpaper",\s*"-f"',
    r'"wallpaper",\s*"-r"',
    r"caelestia\s+scheme\s+set\s+-v\b",
]


def main() -> int:
    # 1. Static scan for forbidden v1 CLI flags across all QML
    bad = []
    subcmds: set[str] = set()
    for p in sorted(SHELL_V2.rglob("*.qml")):
        rel = str(p.relative_to(SHELL_V2))
        if rel.startswith("build/") or rel.startswith("tests/"):
            continue
        txt = p.read_text(encoding="utf-8")
        for pat in FORBIDDEN:
            for m in re.finditer(pat, txt):
                line = txt.count("\n", 0, m.start()) + 1
                bad.append(f"{rel}:{line}: {m.group(0)}")
        for m in re.finditer(r'\["caelestia",\s*"([a-z-]+)"', txt):
            subcmds.add(m.group(1))

    if bad:
        print("FAIL [v1-cli]: forbidden v1 CLI invocations found:")
        for b in bad:
            print("  " + b)
        return 1

    # 2. Validate every discovered subcommand against the live caelestia CLI
    for sub in sorted(subcmds):
        r = subprocess.run(["caelestia", sub, "-h"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if r.returncode != 0:
            print(f"FAIL [cli-help]: 'caelestia {sub} -h' exited {r.returncode}: {r.stdout.strip()}")
            return 1

    # 3. Behavioral seam: Emojis singleton loads >100 emojis via live `caelestia emoji list`
    qml = """
import QtQuick
import Quickshell
import qs.modules.launcher.services

ShellRoot {
    id: root
    property int ticks: 0

    Component.onCompleted: Emojis.reload()

    Timer {
        interval: 200
        repeat: true
        running: true
        onTriggered: {
            root.ticks++;
            if (Emojis._loaded) {
                const ok = Emojis.items.length > 100 && Emojis.items[0].char && Emojis.items[0].name;
                if (ok)
                    console.log("TEST_PASS: emojis=" + Emojis.items.length);
                else
                    console.log("TEST_FAIL: emojis=" + Emojis.items.length);
                Qt.quit();
            } else if (root.ticks >= 20) {
                console.log("TEST_FAIL: Emojis._loaded stayed false");
                Qt.quit();
            }
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=8)
    print(out.strip())
    if "TEST_PASS:" not in out:
        print(f"FAIL [emojis] (rc={rc}): expected TEST_PASS")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
