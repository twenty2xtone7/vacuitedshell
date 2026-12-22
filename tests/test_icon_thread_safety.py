"""Regression test for QIconLoader / KIconLoader GUI-thread safety on image://icon/ URLs."""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SHELL_DIR = Path(__file__).resolve().parent.parent
LINK_DIRS = ("assets", "components", "daemons", "modules", "services", "utils")


def _strip_comments_and_strings(text: str) -> str:
    """Replace comments and string contents with spaces/newlines to keep offsets intact."""
    out: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if ch == "/" and nxt == "/":
            out.append("  ")
            i += 2
            while i < n and text[i] != "\n":
                out.append(" ")
                i += 1
        elif ch == "/" and nxt == "*":
            out.append("  ")
            i += 2
            while i < n:
                if text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    out.append("  ")
                    i += 2
                    break
                out.append("\n" if text[i] == "\n" else " ")
                i += 1
        elif ch in ('"', "'"):
            quote = ch
            out.append(ch)
            i += 1
            while i < n:
                c = text[i]
                if c == "\\" and i + 1 < n:
                    out.append("  ")
                    i += 2
                    continue
                if c == quote:
                    out.append(c)
                    i += 1
                    break
                out.append("\n" if c == "\n" else " ")
                i += 1
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def _iter_direct_block_bodies(sanitized: str, type_names: tuple[str, ...]):
    """Yield (type_name, start_line, direct_body_text) for matching QML object blocks."""
    pattern = re.compile(r"(?<![A-Za-z0-9_.])(" + "|".join(type_names) + r")\s*\{")
    for match in pattern.finditer(sanitized):
        type_name = match.group(1)
        brace_open = match.end() - 1
        depth = 0
        i = brace_open
        direct_chars: list[str] = []
        n = len(sanitized)
        while i < n:
            ch = sanitized[i]
            if ch == "{":
                depth += 1
                if depth > 1:
                    direct_chars.append(" ")
                i += 1
                continue
            if ch == "}":
                depth -= 1
                if depth == 0:
                    break
                direct_chars.append(" ")
                i += 1
                continue
            if depth == 1:
                direct_chars.append(ch)
            elif ch == "\n":
                direct_chars.append("\n")
            i += 1
        start_line = sanitized.count("\n", 0, match.start()) + 1
        yield type_name, start_line, "".join(direct_chars)


def test_static_guard(scan_dirs: tuple[str, ...] = ("components", "modules")) -> None:
    violations: list[str] = []

    for rel_dir in scan_dirs:
        root = SHELL_DIR / rel_dir
        if not root.exists():
            continue
        for qml_file in sorted(root.rglob("*.qml")):
            raw = qml_file.read_text(encoding="utf-8")
            sanitized = _strip_comments_and_strings(raw)
            rel_path = qml_file.relative_to(SHELL_DIR)

            for type_name, start_line, direct_body in _iter_direct_block_bodies(
                sanitized, ("IconImage", "ColouredIcon")
            ):
                async_match = re.search(r"\basynchronous\s*:\s*true\b", direct_body)
                if async_match:
                    offset_lines = direct_body.count("\n", 0, async_match.start())
                    violations.append(
                        f"{rel_path}:{start_line + offset_lines}: {type_name} sets asynchronous: true"
                    )

    if "components" in scan_dirs:
        fade_path = SHELL_DIR / "components/widgets/FadeImage.qml"
        fade_raw = fade_path.read_text(encoding="utf-8")
        fade_sanitized = _strip_comments_and_strings(fade_raw)
        if re.search(r"\basynchronous\s*:\s*true\b", fade_sanitized):
            violations.append(
                "components/widgets/FadeImage.qml: unconditional asynchronous: true (must guard image://icon/)"
            )
        if 'startsWith("image://icon/")' not in fade_raw:
            violations.append(
                'components/widgets/FadeImage.qml: missing startsWith("image://icon/") guard on asynchronous'
            )

        fc_path = SHELL_DIR / "components/filedialog/FolderContents.qml"
        fc_raw = fc_path.read_text(encoding="utf-8")
        fc_sanitized = _strip_comments_and_strings(fc_raw)
        if "IconImage" not in fc_sanitized or "asynchronous: false" not in fc_sanitized:
            violations.append(
                "components/filedialog/FolderContents.qml: must use IconImage with asynchronous: false for non-media entries"
            )

    assert not violations, "Icon thread-safety static guard failed:\n  " + "\n  ".join(violations)


