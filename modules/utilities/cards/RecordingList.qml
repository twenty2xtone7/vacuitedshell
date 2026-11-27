pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.utils

ColumnLayout {
    id: root

    required property var props
    required property ScreenState screenState

    spacing: 0

    property var thumbnailUrls: ({})
    property var thumbnailRequests: []
    property var requestedPaths: ({})
    property string generatingPath: ""

    function djb2(value: string): string {
        let h = 5381;
        for (let i = 0; i < value.length; i++)
            h = (h * 33 + value.charCodeAt(i)) | 0;
        return (h >>> 0).toString(10);
    }

    function cacheFile(path: string): string {
        return `${Paths.cache}/recthumbs/${djb2(String(path))}.jpg`;
    }

    function requestThumbnail(path: string): void {
        // The helper writes to a predictable path, so an existing file needs no process at all.
        if (requestedPaths[path] || CUtils.fileExists(cacheFile(path)))
            return;
        requestedPaths[path] = true;
        thumbnailRequests.push(path);
        startNextThumbnail();
    }

    function startNextThumbnail(): void {
        if (thumbnailProcess.running || !visible || thumbnailRequests.length === 0)
            return;
        generatingPath = thumbnailRequests.shift();
        thumbnailProcess.running = true;
    }

    Process {
        id: thumbnailProcess

        command: ["python3", Paths.toLocalFile(Qt.resolvedUrl("../../../assets/scripts/recording_thumbnail.py")), root.generatingPath, `${Paths.cache}/recthumbs`]
        stdout: StdioCollector {
            onStreamFinished: {
                const urls = Object.assign({}, root.thumbnailUrls);
                urls[root.generatingPath] = text.trim();
                root.thumbnailUrls = urls;
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0) {
                const urls = Object.assign({}, root.thumbnailUrls);
                urls[root.generatingPath] = "";
                root.thumbnailUrls = urls;
            }
            Qt.callLater(root.startNextThumbnail);
        }
    }

    WrapperMouseArea {
        Layout.fillWidth: true

        cursorShape: Qt.PointingHandCursor
        onClicked: root.props.recordingListExpanded = !root.props.recordingListExpanded

        RowLayout {
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                text: "list"
                fontStyle: Tokens.font.icon.large
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: Tr.tr("Recordings")
                font: Tokens.font.body.medium
            }

            IconButton {
                icon: root.props.recordingListExpanded ? "unfold_less" : "unfold_more"
                type: IconButton.Text
                label.animate: true
                onClicked: root.props.recordingListExpanded = !root.props.recordingListExpanded
            }
        }
    }

    StyledListView {
        id: list

        model: FileSystemModel {
            path: Paths.recsdir
            nameFilters: ["recording_*.mp4"]
            sortReverse: true
        }

        Layout.fillWidth: true
        Layout.rightMargin: -Tokens.spacing.small
        implicitHeight: root.props.recordingListExpanded
            ? (45 + Tokens.spacing.small) * 5
            : (45 + Tokens.spacing.small) * 3
        spacing: Tokens.spacing.small
        clip: true

        StyledScrollBar.vertical: StyledScrollBar {
            flickable: list
        }

        delegate: RowLayout {
            id: recording

            required property FileSystemEntry modelData
            property string baseName
            readonly property bool expanded: root.props.recordingListExpanded
            readonly property bool previewVisible: root.visible && y + height >= list.contentY && y <= list.contentY + list.height
            readonly property bool thumbnailCached: CUtils.fileExists(root.cacheFile(modelData.path))
            readonly property string thumbnailUrl: root.thumbnailUrls[modelData.path] ?? (thumbnailCached ? "file://" + root.cacheFile(modelData.path) : "")
            readonly property bool thumbnailFailed: root.thumbnailUrls[modelData.path] === ""

            anchors.left: list.contentItem.left
            anchors.right: list.contentItem.right
            anchors.rightMargin: Tokens.spacing.small
            spacing: Tokens.spacing.extraSmall

            Component.onCompleted: {
                baseName = modelData.baseName;
            }

            Timer {
                interval: 100
                running: recording.previewVisible
                onTriggered: {
                    root.requestThumbnail(recording.modelData.path);
                    root.startNextThumbnail();
                }
            }

            ClippingRectangle {
                Layout.preferredWidth: 45
                Layout.preferredHeight: 45
                Layout.alignment: Qt.AlignVCenter
                radius: Tokens.rounding.small
                color: Colours.palette.m3surfaceContainerHighest

                Image {
                    id: preview

                    anchors.fill: parent
                    source: recording.thumbnailUrl
                    sourceSize.width: 135
                    sourceSize.height: 135
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    visible: preview.status !== Image.Ready
                    text: recording.thumbnailFailed || preview.status === Image.Error ? "videocam_off" : "movie"
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.rightMargin: Tokens.spacing.extraSmall
                text: {
                    const time = recording.baseName;
                    const matches = time.match(/^recording_(\d{4})(\d{2})(\d{2})_(\d{2})-(\d{2})-(\d{2})/);
                    if (!matches)
                        return time;
                    const date = new Date(...matches.slice(1));
                    date.setMonth(date.getMonth() - 1); // Woe (months start from 0)
                    const dateStr = date.toLocaleDateString(Qt.locale(), Locale.ShortFormat);
                    const timeStr = Tr.formatDateTime(date, Units.twelveHourClock ? "h:mm a" : "hh:mm");
                    // TRANSLATORS: %1 = date, %2 = time
                    return Tr.tr("Recording at %1 %2").arg(dateStr).arg(timeStr);
                }
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }

            IconButton {
                icon: "play_arrow"
                type: IconButton.Text
                onClicked: {
                    root.screenState.utilities = false;
                    root.screenState.sidebar = false;
                    Quickshell.execDetached([...GlobalConfig.general.apps.playback, recording.modelData.path]);
                }
            }

            IconButton {
                icon: "folder"
                type: IconButton.Text
                onClicked: {
                    root.screenState.utilities = false;
                    root.screenState.sidebar = false;
                    Quickshell.execDetached([...GlobalConfig.general.apps.explorer, recording.modelData.path]);
                }
            }

            IconButton {
                icon: "content_copy"
                type: IconButton.Text
                onClicked: Quickshell.execDetached(["wl-copy", "--type", "text/uri-list", "file://" + recording.modelData.path])
            }

            IconButton {
                icon: "delete_forever"
                type: IconButton.Text
                label.color: Colours.palette.m3error
                stateLayer.color: Colours.palette.m3error
                onClicked: root.props.recordingConfirmDelete = recording.modelData.path
            }
        }

        add: Transition {
            Anim {
                type: Anim.DefaultEffects
                property: "opacity"
                from: 0
                to: 1
            }
        }

        remove: Transition {
            Anim {
                type: Anim.DefaultEffects
                property: "opacity"
                to: 0
            }
        }

        displaced: Transition {
            Anim {
                type: Anim.DefaultEffects
                property: "opacity"
                to: 1
            }
            Anim {
                property: "y"
            }
        }

        Loader {
            asynchronous: true
            anchors.centerIn: parent

            opacity: list.count === 0 ? 1 : 0
            active: opacity > 0

            sourceComponent: ColumnLayout {
                spacing: Tokens.spacing.small

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: "scan_delete"
                    color: Colours.palette.m3outline
                    fontStyle: Tokens.font.icon.extraLarge

                    opacity: root.props.recordingListExpanded ? 1 : 0
                    scale: root.props.recordingListExpanded ? 1 : 0
                    Layout.preferredHeight: root.props.recordingListExpanded ? implicitHeight : 0

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    Behavior on scale {
                        Anim {}
                    }

                    Behavior on Layout.preferredHeight {
                        Anim {}
                    }
                }

                RowLayout {
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "scan_delete"
                        color: Colours.palette.m3outline

                        opacity: !root.props.recordingListExpanded ? 1 : 0
                        scale: !root.props.recordingListExpanded ? 1 : 0
                        Layout.preferredWidth: !root.props.recordingListExpanded ? implicitWidth : 0

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }

                        Behavior on scale {
                            Anim {}
                        }

                        Behavior on Layout.preferredWidth {
                            Anim {}
                        }
                    }

                    StyledText {
                        text: Tr.tr("No recordings found")
                        color: Colours.palette.m3outline
                    }
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        Behavior on implicitHeight {
            Anim {}
        }
    }
}
