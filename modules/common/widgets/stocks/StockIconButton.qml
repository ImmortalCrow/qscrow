pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root

    property string icon: ""
    property int btnSize: 28
    property real iconScale: 0.58
    property bool spinning: false
    property bool activeAnimation: root.visible
    property color iconColor: Appearance.colors.colOnSurface
    property color bgColor: Appearance.colors.colSurfaceContainerLow

    signal pressed()
    signal clicked()

    implicitWidth: root.btnSize
    implicitHeight: root.btnSize
    radius: Appearance.rounding.full
    color: btnMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : root.bgColor

    Behavior on color { ColorAnimation { duration: 120 } }

    MaterialSymbol {
        anchors.centerIn: parent
        text: root.icon
        iconSize: Math.round(root.btnSize * root.iconScale)
        color: root.iconColor

        RotationAnimation on rotation {
            from: 0
            to: 360
            duration: 800
            loops: Animation.Infinite
            alwaysRunToEnd: true
            running: root.spinning && root.activeAnimation
        }
    }

    MouseArea {
        id: btnMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: root.pressed()
        onClicked: root.clicked()
    }
}
