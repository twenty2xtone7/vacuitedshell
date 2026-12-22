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


def test_slice7_gamemode_effective_transparency() -> None:
    lock_txt = (SHELL_V2 / "modules/lock/LockSurface.qml").read_text(encoding="utf-8")
    assert "RuntimeState.gameMode && GlobalConfig.utilities.gameMode.disableShellTransparency" in lock_txt, (
        "LockSurface.qml must guard Tokens.transparency.enabled with GameMode disableShellTransparency"
    )

    qml = r"""
import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.State
import qs.components
import qs.services
import qs.modules.drawers as Drawers
import qs.modules.session as Session

ShellRoot {
    ScreenState { id: sState }
    Drawers.ContentWindow {
        id: win
        screen: Quickshell.screens[0]
        visible: false
    }
    FloatingWindow {
        visible: false
        width: 800
        height: 600
        Session.Menu {
            id: menu
            anchors.fill: parent
            screenState: sState
            screen: Quickshell.screens[0]
            bar: null
        }
    }
    Timer {
        interval: 200
        running: true
        onTriggered: {
            const origTrEnabled = GlobalConfig.appearance.transparency.enabled;
            const origTrBase = GlobalConfig.appearance.transparency.base;
            const origPitch = GlobalConfig.appearance.pitchBlack;
            const origDisableTr = GlobalConfig.utilities.gameMode.disableShellTransparency;
            const origGm = RuntimeState.gameMode;
            const origHub = GlobalConfig.session.powerHub;

            GlobalConfig.appearance.pitchBlack = false;
            GlobalConfig.appearance.transparency.enabled = true;
            GlobalConfig.appearance.transparency.base = 0.37;
            GlobalConfig.utilities.gameMode.disableShellTransparency = true;
            GlobalConfig.session.powerHub = true;

            RuntimeState.gameMode = false;
            const offOpacity = win.panelBlobs.opacity;
            const offMenuTr = menu.translucentBg;

            RuntimeState.gameMode = true;
            // Allow GameMode binding propagation
            checkTimer.origTrEnabled = origTrEnabled;
            checkTimer.origTrBase = origTrBase;
            checkTimer.origPitch = origPitch;
            checkTimer.origDisableTr = origDisableTr;
            checkTimer.origGm = origGm;
            checkTimer.origHub = origHub;
            checkTimer.offOpacity = offOpacity;
            checkTimer.offMenuTr = offMenuTr;
            checkTimer.start();
        }
    }
    Timer {
        id: checkTimer
        interval: 700
        property bool origTrEnabled
        property real origTrBase
        property bool origPitch
        property bool origDisableTr
        property bool origGm
        property bool origHub
        property real offOpacity
        property bool offMenuTr
        onTriggered: {
            const onOpacity = win.panelBlobs.opacity;
            const onMenuTr = menu.translucentBg;
            console.log("EFF_TR_ON_GM=" + win.effectiveTransparency);
            console.log("OFF_OPACITY=" + offOpacity.toFixed(2) + " ON_OPACITY=" + onOpacity.toFixed(2));
            console.log("OFF_MENU_TR=" + offMenuTr + " ON_MENU_TR=" + onMenuTr);

            // Restore in-memory state (never call GlobalConfig.save())
            RuntimeState.gameMode = origGm;
            GlobalConfig.session.powerHub = origHub;
            GlobalConfig.utilities.gameMode.disableShellTransparency = origDisableTr;
            GlobalConfig.appearance.transparency.base = origTrBase;
            GlobalConfig.appearance.transparency.enabled = origTrEnabled;
            GlobalConfig.appearance.pitchBlack = origPitch;
            Qt.quit();
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice7_gamemode_effective_transparency")
    assert "EFF_TR_ON_GM=false" in out, out
    assert "OFF_OPACITY=0.37" in out, out
    assert "ON_OPACITY=1.00" in out, out
    assert "OFF_MENU_TR=true" in out, out
    assert "ON_MENU_TR=false" in out, out
    print("PASS: test_slice7_gamemode_effective_transparency")


def test_slice8_launcher_mode_switch_no_overlap() -> None:
    qml = r"""
import QtQuick
import Quickshell
import qs.components
import qs.services
import qs.modules.launcher as Launcher

