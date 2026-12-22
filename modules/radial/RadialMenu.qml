pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// Full-screen radial menu overlay. Only exists on screen while open, so it
// does no work when closed.
Variants {
    id: root

    model: Screens.screens

    StyledWindow {
        id: win

        required property ShellScreen modelData

        screen: modelData
        name: "radial"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        // Modal input while open: keys go to this surface only, so an
        // activation keypress can never leak into the app behind the menu.
        // Drops back to None on close, restoring normal input.
        WlrLayershell.keyboardFocus: Radial.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        onVisibleChanged: {
            if (visible)
                keyForwarder.forceActiveFocus();
        }

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        visible: Radial.enabled && Radial.renderOpen && (Radial.screenName === "" || Radial.screenName === modelData.name)

        readonly property real itemSize: contentItem.Tokens.padding.extraLargeIncreased * 2
        readonly property real edgePadding: contentItem.Tokens.padding.extraLarge
        readonly property bool segmented: Radial.style === "segments"
        property int nightPanelIndex: -1

        // Menu origin, derived from the configured anchor
        readonly property point origin: {
            const w = modelData.width;
            const h = modelData.height;
            const m = edgePadding + itemSize / 2;
            switch (Radial.anchor) {
            case "top-left":
                return Qt.point(m, m);
            case "top":
                return Qt.point(w / 2, m);
            case "top-right":
                return Qt.point(w - m, m);
            case "left":
                return Qt.point(m, h / 2);
            case "right":
                return Qt.point(w - m, h / 2);
            case "bottom-left":
                return Qt.point(m, h - m);
            case "bottom":
                return Qt.point(w / 2, h - m);
            case "bottom-right":
                return Qt.point(w - m, h - m);
            default:
                return Qt.point(w / 2, h / 2);
            }
        }

        // Global radius cap, so a huge radius can never throw items away.
        // Individual items are then clamped into the screen below, which keeps
        // the fan shape intact when the menu is anchored near an edge/corner.
        readonly property real radius: {
            const w = modelData.width;
            const h = modelData.height;
            const maxR = Math.min(w, h) / 2 - itemSize - edgePadding;
            return Math.max(0, Math.min(Radial.radius, maxR));
        }

        // Keep a slot fully on screen by nudging its offset inwards
        function clampOffset(offset: point): point {
            const w = modelData.width;
            const h = modelData.height;
            const half = itemSize / 2;
            const minX = edgePadding + half;
            const maxX = w - edgePadding - half;
            const minY = edgePadding + half;
            const maxY = h - edgePadding - half;

            const ax = origin.x + offset.x;
            const ay = origin.y + offset.y;
            return Qt.point(
                offset.x + (maxX - minX < 0 ? 0 : Math.max(minX - ax, Math.min(maxX - ax, 0))),
                offset.y + (maxY - minY < 0 ? 0 : Math.max(minY - ay, Math.min(maxY - ay, 0)))
            );
        }

        // Returns the segment under a screen-space point, or -1 when the
        // pointer is in the centre hole or outside the arc band.
        function segmentAt(px: real, py: real): int {
            const count = Radial.items.length;
            if (!segmented || count === 0 || radius <= 0)
                return -1;
            const dx = px - origin.x;
            const dy = py - origin.y;
            const dist = Math.hypot(dx, dy);
            const thickness = Radial.segmentThickness;
            if (dist < Math.max(1, radius - thickness / 2 - 4) || dist > radius + thickness / 2 + 8)
                return -1;
            const step = 360 / count;
            const raw = Math.atan2(dy, dx) * 180 / Math.PI - Radial.startAngle;
            return Math.round(((raw % 360) + 360) % 360 / step) % count;
        }

        // Night mode's right-click surface. The slot itself only reports the
        // request; positioning and clamping stay with the full-screen host.
        function openNightPanel(index: int): void {
            if (index < 0 || index >= Radial.items.length || !Radial.isNightModeItem(Radial.items[index]))
                return;
            const offset = clampOffset(Radial.offsetFor(index, Radial.items.length, radius));
            nightPanel.anchorPoint = Qt.point(origin.x + offset.x, origin.y + offset.y);
            nightPanel.anchorRadius = itemSize / 2 + contentItem.Tokens.padding.small;
            nightPanel.open = true;
            nightPanelIndex = index;
        }

        function closeNightPanel(): void {
            nightPanel.open = false;
            nightPanelIndex = -1;
            if (Radial.open)
                keyForwarder.forceActiveFocus();
        }

        Connections {
            target: Radial

            function onOpenChanged(): void {
                if (!Radial.open)
                    win.closeNightPanel();
            }
        }

        // No scrim: the radial floats over the current view without dimming,
        // and clicks outside the menu still close it via the MouseArea below.

        // Keyboard activation: event-driven, only alive while the menu is
        // open. Matched keys are consumed (accepted); everything else passes
        // through unaccepted and behaves as before.
        Item {
            id: keyForwarder

            anchors.fill: parent
            focus: Radial.open

            Keys.onPressed: event => {
                if (!Radial.open)
                    return;
                if (event.key === Qt.Key_Escape) {
                    if (nightPanel.open) {
                        win.closeNightPanel();
                        event.accepted = true;
                        return;
                    }
                    Radial.hide();
                    event.accepted = true;
                    return;
                }
                // Leave chords to the system; Shift is fine (it shapes text).
                if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
                    return;
                const text = event.text ?? "";
                if (text.length === 1 && Radial.activateKey(text))
                    event.accepted = true;
            }
        }

        // Catches clicks outside the menu and tracks the pointer for
        // direction-based selection.
        MouseArea {
            id: input

            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            enabled: Radial.open

            onClicked: {
                if (win.segmented) {
                    const idx = win.segmentAt(mouseX, mouseY);
                    if (idx >= 0) {
                        Radial.activate(idx);
                        return;
                    }
                }
                Radial.hide();
            }
            onExited: if (!win.segmented) Radial.selectedIndex = -1
            onPositionChanged: {
                if (!win.segmented) {
                    const dx = mouseX - win.origin.x;
                    const dy = mouseY - win.origin.y;
                    const dist = Math.hypot(dx, dy);
                    const count = Radial.items.length;
                    if (dist < win.itemSize * 0.6 || count === 0) {
                        Radial.selectedIndex = -1;
                        return;
                    }
                    let angle = Math.atan2(dy, dx) * 180 / Math.PI - Radial.startAngle;
                    const step = 360 / count;
                    angle = ((Math.round(angle / step) * step) % 360 + 360) % 360;
                    Radial.selectedIndex = Math.min(count - 1, Math.round(angle / step));
                    return;
                }
                const index = win.segmentAt(mouseX, mouseY);
                if (index >= 0)
                    Radial.selectedIndex = index;
            }
        }

        // Segmented style floats on a soft scrim; the wallpaper otherwise
        // swallows the dark wedges.
        Rectangle {
            anchors.fill: parent
            visible: win.segmented
            color: Qt.rgba(0, 0, 0, 0.42)
        }

        // Items and centre button live in a container anchored at the origin
        Item {
            id: hub

            x: win.origin.x
            y: win.origin.y
            width: 1
            height: 1
            transformOrigin: Item.TopLeft
            property string transitionStyle: Radial.open ? Radial.openAnimation : Radial.closing ? Radial.closeAnimation : Radial.openAnimation
            scale: Radial.open ? 1 : Radial.initialScale(Radial.closing ? Radial.closeAnimation : Radial.openAnimation)
            opacity: Radial.open ? 1 : 0

            Behavior on scale {
                enabled: hub.transitionStyle !== "none"
                Anim {
                    duration: Radial.open ? Radial.openAnimationDuration : Radial.closeAnimationDuration
                    type: hub.transitionStyle === "fade" ? Anim.DefaultEffects : Anim.Emphasized
                }
            }
            Behavior on opacity {
                enabled: hub.transitionStyle !== "none"
                Anim {
                    duration: Radial.open ? Radial.openAnimationDuration : Radial.closeAnimationDuration
                    type: Anim.DefaultEffects
                }
            }

            Repeater {
                model: Radial.items

                delegate: Item {
                    id: delegateRoot

                    required property var modelData
                    required property int index

                    width: 1
                    height: 1

                    Segment {
                        visible: win.segmented
                        itemData: delegateRoot.modelData
                        index: delegateRoot.index
                        count: Radial.items.length
                        radius: win.radius
                        selected: Radial.selectedIndex === delegateRoot.index
                    }

                    Slot {
                        visible: !win.segmented
                        itemData: delegateRoot.modelData
                        index: delegateRoot.index
                        count: Radial.items.length
                        radius: win.radius
                        clampOffset: win.clampOffset
                        selected: Radial.selectedIndex === delegateRoot.index
                        expanded: Radial.selectedIndex === delegateRoot.index

                        onContextRequested: win.openNightPanel(delegateRoot.index)
                    }
                }
            }

            // Centre button: closes, or runs a configured action
            StyledRect {
                id: centre

                visible: !win.segmented
                width: win.itemSize * 0.62
                height: win.itemSize * 0.62
                x: -width / 2
                y: -height / 2
                scale: 1
                opacity: 1

                radius: Tokens.rounding.full
                color: Colours.palette.primary

                MaterialIcon {
                    anchors.centerIn: parent
                    text: Radial.centerAction === "close" ? "close" : "auto_awesome"
                    color: Colours.palette.onPrimary
                    fontStyle: Tokens.font.icon.large
                    rotation: Radial.open ? 0 : -180

                    Behavior on rotation {
                        NumberAnimation {
                            duration: 400
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                StateLayer {
                    radius: parent.radius
                    disabled: !Radial.open
                    color: Colours.palette.onPrimary
                    onClicked: Radial.activateCenter()
                }
            }
        }

        NightModePanel {
            id: nightPanel

            z: 100
            onDismissRequested: win.closeNightPanel()
        }
    }
}
