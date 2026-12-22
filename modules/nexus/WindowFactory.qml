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

    function create(parent: Item, props: var): void {
        nexusComp.createObject(parent ?? dummy, props);
    }

    function openPage(pageIdx: int, subPageIdx: int): void {
        nexusComp.createObject(dummy, {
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
