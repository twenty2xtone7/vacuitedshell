"""Regression & feature tests for UI Scale, ScaledSizeTokens, Islands modes, hitboxes, inline Notch, and Nexus pages."""
from __future__ import annotations

import shutil
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from qs_harness import run_qml


def _run_isolated(qml: str, timeout: int = 20) -> tuple[int, str]:
    tmp_cfg = Path(tempfile.mkdtemp(prefix="vacuited-cfg-"))
    try:
        (tmp_cfg / "caelestia").mkdir(parents=True, exist_ok=True)
        # Seed a minimal clean shell.json with empty bar.entries.center so inline top-bar tests are deterministic
        (tmp_cfg / "caelestia" / "shell.json").write_text(
            '{"bar":{"entries":{"center":[],"start":[{"id":"logo","enabled":true},{"id":"workspaces","enabled":true}],"end":[{"id":"tray","enabled":true},{"id":"clock","enabled":true},{"id":"statusIcons","enabled":true}]}}}\n',
            encoding="utf-8",
        )
        return run_qml(qml, timeout=timeout, extra_env={"XDG_CONFIG_HOME": str(tmp_cfg)})
    finally:
        shutil.rmtree(tmp_cfg, ignore_errors=True)


BAD_PATTERNS = (
    "ERROR:",
    "Failed to load configuration",
    "TypeError:",
    "ReferenceError:",
    "Invalid property assignment",
    "Cannot assign",
    "Property value set multiple times",
    "Binding loop detected",
    "is not a type",
    "Unable to assign [undefined]",
    "WARN scene:",
)


def _assert_no_bad_logs(out: str, label: str) -> None:
    bad = [line for line in out.splitlines() if any(p in line for p in BAD_PATTERNS)]
    assert not bad, f"[{label}] unexpected QML errors/warnings:\n" + "\n".join(bad) + f"\n\nFull output:\n{out}"


