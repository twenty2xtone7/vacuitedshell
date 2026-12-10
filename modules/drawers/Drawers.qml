pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.session as Session

Variants {
    model: Screens.screens

    Scope {
        id: scope

        required property ShellScreen modelData

        Exclusions {
            screen: scope.modelData
            bar: content.bar
        }

        ContentWindow {
            id: content

            screen: scope.modelData
            sessionReveal: sessionWin.reveal
        }

        Session.SessionWindow {
            id: sessionWin

            screen: scope.modelData
            bar: content.bar
        }
    }
}
