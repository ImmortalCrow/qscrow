pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    title: Translation.tr("Live Captions")
    showCenterButton: true
    showClickabilityButton: true
    minimumWidth: 360
    minimumHeight: 68

    onActuallyPinnedChanged: LiveCaptionsService.setPinned(root.actuallyPinned)

    Component.onCompleted: {
        LiveCaptionsService.setPinned(root.actuallyPinned)
    }

    Component.onDestruction: {
        if (root.persistentStateEntry) root.persistentStateEntry.pinned = false
        OverlayContext.registerClickableWidget(root.contentItem, false)
        OverlayContext.pin(root.identifier, false)
        LiveCaptionsService.teardown()
    }

    contentItem: LiveCaptionsContent {
        radius: root.contentRadius
        pinned: root.actuallyPinned
        isClickthrough: root.clickthrough
        onRequestPin: {
            if (!root.pinned) root.togglePinned()
        }
    }
}
