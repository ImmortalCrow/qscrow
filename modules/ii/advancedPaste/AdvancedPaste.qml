pragma ComponentBehavior: Bound

import qs
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.modules.common
import qs.services
import qs.modules.ii.advancedPaste

/**
 * Owns the Advanced Paste popup window. The service (services/AdvancedPaste)
 * holds all state and the global trigger; this scope only keeps the layer
 * surface alive while the popup is open.
 */
Scope {
    id: root

    // A stuck popup must never survive a shell reload and hold the keyboard.
    // Calling AdvancedPaste.close() also instantiates the singleton eagerly so
    // its IPC handler and global shortcut register at shell startup.
    Component.onCompleted: {
        AdvancedPaste.close();
    }

    Loader {
        active: Config.ready && GlobalStates.advancedPasteOpen
        sourceComponent: AdvancedPastePanel {}
    }
}
