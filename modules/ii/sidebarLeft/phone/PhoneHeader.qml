pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Unified Phone header:
 *   Row 1: Device switcher chip, live battery pill, quick Ring, Refresh, Settings.
 *   Row 2: Connection status badges (KDE Connect, ADB USB/Wireless, Cellular signal).
 *
 * Always usable even when KDE Connect devices are offline so the user can switch
 * paired devices, refresh, open Wireless ADB, or change settings.
 */
Item {
    id: root
    implicitHeight: headerCol.implicitHeight
    height: headerCol.implicitHeight

    signal requestDeviceMenu(var originItem, real originW)
    signal requestSettings()
    signal requestAdbPage()
    signal feedback(string message, bool ok)

    // Semantic status colors only (all chrome uses Appearance.colors.*)
    readonly property color okColor: "#4ade80"
    readonly property color warnColor: "#fbbf24"
    readonly property color errColor: "#f87171"
    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)

    readonly property var activeDevice: KdeConnectService.activeDevice ?? null
    readonly property var pairedDevices: (KdeConnectService.devices ?? []).filter(d => d && d.paired)
    readonly property int battery: root.activeDevice ? (root.activeDevice.charge ?? -1) : -1
    readonly property bool charging: root.activeDevice ? Boolean(root.activeDevice.charging) : false
    readonly property string signalType: root.activeDevice ? String(root.activeDevice.signalType ?? "") : ""
    readonly property int signalStrength: root.activeDevice ? Number(root.activeDevice.signalStrength ?? 0) : 0
    readonly property bool kdeOnline: KdeConnectService.available && KdeConnectService.activeReachable
    readonly property bool adbOnline: KdeConnectService.adbReachable
    readonly property string adbConnType: String(KdeConnectService.adbConnectionType ?? "")

    readonly property color batteryTint: root.battery < 0
        ? Appearance.colors.colSubtext
        : (root.charging || root.battery >= 50)
            ? root.okColor
            : (root.battery >= 20 ? root.warnColor : root.errColor)

    readonly property string batteryIcon: {
        if (root.battery < 0) return "battery_unknown"
        if (root.charging) return "battery_charging_full"
        if (root.battery >= 90) return "battery_full"
        if (root.battery >= 65) return "battery_5_bar"
        if (root.battery >= 40) return "battery_3_bar"
        if (root.battery >= 15) return "battery_2_bar"
        return "battery_alert"
    }

    readonly property string deviceIconName: {
        if (!root.activeDevice) return "smartphone"
        if (root.activeDevice.type === "tablet")
            return root.activeDevice.reachable ? "tablet" : "tablet_off"
        return root.activeDevice.reachable ? "smartphone" : "phonelink_off"
    }

    readonly property bool canRing: root.kdeOnline
        && ((root.activeDevice?.supportedPlugins ?? []).indexOf("kdeconnect_findmyphone") >= 0)

    property bool refreshing: false
    Timer {
        id: refreshSpinTimer
        interval: 850
        repeat: false
        onTriggered: root.refreshing = false
    }

    ColumnLayout {
        id: headerCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 8

        // ─── Row 1: Device switcher + Battery + Quick Ring / Refresh / Settings ───
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            // Device selector chip
            RippleButton {
                id: deviceChip
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                Layout.minimumWidth: 110
                enabled: root.pairedDevices.length > 0
                opacity: enabled ? 1.0 : 0.65
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                border: true
                colBorder: deviceChip.hovered
                    ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                    : root.surfaceBorder

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 6

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 8
                        implicitHeight: 8
                        radius: 4
                        color: root.kdeOnline
                            ? root.okColor
                            : (root.adbOnline ? root.warnColor : Appearance.colors.colSubtext)
                    }

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        text: root.deviceIconName
                        iconSize: 17
                        fill: 1
                        color: root.kdeOnline ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.activeDevice
                            ? (KdeConnectService.activeDeviceDisplayName || Translation.tr("Phone"))
                            : (root.adbOnline ? Translation.tr("ADB Device") : Translation.tr("No device"))
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                    }

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        visible: root.pairedDevices.length > 0
                        text: "expand_more"
                        iconSize: 17
                        color: Appearance.colors.colSubtext
                    }
                }

                onClicked: root.requestDeviceMenu(deviceChip, deviceChip.width)

                StyledToolTip {
                    text: root.pairedDevices.length > 0
                        ? Translation.tr("Switch paired device")
                        : Translation.tr("No paired KDE Connect devices")
                }
            }

            // Live Battery pill
            Rectangle {
                id: batteryPill
                visible: root.battery >= 0
                Layout.preferredHeight: 38
                Layout.preferredWidth: batRow.implicitWidth + 18
                radius: Appearance.rounding.full
                color: batMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer1
                border.width: 1
                border.color: Qt.alpha(root.batteryTint, 0.45)

                Behavior on color { ColorAnimation { duration: 120 } }

                RowLayout {
                    id: batRow
                    anchors.centerIn: parent
                    spacing: 3

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        text: root.batteryIcon
                        iconSize: 17
                        fill: 1
                        color: root.batteryTint
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignVCenter
                        text: `${root.battery}%`
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        font.features: ({ "tnum": 1 })
                        color: Appearance.colors.colOnLayer1
                    }
                }

                MouseArea {
                    id: batMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.refreshing = true
                        refreshSpinTimer.restart()
                        KdeConnectService.refreshDevices()
                        KdeConnectService.probeAdb()
                    }
                }

                StyledToolTip {
                    extraVisibleCondition: batMouse.containsMouse
                    text: root.charging
                        ? Translation.tr("Battery %1% (Charging) · Click to refresh").arg(String(root.battery))
                        : Translation.tr("Battery %1% · Click to refresh").arg(String(root.battery))
                }
            }

            // Quick Ring Phone button
            RippleButton {
                id: ringBtn
                implicitWidth: 36
                implicitHeight: 36
                enabled: root.canRing
                opacity: enabled ? 1.0 : 0.4
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.20)
                colRipple: Qt.alpha(Appearance.colors.colPrimary, 0.30)
                border: true
                colBorder: (ringBtn.hovered && ringBtn.enabled)
                    ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                    : root.surfaceBorder

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    text: "ring_volume"
                    iconSize: 18
                    fill: ringBtn.hovered ? 1 : 0
                    color: (ringBtn.hovered && ringBtn.enabled)
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colOnLayer1
                }

                onClicked: {
                    KdeConnectService.findMyPhone(KdeConnectService.activeDeviceId)
                    root.feedback(Translation.tr("Ringing phone…"), true)
                }

                StyledToolTip {
                    text: root.canRing
                        ? Translation.tr("Ring / Find phone")
                        : Translation.tr("Ring phone (requires online KDE Connect)")
                }
            }

            // Quick Refresh button
            RippleButton {
                id: refreshBtn
                implicitWidth: 36
                implicitHeight: 36
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.20)
                colRipple: Qt.alpha(Appearance.colors.colPrimary, 0.30)
                border: true
                colBorder: refreshBtn.hovered
                    ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                    : root.surfaceBorder

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    text: "refresh"
                    iconSize: 18
                    color: refreshBtn.hovered ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1

                    RotationAnimation on rotation {
                        running: (root.refreshing || KdeConnectService.adbBusy) && root.visible
                        loops: Animation.Infinite
                        from: 0
                        to: 360
                        duration: 850
                    }
                }

                onClicked: {
                    root.refreshing = true
                    refreshSpinTimer.restart()
                    KdeConnectService.refreshDevices()
                    KdeConnectService.probeAdb()
                    root.feedback(Translation.tr("Refreshing phone & ADB status…"), true)
                }

                StyledToolTip {
                    text: Translation.tr("Refresh KDE Connect & ADB")
                }
            }

            // Phone settings button
            RippleButton {
                id: settingsBtn
                implicitWidth: 36
                implicitHeight: 36
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.20)
                colRipple: Qt.alpha(Appearance.colors.colPrimary, 0.30)
                border: true
                colBorder: settingsBtn.hovered
                    ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                    : root.surfaceBorder

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    text: "settings"
                    iconSize: 18
                    color: settingsBtn.hovered ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                }

                onClicked: root.requestSettings()

                StyledToolTip {
                    text: Translation.tr("Phone settings")
                }
            }
        }

        // ─── Row 2: Connection type status pills (KDE Connect + ADB USB/Wi-Fi + Signal) ───
        Flow {
            Layout.fillWidth: true
            spacing: 6

            // KDE Connect status pill
            Rectangle {
                implicitHeight: 24
                implicitWidth: kdePillRow.implicitWidth + 14
                radius: Appearance.rounding.full
                color: root.kdeOnline
                    ? Qt.alpha(root.okColor, 0.14)
                    : (!KdeConnectService.serviceEnabled || !KdeConnectService.available
                        ? Qt.alpha(root.errColor, 0.14)
                        : Appearance.colors.colLayer1)
                border.width: 1
                border.color: root.kdeOnline
                    ? Qt.alpha(root.okColor, 0.45)
                    : (!KdeConnectService.serviceEnabled || !KdeConnectService.available
                        ? Qt.alpha(root.errColor, 0.45)
                        : root.surfaceBorder)

                RowLayout {
                    id: kdePillRow
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        implicitWidth: 6
                        implicitHeight: 6
                        radius: 3
                        color: root.kdeOnline
                            ? root.okColor
                            : (!KdeConnectService.serviceEnabled || !KdeConnectService.available
                                ? root.errColor
                                : root.warnColor)
                    }

                    StyledText {
                        text: root.kdeOnline
                            ? Translation.tr("KDE Connect")
                            : (!KdeConnectService.serviceEnabled
                                ? Translation.tr("KDE Connect Off")
                                : (!KdeConnectService.available
                                    ? Translation.tr("KDE Connect Missing")
                                    : Translation.tr("KDE Offline")))
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: root.kdeOnline
                            ? Appearance.colors.colOnLayer1
                            : Appearance.colors.colSubtext
                    }
                }
            }

            // ADB connection pill (clickable -> opens Wireless ADB / Mirror page)
            Rectangle {
                id: adbPill
                implicitHeight: 24
                implicitWidth: adbPillRow.implicitWidth + 14
                radius: Appearance.rounding.full
                color: adbPillMouse.containsMouse
                    ? Appearance.colors.colLayer2Hover
                    : (root.adbOnline
                        ? Qt.alpha(root.okColor, 0.14)
                        : (KdeConnectService.adbBusy
                            ? Qt.alpha(root.warnColor, 0.14)
                            : Appearance.colors.colLayer1))
                border.width: 1
                border.color: adbPillMouse.containsMouse
                    ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                    : (root.adbOnline
                        ? Qt.alpha(root.okColor, 0.45)
                        : (KdeConnectService.adbBusy
                            ? Qt.alpha(root.warnColor, 0.45)
                            : root.surfaceBorder))

                Behavior on color { ColorAnimation { duration: 120 } }

                RowLayout {
                    id: adbPillRow
                    anchors.centerIn: parent
                    spacing: 4

                    MaterialSymbol {
                        text: root.adbConnType === "wireless" ? "wifi" : (root.adbConnType === "usb" ? "usb" : "link_off")
                        iconSize: 13
                        color: root.adbOnline
                            ? root.okColor
                            : (KdeConnectService.adbBusy ? root.warnColor : Appearance.colors.colSubtext)
                    }

                    StyledText {
                        text: KdeConnectService.adbBusy
                            ? Translation.tr("ADB Busy…")
                            : (root.adbOnline
                                ? (root.adbConnType === "wireless"
                                    ? Translation.tr("ADB Wireless")
                                    : Translation.tr("ADB USB"))
                                : Translation.tr("Connect ADB"))
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: root.adbOnline
                            ? Appearance.colors.colOnLayer1
                            : Appearance.colors.colSubtext
                    }
                }

                MouseArea {
                    id: adbPillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.requestAdbPage()
                }

                StyledToolTip {
                    extraVisibleCondition: adbPillMouse.containsMouse
                    text: root.adbOnline
                        ? Translation.tr("Connected (%1) · Click to manage Mirror & Wireless ADB").arg(KdeConnectService.resolvedAdbSerial || root.adbConnType)
                        : Translation.tr("Click to pair or connect Wireless ADB")
                }
            }

            // Cellular signal pill (only shown when reported by phone)
            Rectangle {
                visible: root.kdeOnline && root.signalType.length > 0
                implicitHeight: 24
                implicitWidth: sigRow.implicitWidth + 14
                radius: Appearance.rounding.full
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: root.surfaceBorder

                RowLayout {
                    id: sigRow
                    anchors.centerIn: parent
                    spacing: 4

                    MaterialSymbol {
                        text: root.signalStrength >= 3 ? "signal_cellular_4_bar"
                            : (root.signalStrength >= 2 ? "signal_cellular_2_bar" : "signal_cellular_1_bar")
                        iconSize: 13
                        color: Appearance.colors.colPrimary
                    }

                    StyledText {
                        text: root.signalType
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.Medium
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }
    }
}
