pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.modules.nexus

Singleton {
    id: root

    property var activeWindow: null

    function create(parent: Item, props: var): void {
        if (root.activeWindow)
            return;
        const win = nexusComp.createObject(parent ?? dummy, props ?? {});
        if (win)
            root.activeWindow = win;
    }

    function toggle(): void {
        if (root.activeWindow) {
            const win = root.activeWindow;
            root.activeWindow = null;
            win.destroy();
        } else {
            root.create();
        }
    }

    function openPage(pageIdx: int, subPageIdx: int): void {
        root.activeWindow = nexusComp.createObject(dummy, {
            initialPageIdx: pageIdx,
            initialSubPageIdx: subPageIdx
        });
    }

    QtObject {
        id: dummy
    }

    Timer {
        id: gcTimer

        interval: 600
        repeat: false
        onTriggered: gc()
    }

    Component {
        id: nexusComp

        FloatingWindow {
            id: win

            property int initialPageIdx: 0
            property int initialSubPageIdx: -1

            color: Colours.tPalette.surface
            surfaceFormat.opaque: false

            onVisibleChanged: {
                if (!visible) {
                    if (root.activeWindow === win)
                        root.activeWindow = null;
                    destroy();
                    gcTimer.restart();
                }
            }

            implicitWidth: nexus.implicitWidth
            implicitHeight: nexus.implicitHeight

            minimumSize.width: contentItem.Tokens.sizes.nexus.minWidth
            minimumSize.height: contentItem.Tokens.sizes.nexus.minHeight

            contentItem.Config.screen: screen.name
            contentItem.Tokens.screen: screen.name

            title: Tr.tr("Nexus — %1").arg(PageRegistry.pages[nexus.nState.currentPageIdx].label)

            Nexus {
                id: nexus

                anchors.fill: parent
                nState.screen: win.screen
                nState.isWindow: true
                nState.currentPageIdx: win.initialPageIdx
                nState.pendingSubPageIdx: win.initialSubPageIdx
                onClose: {
                    if (root.activeWindow === win)
                        root.activeWindow = null;
                    win.destroy();
                    gcTimer.restart();
                }
            }

            Behavior on color {
                CAnim {}
            }
        }
    }
}
