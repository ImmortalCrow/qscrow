import QtQuick
import qs.services
import qs.modules.common

/**
 * Remote-Access Mode quick toggle:
 * Keeps screen lock active while pausing DPMS screen-off and auto-suspend
 * so RustDesk / Sunshine / VNC / SSH stay reachable when away.
 */
QuickToggleModel {
    name: Translation.tr("Remote Mode")
    toggled: RemoteModeService.active
    icon: "cast_connected"
    statusText: toggled ? Translation.tr("Active") : Translation.tr("Off")

    mainAction: () => {
        RemoteModeService.toggle();
    }

    tooltipText: Translation.tr("Remote Mode — keeps screen lock active while pausing screen-off & sleep")
}
