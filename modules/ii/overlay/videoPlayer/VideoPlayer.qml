pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    title: Translation.tr("Video Player")
    fancyBorders: false
    showCenterButton: true
    showClickabilityButton: false
    clickthrough: true
    resizable: true
    minimumWidth: 380
    minimumHeight: 240

    function syncViewport() {
        if (!root.contentItem || root.contentItem.width <= 0 || root.contentItem.height <= 0) return;
        const pt = root.contentItem.mapToItem(null, 0, 0);
        const screen = root.QsWindow.window?.screen ?? null;
        const mon = screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor;
        const ox = mon?.x ?? 0;
        const oy = mon?.y ?? 0;
        OverlayMpvService.updateViewportRect(
            pt.x,
            pt.y,
            ox + pt.x,
            oy + pt.y,
            root.contentItem.width,
            root.contentItem.height
        );
    }

    onActuallyPinnedChanged: OverlayMpvService.setWidgetPinned(root.actuallyPinned)
    onXChanged: root.syncViewport()
    onYChanged: root.syncViewport()
    onWidthChanged: root.syncViewport()
    onHeightChanged: root.syncViewport()
    onResizingChanged: root.syncViewport()

    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            Qt.callLater(root.syncViewport);
        }
    }

    Connections {
        target: OverlayMpvService
        function onMediaLoadRequested() {
            // Auto-pin when media is loaded so closing Super + G transitions directly to watch-only playback
            if (root.persistentStateEntry && !root.persistentStateEntry.pinned) {
                root.persistentStateEntry.pinned = true;
            }
            Qt.callLater(root.syncViewport);
        }
        function onRequestResize(targetW, targetH) {
            if (!root.persistentStateEntry) return;
            const w = Math.max(root.minimumWidth, Math.round(targetW));
            const h = Math.max(root.minimumHeight, Math.round(targetH));
            root.persistentStateEntry.width = w;
            root.persistentStateEntry.height = h;
            if (root.contentItem && root.contentItem.parent) {
                root.contentItem.parent.implicitWidth = w;
                root.contentItem.parent.implicitHeight = h;
            }
            Qt.callLater(root.syncViewport);
        }
    }

    Component.onCompleted: {
        OverlayMpvService.setWidgetOpen(true);
        OverlayMpvService.setWidgetPinned(root.actuallyPinned);
        Qt.callLater(root.syncViewport);
    }

    Component.onDestruction: {
        if (root.persistentStateEntry) root.persistentStateEntry.pinned = false;
        OverlayContext.registerClickableWidget(root.contentItem, false);
        OverlayContext.pin(root.identifier, false);
        OverlayMpvService.setWidgetOpen(false);
    }

    contentItem: VideoPlayerContent {
        radius: root.contentRadius
        onGeometryUpdated: root.syncViewport()
    }
}
