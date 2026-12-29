pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

PopupWindow {
    id: popup
    visible: true
    color: "transparent"

    readonly property bool hovered: hoverHandler.hovered
    signal popupClosed()

    implicitWidth: 280
    implicitHeight: card.implicitHeight + 16

    Rectangle {
        id: card
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 8
        }
        implicitHeight: col.implicitHeight + 20
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer0
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant

        WindowGlass {
            anchors.fill: parent
            cardRadius: parent.radius
            tint: parent.color
        }

        HoverHandler {
            id: hoverHandler
        }

        ColumnLayout {
            id: col
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 10
            }
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                MaterialSymbol {
                    text: "alarm"
                    iconSize: 17
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Reminders")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer0
                }
                RippleButton {
                    implicitHeight: 24
                    implicitWidth: newTxt.implicitWidth + 12
                    buttonRadius: 12
                    colBackground: Appearance.colors.colPrimary
                    onClicked: {
                        popup.popupClosed();
                        GlobalStates.remindersOpen = true;
                    }
                    contentItem: StyledText {
                        id: newTxt
                        anchors.centerIn: parent
                        text: Translation.tr("+ New")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colOnPrimary
                    }
                }
            }

            // Quick chips
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: [5, 10, 15, 30]
                    delegate: RippleButton {
                        id: qChip
                        required property int modelData
                        Layout.fillWidth: true
                        implicitHeight: 24
                        buttonRadius: 12
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colSecondaryContainer
                        onClicked: RemindersService.addMinutes(qChip.modelData, "")
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: `+${qChip.modelData}m`
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colOnLayer2
                        }
                    }
                }
            }

            Repeater {
                model: RemindersService.reminders
                delegate: Rectangle {
                    id: rowCard
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    RowLayout {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 4 }
                        spacing: 6
                        StyledText {
                            text: RemindersService.formatRemaining(rowCard.modelData.dueMs)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.family: Appearance.font.family.monospace
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: rowCard.modelData.message
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                        }
                        RippleButton {
                            implicitWidth: 22
                            implicitHeight: 22
                            buttonRadius: 11
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colErrorContainer
                            onClicked: RemindersService.remove(rowCard.modelData.id)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 14
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }
            }

            StyledText {
                visible: RemindersService.reminders.length === 0
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("No active reminders")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
    }
}
