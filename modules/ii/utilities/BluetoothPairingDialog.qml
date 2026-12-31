pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Interactive Material 3 Bluetooth Pairing Dialog backed by BluetoothAgent (org.bluez.Agent1).
 * Handles passkey confirmation, PIN entry, service authorization, and keyboard display codes.
 */
Scope {
    id: root

    Loader {
        active: BluetoothAgent.active
        sourceComponent: PanelWindow {
            id: win

            WlrLayershell.namespace: "quickshell:btPairing"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: BluetoothAgent.mode === "pin"
                ? WlrKeyboardFocus.OnDemand
                : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"

            anchors {
                top: true
            }
            margins.top: Appearance.sizes.barHeight + 18

            implicitWidth: card.implicitWidth + Appearance.sizes.elevationMargin * 2
            implicitHeight: card.implicitHeight + Appearance.sizes.elevationMargin * 2

            readonly property string formattedPasskey: {
                const raw = BluetoothAgent.passkey;
                if (raw.length === 6 && /^\d{6}$/.test(raw))
                    return raw.slice(0, 3) + " " + raw.slice(3);
                return raw;
            }

            Component.onCompleted: {
                if (BluetoothAgent.mode === "pin") {
                    Qt.callLater(() => pinInput.forceActiveFocus());
                }
            }

            StyledRectangularShadow {
                target: card
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                implicitWidth: 344
                implicitHeight: contentCol.implicitHeight + 32
                radius: Appearance.rounding.verylarge
                color: Config.options.background.widgets.glass.enable
                    ? ColorUtils.transparentize(Appearance.colors.colLayer1, 0.25)
                    : Appearance.colors.colLayer1
                border.width: 1
                border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

                WindowGlass {
                    anchors.fill: parent
                    cardRadius: parent.radius
                    tint: parent.color
                }

                ColumnLayout {
                    id: contentCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 16
                    }
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: 18
                            color: Appearance.colors.colPrimaryContainer

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "bluetooth_searching"
                                iconSize: 20
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Bluetooth Pairing")
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer1
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: BluetoothAgent.deviceName
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                        text: {
                            switch (BluetoothAgent.mode) {
                            case "confirm":
                                return Translation.tr("Confirm that this passkey is shown on the device:");
                            case "display":
                                return Translation.tr("Type this passkey on the device and press Enter:");
                            case "pin":
                                return Translation.tr("Enter the pairing PIN for this device:");
                            default:
                                return Translation.tr("Allow this Bluetooth device to pair and connect?");
                            }
                        }
                    }

                    // Large monospace passkey display (confirm / display modes)
                    Rectangle {
                        visible: (BluetoothAgent.mode === "confirm" || BluetoothAgent.mode === "display")
                            && win.formattedPasskey.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colLayer2

                        StyledText {
                            anchors.centerIn: parent
                            text: win.formattedPasskey
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 28
                            font.weight: Font.Bold
                            font.letterSpacing: 3
                            color: Appearance.colors.colPrimary
                        }
                    }

                    // PIN entry input (pin mode)
                    Rectangle {
                        visible: BluetoothAgent.mode === "pin"
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colLayer2
                        border.width: pinInput.activeFocus ? 1.5 : 1
                        border.color: pinInput.activeFocus
                            ? Appearance.colors.colPrimary
                            : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

                        TextInput {
                            id: pinInput
                            anchors {
                                fill: parent
                                leftMargin: 16
                                rightMargin: 16
                            }
                            verticalAlignment: TextInput.AlignVCenter
                            color: Appearance.colors.colOnLayer2
                            selectionColor: Appearance.colors.colPrimary
                            selectedTextColor: Appearance.colors.colOnPrimary
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.large
                            inputMethodHints: BluetoothAgent.numericPin ? Qt.ImhDigitsOnly : Qt.ImhNone
                            maximumLength: 16

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: pinInput.text.length === 0
                                text: BluetoothAgent.numericPin ? "000000" : Translation.tr("Enter PIN...")
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colSubtext
                                opacity: 0.55
                            }

                            Keys.onReturnPressed: if (pinInput.text.trim().length > 0) BluetoothAgent.accept(pinInput.text)
                            Keys.onEnterPressed: if (pinInput.text.trim().length > 0) BluetoothAgent.accept(pinInput.text)
                            Keys.onEscapePressed: BluetoothAgent.reject()
                        }
                    }

                    // Action buttons
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            buttonRadius: 19
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: BluetoothAgent.reject()
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: BluetoothAgent.mode === "display"
                                    ? Translation.tr("Dismiss")
                                    : Translation.tr("Reject")
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer2
                            }
                        }

                        RippleButton {
                            visible: BluetoothAgent.mode !== "display"
                            enabled: BluetoothAgent.mode !== "pin" || pinInput.text.trim().length > 0
                            Layout.fillWidth: true
                            implicitHeight: 38
                            buttonRadius: 19
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            onClicked: BluetoothAgent.accept(BluetoothAgent.mode === "pin" ? pinInput.text : "")
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: BluetoothAgent.mode === "confirm"
                                    ? Translation.tr("Pair")
                                    : Translation.tr("Allow")
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                            }
                        }
                    }
                }
            }
        }
    }
}
