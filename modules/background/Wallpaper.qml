pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import QtQuick.Effects
import qs.components
import qs.components.images
import qs.services
import qs.utils

Item {
    id: root

    property string source: Wallpapers.current
    property Item current: null
    property bool completed
    property string settledSource: ""
    property var screen: null

    property bool weEngineReady: false
    property bool weFailed: false

    readonly property string weDir: Wallpapers.committedWeDir
    readonly property bool isWE: weDir !== ""
    readonly property bool weRunning: isWE && !weFailed && !GameMode.enabled
    readonly property bool isPreviewWE: Wallpapers.previewWeDir !== ""
    readonly property bool weSurfaceVisible: weRunning && (!Wallpapers.showPreview || isPreviewWE) && weEngineReady

    property real weRevealOpacity: 1
    readonly property string wePosterPath: root.isWE ? Wallpapers.getPosterPath(root.weDir) : ""

    property string holdSource: ""
    property bool prevWasWe: false

    readonly property bool showingStaticPreviewOverWe: root.isWE && Wallpapers.showPreview && !root.isPreviewWE
    readonly property bool isHolding: (!root.prevWasWe || root.isPreviewWE) && root.weRunning && !root.weSurfaceVisible && !root.showingStaticPreviewOverWe && root.holdSource !== ""
    readonly property string displaySource: {
        if (root.showingStaticPreviewOverWe)
            return root.source;
        if (root.isHolding)
            return root.holdSource;
        if (root.isWE) {
            if (root.weFailed && !root.prevWasWe && root.holdSource)
                return root.holdSource;
            return root.wePosterPath || Wallpapers.fallback;
        }
        return root.source;
    }
    readonly property bool isPlaceholder: false

    readonly property string currentSchemeName: (Colours.showPreview ? Colours["previewScheme"] : Colours.scheme) || ""
    readonly property string currentVariantName: (Colours.showPreview ? Colours["previewVariant"] : Colours.variant) || ""
    readonly property string currentFlavourName: (Colours.showPreview ? Colours["previewFlavour"] : Colours.flavour) || ""
    readonly property bool isDynamicScheme: root.currentSchemeName.startsWith("dynamic")
    readonly property bool isDynamicMonochrome: root.isDynamicScheme && root.currentVariantName === "monochrome"
    readonly property bool shouldRecolor: !!(Config.background && Config.background["wallpaperRecolor"]) && (!root.isDynamicScheme || root.isDynamicMonochrome)

    function toFileUrl(path) {
        if (!path)
            return "";
        const clean = String(path).trim();
        if (clean.indexOf("file://") === 0)
            return clean;
        if (clean[0] === "/")
            return "file://" + clean;
        return Qt.resolvedUrl(clean);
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

        if (!root.isWE && !Wallpapers.showPreview) {
            root.prevWasWe = false;
            root.holdSource = settledSource;
        }

        // While Skwd renders on top, keep the underlying poster updated silently
        // without running the fade behind the live surface.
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
            color: (Colours.palette && Colours.palette.m3surfaceContainer) || "transparent"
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
        readonly property bool isVideo: Wallpapers.isVideo(path)
        readonly property bool animsEnabled: !!Wallpapers.enableAnimation
        readonly property string verifiedPath: path || ""

        property bool renderActive: false
        property Item outgoing: null

        readonly property bool isPlayerPlaying: !!(videoChannelLoader.item && videoChannelLoader.item["playing"])

        // Reveal from real pixels, not from the layer switch. The image loads
        // asynchronously and a cold wallpaper takes longer than the fade, which
        // made the old code pop the new wallpaper in after the fade had already
        // finished on an empty layer.
        function hasContent(): bool {
            if (img.isVideo)
                return img.isPlayerPlaying || thumbImg.status === Image.Ready;
            if (img.isGif)
                return gifImg.status === Image.Ready;
            return thumbImg.status === Image.Ready;
        }

        anchors.fill: parent
        opacity: 0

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

        onIsPlayerPlayingChanged: {
            if (isPlayerPlaying)
                img.reveal();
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
                colorizationColor: (Colours.palette && Colours.palette.m3primary) || "transparent"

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
                // by the video channel loader below and must never reach AnimatedImage.
                path: (img.isGif && img.renderActive) ? img.verifiedPath : ""
                playing: !root.isPlaceholder && !WallpaperPauser.paused
                visible: img.isGif && !img.isVideo
                asynchronous: true

                onStatusChanged: {
                    if (status === Image.Ready && img.isGif && img.verifiedPath === root.settledSource) {
                        root.current = img;
                        img.reveal();
                    }
                }
            }

            CachingImage {
                id: thumbImg
                anchors.fill: parent
                path: img.renderActive ? img.verifiedPath : ""
                source: {
                    if (!img.renderActive || !img.verifiedPath)
                        return "";
                    if (img.isVideo) {
                        const thumb = Wallpapers.getWallpaperThumb(img.verifiedPath, Wallpapers.cacheBuster);
                        return typeof thumb === "string" ? thumb : "";
                    }
                    return img.verifiedPath;
                }

                visible: (!img.isVideo && !img.isGif) || (img.isVideo && !img.isPlayerPlaying && videoChannelLoader.status !== Loader.Ready)
                asynchronous: true

                onStatusChanged: {
                    if (img.verifiedPath !== root.settledSource)
                        return;
                    if (status === Image.Ready && !img.isVideo && !img.isGif)
                        root.current = img;
                    img.reveal();
                }
            }

            Loader {
                id: videoChannelLoader
                anchors.fill: parent
                asynchronous: true

                active: img.isVideo && img.verifiedPath !== "" && img.renderActive
                source: "VideoWallpaper.qml"

                Timer {
                    id: resumeTimer
                    interval: 150
                    repeat: false
                    onTriggered: {
                        if (videoChannelLoader.item && img.isVideo && !WallpaperPauser.paused && img.state === "active") {
                            videoChannelLoader.item["stop"]();
                            videoChannelLoader.item["play"]();
                        }
                    }
                }

                Connections {
                    target: WallpaperPauser
                    ignoreUnknownSignals: true
                    enabled: img.isVideo && videoChannelLoader.active

                    function onPausedChanged() {
                        if (videoChannelLoader.item && img.isVideo) {
                            if (WallpaperPauser.paused) {
                                resumeTimer.stop();
                                videoChannelLoader.item["pause"]();
                            } else {
                                if (img.state === "active") {
                                    resumeTimer.restart();
                                }
                            }
                        }
                    }
                }

                onLoaded: {
                    if (item && img.verifiedPath !== "") {
                        item.videoSource = root.toFileUrl(img.verifiedPath);
                        item.autoStart = !WallpaperPauser.paused;
                        img.reveal();
                    }
                }
            }
        }
    }
}
