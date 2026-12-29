import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    title: Translation.tr("Performance")
    opacity: 1
    fancyBorders: false
    transparentFrame: true
    allowCompactWidth: true
    resizable: false
    showClickabilityButton: false
    clickthrough: true
    actuallyClickable: false

    readonly property var cfg: Config.options.overlay.perfMonitor

    function savePosition(xPos = root.x, yPos = root.y, width = 0, height = 0) {
        root.persistentStateEntry.x = Math.round(xPos);
        root.persistentStateEntry.y = Math.round(yPos);
        root.persistentStateEntry.width = 0;
        root.persistentStateEntry.height = 0;
    }

    PerfSampler {
        id: hudSampler
        active: root.visible
    }

    Component.onCompleted: {
        OverlayContext.perfSampler = hudSampler;
        if (root.persistentStateEntry && !root.persistentStateEntry.clickthrough)
            root.persistentStateEntry.clickthrough = true;
    }
    Component.onDestruction: {
        if (OverlayContext.perfSampler === hudSampler)
            OverlayContext.perfSampler = null;
    }

    contentItem: PerfMonitorContent {
        id: hudContent
        sampler: hudSampler
    }
}
