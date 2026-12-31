pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Fullscreen-aware lightweight status toast HUD (inspired by Caelestia Toasts).
 * Renders transient pill toasts on the focused monitor without cluttering notification history.
 */
Scope {
    id: root

    Loader {
        id: toastLoader
        active: ToastService.toasts.length > 0 && !GlobalStates.peelHideWidgets

        sourceComponent: PanelWindow {
            id: win
            screen: Quickshell.screens.find(s => s.name === (Hyprland.focusedMonitor?.name ?? "")) ?? Quickshell.screens[0]
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:statusToasts"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            anchors {
                top: true
                right: true
            }
            margins {
                top: Appearance.sizes.barHeight + 14
                right: 16
            }
            implicitWidth: Math.max(220, toastCol.implicitWidth + 12)
            implicitHeight: Math.max(40, toastCol.implicitHeight + 12)

            ColumnLayout {
                id: toastCol
                anchors.top: parent.top
                anchors.right: parent.right
                spacing: 8

                Repeater {
                    model: ToastService.toasts

                    delegate: Rectangle {
                        id: toastCard
                        required property var modelData
                        readonly property color accentColor: {
                            switch (modelData.type) {
                            case "success": return Appearance.colors.colPrimary;
                            case "warning": return Appearance.colors.colTertiary;
                            case "error": return Appearance.colors.colError;
                            default: return Appearance.colors.colSecondary;
                            }
                        }

                        Layout.alignment: Qt.AlignRight
                        implicitWidth: Math.min(340, rowContent.implicitWidth + 24)
                        implicitHeight: rowContent.implicitHeight + 14
                        radius: Appearance.rounding.large
                        color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.08)
                        border.width: 1
                        border.color: ColorUtils.transparentize(toastCard.accentColor, 0.45)

                        WindowGlass {
                            anchors.fill: parent
                            cardRadius: parent.radius
                            tint: parent.color
                        }

                        opacity: 0
                        Component.onCompleted: opacity = 1
                        Behavior on opacity {
                            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                        }

                        RowLayout {
                            id: rowContent
                            anchors.centerIn: parent
                            spacing: 10

                            Rectangle {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                radius: 14
                                color: ColorUtils.transparentize(toastCard.accentColor, 0.8)

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: toastCard.modelData.icon || "info"
                                    iconSize: 17
                                    color: toastCard.accentColor
                                }
                            }

                            ColumnLayout {
                                spacing: 0
                                StyledText {
                                    text: toastCard.modelData.title
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnLayer1
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 260
                                }
                                StyledText {
                                    visible: (toastCard.modelData.body ?? "").length > 0
                                    text: toastCard.modelData.body
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 260
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ToastService.dismiss(toastCard.modelData.id)
                        }
                    }
                }
            }
        }
    }
}
