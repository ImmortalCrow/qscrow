pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Screen Mirror, Recording & Wireless ADB sub-page.
 *
 * Provides:
 *   - Native scrcpy mirror Launch / Focus / Stop + Screen Recording toggle
 *   - Wireless ADB Quick Connect (`adb connect ip:port`) & Pair (`adb pair ip:port code`)
 *   - USB -> Wireless tcpip 5555 helper, Disconnect, Copy Phone IP, live status/error banner
 *   - Remote ADB navigation / power / screenshot shortcuts
 *   - Clean Matugen display & behaviour options (zero inline `component`s)
 */
Item {
    id: root
    signal goBack()

    readonly property color okColor: "#4ade80"
    readonly property color warnColor: "#fbbf24"
    readonly property color errColor: "#f87171"
    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)

    readonly property bool scrcpyPresent: PhoneScrcpyService.available || KdeConnectService.scrcpyAvailable
    readonly property bool adbOnline: KdeConnectService.adbReachable
    readonly property string adbConnType: String(KdeConnectService.adbConnectionType ?? "")
    readonly property bool mirrorRunning: PhoneScrcpyService.mirrorRunning || KdeConnectService.scrcpyRunning
    readonly property bool mirrorLaunching: PhoneScrcpyService.mirrorLaunching || KdeConnectService.scrcpyLaunching
    readonly property bool recordingRunning: PhoneScrcpyService.recordingRunning
    readonly property string phoneLanIp: {
        const addrs = KdeConnectService.activeDevice?.reachableAddresses ?? []
        return addrs.length > 0 ? String(addrs[0]) : ""
    }
    readonly property string wirelessCandidate: KdeConnectService.pinnedAdbHost
        || KdeConnectService.mdnsWirelessHost
        || KdeConnectService.resolvedWirelessHost
        || (root.phoneLanIp.length > 0 ? (root.phoneLanIp + ":5555") : "")

    property string inlineStatus: ""
    property bool inlineStatusOk: true

    Connections {
        target: KdeConnectService
        ignoreUnknownSignals: true
        function onAdbPairResult(ok, message) {
            root.inlineStatus = message || (ok ? Translation.tr("Paired successfully") : Translation.tr("Pairing failed"))
            root.inlineStatusOk = ok
            if (ok) {
                pairCodeField.text = ""
            }
        }
        function onAdbConnectResult(ok, message) {
            root.inlineStatus = message || (ok ? Translation.tr("Connected") : Translation.tr("Connection failed"))
            root.inlineStatusOk = ok
        }
    }

    function fmtElapsed(ms) {
        const s = Math.max(0, Math.floor((ms || 0) / 1000))
        if (s < 60) return s + "s"
        const m = Math.floor(s / 60)
        const rem = s % 60
        return m + "m " + (rem < 10 ? "0" : "") + rem + "s"
    }

    function runConnect() {
        const target = String(connectHostField.text || "").trim() || root.wirelessCandidate
        if (target.length === 0) {
            root.inlineStatus = Translation.tr("Enter IP:port (e.g. 192.168.1.50:37451)")
            root.inlineStatusOk = false
            return
        }
        root.inlineStatus = Translation.tr("Connecting to %1…").arg(target)
        root.inlineStatusOk = true
        KdeConnectService.adbConnect(target)
    }

    function runPair() {
        const host = String(pairHostField.text || "").trim()
        const code = String(pairCodeField.text || "").trim()
        if (host.length === 0 || code.length === 0) {
            root.inlineStatus = Translation.tr("Enter both pairing IP:port and 6-digit code")
            root.inlineStatusOk = false
            return
        }
        root.inlineStatus = Translation.tr("Pairing with %1…").arg(host)
        root.inlineStatusOk = true
        KdeConnectService.adbPair(host, code)
    }

    // ─── Header ─────────────────────────────────────────────
    RowLayout {
        id: header
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 10
        spacing: 10

        RippleButton {
            implicitWidth: 36
            implicitHeight: 36
            buttonRadius: Appearance.rounding.full
            colBackground: Appearance.colors.colLayer1
            colBackgroundHover: Appearance.colors.colLayer2Hover
            colRipple: Appearance.colors.colLayer2Active
            onClicked: root.goBack()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "arrow_back"
                iconSize: 19
                color: Appearance.colors.colOnLayer1
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: -1
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Mirror & Wireless ADB")
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer2
                elide: Text.ElideRight
            }
            StyledText {
                Layout.fillWidth: true
                text: PhoneScrcpyService.version
                    ? Translation.tr("scrcpy %1").arg(PhoneScrcpyService.version)
                    : (root.scrcpyPresent ? Translation.tr("scrcpy ready") : Translation.tr("scrcpy not found"))
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }

        // Live ADB status badge
        Rectangle {
            implicitHeight: 26
            implicitWidth: adbBadgeRow.implicitWidth + 14
            radius: Appearance.rounding.full
            color: root.adbOnline ? Qt.alpha(root.okColor, 0.16) : Appearance.colors.colLayer1
            border.width: 1
            border.color: root.adbOnline ? Qt.alpha(root.okColor, 0.50) : root.surfaceBorder

            RowLayout {
                id: adbBadgeRow
                anchors.centerIn: parent
                spacing: 5
                Rectangle {
                    implicitWidth: 6
                    implicitHeight: 6
                    radius: 3
                    color: root.adbOnline ? root.okColor : (KdeConnectService.adbBusy ? root.warnColor : Appearance.colors.colSubtext)
                }
                StyledText {
                    text: KdeConnectService.adbBusy
                        ? Translation.tr("Busy")
                        : (root.adbOnline
                            ? (root.adbConnType === "wireless" ? Translation.tr("Wi-Fi ADB") : Translation.tr("USB ADB"))
                            : Translation.tr("Offline"))
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }
            }
        }
    }

    // ─── Scrollable Body ────────────────────────────────────
    StyledFlickable {
        id: flick
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.topMargin: 8
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        anchors.bottomMargin: 10
        clip: true
        contentWidth: width
        contentHeight: bodyCol.implicitHeight + 16
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: bodyCol
            width: flick.width
            spacing: 10

            // ─── Live Status / Error Banner ───
            Rectangle {
                id: statusBanner
                readonly property string msg: root.inlineStatus
                    || PhoneScrcpyService.mirrorLaunchError
                    || KdeConnectService.adbLastError
                    || KdeConnectService.adbLastStatus
                    || ""
                readonly property bool isErr: (!root.inlineStatusOk && root.inlineStatus.length > 0)
                    || (root.inlineStatus.length === 0
                        && (PhoneScrcpyService.mirrorLaunchError.length > 0 || KdeConnectService.adbLastError.length > 0))

                visible: statusBanner.msg.length > 0
                Layout.fillWidth: true
                implicitHeight: bannerRow.implicitHeight + 14
                radius: Appearance.rounding.normal
                color: statusBanner.isErr ? Appearance.colors.colErrorContainer : Appearance.colors.colLayer1
                border.width: 1
                border.color: statusBanner.isErr ? Qt.alpha(Appearance.colors.colError, 0.5) : Qt.alpha(Appearance.colors.colPrimary, 0.4)

                RowLayout {
                    id: bannerRow
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    MaterialSymbol {
                        text: statusBanner.isErr ? "error" : "info"
                        iconSize: 16
                        fill: 1
                        color: statusBanner.isErr ? Appearance.colors.colOnErrorContainer : Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: statusBanner.msg.split("\n")[0]
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: statusBanner.isErr ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnLayer1
                        wrapMode: Text.Wrap
                    }
                }
            }

            // ─── Card 1: Screen Mirror & Recording ───
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: mirrorCardCol.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: root.surfaceBorder

                ColumnLayout {
                    id: mirrorCardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        MaterialSymbol {
                            text: "smart_display"
                            iconSize: 17
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Screen Mirror & Recording")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            visible: root.mirrorRunning
                            text: root.fmtElapsed(PhoneScrcpyService.mirrorElapsedMs || KdeConnectService.scrcpyElapsedMs)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.features: ({ "tnum": 1 })
                            color: root.okColor
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            enabled: root.scrcpyPresent
                            opacity: enabled ? 1.0 : 0.45
                            buttonRadius: Appearance.rounding.full
                            colBackground: root.mirrorRunning
                                ? Appearance.colors.colErrorContainer
                                : Appearance.colors.colPrimary
                            colBackgroundHover: root.mirrorRunning
                                ? Appearance.colors.colErrorContainerHover
                                : Appearance.colors.colPrimaryHover
                            onClicked: {
                                if (root.mirrorRunning || root.mirrorLaunching) PhoneScrcpyService.stopMirroring()
                                else PhoneScrcpyService.openMirrorWindow()
                            }
                            contentItem: RowLayout {
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol {
                                    text: root.mirrorRunning ? "stop_circle" : "play_circle"
                                    iconSize: 18
                                    fill: 1
                                    color: root.mirrorRunning
                                        ? Appearance.colors.colOnErrorContainer
                                        : Appearance.colors.colOnPrimary
                                }
                                StyledText {
                                    text: root.mirrorLaunching ? Translation.tr("Connecting…")
                                        : (root.mirrorRunning ? Translation.tr("Stop Mirror") : Translation.tr("Launch Mirror"))
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: root.mirrorRunning
                                        ? Appearance.colors.colOnErrorContainer
                                        : Appearance.colors.colOnPrimary
                                }
                            }
                        }

                        RippleButton {
                            visible: root.mirrorRunning
                            implicitWidth: 40
                            implicitHeight: 40
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            onClicked: PhoneScrcpyService.focusMirror()
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "center_focus_strong"
                                iconSize: 18
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                            StyledToolTip { text: Translation.tr("Focus mirror window") }
                        }

                        RippleButton {
                            implicitHeight: 40
                            implicitWidth: recBtnRow.implicitWidth + 24
                            enabled: root.scrcpyPresent && (root.adbOnline || root.recordingRunning)
                            opacity: enabled ? 1.0 : 0.45
                            buttonRadius: Appearance.rounding.full
                            colBackground: root.recordingRunning
                                ? Appearance.colors.colErrorContainer
                                : Appearance.colors.colSecondaryContainer
                            colBackgroundHover: root.recordingRunning
                                ? Appearance.colors.colErrorContainerHover
                                : Appearance.colors.colSecondaryContainerHover
                            onClicked: PhoneScrcpyService.toggleRecording()
                            contentItem: RowLayout {
                                id: recBtnRow
                                anchors.centerIn: parent
                                spacing: 5
                                MaterialSymbol {
                                    text: root.recordingRunning ? "stop_circle" : "radio_button_checked"
                                    iconSize: 16
                                    fill: 1
                                    color: root.recordingRunning
                                        ? Appearance.colors.colOnErrorContainer
                                        : Appearance.colors.colOnSecondaryContainer
                                }
                                StyledText {
                                    text: root.recordingRunning
                                        ? root.fmtElapsed(PhoneScrcpyService.recordingElapsedMs)
                                        : Translation.tr("Record")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: root.recordingRunning
                                        ? Appearance.colors.colOnErrorContainer
                                        : Appearance.colors.colOnSecondaryContainer
                                }
                            }
                        }
                    }

                    // ADB Remote Shortcuts (Back / Home / Recents / Screenshot / Wake / Lock)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: [
                                { key: "back", icon: "arrow_back", tip: Translation.tr("Back") },
                                { key: "home", icon: "circle", tip: Translation.tr("Home") },
                                { key: "recents", icon: "crop_square", tip: Translation.tr("Recent apps") },
                                { key: "shot", icon: "screenshot_monitor", tip: Translation.tr("Screenshot") },
                                { key: "wake", icon: "wb_sunny", tip: Translation.tr("Wake screen") },
                                { key: "lock", icon: "lock", tip: Translation.tr("Lock screen") }
                            ]
                            delegate: RippleButton {
                                id: navShortcut
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                implicitHeight: 34
                                enabled: root.adbOnline
                                opacity: enabled ? 1.0 : 0.4
                                buttonRadius: Appearance.rounding.small
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: {
                                    const k = navShortcut.modelData.key
                                    if (k === "back") KdeConnectService.adbBack()
                                    else if (k === "home") KdeConnectService.adbHome()
                                    else if (k === "recents") KdeConnectService.adbRecents()
                                    else if (k === "shot") KdeConnectService.adbScreenshot()
                                    else if (k === "wake") KdeConnectService.adbWakeScreen()
                                    else if (k === "lock") KdeConnectService.adbLockScreen()
                                }
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: navShortcut.modelData.icon
                                    iconSize: 17
                                    color: Appearance.colors.colOnLayer2
                                }
                                StyledToolTip { text: navShortcut.modelData.tip }
                            }
                        }
                    }
                }
            }

            // ─── Card 2: Wireless ADB Quick Connect & Pair ───
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: adbCardCol.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: root.surfaceBorder

                ColumnLayout {
                    id: adbCardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 9

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        MaterialSymbol {
                            text: "wifi_tethering"
                            iconSize: 17
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Wireless ADB Connect & Pair")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                        RippleButton {
                            implicitHeight: 26
                            implicitWidth: scanBtnLbl.implicitWidth + 20
                            enabled: !KdeConnectService.adbBusy
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: KdeConnectService.probeAdb()
                            contentItem: StyledText {
                                id: scanBtnLbl
                                anchors.centerIn: parent
                                text: Translation.tr("Scan")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                    }

                    // Active target readout
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: targetRow.implicitHeight + 12
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer2

                        RowLayout {
                            id: targetRow
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 6

                            MaterialSymbol {
                                text: root.adbOnline ? "check_circle" : "router"
                                iconSize: 15
                                fill: root.adbOnline ? 1 : 0
                                color: root.adbOnline ? root.okColor : Appearance.colors.colSubtext
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: root.adbOnline
                                    ? Translation.tr("Connected: %1").arg(KdeConnectService.resolvedAdbSerial || root.adbConnType)
                                    : (root.wirelessCandidate.length > 0
                                        ? Translation.tr("Detected target: %1").arg(root.wirelessCandidate)
                                        : Translation.tr("No ADB device connected"))
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colOnLayer2
                                elide: Text.ElideRight
                            }
                            RippleButton {
                                visible: root.adbOnline && root.adbConnType === "wireless"
                                implicitHeight: 24
                                implicitWidth: discLbl.implicitWidth + 16
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colErrorContainer
                                colBackgroundHover: Appearance.colors.colErrorContainerHover
                                onClicked: KdeConnectService.adbDisconnect(KdeConnectService.resolvedAdbSerial)
                                contentItem: StyledText {
                                    id: discLbl
                                    anchors.centerIn: parent
                                    text: Translation.tr("Disconnect")
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnErrorContainer
                                }
                            }
                        }
                    }

                    // Quick Connect Row (ip:port)
                    StyledText {
                        text: Translation.tr("Connect (Developer Options → Wireless debugging → IP & Port)")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        MaterialTextField {
                            id: connectHostField
                            Layout.fillWidth: true
                            placeholderText: root.wirelessCandidate || "192.168.1.50:5555"
                            Keys.onReturnPressed: root.runConnect()
                            Keys.onEnterPressed: root.runConnect()
                        }

                        RippleButton {
                            implicitHeight: 36
                            implicitWidth: connBtnLbl.implicitWidth + 24
                            enabled: !KdeConnectService.adbBusy
                            opacity: enabled ? 1.0 : 0.5
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            onClicked: root.runConnect()
                            contentItem: StyledText {
                                id: connBtnLbl
                                anchors.centerIn: parent
                                text: Translation.tr("Connect")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                            }
                        }
                    }

                    // Pair New Device Row (ip:port + 6-digit code)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: root.surfaceBorder
                    }

                    StyledText {
                        text: Translation.tr("First-time Pair (Wireless debugging → Pair device with pairing code)")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        MaterialTextField {
                            id: pairHostField
                            Layout.fillWidth: true
                            Layout.preferredWidth: 3
                            placeholderText: root.phoneLanIp.length > 0 ? (root.phoneLanIp + ":port") : "ip:port"
                            Keys.onReturnPressed: root.runPair()
                            Keys.onEnterPressed: root.runPair()
                        }

                        MaterialTextField {
                            id: pairCodeField
                            Layout.fillWidth: true
                            Layout.preferredWidth: 2
                            placeholderText: Translation.tr("6-digit code")
                            Keys.onReturnPressed: root.runPair()
                            Keys.onEnterPressed: root.runPair()
                        }

                        RippleButton {
                            implicitHeight: 36
                            implicitWidth: pairBtnLbl.implicitWidth + 24
                            enabled: !KdeConnectService.adbBusy
                            opacity: enabled ? 1.0 : 0.5
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            onClicked: root.runPair()
                            contentItem: StyledText {
                                id: pairBtnLbl
                                anchors.centerIn: parent
                                text: Translation.tr("Pair")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }

                    // USB tcpip 5555 + Copy IP helper row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            enabled: root.adbOnline && !KdeConnectService.adbBusy
                            opacity: enabled ? 1.0 : 0.45
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: KdeConnectService.enableWirelessAdb()
                            contentItem: RowLayout {
                                anchors.centerIn: parent
                                spacing: 5
                                MaterialSymbol {
                                    text: "usb"
                                    iconSize: 15
                                    color: Appearance.colors.colOnLayer2
                                }
                                StyledText {
                                    text: Translation.tr("Enable tcpip 5555")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnLayer2
                                }
                            }
                            StyledToolTip { text: Translation.tr("Switch USB-connected phone to port 5555 wireless ADB") }
                        }

                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            enabled: root.phoneLanIp.length > 0
                            opacity: enabled ? 1.0 : 0.45
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: {
                                Quickshell.clipboardText = root.phoneLanIp
                                root.inlineStatus = Translation.tr("Copied %1").arg(root.phoneLanIp)
                                root.inlineStatusOk = true
                            }
                            contentItem: RowLayout {
                                anchors.centerIn: parent
                                spacing: 5
                                MaterialSymbol {
                                    text: "content_copy"
                                    iconSize: 15
                                    color: Appearance.colors.colOnLayer2
                                }
                                StyledText {
                                    text: root.phoneLanIp.length > 0
                                        ? Translation.tr("Copy %1").arg(root.phoneLanIp)
                                        : Translation.tr("Copy IP")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnLayer2
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }

            // ─── Card 3: Quick Mirror & Wireless Options ───
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: optsCol.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: root.surfaceBorder

                ColumnLayout {
                    id: optsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        MaterialSymbol {
                            text: "tune"
                            iconSize: 17
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Mirror Options")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    Repeater {
                        model: [
                            { key: "useWireless", icon: "wifi", label: Translation.tr("Prefer wireless ADB"), checked: Config.options.phone.scrcpy.useWireless },
                            { key: "autoWirelessIp", icon: "sync_alt", label: Translation.tr("Auto-detect wireless IP & port"), checked: Config.options.phone.scrcpy.autoWirelessIp },
                            { key: "pinAdbPort", icon: "push_pin", label: Translation.tr("Pin wireless ADB to port 5555"), checked: Config.options.phone.scrcpy.pinAdbPort },
                            { key: "stayAwake", icon: "coffee", label: Translation.tr("Keep phone awake while mirroring"), checked: Config.options.phone.scrcpy.stayAwake },
                            { key: "turnScreenOff", icon: "mobile_off", label: Translation.tr("Turn phone screen off"), checked: Config.options.phone.scrcpy.turnScreenOff },
                            { key: "audio", icon: "volume_up", label: Translation.tr("Forward phone audio"), checked: !Config.options.phone.scrcpy.noAudio },
                            { key: "clipboardSync", icon: "content_paste", label: Translation.tr("Sync clipboard while mirroring"), checked: Config.options.phone.scrcpy.clipboardSync ?? true },
                            { key: "alwaysOnTop", icon: "vertical_align_top", label: Translation.tr("Mirror window always on top"), checked: Config.options.phone.scrcpy.alwaysOnTop }
                        ]
                        delegate: RowLayout {
                            id: swRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8

                            MaterialSymbol {
                                text: swRow.modelData.icon
                                iconSize: 16
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: swRow.modelData.label
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnLayer1
                                elide: Text.ElideRight
                            }
                            StyledSwitch {
                                checked: swRow.modelData.checked
                                onToggled: {
                                    const k = swRow.modelData.key
                                    const cfg = Config.options.phone.scrcpy
                                    if (k === "useWireless") cfg.useWireless = checked
                                    else if (k === "autoWirelessIp") cfg.autoWirelessIp = checked
                                    else if (k === "pinAdbPort") cfg.pinAdbPort = checked
                                    else if (k === "stayAwake") cfg.stayAwake = checked
                                    else if (k === "turnScreenOff") cfg.turnScreenOff = checked
                                    else if (k === "audio") cfg.noAudio = !checked
                                    else if (k === "clipboardSync") cfg.clipboardSync = checked
                                    else if (k === "alwaysOnTop") cfg.alwaysOnTop = checked
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
