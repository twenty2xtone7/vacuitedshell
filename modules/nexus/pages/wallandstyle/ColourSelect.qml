import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.modules.nexus.common
import qs.modules.launcher.services

PageBase {
    id: root

    title: Tr.tr("Colours")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Variants {
            id: schemeItems
            model: Schemes.list
            MenuItem {
                required property var modelData
                text: `${modelData.name} ${modelData.flavour}`
                onClicked: Colours.setScheme(modelData.name, modelData.flavour)
            }
        }

        SectionHeader {
            first: true
            text: qsTr("General")
        }

        ToggleRow {
            first: true
            Layout.fillWidth: true
            text: Tr.tr("Smart scheme mode")
            subtext: Tr.tr("Pick light or dark mode based on the wallpaper")
            checked: LibConfig.smartMode
            onToggled: LibConfig.smartMode = checked
        }

        ToggleRow {
            last: true
            Layout.fillWidth: true
            text: Tr.tr("Smart scheme flavour")
            subtext: Tr.tr("Derive the dynamic scheme flavour from the wallpaper")
            checked: LibConfig.smartFlavour
            onToggled: LibConfig.smartFlavour = checked
        }

        SectionHeader {
            text: qsTr("Scheme Settings")
        }

        SelectRow {
            first: true
            last: true
            label: qsTr("Colour Scheme")
            subtext: qsTr("Select your base colour scheme style")
            menuItems: schemeItems.instances
            active: {
                const current = Colours.scheme + " " + Colours.flavour;
                const list = menuItems;
                for (let i = 0; i < list.length; i++) {
                    if (list[i].text === current)
                        return list[i];
                }
                return null;
            }
            fallbackText: Colours.scheme + " " + Colours.flavour
        }
    }
}
