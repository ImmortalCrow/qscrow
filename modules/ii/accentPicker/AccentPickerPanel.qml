import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

// Quick Accent overlay: immediately shows a compact armed pill on Super+Ctrl+A
// and expands into the character strip once a letter/digit is pressed.
Scope {
    id: root

    readonly property var focusedScreen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]

    Loader {
        id: pickerLoader
        active: AccentPicker.panelOpen || AccentPicker.active

        sourceComponent: PanelWindow {
            id: pickerWindow
            color: "transparent"
            screen: root.focusedScreen

            WlrLayershell.namespace: "quickshell:accentPicker"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0

            Component.onCompleted: GlobalFocusGrab.addDismissable(pickerWindow)
            Component.onDestruction: GlobalFocusGrab.removeDismissable(pickerWindow)

            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    AccentPicker.dismissAndResetSubmap()
                }
            }

            anchors {
                top: !Config.options.bar.bottom
                bottom: Config.options.bar.bottom
            }
            margins {
                top: Appearance.sizes.barHeight + 8
                bottom: Appearance.sizes.barHeight + 8
            }
            implicitWidth: stripWrapper.implicitWidth
            implicitHeight: stripWrapper.implicitHeight
            mask: Region {
                item: stripWrapper
            }

            Rectangle {
                id: stripWrapper
                anchors.centerIn: parent
                implicitWidth: contentRow.implicitWidth + 20
                implicitHeight: Math.max(38, contentRow.implicitHeight + 14)
                radius: height / 2
                color: Appearance.m3colors.m3surfaceContainer
                border.width: 1.5
                border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.3)

                WindowGlass {
                    anchors.fill: parent
                    glassEnabled: (parent?.color.a ?? 0) > 0
                    cardRadius: parent?.radius ?? 0
                    tint: parent?.color ?? "transparent"
                }

                Row {
                    id: contentRow
                    anchors.centerIn: parent
                    spacing: 10

                    // Armed badge (visible immediately on Super+Ctrl+A before any letter is typed)
                    Row {
                        visible: !AccentPicker.active
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Rectangle {
                            width: 24
                            height: 24
                            radius: 12
                            anchors.verticalCenter: parent.verticalCenter
                            color: Appearance.colors.colPrimaryContainer

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "spellcheck"
                                iconSize: 15
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Quick Accent")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer0
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Type a letter · ←/→ pick · Enter insert · Esc or click outside")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }

                    // Active strip once a letter/digit has been typed
                    StyledText {
                        visible: AccentPicker.active && AccentPicker.pending !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: AccentPicker.pending
                        font.pixelSize: Appearance.font.pixelSize.larger
                        color: Appearance.colors.colOnLayer0
                    }

                    Rectangle {
                        visible: AccentPicker.active && AccentPicker.pending !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        width: 1
                        height: 20
                        color: Appearance.colors.colOnLayer0
                        opacity: 0.35
                    }

                    AccentStrip {
                        id: accentStrip
                        visible: AccentPicker.active
                    }

                    StyledText {
                        visible: AccentPicker.active
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("←/→ · Enter · Esc")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    // Compact dismiss button
                    RippleButton {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 24
                        implicitHeight: 24
                        buttonRadius: 12
                        onClicked: AccentPicker.dismissAndResetSubmap()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 15
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "accent"

        function open() {
            AccentPicker.openPicker()
        }

        function toggle() {
            AccentPicker.openPicker()
        }

        function key(baseKey: string, shiftFlag: string) {
            AccentPicker.begin(baseKey, shiftFlag !== "" && shiftFlag !== "0")
        }

        function prev() {
            AccentPicker.prev()
        }

        function next() {
            AccentPicker.next()
        }

        function commit() {
            AccentPicker.commit()
        }

        function cancel() {
            AccentPicker.cancel()
        }
    }
}
