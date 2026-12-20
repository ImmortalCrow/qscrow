pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Type on the phone from the PC keyboard via KDE Connect's Remote Keyboard plugin.
 */
Item {
    id: root
    signal goBack()

    readonly property color okColor: "#4ade80"
    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)
    readonly property bool active: KdeConnectService.remoteKeyboardActive
    property string echo: ""

    function remember(text) {
        root.echo = (root.echo + text).slice(-240)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 10

        // ─── Header ─────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            RippleButton {
                implicitWidth: 36
                implicitHeight: 36
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: root.goBack()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: 19
                    color: Appearance.colors.colOnLayer1
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Type on Phone")
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer2
                elide: Text.ElideRight
            }

            Rectangle {
                implicitHeight: 26
                implicitWidth: statusRow.implicitWidth + 14
                radius: Appearance.rounding.full
                color: root.active ? Qt.alpha(root.okColor, 0.16) : Appearance.colors.colLayer1
                border.width: 1
                border.color: root.active ? Qt.alpha(root.okColor, 0.50) : root.surfaceBorder

                RowLayout {
                    id: statusRow
                    anchors.centerIn: parent
                    spacing: 5
                    MaterialSymbol {
                        text: root.active ? "keyboard" : "keyboard_off"
                        iconSize: 14
                        color: root.active ? root.okColor : Appearance.colors.colSubtext
                    }
                    StyledText {
                        text: root.active ? Translation.tr("Ready") : Translation.tr("Waiting")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                    }
                }
            }
        }

        // Info notice when phone keyboard isn't active
        Rectangle {
            visible: !root.active
            Layout.fillWidth: true
            implicitHeight: infoRow.implicitHeight + 14
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: root.surfaceBorder

            RowLayout {
                id: infoRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8
                MaterialSymbol {
                    text: "info"
                    iconSize: 17
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Switch your phone's input method to \"KDE Connect Remote Keyboard\" and tap a text field to start typing here.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }
            }
        }

        // ─── Key-capture Pad ────────────────────────────────────
        Rectangle {
            id: pad
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 160
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: keyCatcher.activeFocus
                ? Qt.alpha(Appearance.colors.colPrimary, 0.72)
                : root.surfaceBorder
            opacity: root.active ? 1.0 : 0.65

            Behavior on border.color { ColorAnimation { duration: 120 } }

            Item {
                id: keyCatcher
                anchors.fill: parent
                focus: true
                Component.onCompleted: keyCatcher.forceActiveFocus()

                Keys.onPressed: event => {
                    if (!root.active) {
                        event.accepted = false
                        return
                    }
                    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
                    const alt = (event.modifiers & Qt.AltModifier) !== 0
                    const shift = (event.modifiers & Qt.ShiftModifier) !== 0
                    const special = ({
                        [Qt.Key_Backspace]: "backspace", [Qt.Key_Tab]: "tab",
                        [Qt.Key_Left]: "left", [Qt.Key_Up]: "up", [Qt.Key_Right]: "right", [Qt.Key_Down]: "down",
                        [Qt.Key_PageUp]: "pageup", [Qt.Key_PageDown]: "pagedown",
                        [Qt.Key_Home]: "home", [Qt.Key_End]: "end",
                        [Qt.Key_Return]: "enter", [Qt.Key_Enter]: "enter",
                        [Qt.Key_Delete]: "delete", [Qt.Key_Escape]: "escape"
                    })[event.key]

                    if (special) {
                        KdeConnectService.sendRemoteKey(special, shift, ctrl, alt)
                        if (special === "backspace") root.echo = root.echo.slice(0, -1)
                        else if (special === "enter") root.remember("\n")
                    } else if (ctrl && event.key === Qt.Key_V) {
                        const text = Quickshell.clipboardText ?? ""
                        KdeConnectService.sendRemoteText(text)
                        root.remember(text)
                    } else if ((ctrl || alt) && event.key >= Qt.Key_A && event.key <= Qt.Key_Z) {
                        KdeConnectService.sendRemoteKey(String.fromCharCode(event.key).toLowerCase(), shift, ctrl, alt)
                    } else if (event.text.length > 0 && event.text.charCodeAt(0) >= 32) {
                        KdeConnectService.sendRemoteText(event.text)
                        root.remember(event.text)
                    } else {
                        event.accepted = false
                        return
                    }
                    event.accepted = true
                }

                TapHandler {
                    onTapped: keyCatcher.forceActiveFocus()
                }
            }

            StyledText {
                anchors.fill: parent
                anchors.margins: 14
                text: root.echo.length > 0
                    ? root.echo
                    : (keyCatcher.activeFocus
                        ? Translation.tr("Start typing…")
                        : Translation.tr("Click here, then type"))
                color: root.echo.length > 0 ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.normal
                wrapMode: Text.Wrap
                elide: Text.ElideLeft
                verticalAlignment: Text.AlignBottom
            }
        }

        // ─── Footer Actions ─────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Ctrl+V sends PC clipboard")
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
            }

            RippleButton {
                visible: root.echo.length > 0
                implicitHeight: 34
                implicitWidth: clearLbl.implicitWidth + 24
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: root.echo = ""
                contentItem: StyledText {
                    id: clearLbl
                    anchors.centerIn: parent
                    text: Translation.tr("Clear")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer1
                }
            }

            RippleButton {
                implicitHeight: 34
                implicitWidth: pasteRow.implicitWidth + 24
                enabled: root.active
                opacity: enabled ? 1.0 : 0.45
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                onClicked: {
                    const text = Quickshell.clipboardText ?? ""
                    KdeConnectService.sendRemoteText(text)
                    root.remember(text)
                    keyCatcher.forceActiveFocus()
                }
                contentItem: RowLayout {
                    id: pasteRow
                    anchors.centerIn: parent
                    spacing: 5
                    MaterialSymbol {
                        text: "content_paste"
                        iconSize: 15
                        color: Appearance.colors.colOnPrimary
                    }
                    StyledText {
                        text: Translation.tr("Paste")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnPrimary
                    }
                }
            }
        }
    }
}
