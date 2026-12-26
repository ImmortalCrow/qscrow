import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Material password field with an eye trailing button.
 *
 * The eye toggles between the masked and visible text without changing the
 * password value; callers keep the same `text` binding and onTextChanged
 * wiring they used with MaterialTextField.
 */
Item {
    id: root

    property alias text: field.text
    property alias placeholderText: field.placeholderText
    property alias inputMethodHints: field.inputMethodHints
    property bool revealed: false
    readonly property var visibilityButton: revealButton

    signal accepted()

    Layout.fillWidth: true
    implicitHeight: field.implicitHeight

    MaterialTextField {
        id: field
        anchors.fill: parent
        rightPadding: 46
        echoMode: root.revealed ? TextInput.Normal : TextInput.Password
        onAccepted: root.accepted()
    }

    RippleButton {
        id: revealButton
        objectName: "passwordVisibilityToggle"
        anchors {
            right: parent.right
            rightMargin: 4
            verticalCenter: parent.verticalCenter
        }
        width: 32
        height: 32
        buttonRadius: Appearance.rounding.full
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colTertiaryContainer
        colRipple: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.8)
        onClicked: root.revealed = !root.revealed
        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: root.revealed ? "visibility_off" : "visibility"
            iconSize: 18
            color: Appearance.colors.colOnSurfaceVariant
        }
    }
}