def _run_live_stress_iteration(iteration: int, timeout: int = 25) -> None:
    qml_source = r"""
import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Multimedia
import qs.components.effects
import qs.components.widgets

ShellRoot {
    id: root

    readonly property var iconNames: [
        "firefox",
        "chromium",
        "code",
        "kitty",
        "alacritty",
        "nautilus",
        "dolphin",
        "inode-directory",
        "folder",
        "folder-home",
        "folder-documents",
        "folder-downloads",
        "folder-music",
        "folder-pictures",
        "folder-videos",
        "application-x-zerosize",
        "text-plain",
        "image-png",
        "audio-volume-high",
        "audio-volume-muted",
        "network-wireless",
        "battery-full",
        "preferences-system",
        "system-shutdown",
        "edit-copy",
        "document-save",
        "nonexistent-icon-alpha",
        "nonexistent-icon-beta",
        "nonexistent-icon-gamma",
        "nonexistent-icon-delta"
    ]

    property int wave: 0
    readonly property int maxWaves: 5
    property var currentIcons: []
    property bool fadeInitPassed: false
    property bool fadeSwapPassed: false

    function iconUrl(name: string, w: int): string {
        if (name.startsWith("nonexistent-"))
            return "image://icon/" + name + "-w" + w;
        const resolved = Quickshell.iconPath(name, true);
        return resolved !== "" ? resolved : ("image://icon/" + name);
    }

    function advanceWave(): void {
        if (wave >= maxWaves) {
            fadeSwapPassed = (
                String(fadeSwapProbe.source).startsWith("image://icon/")
                && fadeSwapProbe.asynchronous === false
            );
            const ok = fadeInitPassed && fadeSwapPassed;
            console.log(
                "ICON_STRESS_DONE waves=" + wave
                + " fadeInitPassed=" + fadeInitPassed
                + " fadeSwapPassed=" + fadeSwapPassed
                + " fadeChecksPassed=" + ok
            );
            Qt.callLater(() => Qt.quit());
            return;
        }
        const batch = [];
        for (let i = 0; i < iconNames.length; i++) {
            const name = iconNames[(i + wave * 3) % iconNames.length];
            batch.push({
                name: name,
                url: iconUrl(name, wave)
            });
        }
        currentIcons = batch;
        wave += 1;
        waveTimer.restart();
    }

    FadeImage {
        id: fadeIconProbe
        width: 32
        height: 32
        source: "image://icon/firefox"
    }

    FadeImage {
        id: fadePhotoProbe
        width: 32
        height: 32
        source: "file:///tmp/nonexistent-photo-probe.png"
    }

    FadeImage {
        id: fadeSwapProbe
        width: 32
        height: 32
        source: "file:///tmp/nonexistent-photo-probe.png"
    }

    // Offscreen-friendly tiny transparent window so layer effects and VisualAnalyser run.
    FloatingWindow {
        visible: true
        implicitWidth: 64
        implicitHeight: 64
        color: "transparent"

        Grid {
            anchors.fill: parent
            columns: 6

            Repeater {
                model: root.currentIcons

                delegate: Item {
                    id: cell
                    required property var modelData
                    width: 10
                    height: 10

                    IconImage {
                        anchors.fill: parent
                        asynchronous: false
                        source: cell.modelData.url
                    }

                    ColouredIcon {
                        anchors.fill: parent
                        colour: "#ff88aa"
                        source: cell.modelData.url
                    }

                    FadeImage {
                        anchors.fill: parent
                        source: cell.modelData.url
                    }

                    VisualAnalyser {
                        source: cell.modelData.url
                    }
                }
            }
        }
    }

    Timer {
        id: waveTimer
        interval: 250
        repeat: false
        onTriggered: root.advanceWave()
    }

    Component.onCompleted: {
        const iconIsSync = fadeIconProbe.asynchronous === false;
        const photoIsAsync = fadePhotoProbe.asynchronous === true;
        fadeInitPassed = iconIsSync && photoIsAsync;
        console.log("FADE_ASYNC_CHECK iconIsSync=" + iconIsSync + " photoIsAsync=" + photoIsAsync);
        fadeSwapProbe.source = "image://icon/firefox";
        advanceWave();
    }
}
"""
    with (
        tempfile.TemporaryDirectory(prefix="vacuited-icon-cache-") as tmp_cache,
        tempfile.TemporaryDirectory(prefix="vacuited-icon-cfg-") as tmp_cfg,
        tempfile.TemporaryDirectory(prefix="vacuited-icon-qml-") as tmp_qml,
    ):
        cfg_dir = Path(tmp_cfg) / "caelestia"
        cfg_dir.mkdir(parents=True, exist_ok=True)
        (cfg_dir / "shell.json").write_text("{}\n", encoding="utf-8")

        qml_root = Path(tmp_qml)
        for name in LINK_DIRS:
            src = SHELL_DIR / name
            if src.exists():
                os.symlink(src, qml_root / name)
        test_qml = qml_root / "test_icon_stress.qml"
        test_qml.write_text(qml_source, encoding="utf-8")

        env = os.environ.copy()
        env["QT_QPA_PLATFORMTHEME"] = "qtengine"
        env["XDG_CACHE_HOME"] = tmp_cache
        env["XDG_CONFIG_HOME"] = tmp_cfg
        env.setdefault("QT_FFMPEG_DECODING_HW_DEVICE_TYPES", ",")
        env.setdefault("DISABLE_MANGOHUD", "1")

        proc = subprocess.run(
            ["qs", "-n", "-p", str(test_qml)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout,
            env=env,
        )
        out = proc.stdout
        assert proc.returncode == 0, (
            f"[iteration {iteration}] qs exited with {proc.returncode}:\n{out}"
        )
        assert "FADE_ASYNC_CHECK iconIsSync=true photoIsAsync=true" in out, (
            f"[iteration {iteration}] FadeImage async guard check failed:\n{out}"
        )
        assert "ICON_STRESS_DONE waves=5 fadeInitPassed=true fadeSwapPassed=true fadeChecksPassed=true" in out, (
            f"[iteration {iteration}] stress test did not complete cleanly:\n{out}"
        )


def test_live_headless_stress() -> None:
    for i in range(1, 4):
        _run_live_stress_iteration(i)


def main(argv: list[str]) -> int:
    if "--components-only" in argv:
        test_static_guard(scan_dirs=("components",))
        print("PASS: static guard (components/)")
        return 0
    if "--static-only" in argv:
        test_static_guard()
        print("PASS: static guard (components/, modules/)")
        return 0
    if "--live-only" in argv:
        test_live_headless_stress()
        print("PASS: live headless icon stress (3/3 iterations)")
        return 0

    test_static_guard()
    print("PASS: static guard (components/, modules/)")
    test_live_headless_stress()
    print("PASS: live headless icon stress (3/3 iterations)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
