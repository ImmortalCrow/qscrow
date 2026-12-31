import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

Rectangle { // Clickable indicator pill
    id: root
    property string icon: "api"
    property string text: ""
    property string tooltipText: ""
    property bool clickable: false
    signal clicked()

    implicitHeight: rowLayout.implicitHeight + 4 * 2
    implicitWidth: Math.min(rowLayout.implicitWidth + 8 * 2, 200)
    radius: Appearance.rounding.verysmall
    color: (root.clickable && mouseArea.containsMouse)
        ? Appearance.colors.colLayer2Hover
        : "transparent"

    RowLayout {
        id: rowLayout
        anchors.centerIn: parent
        spacing: 4

        MaterialSymbol {
            text: root.icon
            iconSize: Appearance.font.pixelSize.normal
            color: Appearance.m3colors.m3onSurface
        }
        StyledText {
            id: providerName
            Layout.maximumWidth: 160
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.m3colors.m3onSurface
            elide: Text.ElideRight
            text: root.text
            animateChange: true
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: root.clickable || (root.tooltipText?.length > 0)
        cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (root.clickable) root.clicked();
        }

        StyledToolTip {
            id: toolTip
            visible: root.tooltipText?.length > 0 && mouseArea.containsMouse
            extraVisibleCondition: false
            alternativeVisibleCondition: root.tooltipText?.length > 0 && mouseArea.containsMouse
            text: root.tooltipText
        }
    }
}
