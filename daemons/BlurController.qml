import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

Scope {
    id: root

    property bool cooldownPending
    property real lastBaseTransparency

    function reloadHyprRules(): void {
        const ignoreAlpha = Math.max(0, Tokens.transparency.base - 0.03);
        const rule = `eval hl.layer_rule({ match = { namespace = "%1" }, %2 = %3 })`;
        const trEnabled = Tokens.transparency.enabled && !(GameMode.enabled && GlobalConfig.utilities.gameMode.disableShellTransparency);
        const blur = trEnabled && Tokens.transparency.blurEnabled;
        const sessionBlur = GlobalConfig.session.powerHubBlur !== false && !GameMode.enabled && Tokens.transparency.blurEnabled;
        const messages = [
            rule.arg("caelestia-drawers").arg("blur").arg(blur),
            rule.arg("caelestia-drawers").arg("ignore_alpha").arg(ignoreAlpha),
            rule.arg("caelestia-session").arg("blur").arg(sessionBlur),
            rule.arg("caelestia-session").arg("ignore_alpha").arg(0.05),
            `eval hl.layer_rule({ match = { namespace = "caelestia-session" }, no_anim = true })`,
            rule.arg("caelestia-polkit").arg("blur").arg(blur),
            rule.arg("caelestia-polkit").arg("ignore_alpha").arg(ignoreAlpha),
            rule.arg("caelestia-desktopLyricsOverlay").arg("blur").arg(blur),
            rule.arg("caelestia-desktopLyricsOverlay").arg("ignore_alpha").arg(ignoreAlpha),
            rule.arg("hyprshutdown").arg("blur").arg(blur),
            rule.arg("hyprshutdown").arg("ignore_alpha").arg(ignoreAlpha),
            `eval hl.layer_rule({ match = { namespace = "caelestia-shimeji" }, no_anim = true })`
        ];
        Hypr.extras.batchMessage(messages);
    }

    function requestReloadHyprRules(): void {
        if (cooldownTimer.running) {
            cooldownPending = true;
        } else {
            reloadHyprRules();
            cooldownTimer.restart();
        }
    }

    Component.onCompleted: root.requestReloadHyprRules()

    Connections {
        function onConfigReloaded(): void {
            root.reloadHyprRules();
        }

        target: Hypr
    }

    Connections {
        function onEnabledChanged(): void {
            if (Tokens.transparency.enabled)
                root.requestReloadHyprRules();
            else
                cAnimCompleteTimer.start();
        }

        function onBlurEnabledChanged(): void {
            root.requestReloadHyprRules();
        }

        function onBaseChanged(): void {
            if (root.lastBaseTransparency > Tokens.transparency.base)
                root.requestReloadHyprRules();
            else
                cAnimCompleteTimer.start();
            root.lastBaseTransparency = Tokens.transparency.base;
        }

        target: Tokens.transparency
    }

    Connections {
        function onEnabledChanged(): void {
            root.requestReloadHyprRules();
        }

        target: GameMode
    }

    Connections {
        function onPowerHubBlurChanged(): void {
            root.requestReloadHyprRules();
        }

        target: GlobalConfig.session
    }

    Timer {
        id: cooldownTimer

        interval: 30
        onTriggered: {
            if (root.cooldownPending) {
                root.cooldownPending = false;
                root.reloadHyprRules();
                restart();
            }
        }
    }

    Timer {
        id: cAnimCompleteTimer

        interval: Tokens.anim.durations.expressiveSlowEffects
        onTriggered: root.requestReloadHyprRules()
    }
}