ShellRoot {
    ScreenState { id: sState; launcher: true }
    FloatingWindow {
        visible: false
        width: 1200
        height: 800
        Launcher.Content {
            id: launcherContent
            screenState: sState
            panels: ({})
            maxHeight: 700
        }
    }
    function findByObjectName(item, targetName) {
        if (!item) return null;
        if (item.objectName === targetName) return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findByObjectName(kids[i], targetName);
            if (hit) return hit;
        }
        return null;
    }
    function findContentList(item) {
        if (!item) return null;
        if (item.animState !== undefined && item.showKeybinds !== undefined) return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findContentList(kids[i]);
            if (hit) return hit;
        }
        return null;
    }
    function loaderSummary(cl) {
        let activeCount = 0;
        const names = [];
        for (let i = 0; i < cl.children.length; i++) {
            const c = cl.children[i];
            if (c && c.sourceComponent !== undefined && c.active === true) {
                activeCount++;
                names.push(c.item ? (c.item.objectName || c.item.toString().split("_")[0]) : "loading");
            }
        }
        return { count: activeCount, names: names.join(","), state: cl.state };
    }

    property int step: 0
    property var failures: []
    Timer {
        id: driver
        interval: 600
        repeat: true
        running: true
        onTriggered: {
            const search = findByObjectName(launcherContent, "launcherSearch");
            const cl = findContentList(launcherContent);
            if (!search || !cl) {
                failures.push("MISSING_SEARCH_OR_CONTENTLIST");
                stop();
                console.log("FAILURES=" + failures.join(";"));
                Qt.quit();
                return;
            }
            const s = loaderSummary(cl);
            console.log("STEP=" + step + " state=" + s.state + " activeCount=" + s.count + " names=" + s.names);
            if (step === 0) {
                // Start in apps -> switch to >keybinds
                search.text = ">keybinds ";
            } else if (step === 1) {
                if (s.state !== "keybinds" || s.count !== 1)
                    failures.push("keybinds_enter:" + s.state + ":" + s.count + ":" + s.names);
                sState.launcher = false;
            } else if (step === 2) {
                sState.launcher = true;
            } else if (step === 3) {
                if (s.state !== "apps" || s.count !== 1)
                    failures.push("keybinds_reopen:" + s.state + ":" + s.count + ":" + s.names);
                search.text = ">animations ";
            } else if (step === 4) {
                if (s.state !== "animations" || s.count !== 1)
                    failures.push("animations_enter:" + s.state + ":" + s.count + ":" + s.names);
                sState.launcher = false;
            } else if (step === 5) {
                sState.launcher = true;
            } else if (step === 6) {
                if (s.state !== "apps" || s.count !== 1)
                    failures.push("animations_reopen:" + s.state + ":" + s.count + ":" + s.names);
                search.text = ">clipboard ";
            } else if (step === 7) {
                if (s.state !== "clipboard" || s.count !== 1)
                    failures.push("clipboard_enter:" + s.state + ":" + s.count + ":" + s.names);
                sState.launcher = false;
            } else if (step === 8) {
                sState.launcher = true;
            } else if (step === 9) {
                if (s.state !== "apps" || s.count !== 1)
                    failures.push("clipboard_reopen:" + s.state + ":" + s.count + ":" + s.names);
                console.log("FAILURES=" + (failures.length ? failures.join(";") : "NONE"));
                stop();
                Qt.quit();
            }
            step++;
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=25)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice8_launcher_mode_switch")
    assert "FAILURES=NONE" in out, out
    print("PASS: test_slice8_launcher_mode_switch_no_overlap")


def test_slice9_launcher_scheme_preview_no_action_error() -> None:
    qml = r"""
import QtQuick
import Quickshell
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher as Launcher

ShellRoot {
    ScreenState { id: sState; launcher: true }
    FloatingWindow {
        visible: false
        width: 600
        height: 500
        SearchBar {
            id: sb
            text: ">scheme"
        }
        Launcher.AppList {
            id: appList
            width: 500
            height: 400
            search: sb
            screenState: sState
        }
    }
    Timer {
        interval: 150
        running: true
        onTriggered: {
            sb.text = ">scheme ";
            endTimer.start();
        }
    }
    Timer {
        id: endTimer
        interval: 450
        onTriggered: {
            console.log("SCHEME_STATE=" + appList.state + " DISPLAY_STATE=" + appList.displayState);
            Qt.quit();
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=20)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice9_launcher_scheme_preview")
    assert "no such scheme" not in out, out
    assert "Failed to apply scheme" not in out, out
    print("PASS: test_slice9_launcher_scheme_preview_no_action_error")


def test_slice10_launcher_keepalive_clean_reset_after_close() -> None:
    qml = r"""
import QtQuick
import Quickshell
import qs.components
import qs.services
import qs.modules.launcher as Launcher

ShellRoot {
    ScreenState { id: sState; launcher: true }
    FloatingWindow {
        visible: false
        width: 1200
        height: 800
        Item {
            id: mockWrapper
            anchors.fill: parent
            property bool simVisible: true
            visible: simVisible
            Launcher.Content {
                id: launcherContent
                screenState: sState
                panels: ({})
                maxHeight: 700
            }
        }
    }
    function findByObjectName(item, targetName) {
        if (!item) return null;
        if (item.objectName === targetName) return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findByObjectName(kids[i], targetName);
            if (hit) return hit;
        }
        return null;
    }

    property int step: 0
    property var failures: []
    Timer {
        id: driver
        interval: 200
        repeat: true
        running: true
        onTriggered: {
            const search = findByObjectName(launcherContent, "launcherSearch");
            const appList = findByObjectName(launcherContent, "launcherAppList");
            if (!search || !appList) {
                failures.push("MISSING_SEARCH_OR_APPLIST");
                console.log("FAILURES=" + failures.join(";"));
                stop();
                Qt.quit();
                return;
            }
            console.log(
                "STEP=" + step
                + " launcher=" + sState.launcher
                + " wrapperVis=" + mockWrapper.visible
                + " appListVis=" + appList.visible
                + " state=" + appList.state
                + " displayState=" + appList.displayState
                + " displayText=" + JSON.stringify(appList.displayText)
                + " opacity=" + appList.opacity.toFixed(2)
                + " scale=" + appList.scale.toFixed(2)
                + " count=" + appList.count
            );

            if (step === 0) {
                search.text = ">a";
                driver.interval = 500;
            } else if (step === 1) {
                if (appList.state !== "actions" || appList.displayState !== "actions" || appList.displayText !== ">a")
                    failures.push("enter_actions:" + appList.state + ":" + appList.displayState + ":" + appList.displayText);
                // Begin close: screenState.launcher=false, wrapper still visible during slide-out
                sState.launcher = false;
                driver.interval = 100;
            } else if (step === 2) {
                // Mid-close: must stay frozen on actions so close slide doesn't flash apps
                if (appList.state !== "actions" || appList.displayText !== ">a")
                    failures.push("mid_close_flash:" + appList.state + ":" + appList.displayText);
                // Close animation ends: wrapper becomes invisible while keepAlive keeps Content alive
                mockWrapper.simVisible = false;
                driver.interval = 150;
            } else if (step === 3) {
                if (appList.state !== "apps" || appList.displayState !== "apps" || appList.displayText !== "" || appList.opacity !== 1 || appList.scale !== 1 || appList.count <= 0)
                    failures.push("hidden_reset_actions:" + appList.state + ":" + appList.displayState + ":" + JSON.stringify(appList.displayText) + ":" + appList.opacity.toFixed(2) + ":" + appList.scale.toFixed(2) + ":" + appList.count);
                // Reopen and test normal app search reset
                mockWrapper.simVisible = true;
                sState.launcher = true;
                search.text = "zzzz_no_match_xyz";
                driver.interval = 200;
            } else if (step === 4) {
                if (appList.displayText !== "zzzz_no_match_xyz")
                    failures.push("enter_search:" + JSON.stringify(appList.displayText));
                sState.launcher = false;
                driver.interval = 100;
            } else if (step === 5) {
                mockWrapper.simVisible = false;
                driver.interval = 150;
            } else if (step === 6) {
                if (appList.state !== "apps" || appList.displayText !== "" || appList.opacity !== 1 || appList.scale !== 1 || appList.count <= 0)
                    failures.push("hidden_reset_search:" + appList.state + ":" + JSON.stringify(appList.displayText) + ":" + appList.opacity.toFixed(2) + ":" + appList.scale.toFixed(2) + ":" + appList.count);
                console.log("FAILURES=" + (failures.length ? failures.join(";") : "NONE"));
                stop();
                Qt.quit();
            }
            step++;
        }
    }
}
"""
    rc, out = run_qml(qml, timeout=25)
    assert rc == 0, f"quickshell exited {rc}:\n{out}"
    _assert_no_bad_logs(out, "slice10_launcher_keepalive_reset")
    assert "FAILURES=NONE" in out, out
    print("PASS: test_slice10_launcher_keepalive_clean_reset_after_close")


if __name__ == "__main__":
    test_slice1_bar_notifications_and_dnd()
    test_slice2_bar_github_popout()
    test_slice3_notifications_page_fullscreen_enum()
    test_slice4_capture_and_recorder_audio_hooks()
    test_slice5_signals_imports_dismiss_prompt_subtitle()
    test_slice6_workspace_stutter_warm_loader_and_fbo_pause()
    test_slice7_gamemode_effective_transparency()
    test_slice8_launcher_mode_switch_no_overlap()
    test_slice9_launcher_scheme_preview_no_action_error()
    test_slice10_launcher_keepalive_clean_reset_after_close()
