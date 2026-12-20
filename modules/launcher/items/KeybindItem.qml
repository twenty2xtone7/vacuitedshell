import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.launcher.services
import Caelestia.Scheme

Item {
    id: root

    required property var list
    required property var modelData

    function clicked() {
        if (!root.modelData || (!root.modelData.action && !root.modelData.cmd && !root.modelData.lua))
            return;
        root.list.screenState.launcher = false;
        Keybinds.execute(root.modelData);
    }

    implicitHeight: Tokens.sizes.launcher.itemHeight
    width: root.list ? root.list.width : (parent ? parent.width : 0)

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: root.clicked()
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.margins: Tokens.padding.small

        MaterialIcon {
            id: icon

            text: "keyboard"
            fontStyle: Tokens.font.icon.builders.large.scale(1.3).build()

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
        }

        ColumnLayout {
            anchors.left: icon.right
            anchors.leftMargin: Tokens.spacing.medium
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: (modelData && modelData.bind) ? modelData.bind : qsTr("No keybinds")
                font: Tokens.font.body.medium
                color: Colours.palette.onSurface
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: (modelData && modelData.description) ? modelData.description : ((modelData && modelData.action) ? modelData.action : "")
                font: Tokens.font.body.small
                color: Colours.palette.outline
                elide: Text.ElideRight
            }
        }
    }
}