def test_cpp_ui_scale_and_island_config() -> None:
    qml = r"""
import QtQuick
import Quickshell
import Caelestia.Config

ShellRoot {
    readonly property var scr: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

    Item {
        id: probe
        Config.screen: scr ? scr.name : ""

        Component.onCompleted: {
            const origScale = GlobalConfig.appearance.scale;
            const origFontScale = GlobalConfig.appearance.font.scale;
            const origPadScale = GlobalConfig.appearance.padding.scale;
            const origSpcScale = GlobalConfig.appearance.spacing.scale;
            const origRndScale = GlobalConfig.appearance.rounding.scale;

            GlobalConfig.appearance.scale = 1.0;
            GlobalConfig.appearance.font.scale = 1.0;
            GlobalConfig.appearance.padding.scale = 1.0;
            GlobalConfig.appearance.spacing.scale = 1.0;
            GlobalConfig.appearance.rounding.scale = 1.0;

            const rawBarW = TokenConfig.sizes.bar.innerWidth;
            const rawSidebarW = TokenConfig.sizes.sidebar.width;
            const baseBarW = probe.Tokens.sizes.bar.innerWidth;
            const baseSidebarW = probe.Tokens.sizes.sidebar.width;
            const basePadL = probe.Tokens.padding.large;
            const baseSpcL = probe.Tokens.spacing.large;
            const baseRndXL = probe.Tokens.rounding.extraLarge;
            const baseFontM = probe.Tokens.font.body.medium.pointSize;
            const baseSweep = probe.Tokens.sizes.dashboard.mediaProgressSweep;
            const baseLockRatio = probe.Tokens.sizes.lock.ratio;
            const baseNexusMult = probe.Tokens.sizes.nexus.heightMult;

            console.log("ISLAND_DEFAULTS=" + GlobalConfig.appearance.islandMode + "," + GlobalConfig.appearance.islandGap + "," + GlobalConfig.appearance.islandBarPadding + "," + GlobalConfig.appearance.islandWidgetGap);
            console.log("BASE_MATCH=" + (baseBarW === rawBarW && baseSidebarW === rawSidebarW));

            GlobalConfig.appearance.scale = 0.8;
            const smallBarW = probe.Tokens.sizes.bar.innerWidth;
            const smallSidebarW = probe.Tokens.sizes.sidebar.width;
            const smallPadL = probe.Tokens.padding.large;
            const smallSpcL = probe.Tokens.spacing.large;
            const smallRndXL = probe.Tokens.rounding.extraLarge;
            const smallFontM = probe.Tokens.font.body.medium.pointSize;

            console.log("SCALED_DOWN_SIZES=" + (smallBarW < baseBarW && smallSidebarW < baseSidebarW && TokenConfig.sizes.bar.innerWidth === rawBarW));
            console.log("SCALED_DOWN_TOKENS=" + (smallPadL < basePadL && smallSpcL < baseSpcL && smallRndXL < baseRndXL && smallFontM < baseFontM));
            console.log("RATIOS_PRESERVED=" + (probe.Tokens.sizes.dashboard.mediaProgressSweep === baseSweep && Math.abs(probe.Tokens.sizes.lock.ratio - baseLockRatio) < 0.0001 && Math.abs(probe.Tokens.sizes.nexus.heightMult - baseNexusMult) < 0.0001));

            GlobalConfig.appearance.scale = 1.25;
            const largeBarW = probe.Tokens.sizes.bar.innerWidth;
            console.log("SCALED_UP=" + (largeBarW > baseBarW));

            // Restore in-memory state (never save!)
            GlobalConfig.appearance.scale = origScale;
            GlobalConfig.appearance.font.scale = origFontScale;
            GlobalConfig.appearance.padding.scale = origPadScale;
            GlobalConfig.appearance.spacing.scale = origSpcScale;
            GlobalConfig.appearance.rounding.scale = origRndScale;

            Qt.callLater(() => Qt.quit());
        }
    }
}
"""
    rc, out = _run_isolated(qml, timeout=15)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "cpp_ui_scale_and_island_config")
    assert "BASE_MATCH=true" in out, out
    assert "SCALED_DOWN_SIZES=true" in out, out
    assert "SCALED_DOWN_TOKENS=true" in out, out
    assert "RATIOS_PRESERVED=true" in out, out
    assert "SCALED_UP=true" in out, out
    assert "ISLAND_DEFAULTS=" in out, out
    print("PASS: test_cpp_ui_scale_and_island_config")


