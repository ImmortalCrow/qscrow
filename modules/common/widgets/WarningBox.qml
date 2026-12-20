import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    property alias materialIcon: icon.text
    property alias text: warningText.text
    default property alias boxData: buttonRow.data

    Layout.fillWidth: true
    radius: Appearance.rounding.normal
    color: Appearance.colors.colErrorContainer
    implicitWidth: mainRowLayout.implicitWidth + mainRowLayout.anchors.margins * 2
    implicitHeight: mainRowLayout.implicitHeight + mainRowLayout.anchors.margins * 2

    RowLayout {
        id: mainRowLayout
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        MaterialShapeWrappedMaterialSymbol {
            id: icon
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignTop
            text: "warning"
            shape: MaterialShape.Shape.Cookie12Sided
            iconSize: 18
            padding: 6
            color: Appearance.colors.colError
            colSymbol: Appearance.colors.colOnError
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                id: warningText
                Layout.fillWidth: true
                color: Appearance.colors.colOnErrorContainer
                font.pixelSize: Appearance.font.pixelSize.small
                wrapMode: Text.Wrap
            }

            RowLayout {
                id: buttonRow
                Layout.fillWidth: true
                spacing: 8
                visible: children.length > 0
            }
        }
    }
}
