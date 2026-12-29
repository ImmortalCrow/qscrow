pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Top bar Quick Countdown Reminders pill with interactive hover/click popup.
 */
MouseArea {
    id: root
    property bool vertical: false
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false

    readonly property bool hasReminders: RemindersService.count > 0
    implicitWidth: vertical ? Appearance.sizes.verticalBarWidth : contentRow.implicitWidth + 10
    implicitHeight: vertical ? contentRow.implicitHeight + 8 : Appearance.sizes.barHeight
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton

    property bool pinnedOpen: false
    readonly property bool popupHovered: Boolean(popupLoader.item?.hovered)
    readonly property bool shouldKeepOpen: root.pinnedOpen || root.containsMouse || root.popupHovered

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
            if (!root.shouldKeepOpen) popupLoader.active = false;
        }
    }

    GridLayout {
        id: contentRow
        anchors.centerIn: parent
        columns: root.vertical ? 1 : -1
        rowSpacing: 2
        columnSpacing: 4

        MaterialSymbol {
            Layout.alignment: Qt.AlignCenter
            text: root.hasReminders ? "alarm_on" : "alarm"
            iconSize: 15
            color: root.hasReminders && !root.contentColorOverridden
                ? Appearance.colors.colPrimary
                : root.contentColor
        }

        StyledText {
            visible: root.hasReminders && !root.vertical
            Layout.alignment: Qt.AlignVCenter
            text: RemindersService.nextCountdownText
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.family: Appearance.font.family.monospace
            font.weight: Font.DemiBold
            color: root.contentColor
        }
    }

    Loader {
        id: popupLoader
        active: false
        sourceComponent: RemindersPopup {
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
