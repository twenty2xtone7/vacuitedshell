"""Slice 2 (TDD): Smooth video wallpaper switching while preserving 100% eye candy."""
from __future__ import annotations

import re
import sys
import tempfile
from pathlib import Path

from qs_harness import SHELL_V2, run_qml


def main() -> int:
    # 1. Eye-candy + decoder-release contract in Wallpaper.qml
    wall_src = (SHELL_V2 / "modules/background/Wallpaper.qml").read_text(encoding="utf-8")
    if "maskAnim" not in wall_src or "MaterialShape" not in wall_src:
        print("FAIL [eye-candy]: Wallpaper.qml lost MaterialShape animated transitions!")
        return 1
    m = re.search(r"Visual\s*\{[^}]*unloadDelay:\s*(\d+)", wall_src, re.S)
    if not m or int(m.group(1)) > 2000:
        found = m.group(1) if m else "missing"
        print(f"FAIL [decoder]: Wallpaper.qml Visual.unloadDelay is {found} (expected <= 2000)")
        return 1

    # 2. WallpaperList.qml keeps previewTimer enabled with >=200ms debounce for video items
    wl_src = (SHELL_V2 / "modules/launcher/WallpaperList.qml").read_text(encoding="utf-8")
    if "WallpaperBridge.preview(path)" not in wl_src:
        print("FAIL [eye-candy]: WallpaperList.qml removed live desktop preview!")
        return 1
    if "WallpaperBridge.isVideo" not in wl_src or "200" not in wl_src:
        print("FAIL [debounce]: WallpaperList.qml does not use >=200ms preview debounce for videos")
        return 1

    # 3. Behavioral seam: WallpaperBridge deduplicates identical preview() calls & uses commit() fast-path
    with tempfile.TemporaryDirectory(prefix="vacuited-state-") as state_dir, tempfile.TemporaryDirectory(prefix="vacuited-wall-") as wall_dir:
        w = Path(wall_dir) / "sample.mp4"
        w.write_bytes(b"fake")
        qml = f"""
import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.services

ShellRoot {{
    id: root
    Component.onCompleted: {{
        const animDefault = WallpaperBridge.enableAnimation === true;
        const n0 = WallpaperBridge.selectNonce;
        WallpaperBridge.preview("{w}");
        const n1 = WallpaperBridge.selectNonce;
        WallpaperBridge.preview("{w}");
        const n2 = WallpaperBridge.selectNonce;
        const dedupOk = (n1 === n0 + 1) && (n2 === n1);
        if (!animDefault)
            console.log("TEST_FAIL: enableAnimation default is not true");
        else if (!dedupOk)
            console.log("TEST_FAIL: preview dedup failed n0=" + n0 + " n1=" + n1 + " n2=" + n2);
        else {{
            WallpaperBridge.setWallpaper("{w}", true);
            const fastOk = WallpaperBridge._lastCommitUsedFastPath === true;
            if (!fastOk)
                console.log("TEST_FAIL: commit fast-path not used");
            else
                console.log("TEST_PASS: animDefault=true dedup=true fastPath=true");
        }}
        WallpaperBridge.stopPreview();
        Qt.quit();
    }}
}}
"""
        rc, out = run_qml(qml, timeout=8, extra_env={"XDG_STATE_HOME": state_dir})
        print(out.strip())
        if "TEST_PASS:" not in out:
            print(f"FAIL [runtime] (rc={rc}): expected TEST_PASS")
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
