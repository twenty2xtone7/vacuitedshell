pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import Caelestia.Config
import Caelestia.Models
import Caelestia.State
import qs.components.misc
import qs.services

Singleton {
    id: root

    readonly property alias store: store
    readonly property alias list: store.notifs
    readonly property alias groups: store.groups
    readonly property bool dnd: PersistentState.doNotDisturb

    function hasFullscreen(): bool {
        return Hypr.focusedMonitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen === 2) ?? false;
    }

    function shouldShowPopup(): bool {
        if (PersistentState.doNotDisturb || ShellState.anySidebarOpen())
            return false;
        if (GlobalConfig.notifs.fullscreen === NotifsFullscreen.Off && hasFullscreen())
            return false;
        return true;
    }

    function clear(): void {
        store.clear();
    }

    function setDnd(enabled: bool): void {
        PersistentState.doNotDisturb = enabled;
    }

    function addCustomNotification(summary: string, body: string, appIcon: string, actions: list<var>, expanded: bool): var {
        const actionObjs = [];
        if (actions) {
            for (let i = 0; i < actions.length; i++) {
                const a = actions[i];
                const act = customActionComp.createObject(root, {
                    identifier: a.identifier ?? String(i),
                    text: a.text ?? "",
                    _cb: a.invoke ?? null
                });
                actionObjs.push(act);
            }
        }
        const backer = customNotifComp.createObject(root, {
            summary: summary,
            body: body,
            appIcon: appIcon,
            appName: "Quick Share",
            resident: true,
            actions: actionObjs
        });
        const notifData = store.add(backer, root.shouldShowPopup());
        const handle = customHandleComp.createObject(root, {
            _backer: backer,
            _notif: notifData,
            _actions: actionObjs,
            body: body
        });
        return handle;
    }

    Connections {
        function onDoNotDisturbChanged(): void {
            if (PersistentState.doNotDisturb)
                store.closePopups();
        }

        target: PersistentState
    }

    NotifStore {
        id: store
    }

    NotificationServer {
        keepOnReload: false
        actionsSupported: true
        actionIconsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true
        extraHints: ["x-caelestia-actions"]

        onNotification: notif => {
            store.add(notif, root.shouldShowPopup());
            if (!PersistentState.doNotDisturb && notif.appName !== "caelestia-cli" && !GlobalConfig.audio.sounds.disabledNotifApps.includes(notif.appName))
                Audio.playNotification();
        }
    }

    Component {
        id: customActionComp

        QtObject {
            property string identifier: ""
            property string text: ""
            property var _cb: null

            function invoke(): void {
                if (typeof _cb === "function")
                    _cb();
            }
        }
    }

    Component {
        id: customNotifComp

        QtObject {
            property string summary: ""
            property string body: ""
            property string appIcon: ""
            property string appName: ""
            property string image: ""
            property var hints: ({})
            property real expireTimeout: 0
            property int urgency: NotificationUrgency.Normal
            property bool resident: false
            property bool hasActionIcons: false
            property bool tracked: true
            property list<var> actions: []

            signal closed()

            function dismiss(): void {
                closed();
            }
        }
    }

    Component {
        id: customHandleComp

        QtObject {
            property var _backer: null
            property var _notif: null
            property var _actions: []
            property string body: ""

            onBodyChanged: {
                if (_backer && _backer.body !== body)
                    _backer.body = body;
            }

            function close(): void {
                if (_notif)
                    _notif.dismiss();
                if (_backer) {
                    _backer.closed();
                    _backer.destroy();
                    _backer = null;
                }
                for (let i = 0; i < _actions.length; i++) {
                    if (_actions[i])
                        _actions[i].destroy();
                }
                _actions = [];
                destroy();
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clearNotifs"
        description: "Clear all notifications"
        onPressed: store.clear()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "toggleDnd"
        description: "Toggle do not disturb mode"
        onPressed: {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }
    }

    InternalIpc.Handler {
        function clear(): void {
            store.clear();
        }

        function isDndEnabled(): bool {
            return PersistentState.doNotDisturb;
        }

        function toggleDnd(): void {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }

        function enableDnd(): void {
            PersistentState.doNotDisturb = true;
        }

        function disableDnd(): void {
            PersistentState.doNotDisturb = false;
        }

        target: "notifs"
    }
}
