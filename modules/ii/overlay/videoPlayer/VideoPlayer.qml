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
    // Keep fancyBorders: true so contentColumn stays at z: 0 (above parent MouseArea),
    // while transparentFrame: true makes frameBorder transparent behind live mpv video.
    fancyBorders: true
    transparentFrame: true
    allowCompactWidth: true
    showSelectionBorder: false
    showCenterButton: true
    showClickabilityButton: false
    clickthrough: true
    resizable: true
    draggable: GlobalStates.overlayOpen && !videoContent.controlsInteracting
    minimumWidth: 48
    minimumHeight: 36

    // Compute unscaled layout geometry directly (immune to OverlayContent.scale 1.08 -> 1.0 animation!)
    function syncViewport() {
        const container = root.contentItem?.parent;
        if (!container || container.width <= 0 || container.height <= 0) return;
        const localX = root.x + root.resizeMargin + container.x;
        const localY = root.y + root.resizeMargin + container.y;
        const screen = root.QsWindow.window?.screen ?? null;
        const mon = screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor;
        const ox = mon?.x ?? 0;
        const oy = mon?.y ?? 0;
        OverlayMpvService.updateViewportRect(
            localX,
            localY,
            ox + localX,
            oy + localY,
            container.width,
            container.height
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
        function onMediaLoadRequested(firstLoad) {
            // Auto-pin on first load so closing Super + G transitions directly to watch-only playback,
            // without overriding an explicit user unpin when switching videos.
            if (firstLoad && root.persistentStateEntry && !root.persistentStateEntry.pinned) {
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
        const stillOpen = Persistent.states.overlay.open.includes(root.identifier);
        OverlayContext.registerClickableWidget(root.contentItem, false);
        // Only tear down mpv and clear pinned state on explicit widget close (not when unpinned overlay unloads)
        if (!stillOpen) {
            if (root.persistentStateEntry) root.persistentStateEntry.pinned = false;
            OverlayContext.pin(root.identifier, false);
            OverlayMpvService.setWidgetOpen(false);
        }
    }

    contentItem: VideoPlayerContent {
        id: videoContent
        radius: root.contentRadius
        onGeometryUpdated: root.syncViewport()
    }
}
