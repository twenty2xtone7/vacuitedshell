pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import Caelestia.Multimedia
import Caelestia.Services
import Caelestia.State as CState
import QtQuick.Effects
import M3Shapes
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

    readonly property bool screenOccluded: {
        if (!root.screen)
            return false;
        const mon = Hypr.monitorFor(root.screen);
        return Hypr.hasFullscreenWindowOnWs(mon?.activeWorkspace) || Hypr.hasFullscreenWindowOnWs(Hypr.specialWorkspaceFor(mon));
    }

    readonly property var shapes: [MaterialShape.Circle, MaterialShape.Square, MaterialShape.Diamond, MaterialShape.ClamShell, MaterialShape.Pentagon, MaterialShape.Gem, MaterialShape.Clover4Leaf, MaterialShape.SoftBurst, MaterialShape.Cookie6Sided]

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
        readonly property string cleanPath: img.verifiedPath ? Wallpapers.cleanPath(img.verifiedPath).split(/[?#]/)[0] : ""
        readonly property int fadeMs: 400

        property bool renderActive: false

        readonly property bool playbackAllowed: !root.isPlaceholder && img.state === "active" && !root.weSurfaceVisible && !WallpaperPauser.paused && !GameMode.enabled && !SessionManager.locked && !root.screenOccluded && CState.PersistentState.wallpaperPlaying

        anchors.fill: parent
        opacity: 0

        Timer {
            id: cleanupTimer
            interval: (img.animsEnabled && root.completed) ? 2600 : (img.fadeMs + 20)
            repeat: false
            onTriggered: img.state = "inactive"
        }

        states: [
            State {
                name: "active"
                PropertyChanges {
                    img.opacity: 1
                    img.z: 1
                    img.renderActive: true
                }
            },
            State {
                name: "background"
                PropertyChanges {
                    img.opacity: 1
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

        transitions: [
            Transition {
                from: "inactive"
                to: "active"
                enabled: root.completed && !img.animsEnabled
                NumberAnimation {
                    property: "opacity"
                    duration: img.fadeMs
                    easing.type: Easing.InOutQuad
                }
            }
        ]

        onStateChanged: {
            if (state === "active") {
                cleanupTimer.stop();
                if (animsEnabled && root.completed && !root.isPlaceholder) {
                    maskRadius = 0;
                    maskAnim.restart();
                } else {
                    maskRadius = maxRadius;
                }
            } else if (state === "background") {
                cleanupTimer.restart();
                if (animsEnabled) {
                    maskRadius = maxRadius;
                    currentShape = root.shapes[Math.floor(Math.random() * root.shapes.length)];
                }
            } else {
                cleanupTimer.stop();
            }
        }

        Loader {
            id: maskLoader
            anchors.fill: parent
            active: img.animsEnabled && !root.isPlaceholder && img.renderActive && img.maskRadius < (img.maxRadius - 1.5)

            sourceComponent: Item {
                id: maskContainer
                anchors.fill: parent

                readonly property Item maskSource: maskSourceItem

                Item {
                    id: maskWrapper
                    anchors.fill: parent
                    visible: img.needsMask
                    MaterialShape {
                        anchors.centerIn: parent
                        width: img.maxRadius * 2
                        height: img.maxRadius * 2
                        shape: img.currentShape
                        color: "white"
                        scale: img.maxRadius > 0 ? (img.maskRadius / img.maxRadius) : 0
                    }
                }

                ShaderEffectSource {
                    id: maskSourceItem
                    sourceItem: maskWrapper
                    anchors.fill: parent
                    hideSource: true
                    live: img.needsMask
                    visible: false
                }
            }
        }

        readonly property real maxRadius: Math.sqrt(width * width + height * height)
        property real maskRadius: 0
        property int currentShape: MaterialShape.Circle

        onMaxRadiusChanged: {
            if (!root.completed || (!maskAnim.running && (state === "active" || state === "background"))) {
                maskRadius = maxRadius;
            }
        }
        
        readonly property bool hasReadyContent: img.isGif ? (gifImg.status === Image.Ready) : visualItem.ready
        readonly property bool needsMask: animsEnabled && !root.isPlaceholder && img.z === 1 && hasReadyContent && img.maskRadius < (img.maxRadius - 1.5) && !!maskLoader.item

        Component.onCompleted: maskRadius = maxRadius

        Item {
            id: contentItem
            anchors.fill: parent
            opacity: root.weRevealOpacity

            layer.enabled: img.needsMask || (root.shouldRecolor && img.renderActive) || root.isPlaceholder
            layer.effect: MultiEffect {
                maskEnabled: img.needsMask

                maskSource: maskLoader.item ? maskLoader.item.maskSource : null

                shadowEnabled: img.needsMask && !img.isVideo
                shadowColor: "black"
                shadowBlur: 1.0
                shadowVerticalOffset: 15
                shadowHorizontalOffset: 5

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
                // by Visual below and must never reach AnimatedImage.
                path: (img.isGif && img.renderActive) ? img.verifiedPath : ""
                playing: img.playbackAllowed
                visible: img.isGif && !img.isVideo
                asynchronous: true

                onStatusChanged: {
                    if (status === Image.Ready && img.isGif && img.verifiedPath === root.settledSource)
                        root.current = img;
                }
            }

            Visual {
                id: visualItem

                anchors.fill: parent
                visible: !img.isGif
                source: (img.renderActive && !img.isGif) ? img.cleanPath : ""
                playing: img.isVideo && img.playbackAllowed
                unloadDelay: 10000
                animate: false

                onReadyChanged: {
                    if (ready && !img.isGif && img.verifiedPath === root.settledSource)
                        root.current = img;
                }
            }
        }

        Anim {
            id: maskAnim
            target: img
            property: "maskRadius"
            from: 0
            to: img.maxRadius
            type: Anim.Emphasized
            duration: 2500
        }
    }
}