def test_islands_modes_hitboxes_and_inline_notch() -> None:
    qml = r"""
import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.drawers as Drawers

ShellRoot {
    id: root

    readonly property var scr: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    property bool origIslands: GlobalConfig.appearance.islands
    property string origMode: GlobalConfig.appearance.islandMode
    property int origGap: GlobalConfig.appearance.islandGap
    property int origPad: GlobalConfig.appearance.islandBarPadding
    property string origPos: GlobalConfig.bar.position
    property bool origNotchEnabled: GlobalConfig.notch.enabled

    Drawers.ContentWindow {
        id: win
        screen: root.scr
    }

    property int step: 0

    Timer {
        interval: 260
        running: true
        repeat: true
        onTriggered: {
            if (root.step === 0) {
                // Classic mode check
                GlobalConfig.appearance.islands = false;
                GlobalConfig.bar.position = "left";
                GlobalConfig.notch.enabled = true;
            } else if (root.step === 1) {
                console.log("CLASSIC_BAR_PAD=" + win.bar.padding + ",TOP_MARGIN=" + win.bar.exclusiveZone);
                // Switch to Islands: sections, left
                GlobalConfig.appearance.islands = true;
                GlobalConfig.appearance.islandMode = "sections";
                GlobalConfig.appearance.islandGap = 8;
                GlobalConfig.appearance.islandBarPadding = 4;
                GlobalConfig.bar.position = "left";
            } else if (root.step === 2) {
                console.log("ISLAND_SLIM_PAD=" + (win.bar.padding === 4) + ",MASKS=" + win.barIslandMasks.length + ",INLINE_LEFT=" + win.notchInlineInTopBar);
                // Check hit-test inside first non-empty section mask vs empty center of vertical bar
                let hitFirst = false;
                for (let i = 0; i < win.barIslandMasks.length; i++) {
                    const m = win.barIslandMasks[i];
                    if (m.width > 0 && m.height > 0) {
                        hitFirst = win.pointInBarIsland(m.x + m.width / 2, m.y + m.height / 2);
                        break;
                    }
                }
                const hitEmptyMid = win.pointInBarIsland(win.bar.x + win.bar.contentWidth / 2, win.height / 2);
                console.log("SECTIONS_HIT=" + hitFirst + ",EMPTY_MID_MISS=" + (!hitEmptyMid));

                // Switch to widgets mode on left
                GlobalConfig.appearance.islandMode = "widgets";
            } else if (root.step === 3) {
                console.log("WIDGETS_MASKS_OK=" + (win.barIslandMasks.length >= 4));

                // Switch to top bar + sections mode -> verify dynamic inline notch
                GlobalConfig.bar.position = "top";
                GlobalConfig.appearance.islandMode = "sections";
            } else if (root.step === 4) {
                console.log("TOP_SECTIONS_INLINE_NOTCH=" + win.notchInlineInTopBar + ",INLINE_DASH=" + win.dashboardInlineInTopBar);
                const p = win.interactionWrapper.panels;
                const collapsedBaseY = p.notch.baseY;
                // Expand notch and ensure baseY does NOT jump upward
                p.notch.expanded = true;
                console.log("NOTCH_NO_JUMP=" + (Math.abs(p.notch.baseY - collapsedBaseY) < 0.01 && p.notch.minCollapsedHeight === win.bar.contentWidth && p.dashboard.baseY < 0));
                p.notch.expanded = false;

                // Switch to unified mode on top -> inline notch & inline dash must automatically disengage
                GlobalConfig.appearance.islandMode = "unified";
            } else if (root.step === 5) {
                console.log("TOP_UNIFIED_MASKS=" + win.barIslandMasks.length + ",INLINE_UNIFIED=" + win.notchInlineInTopBar + ",DASH_UNIFIED=" + win.dashboardInlineInTopBar);

                // Restore in-memory state
                GlobalConfig.appearance.islands = root.origIslands;
                GlobalConfig.appearance.islandMode = root.origMode;
                GlobalConfig.appearance.islandGap = root.origGap;
                GlobalConfig.appearance.islandBarPadding = root.origPad;
                GlobalConfig.bar.position = root.origPos;
                GlobalConfig.notch.enabled = root.origNotchEnabled;
                stop();
                Qt.callLater(() => Qt.quit());
            }
            root.step++;
        }
    }
}
"""
    rc, out = _run_isolated(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "islands_modes_hitboxes_and_inline_notch")
    assert "ISLAND_SLIM_PAD=true" in out, out
    assert "INLINE_LEFT=false" in out, out
    assert "SECTIONS_HIT=true" in out, out
    assert "WIDGETS_MASKS_OK=true" in out, out
    assert "TOP_SECTIONS_INLINE_NOTCH=true,INLINE_DASH=true" in out, out
    assert "NOTCH_NO_JUMP=true" in out, out
    assert "TOP_UNIFIED_MASKS=1,INLINE_UNIFIED=false,DASH_UNIFIED=false" in out, out
    print("PASS: test_islands_modes_hitboxes_and_inline_notch")


