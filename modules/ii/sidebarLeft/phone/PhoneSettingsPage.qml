pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

/**
 * Phone Settings sub-page.
 *
 * Crash fix: Eliminated ALL inline `component` declarations (previously
 * ToggleRow/StepperRow/FieldRow/ChoiceRow inherited from sibling SettingRow
 * and used StepButton, causing fatal Qt 6.12 runtime crashes).
 *
 * Also removed broken/retired toggles (sidebar ScreencopyView embed, Webcam/Mic
 * tabs, pyaxmlparser icon extractor). Full dynamic Matugen theming.
 */
Item {
    id: root
    signal goBack()

    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)
    readonly property var scrcpy: Config.options.phone.scrcpy
    readonly property var appMode: Config.options.phone.scrcpy.appMode

    readonly property var generalToggles: [
        {
            key: "kdeconnectEnabled",
            icon: "sync",
            title: Translation.tr("Enable KDE Connect integration"),
            desc: Translation.tr("Sync notifications, clipboard, files, SMS and contacts"),
            checked: Config.options.phone.kdeconnectEnabled
        },
        {
            key: "mirrorNotifications",
            icon: "notifications",
            title: Translation.tr("Mirror phone notifications to desktop"),
            desc: Translation.tr("Show phone notifications in desktop popups and notification center"),
            checked: Config.options.phone.mirrorNotificationsToDesktop
        },
        {
            key: "showPeripheralCards",
            icon: "smart_display",
            title: Translation.tr("Show Screen Mirror & ADB card"),
            desc: Translation.tr("Display the collapsible mirror/record card at the bottom"),
            checked: Config.options.phone.showPeripheralCards
        },
        {
            key: "remoteCommands",
            icon: "terminal",
            title: Translation.tr("Offer shell actions to phone"),
            desc: Translation.tr("Expose mirror, record, media and lock under KDE Connect Run Command"),
            checked: Config.options.phone.remoteCommands ?? true
        }
    ]

    readonly property var contactsToggles: [
        {
            key: "contactsEnabled",
            icon: "contacts",
            title: Translation.tr("Sync contacts from phone"),
            desc: Translation.tr("Cache contacts from KDE Connect for quick search and SMS"),
            checked: Config.options.phone.contacts.enabled
        },
        {
            key: "hideUnnamed",
            icon: "filter_alt",
            title: Translation.tr("Hide unnamed numbers"),
            desc: Translation.tr("Filter out contacts without a display name (favorites always stay visible)"),
            checked: Config.options.phone.contacts.hideUnnamed
        }
    ]

    readonly property var scrcpyToggles: [
        {
            key: "useWireless",
            icon: "wifi",
            title: Translation.tr("Prefer wireless ADB"),
            desc: Translation.tr("Connect scrcpy over Wi-Fi instead of USB"),
            checked: root.scrcpy.useWireless
        },
        {
            key: "autoWirelessIp",
            icon: "sync_alt",
            title: Translation.tr("Auto-detect wireless IP & port"),
            desc: KdeConnectService.resolvedWirelessHost !== ""
                ? Translation.tr("Detected: %1").arg(KdeConnectService.resolvedWirelessHost)
                : Translation.tr("Discover IP/port via KDE Connect and mDNS"),
            checked: root.scrcpy.autoWirelessIp
        },
        {
            key: "pinAdbPort",
            icon: "push_pin",
            title: Translation.tr("Pin wireless ADB to port 5555"),
            desc: Translation.tr("Keep a stable port across phone lock/unlock cycles"),
            checked: root.scrcpy.pinAdbPort
        },
        {
            key: "autoResume",
            icon: "restart_alt",
            title: Translation.tr("Reopen windows after a drop"),
            desc: Translation.tr("Restore scrcpy windows automatically if connection recovers"),
            checked: root.scrcpy.autoResume
        },
        {
            key: "stayAwake",
            icon: "coffee",
            title: Translation.tr("Stay awake while mirroring"),
            desc: "",
            checked: root.scrcpy.stayAwake
        },
        {
            key: "turnScreenOff",
            icon: "mobile_off",
            title: Translation.tr("Turn phone screen off"),
            desc: "",
            checked: root.scrcpy.turnScreenOff
        },
        {
            key: "noPowerOn",
            icon: "power_settings_new",
            title: Translation.tr("Don't wake screen on start"),
            desc: "",
            checked: root.scrcpy.noPowerOn
        },
        {
            key: "audio",
            icon: "volume_up",
            title: Translation.tr("Forward phone audio"),
            desc: "",
            checked: !root.scrcpy.noAudio
        },
        {
            key: "uhidKeyboard",
            icon: "keyboard",
            title: Translation.tr("Hardware keyboard (UHID)"),
            desc: Translation.tr("Better layout, accents and shortcut support in scrcpy"),
            checked: (root.scrcpy.keyboardMode ?? "uhid") === "uhid"
        },
        {
            key: "clipboardSync",
            icon: "content_paste",
            title: Translation.tr("Sync clipboard while mirroring"),
            desc: "",
            checked: root.scrcpy.clipboardSync ?? true
        },
        {
            key: "recordAudio",
            icon: "mic",
            title: Translation.tr("Record phone audio too"),
            desc: "",
            checked: root.scrcpy.recording.withAudio
        },
        {
            key: "showTouches",
            icon: "touch_app",
            title: Translation.tr("Show touch indicators"),
            desc: "",
            checked: root.scrcpy.showTouches
        },
        {
            key: "fullscreen",
            icon: "fullscreen",
            title: Translation.tr("Launch fullscreen"),
            desc: "",
            checked: root.scrcpy.fullscreen
        },
        {
            key: "alwaysOnTop",
            icon: "vertical_align_top",
            title: Translation.tr("Always on top"),
            desc: "",
            checked: root.scrcpy.alwaysOnTop
        }
    ]

    readonly property var appModeToggles: [
        {
            key: "appModeEnabled",
            icon: "apps",
            title: Translation.tr("Enable Android App Mode"),
            desc: Translation.tr("Launch individual Android apps in dedicated windows"),
            checked: root.appMode.enabled
        },
        {
            key: "flexDisplay",
            icon: "desktop_windows",
            title: Translation.tr("Use virtual display (--flex-display)"),
            desc: Translation.tr("Run apps on a secondary virtual display"),
            checked: root.appMode.flexDisplay
        },
        {
            key: "autoUnlock",
            icon: "lock_open_right",
            title: Translation.tr("Auto-dismiss lockscreen"),
            desc: Translation.tr("Requires Extended Unlock / trusted device on phone"),
            checked: root.appMode.autoUnlock
        },
        {
            key: "keepActive",
            icon: "keep",
            title: Translation.tr("Keep virtual display active"),
            desc: "",
            checked: root.appMode.keepActive
        },
        {
            key: "systemDecorations",
            icon: "web_asset",
            title: Translation.tr("Show Android system bars"),
            desc: "",
            checked: root.appMode.systemDecorations
        }
    ]

    readonly property var scrcpySteppers: [
        {
            key: "maxFps",
            icon: "speed",
            title: Translation.tr("Max FPS"),
            value: root.scrcpy.maxFps,
            from: 0,
            to: 120,
            step: 10,
            display: root.scrcpy.maxFps === 0 ? Translation.tr("Native") : String(root.scrcpy.maxFps)
        },
        {
            key: "maxSize",
            icon: "aspect_ratio",
            title: Translation.tr("Max resolution (px)"),
            value: root.scrcpy.maxSize,
            from: 0,
            to: 2560,
            step: 240,
            display: root.scrcpy.maxSize === 0 ? Translation.tr("Native") : String(root.scrcpy.maxSize)
        },
        {
            key: "videoBuffer",
            icon: "av_timer",
            title: Translation.tr("Video buffer (ms)"),
            value: root.scrcpy.videoBuffer,
            from: 0,
            to: 500,
            step: 20,
            display: String(root.scrcpy.videoBuffer) + "ms"
        }
    ]

    function applyToggle(key, val) {
        if (key === "kdeconnectEnabled") Config.options.phone.kdeconnectEnabled = val
        else if (key === "mirrorNotifications") Config.options.phone.mirrorNotificationsToDesktop = val
        else if (key === "showPeripheralCards") Config.options.phone.showPeripheralCards = val
        else if (key === "remoteCommands") Config.options.phone.remoteCommands = val
        else if (key === "contactsEnabled") Config.options.phone.contacts.enabled = val
        else if (key === "hideUnnamed") Config.options.phone.contacts.hideUnnamed = val
        else if (key === "useWireless") root.scrcpy.useWireless = val
        else if (key === "autoWirelessIp") root.scrcpy.autoWirelessIp = val
        else if (key === "pinAdbPort") root.scrcpy.pinAdbPort = val
        else if (key === "autoResume") root.scrcpy.autoResume = val
        else if (key === "stayAwake") root.scrcpy.stayAwake = val
        else if (key === "turnScreenOff") root.scrcpy.turnScreenOff = val
        else if (key === "noPowerOn") root.scrcpy.noPowerOn = val
        else if (key === "audio") root.scrcpy.noAudio = !val
        else if (key === "uhidKeyboard") root.scrcpy.keyboardMode = val ? "uhid" : "sdk"
        else if (key === "clipboardSync") root.scrcpy.clipboardSync = val
        else if (key === "recordAudio") root.scrcpy.recording.withAudio = val
        else if (key === "showTouches") root.scrcpy.showTouches = val
        else if (key === "fullscreen") root.scrcpy.fullscreen = val
        else if (key === "alwaysOnTop") root.scrcpy.alwaysOnTop = val
        else if (key === "appModeEnabled") root.appMode.enabled = val
        else if (key === "flexDisplay") root.appMode.flexDisplay = val
        else if (key === "autoUnlock") root.appMode.autoUnlock = val
        else if (key === "keepActive") root.appMode.keepActive = val
        else if (key === "systemDecorations") root.appMode.systemDecorations = val
    }

    function applyStepper(key, nextVal) {
        if (key === "maxFps") root.scrcpy.maxFps = nextVal
        else if (key === "maxSize") root.scrcpy.maxSize = nextVal
        else if (key === "videoBuffer") root.scrcpy.videoBuffer = nextVal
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
                text: Translation.tr("Phone Settings")
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer2
                elide: Text.ElideRight
            }
            StyledText {
                Layout.fillWidth: true
                text: KdeConnectService.activeDevice
                    ? KdeConnectService.activeDeviceDisplayName
                    : Translation.tr("KDE Connect, ADB & scrcpy")
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }
    }

    // ─── Body ───────────────────────────────────────────────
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
        contentHeight: body.implicitHeight + 16
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: body
            width: flick.width
            spacing: 12

            // ─── Section 1: General ───
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: sec1Col.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: root.surfaceBorder

                ColumnLayout {
                    id: sec1Col
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        spacing: 6
                        MaterialSymbol { text: "smartphone"; iconSize: 16; color: Appearance.colors.colPrimary }
                        StyledText {
                            text: Translation.tr("General")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colPrimary
                        }
                    }

                    Repeater {
                        model: root.generalToggles
                        delegate: RowLayout {
                            id: gRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8

                            MaterialSymbol { text: gRow.modelData.icon; iconSize: 16; color: Appearance.colors.colSubtext }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                StyledText {
                                    Layout.fillWidth: true
                                    text: gRow.modelData.title
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer1
                                    wrapMode: Text.WordWrap
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    visible: gRow.modelData.desc.length > 0
                                    text: gRow.modelData.desc
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                    wrapMode: Text.WordWrap
                                }
                            }
                            StyledSwitch {
                                checked: gRow.modelData.checked
                                onToggled: root.applyToggle(gRow.modelData.key, checked)
                            }
                        }
                    }
                }
            }

            // ─── Section 2: Contacts ───
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: sec2Col.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: root.surfaceBorder

                ColumnLayout {
                    id: sec2Col
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        spacing: 6
                        MaterialSymbol { text: "contacts"; iconSize: 16; color: Appearance.colors.colPrimary }
                        StyledText {
                            text: Translation.tr("Contacts")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colPrimary
                        }
                    }

                    Repeater {
                        model: root.contactsToggles
                        delegate: RowLayout {
                            id: cRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8

                            MaterialSymbol { text: cRow.modelData.icon; iconSize: 16; color: Appearance.colors.colSubtext }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                StyledText {
                                    Layout.fillWidth: true
                                    text: cRow.modelData.title
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer1
                                    wrapMode: Text.WordWrap
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    visible: cRow.modelData.desc.length > 0
                                    text: cRow.modelData.desc
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                    wrapMode: Text.WordWrap
                                }
                            }
                            StyledSwitch {
                                checked: cRow.modelData.checked
                                onToggled: root.applyToggle(cRow.modelData.key, checked)
                            }
                        }
                    }
                }
            }

            // ─── Section 3: Wireless ADB & scrcpy ───
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: sec3Col.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: root.surfaceBorder

                ColumnLayout {
                    id: sec3Col
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        spacing: 6
                        MaterialSymbol { text: "smart_display"; iconSize: 16; color: Appearance.colors.colPrimary }
                        StyledText {
                            text: Translation.tr("Wireless ADB & scrcpy")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colPrimary
                        }
                    }

                    Repeater {
                        model: root.scrcpyToggles
                        delegate: RowLayout {
                            id: sRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8

                            MaterialSymbol { text: sRow.modelData.icon; iconSize: 16; color: Appearance.colors.colSubtext }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                StyledText {
                                    Layout.fillWidth: true
                                    text: sRow.modelData.title
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer1
                                    wrapMode: Text.WordWrap
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    visible: sRow.modelData.desc.length > 0
                                    text: sRow.modelData.desc
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                    wrapMode: Text.WordWrap
                                }
                            }
                            StyledSwitch {
                                checked: sRow.modelData.checked
                                onToggled: root.applyToggle(sRow.modelData.key, checked)
                            }
                        }
                    }

                    // Manual wireless IP/port when auto-detect is off
                    RowLayout {
                        visible: root.scrcpy.useWireless && !root.scrcpy.autoWirelessIp
                        Layout.fillWidth: true
                        spacing: 6

                        MaterialTextField {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 3
                            placeholderText: Translation.tr("Wireless IP (e.g. 192.168.1.50)")
                            text: root.scrcpy.wirelessIp
                            onTextChanged: if (text !== root.scrcpy.wirelessIp) root.scrcpy.wirelessIp = text.trim()
                        }
                        MaterialTextField {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            placeholderText: "5555"
                            text: root.scrcpy.wirelessPort
                            onTextChanged: if (text !== root.scrcpy.wirelessPort) root.scrcpy.wirelessPort = text.trim()
                        }
                    }

                    // Numeric steppers (Max FPS, Max Size, Video Buffer)
                    Repeater {
                        model: root.scrcpySteppers
                        delegate: RowLayout {
                            id: stRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 6

                            MaterialSymbol { text: stRow.modelData.icon; iconSize: 16; color: Appearance.colors.colSubtext }
                            StyledText {
                                Layout.fillWidth: true
                                text: stRow.modelData.title
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnLayer1
                            }

                            RippleButton {
                                implicitWidth: 26
                                implicitHeight: 26
                                enabled: stRow.modelData.value > stRow.modelData.from
                                opacity: enabled ? 1.0 : 0.4
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: root.applyStepper(stRow.modelData.key, Math.max(stRow.modelData.from, stRow.modelData.value - stRow.modelData.step))
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "remove"
                                    iconSize: 15
                                    color: Appearance.colors.colOnLayer2
                                }
                            }

                            StyledText {
                                Layout.minimumWidth: 46
                                horizontalAlignment: Text.AlignHCenter
                                text: stRow.modelData.display
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                color: Appearance.colors.colOnLayer1
                            }

                            RippleButton {
                                implicitWidth: 26
                                implicitHeight: 26
                                enabled: stRow.modelData.value < stRow.modelData.to
                                opacity: enabled ? 1.0 : 0.4
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: root.applyStepper(stRow.modelData.key, Math.min(stRow.modelData.to, stRow.modelData.value + stRow.modelData.step))
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "add"
                                    iconSize: 15
                                    color: Appearance.colors.colOnLayer2
                                }
                            }
                        }
                    }

                    // Bitrate & Recordings folder
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        StyledText {
                            text: Translation.tr("Bitrate")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                        MaterialTextField {
                            Layout.preferredWidth: 80
                            placeholderText: "8M"
                            text: root.scrcpy.bitRate
                            onTextChanged: if (text !== root.scrcpy.bitRate) root.scrcpy.bitRate = text.trim()
                        }
                        MaterialTextField {
                            Layout.fillWidth: true
                            placeholderText: FileUtils.trimFileProtocol(Directories.videos)
                            text: root.scrcpy.recording.folder
                            onTextChanged: if (text !== root.scrcpy.recording.folder) root.scrcpy.recording.folder = text
                        }
                    }
                }
            }

            // ─── Section 4: Android App Mode ───
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: sec4Col.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: root.surfaceBorder

                ColumnLayout {
                    id: sec4Col
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        spacing: 6
                        MaterialSymbol { text: "apps"; iconSize: 16; color: Appearance.colors.colPrimary }
                        StyledText {
                            text: Translation.tr("Android App Mode")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colPrimary
                        }
                    }

                    Repeater {
                        model: root.appModeToggles
                        delegate: RowLayout {
                            id: aRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8

                            MaterialSymbol { text: aRow.modelData.icon; iconSize: 16; color: Appearance.colors.colSubtext }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                StyledText {
                                    Layout.fillWidth: true
                                    text: aRow.modelData.title
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer1
                                    wrapMode: Text.WordWrap
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    visible: aRow.modelData.desc.length > 0
                                    text: aRow.modelData.desc
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                    wrapMode: Text.WordWrap
                                }
                            }
                            StyledSwitch {
                                checked: aRow.modelData.checked
                                onToggled: root.applyToggle(aRow.modelData.key, checked)
                            }
                        }
                    }

                    // On session end selector chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        StyledText {
                            text: Translation.tr("When app session closes")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: [
                                    { label: Translation.tr("Home screen"), icon: "home", value: "home" },
                                    { label: Translation.tr("Keep app"), icon: "phonelink", value: "continue" },
                                    { label: Translation.tr("Lock"), icon: "lock", value: "lock" }
                                ]
                                delegate: Rectangle {
                                    id: endChip
                                    required property var modelData
                                    readonly property bool chosen: root.appMode.onSessionEnd === endChip.modelData.value

                                    implicitHeight: 28
                                    implicitWidth: endChipRow.implicitWidth + 16
                                    radius: Appearance.rounding.full
                                    color: chosen ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
                                    border.width: chosen ? 0 : 1
                                    border.color: root.surfaceBorder

                                    RowLayout {
                                        id: endChipRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            text: endChip.modelData.icon
                                            iconSize: 14
                                            color: endChip.chosen ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
                                        }
                                        StyledText {
                                            text: endChip.modelData.label
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: endChip.chosen ? Font.DemiBold : Font.Normal
                                            color: endChip.chosen ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer2
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.appMode.onSessionEnd = endChip.modelData.value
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
