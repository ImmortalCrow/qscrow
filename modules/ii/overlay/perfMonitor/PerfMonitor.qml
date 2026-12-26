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
    }
    Component.onDestruction: {
        if (OverlayContext.perfSampler === hudSampler)
            OverlayContext.perfSampler = null;
    }

    contentItem: PerfMonitorContent {
        id: hudContent
        sampler: hudSampler
    }

    readonly property string corner: root.cfg.anchor ?? "none"
    readonly property bool snapped: ["topLeft", "topRight", "bottomLeft", "bottomRight"].includes(root.corner)
    readonly property real snapMargin: root.cfg.snapMargin ?? 16
    readonly property real snapX: root.corner.endsWith("Left")
        ? root.snapMargin
        : (root.parent?.width ?? 0) - root.width - root.snapMargin
    readonly property real snapY: root.corner.startsWith("top")
        ? root.snapMargin
        : (root.parent?.height ?? 0) - root.height - root.snapMargin

    function snapTo(corner) {
        Config.options.overlay.perfMonitor.anchor = corner;
    }
    onDraggingChanged: {
        if (root.dragging && root.snapped)
            Config.options.overlay.perfMonitor.anchor = "none";
    }

    Binding {
        target: root
        property: "x"
        value: Math.round(root.snapX)
        when: root.snapped && !root.dragging
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: root
        property: "y"
        value: Math.round(root.snapY)
        when: root.snapped && !root.dragging
        restoreMode: Binding.RestoreNone
    }

    onSnapXChanged: snapSaveTimer.restart()
    onSnapYChanged: snapSaveTimer.restart()
    Timer {
        id: snapSaveTimer
        interval: 500
        onTriggered: {
            if (root.snapped && !root.dragging)
                root.savePosition(Math.round(root.snapX), Math.round(root.snapY));
        }
    }

    titleExtraComponent: Component {
        RowLayout {
            spacing: 0

            Repeater {
                model: [
                    { "corner": "topLeft", "icon": "north_west", "name": Translation.tr("Top left") },
                    { "corner": "topRight", "icon": "north_east", "name": Translation.tr("Top right") },
                    { "corner": "bottomLeft", "icon": "south_west", "name": Translation.tr("Bottom left") },
                    { "corner": "bottomRight", "icon": "south_east", "name": Translation.tr("Bottom right") }
                ]
                delegate: RippleButton {
                    id: snapButton
                    required property var modelData
                    implicitWidth: 30
                    implicitHeight: 30
                    buttonRadius: height / 2
                    toggled: root.corner === snapButton.modelData.corner
                    colBackgroundToggled: Appearance.colors.colSecondaryContainer
                    colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                    colRippleToggled: Appearance.colors.colSecondaryContainerActive
                    onClicked: root.snapTo(snapButton.modelData.corner)

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: snapButton.modelData.icon
                        iconSize: 18
                        color: snapButton.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                    }
                    StyledToolTip {
                        text: Translation.tr("Snap to %1").arg(snapButton.modelData.name)
                    }
                }
            }
        }
    }
}