def test_notch_compact_vs_normal_distinct() -> None:
    qml = r"""
import QtQuick
import Quickshell
import qs.modules.notch as Notch

ShellRoot {
    FloatingWindow {
        visible: false
        implicitWidth: 600
        implicitHeight: 200
        Item {
            anchors.fill: parent
            Notch.Pill {
                id: normalPill
                showClock: false
                showMedia: true
                showFocus: false
                compact: false
            }
            Notch.Pill {
                id: compactPill
                showClock: false
                showMedia: true
                showFocus: false
                compact: true
            }
        }
    }
    Timer {
        interval: 120
        running: true
        onTriggered: {
            console.log("NOTCH_COMPACT_SMALLER=" + (compactPill.implicitHeight < normalPill.implicitHeight && compactPill.coverSize < normalPill.coverSize && compactPill.barCount === 5 && normalPill.barCount === 7 && compactPill.visWidth > compactPill.coverSize));
            Qt.callLater(() => Qt.quit());
        }
    }
}
"""
    rc, out = _run_isolated(qml, timeout=15)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "notch_compact_vs_normal_distinct")
    assert "NOTCH_COMPACT_SMALLER=true" in out, out
    print("PASS: test_notch_compact_vs_normal_distinct")


def test_nexus_scale_and_islands_pages() -> None:
    qml = r"""
import QtQuick
import Quickshell
import qs.modules.nexus
import qs.modules.nexus.pages as NexusPages
import qs.modules.nexus.pages.tokens as TokenPages

ShellRoot {
    readonly property var scr: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

    NexusState {
        id: nState
        screen: scr
        isWindow: true
    }

    FloatingWindow {
        visible: false
        implicitWidth: 900
        implicitHeight: 750

        Item {
            anchors.fill: parent

            NexusPages.WallpaperAndStyle {
                id: wallPage
                nState: nState
                width: 900
                height: 750
            }

            NexusPages.TokensPage {
                id: tokensPage
                nState: nState
                width: 900
                height: 750
            }

            TokenPages.FontSizesPage {
                id: fontPage
                nState: nState
                width: 900
                height: 750
            }

            TokenPages.RoundingSpacingPage {
                id: rndPage
                nState: nState
                width: 900
                height: 750
            }
        }
    }

    Timer {
        interval: 150
        running: true
        onTriggered: {
            function hasRowLabel(item, target) {
                if (!item) return false;
                if (item.label === target || item.text === target) return true;
                const kids = item.children || [];
                for (let i = 0; i < kids.length; i++) {
                    if (hasRowLabel(kids[i], target)) return true;
                }
                return false;
            }

            console.log("WALL_OK=" + (wallPage.width > 0 && wallPage.height > 0 && hasRowLabel(wallPage, "UI scale") && hasRowLabel(wallPage, "Island bar layout")));
            console.log("TOKENS_OK=" + (tokensPage.width > 0 && tokensPage.height > 0 && hasRowLabel(tokensPage, "UI scale") && hasRowLabel(tokensPage, "Bar thickness (inner width)")));
            console.log("FONT_OK=" + (fontPage.width > 0 && fontPage.height > 0 && hasRowLabel(fontPage, "Font scale") && hasRowLabel(fontPage, "Body Medium")));
            console.log("RND_OK=" + (rndPage.width > 0 && rndPage.height > 0 && hasRowLabel(rndPage, "Rounding scale") && hasRowLabel(rndPage, "Padding scale")));
            Qt.callLater(() => Qt.quit());
        }
    }
}
"""
    rc, out = _run_isolated(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "nexus_scale_and_islands_pages")
    assert "WALL_OK=true" in out, out
    assert "TOKENS_OK=true" in out, out
    assert "FONT_OK=true" in out, out
    assert "RND_OK=true" in out, out
    print("PASS: test_nexus_scale_and_islands_pages")


if __name__ == "__main__":
    test_cpp_ui_scale_and_island_config()
    test_islands_modes_hitboxes_and_inline_notch()
    test_notch_compact_vs_normal_distinct()
    test_nexus_scale_and_islands_pages()
    print("ALL SCALE & ISLANDS TESTS PASSED")
