pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services

/**
 * Main Phone page in the left sidebar.
 *
 * Designed to stay functional even when KDE Connect is offline:
 *   - Unified header (device switcher, battery %, KDE/ADB connection badges, Ring, Refresh, Settings)
 *   - Offline / pairing notice banner (non-blocking — ADB, Mirror, Contacts remain usable)
 *   - Quick actions + remote media/volume/lock/keyboard bar + inline Push URL/Text bar
 *   - Contacts & Android Apps navigation cards
 *   - Live Phone MPRIS media card + Notifications list + Sync/Clear toolbar
 *   - Collapsible Screen Mirror, Screen Recording & Wireless ADB footer card
 *   - Drag-and-drop file sharing overlay + slide-over sub-pages
 *
 * Zero inline `component` declarations, zero Wayland embed/ScreencopyView hacks,
 * zero Webcam/Mic clutter, full dynamic Matugen theming.
 */
Item {
    id: root

    property url activeSubPage: ""
    property bool pushUrlOpen: false
    property var stagedFiles: []
    readonly property bool hasStagedFiles: stagedFiles.length > 0
    readonly property bool showOverlay: phoneDropArea.containsDrag || root.hasStagedFiles || root.isSending
    property bool isSending: false
    property int sendingIndex: 0

    readonly property color okColor: "#4ade80"
    readonly property color warnColor: "#fbbf24"
    readonly property color errColor: "#f87171"
    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)

    readonly property var pairedDevices: (KdeConnectService.devices ?? []).filter(d => d && d.paired)
    readonly property bool kdeOnline: KdeConnectService.available && KdeConnectService.activeReachable

    readonly property var phoneMprisPlayer: {
        const list = MprisController.players ?? []
        return list.find(p => p && String(p.dbusName ?? "").indexOf("kdeconnect") >= 0) ?? null
    }
    readonly property bool phoneHasMedia: root.phoneMprisPlayer !== null
        && String(root.phoneMprisPlayer.trackTitle ?? "").trim() !== ""

    Component.onCompleted: root.consumeSubPageRequest()

    function openSubPage(rawUrl): void {
        const str = String(rawUrl || "")
        if (str.length === 0) return
        // Redirect retired/removed pages cleanly
        if (str.indexOf("PhoneMirrorPage") >= 0) {
            root.activeSubPage = Qt.resolvedUrl("PhoneScrcpyPage.qml")
            return
        }
        if (str.indexOf("PhoneWebcamPage") >= 0 || str.indexOf("PhoneMicPage") >= 0) {
            toastLayer.show(Translation.tr("Webcam and Mic streaming are disabled on this system"), false)
            return
        }
        root.activeSubPage = Qt.resolvedUrl(str)
    }

    function closeSubPage(): void {
        root.activeSubPage = ""
    }

    function consumeSubPageRequest(): void {
        const wanted = String(GlobalStates.phoneRequestSubPage || "")
        if (wanted.length === 0) return
        GlobalStates.phoneRequestSubPage = ""
        root.openSubPage(wanted)
    }

    function submitPushInput(): void {
        const raw = String(pushUrlField.text || "").trim()
        if (raw.length === 0) {
            toastLayer.show(Translation.tr("Enter a URL or message to push"), false)
            return
        }
        const devId = KdeConnectService.activeDeviceId || ""
        const looksUrl = /^https?:\/\//i.test(raw) || /^[\w.-]+\.[a-z]{2,}(\/\S*)?$/i.test(raw)
        if (looksUrl) {
            const fullUrl = /^https?:\/\//i.test(raw) ? raw : ("https://" + raw)
            KdeConnectService.openUrlOnPhone(devId, fullUrl)
            toastLayer.show(Translation.tr("Link sent to phone"), true)
        } else {
            KdeConnectService.shareText(devId, raw)
            toastLayer.show(Translation.tr("Text sent to phone"), true)
        }
        pushUrlField.text = ""
        root.pushUrlOpen = false
    }

    function sendNextFile(): void {
        if (root.sendingIndex >= root.stagedFiles.length) {
            const count = root.stagedFiles.length
            root.isSending = false
            root.sendingIndex = 0
            root.stagedFiles = []
            toastLayer.show(
                count === 1
                    ? Translation.tr("File sent to phone")
                    : Translation.tr("%1 files sent to phone").arg(String(count)),
                true
            )
            return
        }
        KdeConnectService.shareUrl(KdeConnectService.activeDeviceId, root.stagedFiles[root.sendingIndex])
        root.sendingIndex++
        sendTimer.restart()
    }

    Connections {
        target: GlobalStates
        ignoreUnknownSignals: true
        function onPhoneRequestSubPageChanged() {
            root.consumeSubPageRequest()
        }
    }

    Timer {
        id: sendTimer
        interval: 300
        repeat: false
        onTriggered: root.sendNextFile()
    }

    Rectangle {
        id: panelBg
        anchors.fill: parent
        color: Appearance.colors.colLayer2
        radius: Appearance.rounding.normal
        clip: true

        // ─── Floating Toast ─────────────────────────────────────────
        Item {
            id: toastLayer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 10
            z: 9999
            height: toastBg.height + anchors.topMargin
            visible: opacity > 0.01
            opacity: 0
            scale: 0.96

            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            property string message: ""
            property bool ok: true

            function show(msg, success) {
                if (!msg) return
                toastLayer.message = String(msg).split("\n")[0]
                toastLayer.ok = Boolean(success)
                toastHideTimer.restart()
                toastLayer.opacity = 1
                toastLayer.scale = 1
            }

            function hide() {
                toastLayer.opacity = 0
                toastLayer.scale = 0.96
            }

            Timer {
                id: toastHideTimer
                interval: 2800
                repeat: false
                onTriggered: toastLayer.hide()
            }

            Rectangle {
                id: toastBg
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 20, toastRow.implicitWidth + 28)
                height: Math.max(36, toastRow.implicitHeight + 14)
                radius: Appearance.rounding.full
                color: toastLayer.ok
                    ? Appearance.colors.colPrimaryContainer
                    : Appearance.colors.colErrorContainer
                border.width: 1
                border.color: toastLayer.ok
                    ? Qt.alpha(Appearance.colors.colPrimary, 0.45)
                    : Qt.alpha(Appearance.colors.colError, 0.45)

                RowLayout {
                    id: toastRow
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, panelBg.width - 48)
                    spacing: 7

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        text: toastLayer.ok ? "check_circle" : "error"
                        iconSize: 17
                        fill: 1
                        color: toastLayer.ok
                            ? Appearance.colors.colOnPrimaryContainer
                            : Appearance.colors.colOnErrorContainer
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.fillWidth: true
                        text: toastLayer.message
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: toastLayer.ok
                            ? Appearance.colors.colOnPrimaryContainer
                            : Appearance.colors.colOnErrorContainer
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                    }
                }
            }
        }

        // ─── Service Feedback Connections ───────────────────────────
        Connections {
            target: KdeConnectService
            ignoreUnknownSignals: true

            function onActionFeedback(message, ok) {
                toastLayer.show(message, ok)
            }
            function onAdbPairResult(ok, message) {
                toastLayer.show(message || (ok ? Translation.tr("ADB paired") : Translation.tr("ADB pairing failed")), ok)
            }
            function onAdbConnectResult(ok, message) {
                toastLayer.show(message || (ok ? Translation.tr("ADB connected") : Translation.tr("ADB connection failed")), ok)
            }
            function onActiveDeviceBatteryLow(devId, charge) {
                const name = KdeConnectService.activeDevice
                    ? KdeConnectService.activeDeviceDisplayName
                    : Translation.tr("Phone")
                Quickshell.execDetached([
                    "notify-send", "-i", "phone", "-u", "normal",
                    Translation.tr("Low battery: %1").arg(name),
                    Translation.tr("Charge is at %1%.").arg(String(charge))
                ])
            }
            function onActiveDeviceBatteryRecovered(devId, charge) {
                const name = KdeConnectService.activeDevice
                    ? KdeConnectService.activeDeviceDisplayName
                    : Translation.tr("Phone")
                Quickshell.execDetached([
                    "notify-send", "-i", "phone", "-u", "low",
                    Translation.tr("Battery recovered: %1").arg(name),
                    Translation.tr("Charge is back to %1%.").arg(String(charge))
                ])
            }
        }

        // ─── Device Selector Dropdown Overlay ───────────────────────
        Item {
            id: deviceMenuOverlay
            anchors.fill: parent
            property bool open: false
            visible: open || deviceMenu.opacity > 0.01
            enabled: open
            z: 99999

            MouseArea {
                anchors.fill: parent
                onClicked: deviceMenuOverlay.open = false
                z: 0
            }

            Rectangle {
                id: deviceMenu
                color: Appearance.colors.colLayer4Base
                radius: Appearance.rounding.normal
                border.width: 1
                border.color: root.surfaceBorder
                width: Math.min(280, parent.width - 12)
                height: deviceMenuColumn.implicitHeight + 16
                x: deviceMenuOriginX
                y: deviceMenuOriginY + (deviceMenuOverlay.open ? 0 : -8)
                z: 1
                opacity: deviceMenuOverlay.open ? 1.0 : 0.0
                scale: deviceMenuOverlay.open ? 1.0 : 0.94
                transformOrigin: Item.Top

                property real deviceMenuOriginX: 8
                property real deviceMenuOriginY: 48

                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    id: deviceMenuColumn
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 4

                    StyledText {
                        Layout.leftMargin: 8
                        Layout.bottomMargin: 2
                        text: Translation.tr("Paired devices")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colSubtext
                    }

                    Repeater {
                        model: root.pairedDevices
                        delegate: RippleButton {
                            id: deviceMenuItem
                            required property var modelData
                            readonly property bool isCurrent: modelData?.id === KdeConnectService.activeDeviceId

                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            buttonRadius: Appearance.rounding.small
                            colBackground: isCurrent ? Appearance.colors.colPrimaryContainer : "transparent"
                            colBackgroundHover: isCurrent
                                ? Appearance.colors.colPrimaryContainerHover
                                : Appearance.colors.colLayer4Hover
                            colRipple: isCurrent
                                ? Appearance.colors.colPrimaryContainerActive
                                : Appearance.colors.colLayer4Active

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 9

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: 8
                                    implicitHeight: 8
                                    radius: 4
                                    color: deviceMenuItem.modelData?.reachable
                                        ? root.okColor
                                        : Appearance.colors.colSubtext
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: -1
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: deviceMenuItem.modelData?.name || Translation.tr("Unknown")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: deviceMenuItem.isCurrent
                                            ? Appearance.colors.colOnPrimaryContainer
                                            : Appearance.colors.colOnLayer4
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: deviceMenuItem.modelData?.reachable
                                            ? Translation.tr("Online")
                                            : Translation.tr("Offline · paired")
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: deviceMenuItem.isCurrent
                                            ? Appearance.colors.colOnPrimaryContainer
                                            : Appearance.colors.colSubtext
                                        opacity: 0.85
                                        elide: Text.ElideRight
                                    }
                                }

                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: deviceMenuItem.isCurrent ? "check_circle" : "radio_button_unchecked"
                                    iconSize: 17
                                    fill: deviceMenuItem.isCurrent ? 1 : 0
                                    color: deviceMenuItem.isCurrent
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colSubtext
                                }
                            }

                            onClicked: {
                                KdeConnectService.selectDevice(deviceMenuItem.modelData?.id)
                                deviceMenuOverlay.open = false
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Appearance.colors.colOutlineVariant
                        opacity: 0.45
                    }

                    RippleButton {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        buttonRadius: Appearance.rounding.small
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer4Hover
                        colRipple: Appearance.colors.colLayer4Active

                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8
                            MaterialSymbol {
                                text: "refresh"
                                iconSize: 16
                                color: Appearance.colors.colOnLayer4
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Refresh devices")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer4
                            }
                        }

                        onClicked: {
                            KdeConnectService.refreshDevices()
                            KdeConnectService.probeAdb()
                            deviceMenuOverlay.open = false
                        }
                    }
                }
            }
        }

        // ─── Main Content Column ────────────────────────────────────
        ColumnLayout {
            id: contentRoot
            anchors.fill: parent
            anchors.margins: 10
            spacing: 9
            opacity: (root.showOverlay || root.activeSubPage.toString() !== "") ? 0.0 : 1.0
            visible: opacity > 0.01

            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            // 1. Unified Device Header
            PhoneHeader {
                id: phoneHeader
                Layout.fillWidth: true
                onRequestDeviceMenu: (originItem, originW) => {
                    const p = deviceMenuOverlay.mapFromItem(originItem, 0, originItem.height + 4)
                    const maxX = Math.max(6, deviceMenuOverlay.width - deviceMenu.width - 6)
                    deviceMenu.deviceMenuOriginX = Math.max(6, Math.min(maxX, p.x))
                    deviceMenu.deviceMenuOriginY = p.y
                    deviceMenuOverlay.open = true
                }
                onRequestSettings: root.openSubPage("PhoneSettingsPage.qml")
                onRequestAdbPage: root.openSubPage("PhoneScrcpyPage.qml")
                onFeedback: (msg, ok) => toastLayer.show(msg, ok)
            }

            // 2. Non-blocking KDE Connect status banner (only when off/missing/offline)
            Rectangle {
                visible: !root.kdeOnline
                Layout.fillWidth: true
                implicitHeight: statusNoticeRow.implicitHeight + 14
                radius: Appearance.rounding.normal
                color: !KdeConnectService.serviceEnabled || !KdeConnectService.available
                    ? Appearance.colors.colErrorContainer
                    : Appearance.colors.colLayer1
                border.width: 1
                border.color: !KdeConnectService.serviceEnabled || !KdeConnectService.available
                    ? Qt.alpha(Appearance.colors.colError, 0.45)
                    : Qt.alpha(root.warnColor, 0.45)

                RowLayout {
                    id: statusNoticeRow
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    anchors.topMargin: 7
                    anchors.bottomMargin: 7
                    spacing: 8

                    MaterialSymbol {
                        text: !KdeConnectService.serviceEnabled ? "sync_disabled"
                            : (!KdeConnectService.available ? "phonelink_erase" : "wifi_off")
                        iconSize: 17
                        color: !KdeConnectService.serviceEnabled || !KdeConnectService.available
                            ? Appearance.colors.colOnErrorContainer
                            : root.warnColor
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: !KdeConnectService.serviceEnabled
                            ? Translation.tr("KDE Connect is switched off. ADB & Mirror still work.")
                            : (!KdeConnectService.available
                                ? Translation.tr("KDE Connect CLI not found. Install kdeconnect for wireless sync.")
                                : (root.pairedDevices.length > 0
                                    ? Translation.tr("Phone offline on KDE Connect — open app on same Wi-Fi, or use USB/Wireless ADB below.")
                                    : Translation.tr("No paired KDE Connect device — pair via KDE Connect or use ADB below.")))
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: !KdeConnectService.serviceEnabled || !KdeConnectService.available
                            ? Appearance.colors.colOnErrorContainer
                            : Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                    }

                    RippleButton {
                        visible: !KdeConnectService.serviceEnabled || KdeConnectService.available
                        implicitHeight: 26
                        implicitWidth: noticeBtnLbl.implicitWidth + 20
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        colRipple: Appearance.colors.colPrimaryActive

                        contentItem: StyledText {
                            id: noticeBtnLbl
                            anchors.centerIn: parent
                            text: !KdeConnectService.serviceEnabled
                                ? Translation.tr("Enable")
                                : Translation.tr("Refresh")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimary
                        }

                        onClicked: {
                            if (!KdeConnectService.serviceEnabled) {
                                Config.options.phone.kdeconnectEnabled = true
                            } else {
                                KdeConnectService.refreshDevices()
                                KdeConnectService.probeAdb()
                            }
                        }
                    }
                }
            }

            // 3. Pending KDE Connect Pairing Request Banners
            Repeater {
                model: KdeConnectService.pendingPairRequests ?? []
                delegate: Rectangle {
                    id: pairBannerItem
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: pairBannerLayout.implicitHeight + 14
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colPrimaryContainer
                    border.width: 1
                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)

                    RowLayout {
                        id: pairBannerLayout
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 8

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "phonelink_setup"
                            iconSize: 19
                            fill: 1
                            color: Appearance.colors.colOnPrimaryContainer
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Pairing request")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: pairBannerItem.modelData?.name || Translation.tr("Unknown device")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colOnPrimaryContainer
                                opacity: 0.85
                                elide: Text.ElideRight
                            }
                        }

                        RippleButton {
                            implicitWidth: 30
                            implicitHeight: 30
                            buttonRadius: Appearance.rounding.full
                            colBackground: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.14)
                            colBackgroundHover: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.24)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 16
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                            onClicked: KdeConnectService.declinePairing(pairBannerItem.modelData?.id)
                            StyledToolTip { text: Translation.tr("Decline") }
                        }

                        RippleButton {
                            implicitHeight: 30
                            implicitWidth: acceptLbl.implicitWidth + 22
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            contentItem: StyledText {
                                id: acceptLbl
                                anchors.centerIn: parent
                                text: Translation.tr("Accept")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                            }
                            onClicked: KdeConnectService.acceptPairing(pairBannerItem.modelData?.id)
                        }
                    }
                }
            }

            // 4. Quick Actions + Remote Controls Row
            PhoneActionsRow {
                id: actionsRow
                Layout.fillWidth: true
                pushUrlOpen: root.pushUrlOpen
                phoneMprisPlayer: root.phoneMprisPlayer
                onTogglePushUrl: {
                    root.pushUrlOpen = !root.pushUrlOpen
                    if (root.pushUrlOpen) {
                        const clip = String(Quickshell.clipboardText || "").trim()
                        if (pushUrlField.text.length === 0 && /^https?:\/\//i.test(clip)) {
                            pushUrlField.text = clip
                        }
                        Qt.callLater(() => pushUrlField.forceActiveFocus())
                    }
                }
                onOpenKeyboard: root.openSubPage("PhoneKeyboardPage.qml")
                onFeedback: (msg, ok) => toastLayer.show(msg, ok)
            }

            // 4b. Inline Push URL / Text Bar (expands when "Push" is clicked)
            Rectangle {
                visible: root.pushUrlOpen
                Layout.fillWidth: true
                implicitHeight: pushRow.implicitHeight + 12
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colPrimary, 0.55)

                RowLayout {
                    id: pushRow
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 6

                    MaterialTextField {
                        id: pushUrlField
                        Layout.fillWidth: true
                        placeholderText: Translation.tr("Paste URL or text to open on phone…")
                        Keys.onReturnPressed: root.submitPushInput()
                        Keys.onEnterPressed: root.submitPushInput()
                        Keys.onEscapePressed: root.pushUrlOpen = false
                    }

                    RippleButton {
                        implicitWidth: 34
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.small
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: {
                            const clip = String(Quickshell.clipboardText || "").trim()
                            if (clip.length > 0) pushUrlField.text = clip
                        }
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "content_paste"
                            iconSize: 16
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledToolTip { text: Translation.tr("Paste from clipboard") }
                    }

                    RippleButton {
                        implicitHeight: 34
                        implicitWidth: pushSendLbl.implicitWidth + 22
                        buttonRadius: Appearance.rounding.small
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        onClicked: root.submitPushInput()
                        contentItem: StyledText {
                            id: pushSendLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Send")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }

            // 5. Contacts & Android Apps Navigation Cards
            PhoneNavigationCards {
                id: navCards
                Layout.fillWidth: true
                onRequestOpenSubPage: url => root.openSubPage(url)
            }

            // 6. Notifications Area + Live Phone Media Card
            Item {
                id: notifArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 110

                Loader {
                    id: phoneMediaLoader
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    active: root.phoneHasMedia
                    visible: active
                    sourceComponent: PhoneMediaWidget {
                        width: phoneMediaLoader.width
                        player: root.phoneMprisPlayer
                    }
                }

                RemoteNotificationListView {
                    id: notifList
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: phoneMediaLoader.active ? (phoneMediaLoader.height + 8) : 0
                    anchors.bottom: listBottomRow.top
                    anchors.bottomMargin: 6
                    clip: true
                }

                // Bottom notification toolbar
                RowLayout {
                    id: listBottomRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    spacing: 6

                    RippleButton {
                        implicitWidth: 34
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.full
                        enabled: root.kdeOnline
                        opacity: enabled ? 1.0 : 0.4
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colRipple: Appearance.colors.colLayer2Active
                        onClicked: KdeConnectService.requestNotificationsRefresh()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "sync"
                            iconSize: 17
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledToolTip { text: Translation.tr("Sync phone notifications") }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colLayer1
                        border.width: 1
                        border.color: root.surfaceBorder

                        StyledText {
                            anchors.centerIn: parent
                            text: root.kdeOnline
                                ? (KdeConnectService.notificationCount === 1
                                    ? Translation.tr("1 notification")
                                    : Translation.tr("%1 notifications").arg(String(KdeConnectService.notificationCount)))
                                : Translation.tr("Notifications paused (offline)")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }

                    RippleButton {
                        implicitWidth: 34
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.full
                        enabled: root.kdeOnline && KdeConnectService.notificationCount > 0
                        opacity: enabled ? 1.0 : 0.4
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colErrorContainer
                        colRipple: Appearance.colors.colErrorContainerActive
                        onClicked: KdeConnectService.discardAllNotifications()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "delete_sweep"
                            iconSize: 17
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledToolTip { text: Translation.tr("Dismiss all phone notifications") }
                    }
                }
            }

            // 7. Footer: Screen Mirror, Recording & Wireless ADB Card
            PhoneFooter {
                id: phoneFooter
                Layout.fillWidth: true
                onRequestOpenSubPage: url => root.openSubPage(url)
            }
        }

        // ─── Drag-and-Drop File Sharing Zone ────────────────────────
        DropArea {
            id: phoneDropArea
            anchors.fill: parent
            enabled: root.kdeOnline && root.activeSubPage.toString() === ""

            onEntered: drag => {
                if (drag.hasUrls) {
                    drag.accepted = true
                    drag.acceptProposedAction()
                }
            }

            onDropped: drag => {
                if (drag.urls && drag.urls.length > 0) {
                    const urls = []
                    for (let i = 0; i < drag.urls.length; i++) {
                        urls.push(String(drag.urls[i]))
                    }
                    root.stagedFiles = urls
                }
                drag.accepted = true
            }
        }

        // Drag-and-Drop confirmation / sending overlay
        Rectangle {
            id: dndOverlay
            anchors.fill: parent
            color: Appearance.colors.colLayer2
            visible: opacity > 0.01
            opacity: root.showOverlay ? 1.0 : 0.0

            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 14
                visible: phoneDropArea.containsDrag && !root.isSending

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: "upload_file"
                    iconSize: 72
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("Drop to send to phone")
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer2
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("Shares via KDE Connect")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 20
                visible: !phoneDropArea.containsDrag && root.hasStagedFiles && !root.isSending

                Item { Layout.fillHeight: true }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.stagedFiles.length > 1 ? "file_copy" : "draft"
                    iconSize: 64
                    fill: 1
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: parent.width - 24
                    text: {
                        if (root.stagedFiles.length === 0) return ""
                        if (root.stagedFiles.length === 1) {
                            const urlStr = root.stagedFiles[0]
                            return decodeURIComponent(urlStr.substring(urlStr.lastIndexOf("/") + 1))
                        }
                        return Translation.tr("%1 files selected").arg(String(root.stagedFiles.length))
                    }
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer2
                    elide: Text.ElideMiddle
                    horizontalAlignment: Text.AlignHCenter
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 44
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: root.stagedFiles = []
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Cancel")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 44
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        enabled: !root.isSending
                        onClicked: {
                            if (root.stagedFiles.length > 0) {
                                root.isSending = true
                                root.sendingIndex = 0
                                root.sendNextFile()
                            }
                        }
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Send")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 14
                visible: root.isSending

                MaterialLoadingIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    implicitSize: 48
                    loading: root.isSending
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("Sending %1 / %2…")
                        .arg(String(root.sendingIndex))
                        .arg(String(root.stagedFiles.length))
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer2
                }
            }
        }

        // ─── Sub-Page Slide-Over Overlay (NO anchor conflicts!) ─────
        Item {
            id: subPageOverlay
            width: parent.width
            height: parent.height
            y: 0
            z: 20

            readonly property bool isOpen: root.activeSubPage.toString() !== ""
            x: isOpen ? 0 : width
            enabled: isOpen
            visible: isOpen || x < width - 1

            Behavior on x {
                NumberAnimation {
                    duration: 210
                    easing.type: Easing.OutCubic
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer2
            }

            Loader {
                id: subPageLoader
                anchors.fill: parent
                asynchronous: false
                active: subPageOverlay.isOpen
                source: subPageOverlay.isOpen ? root.activeSubPage : ""
                onLoaded: {
                    if (item && item.hasOwnProperty("showBackButton")) {
                        item.showBackButton = true
                    }
                }
            }

            Connections {
                target: subPageLoader.item
                ignoreUnknownSignals: true
                function onGoBack() {
                    root.closeSubPage()
                }
                function onRequestOpenSubPage(targetUrl) {
                    root.openSubPage(targetUrl)
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width * 0.85
                spacing: 12
                visible: subPageLoader.status === Loader.Error

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: "error"
                    iconSize: 38
                    color: Appearance.colors.colError
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: Translation.tr("Could not open page")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer2
                }

                RippleButton {
                    Layout.alignment: Qt.AlignHCenter
                    implicitHeight: 36
                    implicitWidth: errBackLbl.implicitWidth + 28
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colSecondaryContainer
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                    onClicked: root.closeSubPage()
                    contentItem: StyledText {
                        id: errBackLbl
                        anchors.centerIn: parent
                        text: Translation.tr("Back")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                }
            }
        }
    }
}
