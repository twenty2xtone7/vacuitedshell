pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import M3Shapes
import Caelestia.Config
import Caelestia.Services
import qs.services
import Caelestia.Scheme

Item {
    id: root

    property bool forceEnabled: false
    readonly property bool activeVisuals: root.visible && (root.forceEnabled || Config.dashboard.useMediaShapes) && !GameMode.enabled

    readonly property list<int> shapeTiers: [
        MaterialShape.Circle,
        MaterialShape.Cookie4Sided,
        MaterialShape.Cookie6Sided, 
        MaterialShape.Cookie7Sided,
        MaterialShape.Cookie9Sided,
        MaterialShape.Cookie12Sided
    ]

    readonly property list<string> colorPool: [
        Colours.palette.primary,
        Colours.palette.secondary,
        Colours.palette.tertiary,
        Colours.palette.primaryContainer,
        Colours.palette.secondaryContainer,
        Colours.palette.tertiaryContainer,
        Colours.palette.error
    ]

    Loader {
        active: root.activeVisuals
        sourceComponent: Component {
            ServiceRef {
                service: Audio.cava
            }
        }
    }

    MaterialShape {
        id: materialShape
        
        anchors.centerIn: parent
        implicitSize: Math.min(parent.width, parent.height) * 0.8
        
        shape: root.shapeTiers[0]
        color: Colours.palette.primary
        
        Behavior on color {
            ColorAnimation { duration: 150 }
        }

        function morph() {
            if (root.activeVisuals) {
                if (Config.dashboard.syncMediaShapesToBeat) {
                    materialShape.shape = root.shapeTiers[Math.floor(Math.random() * root.shapeTiers.length)];
                } else {
                    let bassValue = 0;
                    if (Audio.cava && Audio.cava.values && Audio.cava.values.length > 2) {
                        bassValue = (Audio.cava.values[0] + Audio.cava.values[1] + Audio.cava.values[2]) / 3.0;
                    }
                    bassValue = Math.min(1.0, bassValue * 1.3); 
                    let tier = Math.floor(bassValue * root.shapeTiers.length);
                    if (tier >= root.shapeTiers.length) tier = root.shapeTiers.length - 1;
                    if (tier < 0) tier = 0;
                    materialShape.shape = root.shapeTiers[tier];
                }
                
                if (Config.dashboard.randomizeMediaShapeColors) {
                    materialShape.color = root.colorPool[Math.floor(Math.random() * root.colorPool.length)];
                } else {
                    materialShape.color = Colours.palette.primary;
                }
                materialShape.rotation = Math.random() * 360;
                beatAnim.restart();
            }
        }

        property real speedMultiplier: Config.dashboard.syncMediaShapesToBeat ? (Config.general.mediaGifSpeedAdjustment / 300) : 1.0

        Timer {
            running: root.activeVisuals && (Players.active?.isPlaying ?? false)
            repeat: true
            interval: (60000 / Math.max(1, Audio.beatTracker.bpm > 0 ? Audio.beatTracker.bpm : 120)) * materialShape.speedMultiplier
            onTriggered: materialShape.morph()
        }
        
        Connections {
            target: Audio.beatTracker
            function onBeat(bpm) {
                materialShape.morph();
            }
        }
        
        Behavior on rotation {
            NumberAnimation { duration: 250 * materialShape.speedMultiplier; easing.type: Easing.OutElastic }
        }

        SequentialAnimation on scale {
            id: beatAnim
            running: false
            NumberAnimation { to: 1.15; duration: 80 * materialShape.speedMultiplier; easing.type: Easing.OutQuad }
            NumberAnimation { to: 1.0; duration: 170 * materialShape.speedMultiplier; easing.type: Easing.InOutQuad }
        }
    }
}
