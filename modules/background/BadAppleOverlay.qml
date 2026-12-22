pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.components.containers
import qs.services
import Caelestia.Scheme

Variants {
    model: BadApplePlayer.shouldPlay ? Quickshell.screens : []

    StyledWindow {
        id: root
        required property ShellScreen modelData
        screen: modelData
        name: "drawers" // Use 'drawers' namespace so Hyprland blurs it automatically
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Bottom
        color: "transparent"

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        visible: BadApplePlayer.shouldPlay
        mask: Region {}

        Item {
            id: badAppleMaskContainer
            anchors.fill: parent
            layer.enabled: BadApplePlayer.shouldPlay
            layer.effect: BadApplePlayer.shouldPlay ? badAppleShaderComponent : null

            Rectangle {
                anchors.fill: parent
                color: GlobalConfig.appearance.pitchBlack ? "#000000" : Colours.tPalette.surface
                visible: BadApplePlayer.shouldPlay
                opacity: 1.0
            }
        }

        Component {
            id: badAppleShaderComponent
            ShaderEffect {
                property variant mask: ShaderEffectSource {
                    sourceItem: badAppleMaskSource.videoOutput
                    hideSource: true
                }
                // Use the video's real display aspect instead of a hardcoded 4:3,
                // so swapping in a 16:9 (or any) clip keeps its proportions.
                property real videoRatio: {
                    const vo = badAppleMaskSource.videoOutput;
                    if (vo && vo.sourceRect && vo.sourceRect.height > 0)
                        return vo.sourceRect.width / vo.sourceRect.height;
                    return root.width / Math.max(1, root.height);
                }
                property real screenRatio: root.width / Math.max(1, root.height)
                fragmentShader: Qt.resolvedUrl("../../assets/shaders/badapple.frag.qsb")
            }
        }

        BadAppleVideo {
            id: badAppleMaskSource
            screenModel: root.screen
            anchors.fill: parent
            opacity: 0.0
        }
    }
}
