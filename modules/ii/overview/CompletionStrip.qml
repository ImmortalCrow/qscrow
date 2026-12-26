pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common

// Compact command/path suggestions shown under the overview search field.
RowLayout {
    id: root

    property var entries: LauncherSearch.completions

    spacing: 6
    Layout.fillWidth: true
    Layout.leftMargin: 14
    Layout.rightMargin: 8
    Layout.bottomMargin: 6

    Repeater {
        model: Math.min(root.entries.length, 5)

        delegate: Rectangle {
            id: chip
            required property int index

            implicitHeight: 24
            implicitWidth: label.implicitWidth + 16
            radius: 8
            color: area.containsMouse
                ? Appearance.colors.colPrimaryContainer
                : Appearance.colors.colSurfaceContainerHigh

            Text {
                id: label
                anchors.centerIn: parent
                text: root.entries[chip.index]?.display ?? ""
                color: Appearance.colors.colOnSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
            }

            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: LauncherSearch.acceptCompletion(chip.index)
            }
        }
    }
}
