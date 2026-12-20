import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    property string text: ""
    property string icon: ""
    property string tooltip: ""
    property Component rightAction: null
    property string badgeText: ""

    property alias placeholderText: textFieldWidget.placeholderText
    property alias inputText: textFieldWidget.text
    property alias textField: textFieldWidget

    Layout.fillWidth: true
    implicitHeight: mainLayout.implicitHeight + 20
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer2

    ColumnLayout {
        id: mainLayout
        anchors {
            fill: parent
            leftMargin: 14
            rightMargin: 14
            topMargin: 10
            bottomMargin: 10
        }
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MaterialSymbol {
                visible: root.icon.length > 0
                text: root.icon
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer2
                opacity: root.enabled ? 1 : 0.4
            }

            StyledText {
                Layout.fillWidth: true
                text: root.text
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: Appearance.colors.colOnLayer2
                opacity: root.enabled ? 1 : 0.4
                elide: Text.ElideRight
            }

            Rectangle {
                visible: root.badgeText.length > 0
                implicitWidth: badgeLbl.implicitWidth + 10
                implicitHeight: 20
                radius: Appearance.rounding.full
                color: Appearance.colors.colSecondaryContainer

                StyledText {
                    id: badgeLbl
                    anchors.centerIn: parent
                    text: root.badgeText
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }

            Loader {
                active: root.rightAction !== null
                visible: active
                sourceComponent: root.rightAction
            }
        }

        MaterialTextField {
            id: textFieldWidget
            Layout.fillWidth: true
            enabled: root.enabled
        }
    }

    StyledToolTip {
        text: root.tooltip
        extraVisibleCondition: root.tooltip.length > 0
    }
}
