"""Slice 1 (TDD): Wallpaper Engine discovery & selection in >wallpaper launcher."""
from __future__ import annotations

import json
import sys
import tempfile
from pathlib import Path

from qs_harness import SHELL_V2, run_qml


def main() -> int:
    # 1. Static seam: WallpaperItem must prefer getThumbnailPath (not raw getVisualPath)
    wi_src = (SHELL_V2 / "modules/launcher/items/WallpaperItem.qml").read_text(encoding="utf-8")
    if "WallpaperBridge.getThumbnailPath(" not in wi_src:
        print("FAIL [static]: WallpaperItem.qml does not use WallpaperBridge.getThumbnailPath()")
        return 1

    # 2. Behavioral seam: WallpaperBridge discovers WE workshop items, exposes tab, searches titles, resolves preview
    with tempfile.TemporaryDirectory(prefix="vacuited-we-fixture-") as ws_dir, tempfile.TemporaryDirectory(prefix="vacuited-state-") as state_dir:
        ws = Path(ws_dir)
        state = Path(state_dir) / "caelestia" / "wallpaper"
        state.mkdir(parents=True)
        (state / "wallpaper-engine.json").write_text(json.dumps({"workshopDir": str(ws)}))
        w1 = ws / "111111"
        w2 = ws / "222222"
        w1.mkdir()
        w2.mkdir()
        (w1 / "preview.png").write_bytes(b"\x89PNG\r\n\x1a\n")
        (w1 / "project.json").write_text(json.dumps({"title": "Cyber Void", "preview": "preview.png", "type": "scene"}))
        (w2 / "preview.jpg").write_bytes(b"\xff\xd8\xff\xe0")
        (w2 / "project.json").write_text(json.dumps({"title": "Acheron Space", "preview": "preview.jpg", "type": "video"}))

        qml = f"""
import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

ShellRoot {{
    id: root
    property int ticks: 0

    Timer {{
        interval: 200
        repeat: true
        running: true
        onTriggered: {{
            root.ticks++;
            const cats = WallpaperBridge.categories || [];
            const we = WallpaperBridge.grouped["Wallpaper Engine"] || [];
            const hasCat = cats.includes("Wallpaper Engine");
            if (hasCat && we.length >= 2 && we.some(e => e.path.includes("{ws}"))) {{
                const thumb = WallpaperBridge.getThumbnailPath("{w1}/project.json");
                const thumbOk = thumb.endsWith("preview.png") && !thumb.endsWith("project.json");
                let searchOk = false;
                if (typeof WallpaperBridge.searchWe === "function") {{
                    const hits = WallpaperBridge.searchWe("Cyber") || [];
                    searchOk = hits.length === 1 && hits[0].path.includes("111111");
                    if (!searchOk)
                        console.log("TEST_FAIL: searchWe('Cyber') hits=" + hits.length + " first=" + (hits[0]?.path || "none") + " we0=" + we[0].path);
                }} else {{
                    console.log("TEST_FAIL: WallpaperBridge.searchWe missing");
                }}
                if (!thumbOk)
                    console.log("TEST_FAIL: bad thumb=" + thumb);
                if (thumbOk && searchOk)
                    console.log("TEST_PASS: we_count=" + we.length + " thumb=" + thumb);
                Qt.quit();
            }} else if (root.ticks >= 20) {{
                console.log("TEST_FAIL: hasCat=" + hasCat + " we_count=" + we.length + " we0=" + (we[0]?.path || "none") + " cats=" + JSON.stringify(cats));
                Qt.quit();
            }}
        }}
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
