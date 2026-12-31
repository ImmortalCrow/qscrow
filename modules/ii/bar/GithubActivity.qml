pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

MouseArea {
    id: root
    property bool vertical: false
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false

    implicitWidth: vertical ? Appearance.sizes.verticalBarWidth : contentRow.implicitWidth + 10
    implicitHeight: vertical ? contentRow.implicitHeight + 8 : Appearance.sizes.barHeight
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton

    property bool pinnedOpen: false
    readonly property bool popupHovered: Boolean(popupLoader.item?.hovered)
    readonly property bool popupEditing: Boolean(popupLoader.item?.editingUsername)
    readonly property bool shouldKeepOpen: root.pinnedOpen || root.containsMouse || root.popupHovered || root.popupEditing

    onShouldKeepOpenChanged: {
        if (root.shouldKeepOpen) {
            closeGraceTimer.stop();
            popupLoader.active = true;
        } else {
            closeGraceTimer.restart();
        }
    }

    onClicked: {
        root.pinnedOpen = !root.pinnedOpen;
        if (root.pinnedOpen) {
            closeGraceTimer.stop();
            popupLoader.active = true;
        } else {
            popupLoader.active = false;
        }
    }

    Timer {
        id: closeGraceTimer
        interval: 260
        repeat: false
        onTriggered: {
            if (!root.shouldKeepOpen) {
                popupLoader.active = false;
            }
        }
    }

    function levelColor(level) {
        switch (level) {
        case 1: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.72);
        case 2: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.48);
        case 3: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.22);
        case 4: return Appearance.colors.colPrimary;
        default: return ColorUtils.transparentize(root.contentColor, 0.8);
        }
    }

    GridLayout {
        id: contentRow
        anchors.centerIn: parent
        columns: root.vertical ? 1 : -1
        rowSpacing: 3
        columnSpacing: 4

        MaterialSymbol {
            Layout.alignment: Qt.AlignCenter
            text: "code"
            iconSize: 15
            color: root.contentColor
        }

        Row {
            visible: !root.vertical
            Layout.alignment: Qt.AlignVCenter
            spacing: 2
            Repeater {
                model: GithubActivityService.last7.length > 0 ? GithubActivityService.last7 : [0, 0, 0, 0, 0, 0, 0]
                delegate: Rectangle {
                    required property var modelData
                    width: 7
                    height: 7
                    radius: 2
                    color: root.levelColor(typeof modelData === "object" ? (modelData.level ?? 0) : 0)
                }
            }
        }
    }

    Loader {
        id: popupLoader
        active: false
        sourceComponent: GithubActivityPopup {
            anchor {
                window: root.QsWindow.window
                item: root
                gravity: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
                edges: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
            }
            onPopupClosed: {
                root.pinnedOpen = false;
                popupLoader.active = false;
            }
        }
    }
}
