pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components.controls
import qs.services
import Caelestia.Scheme

IconButton {
    id: root

    property bool translucent: true
    property real scaleFactor: 1.0
    readonly property real s: Math.max(0.65, scaleFactor > 0 ? scaleFactor : 1.0)

    font: Tokens.font.icon.builders.medium.scale(s).build()
    padding: type === IconButton.Text
        ? Math.max(2, Math.round(Tokens.padding.extraSmall / 2 * s))
        : Math.max(4, Math.round(Tokens.padding.small * s))

    activeColour: translucent
        ? Qt.alpha(type === IconButton.Filled ? Colours.palette.primary : Colours.palette.secondary, (Colours.mode === Colours.Light) ? 0.82 : 0.72)
        : (type === IconButton.Filled ? Colours.palette.primary : Colours.palette.secondary)

    inactiveColour: {
        if (translucent) {
            if (!isToggle && type === IconButton.Filled)
                return Qt.alpha(Colours.palette.primary, (Colours.mode === Colours.Light) ? 0.82 : 0.72);
            if (type === IconButton.Filled)
                return Qt.alpha(Colours.palette.primaryContainer, (Colours.mode === Colours.Light) ? 0.70 : 0.50);
            if (type === IconButton.Tonal)
                return Qt.alpha(Colours.palette.secondaryContainer, (Colours.mode === Colours.Light) ? 0.62 : 0.44);
            return "transparent";
        }
        if (!isToggle && type === IconButton.Filled)
            return Colours.palette.primary;
        if (type === IconButton.Filled)
            return Colours.palette.primaryContainer;
        return type === IconButton.Tonal ? Colours.palette.secondaryContainer : "transparent";
    }

    activeOnColour: type === IconButton.Filled
        ? Colours.palette.onPrimary
        : (type === IconButton.Tonal ? Colours.palette.onSecondary : Colours.palette.primary)

    inactiveOnColour: {
        if (!isToggle && type === IconButton.Filled)
            return Colours.palette.onPrimary;
        if (type === IconButton.Filled)
            return Colours.palette.onPrimaryContainer;
        return type === IconButton.Tonal ? Colours.palette.onSecondaryContainer : Colours.palette.onSurfaceVariant;
    }

    disabledColour: translucent
        ? Qt.alpha(Colours.palette.surfaceContainerHigh, (Colours.mode === Colours.Light) ? 0.48 : 0.38)
        : Qt.alpha(Colours.palette.onSurface, 0.14)
    disabledOnColour: Qt.alpha(Colours.palette.onSurface, 0.50)
}
