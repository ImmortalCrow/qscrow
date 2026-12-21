pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root

    property string title: ""
    property real low: 0
    property real high: 0
    property real current: 0
    property string lowText: ""
    property string highText: ""
    property color accent: Appearance.colors.colPrimary
    property color titleColor: Appearance.colors.colOnSurfaceVariant
    property real titleOpacity: 0.78
    property color valueColor: Appearance.colors.colOnSurface
    property color trackColor: Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.18)
    property real fillOpacity: 0.78
    property color thumbBorderColor: Appearance.colors.colUiPopupBackground

    readonly property bool valid: root.low > 0 && root.high > root.low && root.current > 0
    readonly property real ratio: root.valid
        ? Math.max(0, Math.min(1, (root.current - root.low) / (root.high - root.low)))
        : 0.5

    spacing: 4

    RowLayout {
        Layout.fillWidth: true

        StyledText {
            text: root.title
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.Medium
            color: root.titleColor
            opacity: root.titleOpacity
        }

        Item { Layout.fillWidth: true }

        StyledText {
            text: root.valid ? `${root.lowText} – ${root.highText}` : "--"
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.DemiBold
            font.features: ({ "tnum": 1 })
            color: root.valueColor
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 8

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 4
            radius: 2
            color: root.trackColor

            Rectangle {
                width: parent.width * root.ratio
                height: parent.height
                radius: 2
                color: Qt.alpha(root.accent, root.fillOpacity)
            }
        }

        Rectangle {
            visible: root.valid
            x: Math.max(0, Math.min(parent.width - width, parent.width * root.ratio - width / 2))
            anchors.verticalCenter: parent.verticalCenter
            width: 8
            height: 8
            radius: 4
            color: root.accent
            border.width: 1.5
            border.color: root.thumbBorderColor
        }
    }
}
