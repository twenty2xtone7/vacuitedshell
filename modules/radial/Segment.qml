pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

// One wedge of the segmented radial style, drawn as a filled annular sector
// with a visible rim so it reads as a solid segment against the wallpaper.
Item {
    id: root

    required property var itemData
    required property int index
    required property int count
    required property real radius
    required property bool selected

    readonly property color accent: Colours.palette.primary
    readonly property real thickness: Radial.segmentThickness
    readonly property real outerRadius: root.radius + root.thickness / 2
    readonly property real innerRadius: Math.max(1, root.radius - root.thickness / 2)
    readonly property real step: root.count > 0 ? 360 / root.count : 360
    readonly property real angle: Radial.startAngle + root.step * root.index
    readonly property real angleRad: root.angle * Math.PI / 180
    readonly property real halfSweep: Math.max(2.5, root.step / 2 - Math.min(5.5, root.step * 0.13))
    readonly property real a0: (root.angle - root.halfSweep) * Math.PI / 180
    readonly property real a1: (root.angle + root.halfSweep) * Math.PI / 180
    readonly property real span: root.a1 - root.a0
    readonly property real corner: 10
    readonly property real dOuter: Math.min(root.span / 3, root.corner / Math.max(1, root.outerRadius))
    readonly property real dInner: Math.min(root.span / 3, root.corner / Math.max(1, root.innerRadius))
    readonly property real outerSideR: root.outerRadius - root.corner
    readonly property real innerSideR: root.innerRadius + root.corner
    readonly property real cosA0: Math.cos(root.a0)
    readonly property real sinA0: Math.sin(root.a0)
    readonly property real cosA1: Math.cos(root.a1)
    readonly property real sinA1: Math.sin(root.a1)
    readonly property color fillColor: root.selected ? root.accent : Colours.tPalette.surfaceContainerHighest
    readonly property string keyText: Radial.keyFor(root.itemData)

    width: root.outerRadius * 2 + 40
    height: width
    x: -root.outerRadius - 20
    y: -root.outerRadius - 20

    readonly property real centerX: root.outerRadius + 20
    readonly property real centerY: root.outerRadius + 20

    // Soft theme-coloured halo behind the selected wedge.
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        visible: root.selected
        layer.enabled: root.selected
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: root.accent
            shadowOpacity: 0.7
            shadowBlur: 1.0
            shadowVerticalOffset: 0
        }

        ShapePath {
            fillColor: "transparent"
            strokeColor: Qt.alpha(root.accent, 0.35)
            strokeWidth: 10
            joinStyle: ShapePath.RoundJoin

            PathAngleArc {
                moveToStart: true
                centerX: root.centerX
                centerY: root.centerY
                radiusX: root.radius
                radiusY: root.radius
                startAngle: root.angle - root.halfSweep
                sweepAngle: root.halfSweep * 2
            }
        }
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.fillColor
            strokeColor: "transparent"
            strokeWidth: 0

            PathAngleArc {
                moveToStart: true
                centerX: root.centerX
                centerY: root.centerY
                radiusX: root.outerRadius
                radiusY: root.outerRadius
                startAngle: (root.a0 + root.dOuter) * 180 / Math.PI
                sweepAngle: (root.span - root.dOuter * 2) * 180 / Math.PI
            }

            PathQuad {
                controlX: root.centerX + root.cosA1 * root.outerRadius
                controlY: root.centerY + root.sinA1 * root.outerRadius
                x: root.centerX + root.cosA1 * root.outerSideR
                y: root.centerY + root.sinA1 * root.outerSideR
            }

            PathLine {
                x: root.centerX + root.cosA1 * root.innerSideR
                y: root.centerY + root.sinA1 * root.innerSideR
            }

            PathQuad {
                controlX: root.centerX + root.cosA1 * root.innerRadius
                controlY: root.centerY + root.sinA1 * root.innerRadius
                x: root.centerX + Math.cos(root.a1 - root.dInner) * root.innerRadius
                y: root.centerY + Math.sin(root.a1 - root.dInner) * root.innerRadius
            }

            PathAngleArc {
                moveToStart: false
                centerX: root.centerX
                centerY: root.centerY
                radiusX: root.innerRadius
                radiusY: root.innerRadius
                startAngle: (root.a1 - root.dInner) * 180 / Math.PI
                sweepAngle: -(root.span - root.dInner * 2) * 180 / Math.PI
            }

            PathQuad {
                controlX: root.centerX + root.cosA0 * root.innerRadius
                controlY: root.centerY + root.sinA0 * root.innerRadius
                x: root.centerX + root.cosA0 * root.innerSideR
                y: root.centerY + root.sinA0 * root.innerSideR
            }

            PathLine {
                x: root.centerX + root.cosA0 * root.outerSideR
                y: root.centerY + root.sinA0 * root.outerSideR
            }

            PathQuad {
                controlX: root.centerX + root.cosA0 * root.outerRadius
                controlY: root.centerY + root.sinA0 * root.outerRadius
                x: root.centerX + Math.cos(root.a0 + root.dOuter) * root.outerRadius
                y: root.centerY + Math.sin(root.a0 + root.dOuter) * root.outerRadius
            }
        }
    }

    Item {
        id: iconBox

        width: 32
        height: 32
        x: root.centerX + Math.cos(root.angleRad) * root.radius - width / 2
        y: root.centerY + Math.sin(root.angleRad) * root.radius - height / 2
        scale: root.selected ? 1.12 : 1

        Behavior on scale {
            Anim {
                type: Anim.Emphasized
            }
        }

        MaterialIcon {
            anchors.centerIn: parent
            text: Radial.iconName(root.itemData)
            color: root.selected ? Colours.palette.onPrimary : Colours.palette.onSurface
            fontStyle: Tokens.font.icon.large

            Behavior on color {
                CAnim {}
            }
        }

        Image {
            anchors.centerIn: parent
            width: 21
            height: 21
            visible: status === Image.Ready && !/\.svg($|\?)/.test(String(source))
            source: Radial.iconUrl(root.itemData)
            asynchronous: true
            fillMode: Image.PreserveAspectFit
            sourceSize.width: 192
        }
    }

    StyledText {
        visible: root.keyText !== ""
        text: root.keyText
        width: implicitWidth
        height: implicitHeight
        color: root.selected ? Colours.palette.onPrimary : Colours.palette.onSurfaceVariant
        font: Tokens.font.label.builders.small.weight(Font.Medium).build()
        opacity: root.selected ? 0.9 : 0.65
        x: root.centerX + Math.cos(root.angleRad) * (root.outerRadius - 15) - width / 2
        y: root.centerY + Math.sin(root.angleRad) * (root.outerRadius - 15) - height / 2

        Behavior on opacity {
            CAnim {}
        }
    }
}
