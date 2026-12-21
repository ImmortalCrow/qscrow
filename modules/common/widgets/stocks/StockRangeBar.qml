pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root

    property var ranges: ["1D", "5D", "1M", "6M", "1Y"]
    property string activeRange: "1D"
    property color accentColor: Appearance.colors.colPrimary
    property color pillBgColor: Qt.alpha(root.accentColor, 0.22)
    property color inactiveBgColor: "transparent"
    property color inactiveTextColor: Appearance.colors.colOnSurfaceVariant
    property real barHeight: 24
    property real spacing: 4
    property real fontPixelSize: Appearance.font.pixelSize.smallest

    signal rangeSelected(string range)

    readonly property int rangeCount: root.ranges ? root.ranges.length : 0
    readonly property int activeIndex: {
        if (!root.ranges || root.ranges.length === 0) return -1
        return root.ranges.indexOf(root.activeRange)
    }
    readonly property real segmentWidth: root.rangeCount > 0
        ? Math.max(0, (root.width - root.spacing * Math.max(0, root.rangeCount - 1)) / root.rangeCount)
        : 0

    implicitWidth: Math.max(120, root.rangeCount * 36 + Math.max(0, root.rangeCount - 1) * root.spacing)
    implicitHeight: root.barHeight

    // Optional per-segment background pills when unselected segments have a visible fill
    RowLayout {
        anchors.fill: parent
        spacing: root.spacing
        visible: root.inactiveBgColor.a > 0

        Repeater {
            model: root.rangeCount
            delegate: Rectangle {
                required property int index
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                radius: Appearance.rounding.full
                color: root.inactiveBgColor
                opacity: index === root.activeIndex ? 0 : 1

                Behavior on opacity {
                    NumberAnimation { duration: 150 }
                }
            }
        }
    }

    // Smooth sliding active pill indicator
    Rectangle {
        id: activePill
        visible: root.activeIndex >= 0 && root.segmentWidth > 0
        x: Math.max(0, root.activeIndex) * (root.segmentWidth + root.spacing)
        y: 0
        width: root.segmentWidth
        height: root.height
        radius: Appearance.rounding.full
        color: root.pillBgColor

        Behavior on x {
            NumberAnimation {
                duration: 180
                easing.type: Easing.OutCubic
            }
        }
        Behavior on color {
            ColorAnimation { duration: 150 }
        }
    }

    // Segment labels and hit targets
    RowLayout {
        anchors.fill: parent
        spacing: root.spacing

        Repeater {
            model: root.ranges
            delegate: Item {
                id: segItem
                required property string modelData
                readonly property bool selected: modelData === root.activeRange

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1

                StyledText {
                    anchors.centerIn: parent
                    text: segItem.modelData
                    font.pixelSize: root.fontPixelSize
                    font.weight: segItem.selected ? Font.Bold : Font.Medium
                    color: segItem.selected ? root.accentColor : root.inactiveTextColor

                    Behavior on color {
                        ColorAnimation { duration: 150 }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.rangeSelected(segItem.modelData)
                }
            }
        }
    }
}
