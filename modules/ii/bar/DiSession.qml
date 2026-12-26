import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item {
    id: diSessionRoot
    required property Item di
    anchors.fill: parent
    
    readonly property var actions: [
        { icon: "lock",              label: Translation.tr("Lock"),     action: () => Session.lock() },
        { icon: "dark_mode",         label: Translation.tr("Sleep"),    action: () => Session.suspend() },
        { icon: "restart_alt",       label: Translation.tr("Reboot"),   action: () => Session.reboot() },
        { icon: "power_settings_new", label: Translation.tr("Shutdown"), action: () => Session.poweroff() }
    ]

    property int focusedIndex: 0

    function confirmCurrent() {
        diSessionRoot.actions[diSessionRoot.focusedIndex].action()
        GlobalStates.diSessionOpen = false
    }

    function close() {
        GlobalStates.diSessionOpen = false
    }

    focus: true
    onVisibleChanged: if (visible) diSessionRoot.forceActiveFocus()
    Component.onCompleted: if (diSessionRoot.visible) diSessionRoot.forceActiveFocus()

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
            diSessionRoot.focusedIndex = (diSessionRoot.focusedIndex - 1 + diSessionRoot.actions.length) % diSessionRoot.actions.length
            event.accepted = true
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_Tab) {
            diSessionRoot.focusedIndex = (diSessionRoot.focusedIndex + 1) % diSessionRoot.actions.length
            event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            diSessionRoot.confirmCurrent()
            event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
            diSessionRoot.close()
            event.accepted = true
        }
    }

    RowLayout {
        anchors.centerIn: parent
        spacing: 8

        Repeater {
            model: diSessionRoot.actions
            delegate: Item {
                id: actionDelegate
                required property var modelData
                required property int index
                implicitWidth: 34
                implicitHeight: 34

                readonly property bool isFocused: diSessionRoot.focusedIndex === actionDelegate.index

                MaterialShapeWrappedMaterialSymbol {
                    anchors.fill: parent
                    wrappedShape: MaterialShape.Shape.Cookie12Sided
                    text: actionDelegate.modelData.icon
                    iconSize: 18
                    fill: actionDelegate.isFocused ? 1 : 0
                    padding: 4
                    color: actionDelegate.isFocused ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
                    colSymbol: actionDelegate.isFocused ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1

                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on colSymbol { ColorAnimation { duration: 150 } }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: diSessionRoot.focusedIndex = actionDelegate.index
                    onClicked: {
                        diSessionRoot.focusedIndex = actionDelegate.index
                        diSessionRoot.confirmCurrent()
                    }
                }
            }
        }
    }
}