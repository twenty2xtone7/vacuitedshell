"""TDD regression tests for shell-v2 audit findings and workspace stutter."""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from qs_harness import SHELL_V2, run_qml


def _assert_no_bad_logs(output: str, ctx: str) -> None:
    bad_markers = (
        "TypeError:",
        "ReferenceError:",
        "Cannot assign to read-only property",
        "Detected function \"onLightChanged\"",
        "Detected function \"onVariantChanged\"",
        "No such method",
        "::dismiss()",
    )
    hits = [line for line in output.splitlines() if any(m in line for m in bad_markers)]
    assert not hits, f"{ctx} produced bad QML warnings:\n" + "\n".join(hits)


def test_slice1_bar_notifications_and_dnd() -> None:
    qml = r"""
import QtQuick
import Quickshell
import Caelestia.State
import qs.services
import qs.modules.bar.components.status as Status
import qs.modules.bar.popouts as BarPopouts

ShellRoot {
    BarPopouts.PopoutState { id: pState }
    FloatingWindow {
        visible: false
        width: 400
        height: 400
        Item {
            id: host
            anchors.fill: parent
            Status.NotificationsStatus {
                id: statusIcon
                colour: "white"
            }
            BarPopouts.Notifications {
                id: popout
                popouts: pState
            }
        }
    }
    Timer {
        interval: 80
        running: true
        onTriggered: {
            const orig = PersistentState.doNotDisturb;
            const hasSetDnd = (typeof Notifs.setDnd === "function");
            console.log("HAS_SET_DND=" + hasSetDnd);
            if (hasSetDnd) {
                Notifs.setDnd(true);
                console.log("DND_TRUE=" + (Notifs.dnd === true && PersistentState.doNotDisturb === true));
                Notifs.setDnd(false);
                console.log("DND_FALSE=" + (Notifs.dnd === false && PersistentState.doNotDisturb === false));
                Notifs.setDnd(orig);
            }
            console.log("ICON_TEXT=" + statusIcon.text);
            console.log("POPOUT_OK=" + (popout !== null));
            Qt.quit();
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice1_bar_notifications")
    assert "HAS_SET_DND=true" in out, out
    assert "DND_TRUE=true" in out, out
    assert "DND_FALSE=true" in out, out
    assert "POPOUT_OK=true" in out, out
    print("PASS: test_slice1_bar_notifications_and_dnd")


def test_slice2_bar_github_popout() -> None:
    qml = r"""
import QtQuick
import Quickshell
import qs.modules.bar.popouts as BarPopouts

