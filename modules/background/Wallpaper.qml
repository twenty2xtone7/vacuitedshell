pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.Multimedia
import Caelestia.Services
import Caelestia.State as CState
import QtQuick.Effects
import qs.components
import qs.components.widgets
import qs.services
import qs.utils

Item {
    id: root

    property string source: WallpaperBridge.current
    property Item current: null
    property bool completed
    property string settledSource: ""
    property var screen: null

    property bool weEngineReady: false
    property bool weFailed: false

    readonly property string weDir: WallpaperBridge.committedWeDir
    readonly property bool isWE: weDir !== ""
    readonly property bool weRunning: isWE && !weFailed && !GameMode.enabled
    readonly property bool isPreviewWE: WallpaperBridge.previewWeDir !== ""
    readonly property bool weSurfaceVisible: weRunning && (Wallpapers.committed || isPreviewWE) && weEngineReady

    property real weRevealOpacity: 1
    readonly property string wePosterPath: root.isWE ? WallpaperBridge.getPosterPath(root.weDir) : ""

    property string holdSource: ""
    property bool prevWasWe: false

    readonly property bool showingStaticPreviewOverWe: root.isWE && (!Wallpapers.committed) && !root.isPreviewWE
    readonly property bool isHolding: (!root.prevWasWe || root.isPreviewWE) && root.weRunning && !root.weSurfaceVisible && !root.showingStaticPreviewOverWe && root.holdSource !== ""
    readonly property string displaySource: {
        if (root.showingStaticPreviewOverWe)
            return root.source;
        if (root.isHolding)
            return root.holdSource;
        if (root.isWE) {
            if (root.weFailed && !root.prevWasWe && root.holdSource)
                return root.holdSource;
            return root.wePosterPath || WallpaperBridge.fallback;
        }
        return root.source;
    }
    readonly property bool isPlaceholder: false

    readonly property string currentSchemeName: Colours.scheme || ""
    readonly property string currentVariantName: Colours.flavour || ""
    readonly property string currentFlavourName: Colours.flavour || ""
    readonly property bool isDynamicScheme: root.currentSchemeName.startsWith("dynamic")
    readonly property bool isDynamicMonochrome: root.isDynamicScheme && root.currentVariantName === "monochrome"
    readonly property bool shouldRecolor: !!(Config.background && Config.background["wallpaperRecolor"]) && (!root.isDynamicScheme || root.isDynamicMonochrome)

    readonly property bool screenOccluded: {
        if (!root.screen)
            return false;
        const mon = Hypr.monitorFor(root.screen);
        return Hypr.hasFullscreenWindowOnWs(mon?.activeWorkspace) || Hypr.hasFullscreenWindowOnWs(Hypr.specialWorkspaceFor(mon));
    }

    Timer {
        id: coalesceTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (!weRevealFadeAnim.running) {
                root.applySourceChange();
            }
        }
    }

    onSourceChanged: {
        coalesceTimer.restart();
    }

    onDisplaySourceChanged: {
        coalesceTimer.restart();
    }

    NumberAnimation {
        id: weRevealFadeAnim
        target: root
        property: "weRevealOpacity"
        to: 0
        duration: 220
        easing.type: Easing.OutCubic
        onFinished: {
            if (root.weSurfaceVisible && root.displaySource !== root.settledSource) {
                root.applySourceChange();
            }
        }
    }

    onWeSurfaceVisibleChanged: {
        weRevealFadeAnim.stop();
        if (weSurfaceVisible) {
            root.prevWasWe = true;
            if (Skwd.usedTransitionFrom) {
                root.weRevealOpacity = 0;
                if (displaySource !== settledSource) {
                    applySourceChange();
                }
            } else {
                root.weRevealOpacity = 1;
                weRevealFadeAnim.start();
            }
        } else {
            root.weRevealOpacity = 1;
        }
    }

    onWeFailedChanged: {
        if (weFailed) {
            Qt.callLater(() => {
                if (displaySource !== settledSource) {
                    applySourceChange();
                }
            });
        }
    }

    function applySourceChange() {
        if (displaySource === settledSource && root.current && root.current.state === "active") {
            return;
        }

        settledSource = displaySource;

        if (!settledSource) {
            one.state = "inactive";
            two.state = "inactive";
            current = null;
            return;
        }

        if (!root.isWE && Wallpapers.committed) {
            root.prevWasWe = false;
            root.holdSource = settledSource;
        }

        // While Skwd renders on top, keep the underlying poster updated silently
        // without running a MaterialShape transition behind the live surface.
        if (root.weSurfaceVisible && root.current && root.current.state === "active") {
            root.current.path = settledSource;
            return;
        }

        let nextLayer = null;
        let prevLayer = null;

        if (one.state === "active") {
            prevLayer = one;
            nextLayer = two;
        } else if (two.state === "active") {
            prevLayer = two;
            nextLayer = one;
        } else {
            prevLayer = null;
            nextLayer = one;
        }

        if (nextLayer.state === "background") {
            nextLayer.state = "inactive";
        }

        if (prevLayer) {
            prevLayer.state = "background";
        }

        nextLayer.path = settledSource;
        nextLayer.outgoing = prevLayer;
        nextLayer.state = "active";
        root.current = nextLayer;
    }

    Component.onCompleted: {
        if (displaySource) {
            if (!isWE) {
                holdSource = displaySource;
            }
            prevWasWe = isWE;
            settledSource = displaySource;
            one.path = settledSource;
            one.state = "active";
            root.current = one;
            if (weSurfaceVisible) {
                weRevealOpacity = 0;
            }
            completed = true;
        } else {
            completed = true;
        }
    }

    Loader {
        asynchronous: true
        anchors.fill: parent
        active: root.completed && !root.source
        sourceComponent: StyledRect {
            color: (Colours.palette && Colours.palette.surfaceContainer) || "transparent"
        }
    }

    Img {
        id: one
    }
    Img {
        id: two
    }

    component Img: Item {
        id: img

        property string path: ""
        state: "inactive"

        readonly property bool isGif: img.verifiedPath.toLowerCase().endsWith(".gif")
        readonly property bool isVideo: WallpaperBridge.isVideo(path)
        readonly property bool animsEnabled: !!WallpaperBridge.enableAnimation
        readonly property string verifiedPath: path || ""
        readonly property string cleanPath: img.verifiedPath ? WallpaperBridge.cleanPath(img.verifiedPath).split(/[?#]/)[0] : ""

        property bool renderActive: false
        property Item outgoing: null

        readonly property bool playbackAllowed: !root.isPlaceholder && img.state === "active" && !root.weSurfaceVisible && !WallpaperPauser.paused && !GameMode.enabled && !SessionManager.locked && !root.screenOccluded && CState.PersistentState.wallpaperPlaying

        anchors.fill: parent
        opacity: 0

        // Reveal from real pixels, not from the layer switch. The image loads
        // asynchronously and a cold wallpaper takes longer than the fade, which
        // made the old code pop the new wallpaper in after the fade had already
        // finished on an empty layer.
        function hasContent(): bool {
            if (img.isGif)
                return gifImg.status === Image.Ready;
            return visualItem.ready;
        }

        function reveal() {
            if (img.state !== "active" || !img.hasContent() || img.opacity >= 0.999)
                return;
            if (img.outgoing) {
                const prev = img.outgoing;
                img.outgoing = null;
                prev.fadeOut();
            }
            fadeOutAnim.stop();
            revealAnim.stop();
            if (!img.animsEnabled) {
                img.opacity = 1;
                return;
            }
            revealAnim.start();
        }

        function fadeOut() {
            if (img.state === "inactive")
                return;
            revealAnim.stop();
            fadeOutAnim.stop();
            if (!img.animsEnabled) {
                img.deactivate();
                return;
            }
            fadeOutAnim.start();
        }

        function deactivate() {
            revealAnim.stop();
            fadeOutAnim.stop();
            img.outgoing = null;
            img.opacity = 0;
            if (img.state !== "inactive")
                img.state = "inactive";
        }

        Anim {
            id: revealAnim
            target: img
            property: "opacity"
            from: 0
            to: 1
            type: Anim.SlowEffects
            running: false
        }

        Anim {
            id: fadeOutAnim
            target: img
            property: "opacity"
            to: 0
            type: Anim.SlowEffects
            running: false
            onFinished: img.deactivate()
        }

        states: [
            State {
                name: "active"
                PropertyChanges {
                    img.z: 1
                    img.renderActive: true
                }
            },
            State {
                name: "background"
                PropertyChanges {
                    img.z: 0
                    img.renderActive: true
                }
            },
            State {
                name: "inactive"
                PropertyChanges {
                    img.opacity: 0
                    img.z: 0
                    img.renderActive: false
                }
            }
        ]

        onStateChanged: {
            if (state === "active")
                Qt.callLater(img.reveal);
            else if (state === "inactive") {
                revealAnim.stop();
                fadeOutAnim.stop();
                img.opacity = 0;
            }
        }

        Item {
            id: contentItem
            anchors.fill: parent
            opacity: root.weRevealOpacity

            // The recolor and placeholder blur still need an effect layer; the
            // old transition also used this layer to run the shape mask, which
            // meant a live ShaderEffectSource plus a full-screen MultiEffect on
            // every wallpaper change. The transition is a plain opacity fade
            // now, so only the recolour/placeholder cases pay for a layer.
            layer.enabled: (root.shouldRecolor && img.renderActive) || root.isPlaceholder
            layer.effect: MultiEffect {
                blurEnabled: root.isPlaceholder
                blur: root.isPlaceholder ? 0.8 : 0.0
                blurMax: 64
                brightness: 0.0

                saturation: root.isPlaceholder ? 0.0 : ((root.shouldRecolor && root.isDynamicMonochrome) ? -1 : 0)
                colorization: root.isPlaceholder ? 0.0 : ((root.shouldRecolor && !root.isDynamicMonochrome) ? (Config.background ? Config.background["wallpaperRecolorStrength"] : 0) : 0)
                colorizationColor: (Colours.palette && Colours.palette.primary) || "transparent"

                contrast: root.isPlaceholder ? 0.0 : ((root.shouldRecolor && root.currentFlavourName === "hard") ? 0.45 : 0.0)

                Behavior on saturation {
                    enabled: img.animsEnabled && img.state === "active"
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
                Behavior on colorization {
                    enabled: img.animsEnabled && img.state === "active"
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
                Behavior on contrast {
                    enabled: img.animsEnabled && img.state === "active"
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
                Behavior on colorizationColor {
                    enabled: img.animsEnabled && img.state === "active"
                    CAnim {}
                }
            }

            CachingAnimatedImage {
                id: gifImg
                anchors.fill: parent
                // Only GIFs go through the animated-image path; videos are handled
                // by Visual below and must never reach AnimatedImage.
                path: (img.isGif && img.renderActive) ? img.verifiedPath : ""
                playing: img.playbackAllowed
                visible: img.isGif && !img.isVideo
                asynchronous: true
                sourceSize: Qt.size(
                    Math.max(1, Math.round(width * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1))),
                    Math.max(1, Math.round(height * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1)))
                )

                onStatusChanged: {
                    if (status === Image.Ready && img.isGif && img.verifiedPath === root.settledSource) {
                        root.current = img;
                        img.reveal();
                    }
                }
            }

            Visual {
                id: visualItem

                anchors.fill: parent
                visible: !img.isGif
                source: (img.renderActive && !img.isGif) ? img.cleanPath : ""
                playing: img.isVideo && img.playbackAllowed
                unloadDelay: 2000
                animate: false

                onReadyChanged: {
                    if (ready && !img.isGif && img.verifiedPath === root.settledSource) {
                        root.current = img;
                        img.reveal();
                    }
                }
            }
        }
    }
}
