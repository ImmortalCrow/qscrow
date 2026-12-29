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
 * Quick Countdown Reminders floating overlay (Super + Alt + T),
 * inspired by Omarchy's quick reminder workflow.
 */
Scope {
    id: root

    Loader {
        id: overlayLoader
        active: GlobalStates.remindersOpen

        sourceComponent: PanelWindow {
            id: win
            screen: Quickshell.screens.find(s => s.name === (Hyprland.focusedMonitor?.name ?? "")) ?? Quickshell.screens[0]
            visible: true
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:reminders"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Rectangle {
                anchors.fill: parent
                color: ColorUtils.applyAlpha(Appearance.m3colors.m3scrim, 0.32)
                MouseArea {
                    anchors.fill: parent
                    onClicked: GlobalStates.remindersOpen = false
                }
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 440)
                implicitHeight: cardCol.implicitHeight + 28
                radius: Appearance.rounding.verylarge
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Appearance.colors.colOutlineVariant

                WindowGlass {
                    anchors.fill: parent
                    cardRadius: parent.radius
                    tint: parent.color
                }

                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: cardCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 14
                    }
                    spacing: 10

                    // Header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MaterialSymbol {
                            text: "alarm"
                            iconSize: 20
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Quick Reminders")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer0
                        }
                        StyledText {
                            text: "Super + Alt + T"
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.family: Appearance.font.family.monospace
                            color: Appearance.colors.colSubtext
                        }
                        RippleButton {
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: 14
                            colBackground: Appearance.colors.colLayer2
                            onClicked: GlobalStates.remindersOpen = false
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 16
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                    }

                    // Fired alert banner with Snooze +5m
                    Rectangle {
                        visible: RemindersService.lastFired !== null
                        Layout.fillWidth: true
                        implicitHeight: firedRow.implicitHeight + 12
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colTertiaryContainer

                        RowLayout {
                            id: firedRow
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 8 }
                            spacing: 8

                            MaterialSymbol {
                                text: "notifications_active"
                                iconSize: 18
                                color: Appearance.colors.colOnTertiaryContainer
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: RemindersService.lastFired?.message ?? ""
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnTertiaryContainer
                            }
                            RippleButton {
                                implicitHeight: 26
                                implicitWidth: snoozeTxt.implicitWidth + 14
                                buttonRadius: 13
                                colBackground: Appearance.colors.colPrimary
                                onClicked: RemindersService.snoozeLastFired(5)
                                contentItem: StyledText {
                                    id: snoozeTxt
                                    anchors.centerIn: parent
                                    text: Translation.tr("+5m")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colOnPrimary
                                }
                            }
                            RippleButton {
                                implicitWidth: 26
                                implicitHeight: 26
                                buttonRadius: 13
                                colBackground: "transparent"
                                onClicked: RemindersService.dismissLastFired()
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 15
                                    color: Appearance.colors.colOnTertiaryContainer
                                }
                            }
                        }
                    }

                    // Input row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        MaterialTextField {
                            id: reminderInput
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("15m Check oven · 45s Stretch · 14:30 Call")
                            Component.onCompleted: forceActiveFocus()
                            Keys.onEscapePressed: GlobalStates.remindersOpen = false
                            onAccepted: {
                                if (RemindersService.addFromInput(text)) {
                                    text = "";
                                }
                            }
                        }

                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: 18
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            onClicked: {
                                if (RemindersService.addFromInput(reminderInput.text)) {
                                    reminderInput.text = "";
                                }
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "add_alarm"
                                iconSize: 18
                                color: Appearance.colors.colOnPrimary
                            }
                        }
                    }

                    // One-click preset chips
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                { label: "+5m",  mins: 5  },
                                { label: "+10m", mins: 10 },
                                { label: "+15m", mins: 15 },
                                { label: "+30m", mins: 30 },
                                { label: "+1h",  mins: 60 }
                            ]
                            delegate: RippleButton {
                                id: chipBtn
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colSecondaryContainer
                                onClicked: {
                                    const customLabel = reminderInput.text.trim();
                                    RemindersService.addMinutes(chipBtn.modelData.mins, customLabel);
                                    reminderInput.text = "";
                                }
                                contentItem: StyledText {
                                    anchors.centerIn: parent
                                    text: chipBtn.modelData.label
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer2
                                }
                            }
                        }
                    }

                    // Active reminders list
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        visible: RemindersService.reminders.length > 0

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Active (%1)").arg(RemindersService.reminders.length)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                            RippleButton {
                                implicitHeight: 22
                                implicitWidth: clearTxt.implicitWidth + 12
                                buttonRadius: 11
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colErrorContainer
                                onClicked: RemindersService.clearAll()
                                contentItem: StyledText {
                                    id: clearTxt
                                    anchors.centerIn: parent
                                    text: Translation.tr("Clear all")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        Repeater {
                            model: RemindersService.reminders
                            delegate: Rectangle {
                                id: remRow
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 38
                                radius: Appearance.rounding.small
                                color: Appearance.colors.colLayer1

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 10; rightMargin: 6 }
                                    spacing: 8

                                    Rectangle {
                                        implicitHeight: 22
                                        implicitWidth: cdTxt.implicitWidth + 12
                                        radius: 11
                                        color: Appearance.colors.colSecondaryContainer
                                        StyledText {
                                            id: cdTxt
                                            anchors.centerIn: parent
                                            text: RemindersService.formatRemaining(remRow.modelData.dueMs)
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.family: Appearance.font.family.monospace
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnSecondaryContainer
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: remRow.modelData.message
                                        elide: Text.ElideRight
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colOnLayer1
                                    }

                                    RippleButton {
                                        implicitHeight: 24
                                        implicitWidth: extTxt.implicitWidth + 10
                                        buttonRadius: 12
                                        colBackground: Appearance.colors.colLayer2
                                        onClicked: RemindersService.extend(remRow.modelData.id, 5)
                                        contentItem: StyledText {
                                            id: extTxt
                                            anchors.centerIn: parent
                                            text: "+5m"
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: Appearance.colors.colOnLayer2
                                        }
                                    }

                                    RippleButton {
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        buttonRadius: 12
                                        colBackground: "transparent"
                                        colBackgroundHover: Appearance.colors.colErrorContainer
                                        onClicked: RemindersService.remove(remRow.modelData.id)
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "delete"
                                            iconSize: 15
                                            color: Appearance.colors.colSubtext
                                        }
                                    }
                                }
                            }
                        }
                    }

                    StyledText {
                        visible: RemindersService.reminders.length === 0
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: Translation.tr("No active reminders — type a time above or pick a preset")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }
    }
}
