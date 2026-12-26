pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

PopupWindow {
    id: root

    signal popupClosed()

    readonly property real cardWidth: 320
    readonly property real cardRadius: 24
    readonly property real cardPadding: 14
    readonly property real innerRadius: 14
    readonly property real bounceRoom: 20

    property bool closing: false

    readonly property bool barVertical: Config.options.bar.vertical
    readonly property string barEdge: {
        if (!barVertical) return Config.options.bar.bottom ? "bottom" : "top"
        return Config.options.bar.bottom ? "right" : "left"
    }

    readonly property bool running: TimerService.pomodoroRunning
    readonly property bool isBreak: TimerService.pomodoroBreak
    readonly property bool isLongBreak: TimerService.pomodoroLongBreak
    readonly property color accentColor: root.isBreak ? Appearance.colors.colTertiary : Appearance.colors.colPrimary
    readonly property color accentContainer: root.isBreak ? Appearance.colors.colTertiaryContainer : Appearance.colors.colPrimaryContainer
    readonly property color accentOnContainer: root.isBreak ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnPrimaryContainer
    readonly property color tileBg: Appearance.colors.colSurfaceContainerLow

    readonly property real progress: TimerService.pomodoroLapDuration > 0
        ? Math.max(0, Math.min(1, 1 - (TimerService.pomodoroSecondsLeft / TimerService.pomodoroLapDuration)))
        : 0

    readonly property int focusMins: Math.max(1, Math.round((Config.options.time.pomodoro.focus ?? 1500) / 60))
    readonly property int breakMins: Math.max(1, Math.round((Config.options.time.pomodoro.breakTime ?? 300) / 60))
    readonly property int longBreakMins: Math.max(1, Math.round((Config.options.time.pomodoro.longBreak ?? 900) / 60))
    readonly property int cyclesCount: Math.max(1, Number(Config.options.time.pomodoro.cyclesBeforeLongBreak ?? 4))

    color: "transparent"
    implicitWidth: root.cardWidth + Appearance.sizes.elevationMargin * 2 + (barVertical ? bounceRoom : 0)
    implicitHeight: card.implicitHeight + Appearance.sizes.elevationMargin * 2 + (barVertical ? 0 : bounceRoom)

    function formatClock(secs) {
        const s = Math.max(0, Math.floor(secs))
        const m = Math.floor(s / 60).toString().padStart(2, "0")
        const rem = (s % 60).toString().padStart(2, "0")
        return `${m}:${rem}`
    }

    function setFocusMinutes(mins) {
        const clamped = Math.max(1, Math.min(180, Math.round(mins)))
        Config.options.time.pomodoro.focus = clamped * 60
        if (!TimerService.pomodoroRunning && !TimerService.pomodoroBreak)
            TimerService.pomodoroSecondsLeft = clamped * 60
    }

    function setBreakMinutes(mins) {
        const clamped = Math.max(1, Math.min(60, Math.round(mins)))
        Config.options.time.pomodoro.breakTime = clamped * 60
        if (!TimerService.pomodoroRunning && TimerService.pomodoroBreak && !TimerService.pomodoroLongBreak)
            TimerService.pomodoroSecondsLeft = clamped * 60
    }

    function setLongBreakMinutes(mins) {
        const clamped = Math.max(1, Math.min(90, Math.round(mins)))
        Config.options.time.pomodoro.longBreak = clamped * 60
        if (!TimerService.pomodoroRunning && TimerService.pomodoroLongBreak)
            TimerService.pomodoroSecondsLeft = clamped * 60
    }

    function setCycles(count) {
        Config.options.time.pomodoro.cyclesBeforeLongBreak = Math.max(2, Math.min(10, Math.round(count)))
    }

    function skipPhase() {
        const nextBreak = !Persistent.states.timer.pomodoro.isBreak
        Persistent.states.timer.pomodoro.isBreak = nextBreak
        if (!nextBreak) {
            Persistent.states.timer.pomodoro.cycle = (Persistent.states.timer.pomodoro.cycle + 1) % root.cyclesCount
        }
        Persistent.states.timer.pomodoro.start = TimerService.getCurrentTimeInSeconds()
        TimerService.pomodoroSecondsLeft = TimerService.pomodoroLapDuration
    }

    function open() {
        root.visible = true
        closeAnim.stop()
        openAnim.restart()
    }

    function close() {
        if (root.closing) return
        root.closing = true
        openAnim.stop()
        closeAnim.restart()
    }

    Component.onCompleted: {
        GlobalFocusGrab.addDismissable(root)
        root.open()
    }

    Component.onDestruction: {
        GlobalFocusGrab.removeDismissable(root)
    }

    Connections {
        target: GlobalFocusGrab
        function onDismissed() { root.close() }
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "xScale" : "yScale"
            to: 1
            duration: 420
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "yScale" : "xScale"
            to: 1
            duration: Appearance.animationCurves.expressiveDefaultSpatialDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
        }
        NumberAnimation {
            target: card
            property: "opacity"
            to: 1
            duration: Appearance.animationCurves.expressiveEffectsDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveEffects
        }
    }

    ParallelAnimation {
        id: closeAnim
        onFinished: {
            root.visible = false
            root.popupClosed()
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "xScale" : "yScale"
            to: 0.45
            duration: 200
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "yScale" : "xScale"
            to: 0.85
            duration: 200
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        NumberAnimation {
            target: card
            property: "opacity"
            to: 0
            duration: 180
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
    }

    Item {
        anchors.fill: parent

        StyledRectangularShadow {
            target: card
            opacity: card.opacity
        }

        Rectangle {
            id: card
            anchors {
                left: parent.left
                right: parent.right
                top: root.barEdge === "bottom" ? undefined : parent.top
                bottom: root.barEdge === "bottom" ? parent.bottom : undefined
                leftMargin: Appearance.sizes.elevationMargin + (root.barEdge === "right" ? root.bounceRoom : 0)
                rightMargin: Appearance.sizes.elevationMargin + (root.barEdge === "left" ? root.bounceRoom : 0)
                topMargin: Appearance.sizes.elevationMargin + (root.barEdge === "bottom" ? root.bounceRoom : 0)
                bottomMargin: Appearance.sizes.elevationMargin + (root.barEdge === "top" ? root.bounceRoom : 0)
            }
            implicitHeight: contentCol.implicitHeight + root.cardPadding * 2
            radius: root.cardRadius
            color: Appearance.colors.colSurfaceContainer
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)
            opacity: 0
            clip: true

            transform: Scale {
                id: cardScale
                origin.x: root.barEdge === "right" ? card.width : (root.barEdge === "left" ? 0 : card.width / 2)
                origin.y: root.barEdge === "bottom" ? card.height : (root.barEdge === "top" ? 0 : card.height / 2)
                xScale: root.barVertical ? 0.45 : 0.88
                yScale: root.barVertical ? 0.88 : 0.45
            }

            WindowGlass {
                anchors.fill: parent
                glassEnabled: (parent?.color.a ?? 0) > 0
                cardRadius: parent?.radius ?? 0
                tint: parent?.color ?? "transparent"
            }

            ColumnLayout {
                id: contentCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: root.cardPadding
                }
                spacing: 12

                // Header: Phase badge + Cycle pill + Sound toggle
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        implicitWidth: phaseRow.implicitWidth + 14
                        implicitHeight: 26
                        radius: Appearance.rounding.full
                        color: root.accentContainer

                        RowLayout {
                            id: phaseRow
                            anchors.centerIn: parent
                            spacing: 5
                            MaterialSymbol {
                                text: root.isBreak ? "coffee" : "timer"
                                fill: root.running ? 1 : 0
                                iconSize: 15
                                color: root.accentOnContainer
                            }
                            StyledText {
                                text: root.isLongBreak ? Translation.tr("Long Break")
                                    : root.isBreak ? Translation.tr("Break")
                                    : Translation.tr("Focus")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.accentOnContainer
                            }
                        }
                    }

                    Rectangle {
                        implicitWidth: cycleText.implicitWidth + 14
                        implicitHeight: 26
                        radius: Appearance.rounding.full
                        color: root.tileBg

                        StyledText {
                            id: cycleText
                            anchors.centerIn: parent
                            text: Translation.tr("Cycle %1/%2").arg(TimerService.pomodoroCycle + 1).arg(root.cyclesCount)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RippleButton {
                        implicitWidth: 28
                        implicitHeight: 28
                        buttonRadius: Appearance.rounding.full
                        colBackground: Config.options.sounds.pomodoro ? Appearance.colors.colSecondaryContainer : root.tileBg
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        onClicked: Config.options.sounds.pomodoro = !Config.options.sounds.pomodoro
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: Config.options.sounds.pomodoro ? "notifications_active" : "notifications_off"
                            iconSize: 16
                            color: Config.options.sounds.pomodoro
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }

                // Timer display card + progress bar
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: timerCardCol.implicitHeight + 20
                    radius: root.innerRadius
                    color: root.tileBg

                    ColumnLayout {
                        id: timerCardCol
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            margins: 12
                        }
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true

                            StyledText {
                                text: root.formatClock(TimerService.pomodoroSecondsLeft)
                                font.pixelSize: 34
                                font.weight: Font.Bold
                                font.features: ({ "tnum": 1 })
                                color: Appearance.colors.colOnSurface
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                implicitWidth: stateRow.implicitWidth + 12
                                implicitHeight: 22
                                radius: Appearance.rounding.full
                                color: root.running
                                    ? Qt.alpha(root.accentColor, 0.18)
                                    : Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.12)

                                RowLayout {
                                    id: stateRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Rectangle {
                                        implicitWidth: 6
                                        implicitHeight: 6
                                        radius: 3
                                        color: root.running ? root.accentColor : Appearance.colors.colOnSurfaceVariant
                                    }
                                    StyledText {
                                        text: root.running ? Translation.tr("LIVE") : Translation.tr("PAUSED")
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: root.running ? root.accentColor : Appearance.colors.colOnSurfaceVariant
                                    }
                                }
                            }
                        }

                        // Progress track
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 6
                            radius: 3
                            color: Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.16)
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
                                Behavior on width {
                                    NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        // Action buttons
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RippleButton {
                                Layout.fillWidth: true
                                implicitHeight: 36
                                buttonRadius: Appearance.rounding.full
                                colBackground: root.accentContainer
                                colBackgroundHover: root.isBreak ? Appearance.colors.colTertiaryContainerHover : Appearance.colors.colPrimaryContainerHover
                                colRipple: root.isBreak ? Appearance.colors.colTertiaryContainerActive : Appearance.colors.colPrimaryContainerActive
                                onClicked: TimerService.togglePomodoro()
                                contentItem: RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MaterialSymbol {
                                        text: root.running ? "pause" : "play_arrow"
                                        fill: 1
                                        iconSize: 18
                                        color: root.accentOnContainer
                                    }
                                    StyledText {
                                        text: root.running ? Translation.tr("Pause") : Translation.tr("Start")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: root.accentOnContainer
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 36
                                implicitHeight: 36
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colRipple: Appearance.colors.colLayer2Active
                                onClicked: root.skipPhase()
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "skip_next"
                                    iconSize: 18
                                    color: Appearance.colors.colOnLayer2
                                }
                            }

                            RippleButton {
                                implicitWidth: 36
                                implicitHeight: 36
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colRipple: Appearance.colors.colLayer2Active
                                onClicked: TimerService.resetPomodoro()
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "restart_alt"
                                    iconSize: 18
                                    color: Appearance.colors.colOnLayer2
                                }
                            }
                        }
                    }
                }

                // Quick Focus Presets
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: [15, 25, 45, 60]
                        delegate: RippleButton {
                            required property int modelData
                            readonly property bool selected: root.focusMins === modelData
                            Layout.fillWidth: true
                            implicitHeight: 28
                            buttonRadius: Appearance.rounding.full
                            colBackground: selected ? Appearance.colors.colSecondaryContainer : root.tileBg
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            onClicked: root.setFocusMinutes(modelData)
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: `${modelData}m`
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: selected ? Font.DemiBold : Font.Normal
                                color: selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
                            }
                        }
                    }
                }

                // Duration & Cycle Steppers
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: editCol.implicitHeight + 16
                    radius: root.innerRadius
                    color: root.tileBg

                    ColumnLayout {
                        id: editCol
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            margins: 10
                        }
                        spacing: 6

                        Repeater {
                            model: [
                                { key: "focus", label: Translation.tr("Focus"), icon: "schedule", valueText: `${root.focusMins}m`, step: 5 },
                                { key: "break", label: Translation.tr("Short break"), icon: "coffee", valueText: `${root.breakMins}m`, step: 1 },
                                { key: "longBreak", label: Translation.tr("Long break"), icon: "weekend", valueText: `${root.longBreakMins}m`, step: 5 },
                                { key: "cycles", label: Translation.tr("Cycles"), icon: "repeat", valueText: `${root.cyclesCount}`, step: 1 }
                            ]
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 8

                                MaterialSymbol {
                                    text: modelData.icon
                                    iconSize: 16
                                    color: Appearance.colors.colOnSurfaceVariant
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnSurface
                                }

                                RippleButton {
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    buttonRadius: Appearance.rounding.full
                                    colBackground: Appearance.colors.colLayer2
                                    colBackgroundHover: Appearance.colors.colLayer2Hover
                                    onClicked: {
                                        if (modelData.key === "focus") root.setFocusMinutes(root.focusMins - modelData.step)
                                        else if (modelData.key === "break") root.setBreakMinutes(root.breakMins - modelData.step)
                                        else if (modelData.key === "longBreak") root.setLongBreakMinutes(root.longBreakMins - modelData.step)
                                        else root.setCycles(root.cyclesCount - 1)
                                    }
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "remove"
                                        iconSize: 15
                                        color: Appearance.colors.colOnLayer2
                                    }
                                }

                                StyledText {
                                    Layout.preferredWidth: 38
                                    horizontalAlignment: Text.AlignHCenter
                                    text: modelData.valueText
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    font.features: ({ "tnum": 1 })
                                    color: Appearance.colors.colOnSurface
                                }

                                RippleButton {
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    buttonRadius: Appearance.rounding.full
                                    colBackground: Appearance.colors.colLayer2
                                    colBackgroundHover: Appearance.colors.colLayer2Hover
                                    onClicked: {
                                        if (modelData.key === "focus") root.setFocusMinutes(root.focusMins + modelData.step)
                                        else if (modelData.key === "break") root.setBreakMinutes(root.breakMins + modelData.step)
                                        else if (modelData.key === "longBreak") root.setLongBreakMinutes(root.longBreakMins + modelData.step)
                                        else root.setCycles(root.cyclesCount + 1)
                                    }
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "add"
                                        iconSize: 15
                                        color: Appearance.colors.colOnLayer2
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
