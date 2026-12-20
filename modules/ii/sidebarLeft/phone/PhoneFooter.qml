pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Compact, crash-free Screen Mirror, Screen Recording & Wireless ADB footer card.
 *
 * Replaces the broken embedded ScreencopyView / DroidCam Webcam / PipeWire Mic
 * tabs with reliable native scrcpy window controls, screen recording, quick
 * option chips, and instant Wireless ADB status/connect.
 *
 * Zero inline `component` declarations.
 */
Rectangle {
    id: root

    signal requestOpenSubPage(url target)

    // Semantic status colors only
    readonly property color okColor: "#4ade80"
    readonly property color warnColor: "#fbbf24"
    readonly property color errColor: "#f87171"
    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)

    visible: Config.options?.phone?.showPeripheralCards ?? true
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer1
    border.width: 1
    border.color: (root.mirrorRunning || root.recordingRunning)
        ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
        : root.surfaceBorder
    clip: true

    readonly property bool collapsed: Persistent.states?.sidebar?.policies?.phone?.peripherals?.collapsed ?? false
    readonly property bool scrcpyPresent: PhoneScrcpyService.available || KdeConnectService.scrcpyAvailable
    readonly property bool adbReady: KdeConnectService.adbReachable
    readonly property bool mirrorRunning: PhoneScrcpyService.mirrorRunning || KdeConnectService.scrcpyRunning
    readonly property bool mirrorLaunching: PhoneScrcpyService.mirrorLaunching || KdeConnectService.scrcpyLaunching
    readonly property bool recordingRunning: PhoneScrcpyService.recordingRunning
    readonly property bool recordingLaunching: PhoneScrcpyService.recordingLaunching
    readonly property string errorText: (PhoneScrcpyService.mirrorLaunchError
        || KdeConnectService.scrcpyLaunchError
        || KdeConnectService.adbLastError
        || "").split("\n")[0]
    readonly property string wirelessCandidate: KdeConnectService.pinnedAdbHost
        || KdeConnectService.mdnsWirelessHost
        || KdeConnectService.resolvedWirelessHost
        || ""

    implicitHeight: visible ? (footerCol.implicitHeight + 16) : 0

    function setCollapsed(state) {
        if (Persistent.states?.sidebar?.policies?.phone?.peripherals) {
            Persistent.states.sidebar.policies.phone.peripherals.collapsed = state
        }
    }

    function fmtElapsed(ms) {
        const s = Math.max(0, Math.floor((ms || 0) / 1000))
        if (s < 60) return s + "s"
        const m = Math.floor(s / 60)
        const rem = s % 60
        if (m < 60) return m + "m " + (rem < 10 ? "0" : "") + rem + "s"
        const h = Math.floor(m / 60)
        const rm = m % 60
        return h + "h " + (rm < 10 ? "0" : "") + rm + "m"
    }

    readonly property var quickToggles: [
        {
            key: "screenOff",
            icon: "mobile_off",
            label: Translation.tr("Screen off"),
            checked: Config.options.phone.scrcpy.turnScreenOff
        },
        {
            key: "stayAwake",
            icon: "coffee",
            label: Translation.tr("Stay awake"),
            checked: Config.options.phone.scrcpy.stayAwake
        },
        {
            key: "audio",
            icon: "volume_up",
            label: Translation.tr("Audio"),
            checked: !Config.options.phone.scrcpy.noAudio
        },
        {
            key: "wireless",
            icon: "wifi",
            label: Translation.tr("Wireless"),
            checked: Config.options.phone.scrcpy.useWireless
        },
        {
            key: "clipboard",
            icon: "content_paste",
            label: Translation.tr("Clipboard"),
            checked: Config.options.phone.scrcpy.clipboardSync ?? true
        }
    ]

    function flipToggle(key) {
        const cfg = Config.options.phone.scrcpy
        if (key === "screenOff") cfg.turnScreenOff = !cfg.turnScreenOff
        else if (key === "stayAwake") cfg.stayAwake = !cfg.stayAwake
        else if (key === "audio") cfg.noAudio = !cfg.noAudio
        else if (key === "wireless") cfg.useWireless = !cfg.useWireless
        else if (key === "clipboard") cfg.clipboardSync = !(cfg.clipboardSync ?? true)
    }

    // Drag-and-drop onto footer while mirroring shares files to phone
    DropArea {
        anchors.fill: parent
        enabled: root.mirrorRunning && KdeConnectService.activeReachable
        onDropped: drop => {
            if (drop.hasUrls) {
                for (let i = 0; i < drop.urls.length; i++) {
                    const urlStr = String(drop.urls[i])
                    if (urlStr.length > 0)
                        KdeConnectService.shareUrl(KdeConnectService.activeDeviceId, urlStr)
                }
            }
        }
    }

    ColumnLayout {
        id: footerCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 8
        spacing: 8

        // ─── Card Header (always visible, click to collapse/expand) ───
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                implicitWidth: 28
                implicitHeight: 28
                radius: 14
                color: collapseMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
                border.width: 1
                border.color: root.surfaceBorder

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.collapsed ? "keyboard_arrow_up" : "keyboard_arrow_down"
                    iconSize: 17
                    color: Appearance.colors.colOnLayer2
                }

                MouseArea {
                    id: collapseMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setCollapsed(!root.collapsed)
                }

                StyledToolTip {
                    extraVisibleCondition: collapseMouse.containsMouse
                    text: root.collapsed ? Translation.tr("Expand Mirror & ADB") : Translation.tr("Collapse")
                }
            }

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: "smart_display"
                iconSize: 18
                fill: (root.mirrorRunning || root.recordingRunning) ? 1 : 0
                color: (root.mirrorRunning || root.recordingRunning)
                    ? Appearance.colors.colPrimary
                    : Appearance.colors.colOnLayer1
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Screen Mirror & ADB")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!root.scrcpyPresent) return Translation.tr("scrcpy not installed")
                        if (root.recordingRunning)
                            return Translation.tr("Recording · %1").arg(root.fmtElapsed(PhoneScrcpyService.recordingElapsedMs))
                        if (root.mirrorRunning)
                            return Translation.tr("Mirroring · %1").arg(root.fmtElapsed(PhoneScrcpyService.mirrorElapsedMs || KdeConnectService.scrcpyElapsedMs))
                        if (root.mirrorLaunching) return Translation.tr("Starting scrcpy…")
                        if (root.adbReady) {
                            const via = KdeConnectService.adbConnectionType === "wireless" ? "Wi-Fi" : "USB"
                            return Translation.tr("ADB ready via %1").arg(via)
                        }
                        return root.wirelessCandidate.length > 0
                            ? Translation.tr("Wireless target: %1").arg(root.wirelessCandidate)
                            : Translation.tr("Connect USB or Wireless ADB")
                    }
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.recordingRunning
                        ? root.errColor
                        : (root.mirrorRunning ? root.okColor : Appearance.colors.colSubtext)
                    elide: Text.ElideRight
                }
            }

            // Live pill when mirroring or recording
            Rectangle {
                visible: root.mirrorRunning || root.recordingRunning
                implicitHeight: 22
                implicitWidth: livePillRow.implicitWidth + 12
                radius: Appearance.rounding.full
                color: root.recordingRunning ? Qt.alpha(root.errColor, 0.20) : Qt.alpha(root.okColor, 0.18)
                border.width: 1
                border.color: root.recordingRunning ? Qt.alpha(root.errColor, 0.55) : Qt.alpha(root.okColor, 0.55)

                RowLayout {
                    id: livePillRow
                    anchors.centerIn: parent
                    spacing: 4
                    Rectangle {
                        implicitWidth: 6
                        implicitHeight: 6
                        radius: 3
                        color: root.recordingRunning ? root.errColor : root.okColor
                    }
                    StyledText {
                        text: root.recordingRunning ? Translation.tr("REC") : Translation.tr("LIVE")
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnLayer1
                    }
                }
            }

            // Open Wireless ADB & Mirror Options sub-page
            Rectangle {
                implicitWidth: 28
                implicitHeight: 28
                radius: 14
                color: tuneMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.20) : Appearance.colors.colLayer2
                border.width: 1
                border.color: tuneMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.55) : root.surfaceBorder

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "tune"
                    iconSize: 16
                    color: tuneMouse.containsMouse ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer2
                }

                MouseArea {
                    id: tuneMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.requestOpenSubPage(Qt.resolvedUrl("PhoneScrcpyPage.qml"))
                }

                StyledToolTip {
                    extraVisibleCondition: tuneMouse.containsMouse
                    text: Translation.tr("Wireless ADB Pair/Connect & Mirror options")
                }
            }
        }

        // ─── Expanded Body ───
        ColumnLayout {
            Layout.fillWidth: true
            visible: !root.collapsed
            spacing: 8

            // Error banner (if any)
            Rectangle {
                visible: root.errorText.length > 0
                Layout.fillWidth: true
                implicitHeight: errRow.implicitHeight + 10
                radius: Appearance.rounding.small
                color: Appearance.colors.colErrorContainer

                RowLayout {
                    id: errRow
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    anchors.topMargin: 5
                    anchors.bottomMargin: 5
                    spacing: 6

                    MaterialSymbol {
                        text: "error"
                        iconSize: 15
                        fill: 1
                        color: Appearance.colors.colOnErrorContainer
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: root.errorText
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colOnErrorContainer
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
            }

            // Primary actions: Mirror Screen (+ Focus/Stop) & Record Screen
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                // Mirror / Focus button
                RippleButton {
                    id: mirrorBtn
                    Layout.fillWidth: true
                    implicitHeight: 38
                    enabled: root.scrcpyPresent
                    opacity: enabled ? 1.0 : 0.45
                    buttonRadius: Appearance.rounding.full
                    colBackground: root.mirrorLaunching
                        ? Appearance.colors.colErrorContainer
                        : Appearance.colors.colPrimary
                    colBackgroundHover: root.mirrorLaunching
                        ? Appearance.colors.colErrorContainerHover
                        : Appearance.colors.colPrimaryHover
                    colRipple: root.mirrorLaunching
                        ? Appearance.colors.colErrorContainerActive
                        : Appearance.colors.colPrimaryActive

                    onClicked: {
                        if (root.mirrorLaunching) PhoneScrcpyService.stopMirroring()
                        else if (root.mirrorRunning) PhoneScrcpyService.focusMirror()
                        else PhoneScrcpyService.openMirrorWindow()
                    }

                    contentItem: RowLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            text: root.mirrorLaunching ? "close"
                                : (root.mirrorRunning ? "center_focus_strong" : "smart_display")
                            iconSize: 17
                            fill: 1
                            color: root.mirrorLaunching
                                ? Appearance.colors.colOnErrorContainer
                                : Appearance.colors.colOnPrimary
                        }
                        StyledText {
                            text: root.mirrorLaunching ? Translation.tr("Cancel")
                                : (root.mirrorRunning ? Translation.tr("Focus Mirror") : Translation.tr("Mirror Screen"))
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.mirrorLaunching
                                ? Appearance.colors.colOnErrorContainer
                                : Appearance.colors.colOnPrimary
                        }
                    }
                }

                // Stop Mirror button (shown when mirror is running)
                RippleButton {
                    visible: root.mirrorRunning && !root.mirrorLaunching
                    implicitWidth: 38
                    implicitHeight: 38
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colErrorContainer
                    colBackgroundHover: Appearance.colors.colErrorContainerHover
                    colRipple: Appearance.colors.colErrorContainerActive
                    onClicked: PhoneScrcpyService.stopMirroring()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "stop"
                        iconSize: 18
                        fill: 1
                        color: Appearance.colors.colOnErrorContainer
                    }

                    StyledToolTip {
                        text: Translation.tr("Stop screen mirror")
                    }
                }

                // Record Screen button
                RippleButton {
                    id: recordBtn
                    implicitHeight: 38
                    implicitWidth: recRow.implicitWidth + 22
                    enabled: root.scrcpyPresent && (root.adbReady || root.recordingRunning)
                    opacity: enabled ? 1.0 : 0.45
                    buttonRadius: Appearance.rounding.full
                    colBackground: (root.recordingRunning || root.recordingLaunching)
                        ? Appearance.colors.colErrorContainer
                        : Appearance.colors.colSecondaryContainer
                    colBackgroundHover: (root.recordingRunning || root.recordingLaunching)
                        ? Appearance.colors.colErrorContainerHover
                        : Appearance.colors.colSecondaryContainerHover
                    colRipple: (root.recordingRunning || root.recordingLaunching)
                        ? Appearance.colors.colErrorContainerActive
                        : Appearance.colors.colSecondaryContainerActive

                    onClicked: PhoneScrcpyService.toggleRecording()

                    contentItem: RowLayout {
                        id: recRow
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol {
                            text: (root.recordingRunning || root.recordingLaunching) ? "stop_circle" : "radio_button_checked"
                            iconSize: 16
                            fill: 1
                            color: (root.recordingRunning || root.recordingLaunching)
                                ? Appearance.colors.colOnErrorContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }
                        StyledText {
                            text: (root.recordingRunning || root.recordingLaunching)
                                ? Translation.tr("Stop")
                                : Translation.tr("Record")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: (root.recordingRunning || root.recordingLaunching)
                                ? Appearance.colors.colOnErrorContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }
                    }

                    StyledToolTip {
                        text: root.recordingRunning
                            ? Translation.tr("Stop recording phone screen")
                            : Translation.tr("Record phone screen via scrcpy")
                    }
                }
            }

            // Quick Wireless ADB Connect / Pair strip when ADB is offline
            RowLayout {
                visible: !root.adbReady && root.scrcpyPresent
                Layout.fillWidth: true
                spacing: 6

                RippleButton {
                    visible: root.wirelessCandidate.length > 0
                    Layout.fillWidth: true
                    implicitHeight: 32
                    enabled: !KdeConnectService.adbBusy
                    opacity: enabled ? 1.0 : 0.55
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colSecondaryContainer
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                    colRipple: Appearance.colors.colSecondaryContainerActive
                    onClicked: KdeConnectService.adbConnect(root.wirelessCandidate)

                    contentItem: RowLayout {
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol {
                            text: "wifi_tethering"
                            iconSize: 15
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                        StyledText {
                            text: KdeConnectService.adbBusy
                                ? Translation.tr("Connecting…")
                                : Translation.tr("Connect %1").arg(root.wirelessCandidate)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSecondaryContainer
                            elide: Text.ElideRight
                        }
                    }
                }

                RippleButton {
                    Layout.fillWidth: root.wirelessCandidate.length === 0
                    implicitHeight: 32
                    implicitWidth: pairAdbRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    onClicked: root.requestOpenSubPage(Qt.resolvedUrl("PhoneScrcpyPage.qml"))

                    contentItem: RowLayout {
                        id: pairAdbRow
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol {
                            text: "phonelink_setup"
                            iconSize: 15
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: Translation.tr("Pair / Wireless ADB")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer2
                        }
                    }
                }
            }

            // Quick scrcpy toggle chips
            Flow {
                Layout.fillWidth: true
                spacing: 5

                Repeater {
                    model: root.quickToggles
                    delegate: Rectangle {
                        id: optChip
                        required property var modelData

                        implicitHeight: 26
                        implicitWidth: optRow.implicitWidth + 14
                        radius: Appearance.rounding.full
                        color: optChip.modelData.checked
                            ? Qt.alpha(Appearance.colors.colPrimary, 0.20)
                            : (optMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2)
                        border.width: 1
                        border.color: optChip.modelData.checked
                            ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                            : root.surfaceBorder

                        Behavior on color { ColorAnimation { duration: 110 } }

                        RowLayout {
                            id: optRow
                            anchors.centerIn: parent
                            spacing: 4

                            MaterialSymbol {
                                text: optChip.modelData.icon
                                iconSize: 13
                                fill: optChip.modelData.checked ? 1 : 0
                                color: optChip.modelData.checked
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colSubtext
                            }
                            StyledText {
                                text: optChip.modelData.label
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: optChip.modelData.checked ? Font.DemiBold : Font.Normal
                                color: optChip.modelData.checked
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colOnLayer2
                            }
                        }

                        MouseArea {
                            id: optMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.flipToggle(optChip.modelData.key)
                        }
                    }
                }
            }
        }
    }
}