ShellRoot {
    BarPopouts.PopoutState { id: pState }
    FloatingWindow {
        visible: false
        width: 400
        height: 400
        Item {
            anchors.fill: parent
            BarPopouts.Github {
                id: gh
                popouts: pState
            }
        }
    }
    Timer {
        interval: 80
        running: true
        onTriggered: {
            console.log("GH_OK=" + (gh !== null && gh.children.length > 0));
            Qt.quit();
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice2_bar_github_popout")
    assert "GH_OK=true" in out, out
    print("PASS: test_slice2_bar_github_popout")


def test_slice3_notifications_page_fullscreen_enum() -> None:
    qml = r"""
import QtQuick
import Quickshell
import qs.modules.nexus
import qs.modules.nexus.pages.services as ServicesPages

ShellRoot {
    readonly property var screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    NexusState {
        id: nState
        screen: screen
        isWindow: true
    }
    FloatingWindow {
        visible: false
        width: 800
        height: 700
        Item {
            anchors.fill: parent
            ServicesPages.NotificationsPage {
                id: page
                nState: nState
                width: 800
                height: 700
            }
        }
    }
    Timer {
        interval: 80
        running: true
        onTriggered: {
            function findFirstSelectRow(item) {
                if (!item) return null;
                if (item.label === "Show in fullscreen") return item;
                const kids = item.children || [];
                for (let i = 0; i < kids.length; i++) {
                    const found = findFirstSelectRow(kids[i]);
                    if (found) return found;
                }
                return null;
            }
            const row = findFirstSelectRow(page);
            console.log("ROW_FOUND=" + (row !== null));
            console.log("ACTIVE_NON_NULL=" + (row !== null && row.active !== null && row.active !== undefined));
            Qt.quit();
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice3_notifications_page")
    assert "ROW_FOUND=true" in out, out
    assert "ACTIVE_NON_NULL=true" in out, out
    print("PASS: test_slice3_notifications_page_fullscreen_enum")


def test_slice4_capture_and_recorder_audio_hooks() -> None:
    cap_txt = (SHELL_V2 / "modules/overlays/CaptureOverlay.qml").read_text(encoding="utf-8")
    assert "onSaved:" in cap_txt and "Audio.playCameraClick()" in cap_txt, "CaptureOverlay missing playCameraClick on saved"
    assert cap_txt.count("Audio.playCameraClick()") >= 2, "CaptureOverlay must call Audio.playCameraClick() on both saved and copied"

    audio_txt = (SHELL_V2 / "services/Audio.qml").read_text(encoding="utf-8")
    assert "target: Recorder" in audio_txt, "Audio.qml missing Recorder Connections"
    assert "playVideoRecord()" in audio_txt and "playVideoStop()" in audio_txt, "Audio.qml missing record start/stop audio hooks"
    print("PASS: test_slice4_capture_and_recorder_audio_hooks")


def test_slice5_signals_imports_dismiss_prompt_subtitle() -> None:
    qml = r"""
import QtQuick
import Quickshell
import qs.components.controls
import qs.services
import qs.modules.launcher
import qs.modules.dashboard.notes
import qs.modules.nexus

ShellRoot {
    SearchBar { id: sb }
    FloatingWindow {
        visible: false
        width: 500
        height: 500
        Item {
            anchors.fill: parent
            ClipboardPreview {
                width: 300
                height: 300
            }
            MarkdownNoteView {
                width: 300
                height: 300
            }
        }
    }
    Timer {
        interval: 80
        running: true
        onTriggered: {
            void DiscordRPC.active;
            const h = Notifs.addCustomNotification("QS Test", "Body", "share", [], true);
            if (h) h.close();
            const panels = PageRegistry.pages.find(p => p.key === "panels");
            console.log("PANELS_DESC=" + (panels ? panels.description : ""));
            console.log("SLICE5_DONE=true");
            Qt.quit();
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice5")
    assert "SLICE5_DONE=true" in out, out
    assert "notch" in out.lower(), f"Panels description missing 'notch':\n{out}"

    md_txt = (SHELL_V2 / "modules/dashboard/notes/MarkdownNoteView.qml").read_text(encoding="utf-8")
    assert "\nimport Caelestia\n" in md_txt, "MarkdownNoteView.qml missing 'import Caelestia' for Toaster"

    ai_txt = (SHELL_V2 / "services/AiEngine.qml").read_text(encoding="utf-8")
    assert "resizer" not in ai_txt.lower(), "AiEngine.qml still lists removed 'resizer' subcommand"
    print("PASS: test_slice5_signals_imports_dismiss_prompt_subtitle")


def test_slice6_workspace_stutter_warm_loader_and_fbo_pause() -> None:
    bg_txt = (SHELL_V2 / "modules/background/Background.qml").read_text(encoding="utf-8")
    idx = bg_txt.find("id: widgetsLoader")
    assert idx >= 0, "widgetsLoader not found in Background.qml"
    block = bg_txt[idx:idx + 1200]
    assert "asynchronous: true" in block, "widgetsLoader must be asynchronous: true"
    assert "active: Config.background.desktopWidgets.enabled && reveal" not in block, (
        "widgetsLoader.active must not toggle on reveal (destroys/recreates DesktopWidgets on WS switch)"
    )
    assert "widgetsHidden: !widgetsLoader.visible" in block, (
        "widgetsLoader must pass widgetsHidden: !widgetsLoader.visible into DesktopWidgets"
    )

    dw_txt = (SHELL_V2 / "modules/background/DesktopWidgets.qml").read_text(encoding="utf-8")
    assert "property bool widgetsHidden: false" in dw_txt, "DesktopWidgets missing widgetsHidden property"

    qml = r"""
import QtQuick
import Quickshell
import qs.modules.background.components

ShellRoot {
    FloatingWindow {
        visible: false
        width: 500
        height: 400
        Item {
            id: fakeWall
            width: 400
            height: 300
        }
        Item {
            id: mockCanvas
            readonly property bool isWidgetCanvas: true
            property bool widgetsHidden: false
            width: 400
            height: 300
            WidgetSurface {
                id: surf
                width: 150
                height: 150
                wallpaper: fakeWall
                surfaceStyle: "frosted"
                shadowEnabled: true
            }
        }
    }
    Timer {
        interval: 60
        running: true
        onTriggered: {
            const s1 = (surf.frostedActive === true && surf.layer.enabled === true);
            mockCanvas.widgetsHidden = true;
            const s2 = (surf.frostedActive === false && surf.blurActive === false && surf.layer.enabled === false);
            mockCanvas.widgetsHidden = false;
            const s3 = (surf.frostedActive === true && surf.layer.enabled === true);
            console.log("S1=" + s1 + " S2=" + s2 + " S3=" + s3);
            Qt.quit();
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice6")
    assert "S1=true S2=true S3=true" in out, out
    print("PASS: test_slice6_workspace_stutter_warm_loader_and_fbo_pause")


if __name__ == "__main__":
    test_slice1_bar_notifications_and_dnd()
    test_slice2_bar_github_popout()
    test_slice3_notifications_page_fullscreen_enum()
    test_slice4_capture_and_recorder_audio_hooks()
    test_slice5_signals_imports_dismiss_prompt_subtitle()
    test_slice6_workspace_stutter_warm_loader_and_fbo_pause()
