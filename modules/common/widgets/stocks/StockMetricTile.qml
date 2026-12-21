pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root

    property string icon: ""
    property string label: ""
    property string value: "--"
    property color bgColor: Appearance.colors.colSurfaceContainerLow
    property color iconColor: Appearance.colors.colPrimary
    property real iconOpacity: 1.0
    property real iconSize: 12
    property color labelColor: Appearance.colors.colOnSurfaceVariant
    property real labelOpacity: 0.75
    property color valueColor: Appearance.colors.colOnSurface
    property real verticalPadding: 5

    radius: Appearance.rounding?.small ?? 10
    color: root.bgColor
    implicitHeight: 42

    ColumnLayout {
        anchors {
            fill: parent
            leftMargin: 8
            rightMargin: 8
            topMargin: root.verticalPadding
            bottomMargin: root.verticalPadding
        }
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            spacing: 3

            MaterialSymbol {
                visible: root.icon.length > 0
                text: root.icon
                iconSize: root.iconSize
                color: root.iconColor
                opacity: root.iconOpacity
            }

            StyledText {
                Layout.fillWidth: true
                text: root.label
                font.pixelSize: 10
                color: root.labelColor
                opacity: root.labelOpacity
                elide: Text.ElideRight
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: root.value
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Bold
            font.features: ({ "tnum": 1 })
            color: root.valueColor
            elide: Text.ElideRight
        }
    }
}
