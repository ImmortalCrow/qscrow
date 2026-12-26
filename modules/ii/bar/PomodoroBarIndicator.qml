pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell

Item {
    id: root

    property bool vertical: Config.options.bar.vertical
    readonly property bool running: TimerService.pomodoroRunning
    readonly property bool isBreak: TimerService.pomodoroBreak
    readonly property bool isLongBreak: TimerService.pomodoroLongBreak
    readonly property bool containsMouse: pillBtn.hovered

    readonly property color accentColor: root.isBreak ? Appearance.colors.colTertiary : Appearance.colors.colPrimary
    readonly property color stateColor: !running
        ? "transparent"
        : (root.isBreak ? Appearance.colors.colTertiaryContainer : Appearance.colors.colPrimaryContainer)
    readonly property color stateColorHover: !running
        ? Appearance.colors.colLayer1Hover
        : (root.isBreak ? Appearance.colors.colTertiaryContainerHover : Appearance.colors.colPrimaryContainerHover)
    readonly property color stateColorActive: !running
        ? Appearance.colors.colLayer1Active
        : (root.isBreak ? Appearance.colors.colTertiaryContainerActive : Appearance.colors.colPrimaryContainerActive)
    readonly property color stateTextColor: !running
        ? Appearance.colors.colOnLayer1
        : (root.isBreak ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnPrimaryContainer)

    readonly property real progress: TimerService.pomodoroLapDuration > 0
        ? Math.max(0, Math.min(1, 1 - (TimerService.pomodoroSecondsLeft / TimerService.pomodoroLapDuration)))
        : 0

    implicitWidth: pillBtn.implicitWidth
    implicitHeight: pillBtn.implicitHeight

    function pomodoroTimeText() {
        const secs = Math.max(0, Math.floor(TimerService.pomodoroSecondsLeft));
        const minutes = Math.floor(secs / 60).toString().padStart(2, "0");
        const seconds = (secs % 60).toString().padStart(2, "0");
        return `${minutes}:${seconds}`;
    }

    function compactMinutesText() {
        return Math.ceil(Math.max(0, TimerService.pomodoroSecondsLeft) / 60).toString().padStart(2, "0");
    }

    function togglePopup() {
        if (popupLoader.active) {
            if (popupLoader.item) popupLoader.item.close()
            else popupLoader.active = false
        } else {
            popupLoader.active = true
        }
    }

    RippleButton {
        id: pillBtn
        anchors.fill: parent
        implicitWidth: root.vertical ? Appearance.sizes.verticalBarWidth - 10 : Math.max(82, contentRow.implicitWidth + 18)
        implicitHeight: root.vertical ? 54 : Appearance.sizes.baseBarHeight - 8

        buttonRadius: Appearance.rounding.full
        toggled: root.running
        colBackground: root.stateColor
        colBackgroundHover: root.stateColorHover
        colRipple: root.stateColorActive
        colBackgroundToggled: root.stateColor
        colBackgroundToggledHover: root.stateColorHover
        colRippleToggled: root.stateColorActive

        onClicked: root.togglePopup()
        middleClickAction: () => TimerService.togglePomodoro()

        contentItem: Item {
            anchors.fill: parent

            RowLayout {
                id: contentRow
                anchors.centerIn: parent
                visible: !root.vertical
                spacing: 5

                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    text: root.isBreak ? "coffee" : (root.running ? "timer" : "schedule")
                    fill: root.running ? 1 : 0
                    iconSize: Appearance.font.pixelSize.larger
                    color: root.stateTextColor
                }

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: root.pomodoroTimeText()
                    font.family: Appearance.font.family.main
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: root.running ? Font.DemiBold : Font.Medium
                    font.features: ({ "tnum": 1 })
                    color: root.stateTextColor
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                visible: root.vertical
                spacing: 1

                ClippedFilledCircularProgress {
                    Layout.alignment: Qt.AlignHCenter
                    implicitSize: 28
                    lineWidth: 3
                    value: TimerService.pomodoroLapDuration > 0
                        ? (TimerService.pomodoroSecondsLeft / TimerService.pomodoroLapDuration)
                        : 1
                    colPrimary: root.stateTextColor
                    colSecondary: root.stateColorHover
                    enableAnimation: true

                    textMask: Item {
                        width: 28
                        height: 28

                        StyledText {
                            anchors.centerIn: parent
                            text: root.compactMinutesText()
                            font.family: Appearance.font.family.main
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }
                }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.isBreak ? "coffee" : "timer"
                    iconSize: 14
                    color: root.stateTextColor
                }
            }
        }
    }

    // Rich Material You hover card (same pattern as StockTicker, suppressed while interactive popup is open)
    StyledPopup {
        id: hoverPreview
        hoverTarget: root
        suppressed: popupLoader.active

        ColumnLayout {
            implicitWidth: 232
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: root.isBreak ? "coffee" : "timer"
                    fill: root.running ? 1 : 0
                    iconSize: 18
                    color: root.accentColor
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.isLongBreak ? Translation.tr("Long Break")
                        : root.isBreak ? Translation.tr("Break")
                        : Translation.tr("Focus")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                }

                Rectangle {
                    implicitWidth: statusPillRow.implicitWidth + 10
                    implicitHeight: 18
                    radius: Appearance.rounding.full
                    color: root.running
                        ? Qt.alpha(root.accentColor, 0.18)
                        : Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.14)

                    RowLayout {
                        id: statusPillRow
                        anchors.centerIn: parent
                        spacing: 4
                        Rectangle {
                            implicitWidth: 6
                            implicitHeight: 6
                            radius: 3
                            color: root.running ? root.accentColor : Appearance.colors.colOnSurfaceVariant
                        }
                        StyledText {
                            text: root.running ? Translation.tr("LIVE") : Translation.tr("PAUSED")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: root.running ? root.accentColor : Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }
            }

            StyledText {
                text: root.pomodoroTimeText()
                font.pixelSize: Appearance.font.pixelSize.huge
                font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colOnSurface
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 5
                radius: 3
                color: Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.18)
                clip: true

                Rectangle {
                    anchors {
                        left: parent.left
                        top: parent.top
                        bottom: parent.bottom
                    }
                    width: Math.max(0, parent.width * root.progress)
                    radius: 3
                    color: root.accentColor
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                StyledPopupValueRow {
                    Layout.fillWidth: true
                    icon: "repeat"
                    label: Translation.tr("Cycle")
                    value: `${TimerService.pomodoroCycle + 1} / ${TimerService.cyclesBeforeLongBreak}`
                }
                StyledPopupValueRow {
                    Layout.fillWidth: true
                    icon: "schedule"
                    label: Translation.tr("Focus")
                    value: `${Math.round(TimerService.focusTime / 60)}m`
                }
                StyledPopupValueRow {
                    Layout.fillWidth: true
                    icon: "coffee"
                    label: Translation.tr("Break")
                    value: `${Math.round(TimerService.breakTime / 60)}m · ${Math.round(TimerService.longBreakTime / 60)}m`
                }
            }
        }
    }

    // Full interactive click popup (Start/Pause, Skip, Reset, presets, live duration & cycle steppers)
    Loader {
        id: popupLoader
        active: false
        sourceComponent: PomodoroBarPopup {
            anchor {
                window: root.QsWindow.window
                item: root
                gravity: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
                edges: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
            }
            onPopupClosed: popupLoader.active = false
        }
    }
}
