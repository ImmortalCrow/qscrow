pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Phone-as-Microphone sub-page (scrcpy --audio-source=mic -> PipeWire virtual source).
 */
Item {
    id: root
    signal goBack()

    readonly property var micCfg: Config.options.phone?.microphone
    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)

    Component.onCompleted: PhoneMicService.refreshCapabilities()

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
            spacing: 0
            StyledText {
                text: Translation.tr("Phone Microphone")
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                text: PhoneMicService.active
                    ? Translation.tr("Active · %1").arg(PhoneMicService.pulseSource)
                    : (PhoneMicService.deviceReachable
                        ? Translation.tr("Ready via scrcpy")
                        : Translation.tr("Connect phone via ADB"))
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }
    }

    StyledFlickable {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.margins: 10
        contentHeight: contentCol.implicitHeight + 16
        clip: true

        ColumnLayout {
            id: contentCol
            width: parent.width
            spacing: 10

            // Error notice
            Rectangle {
                Layout.fillWidth: true
                visible: PhoneMicService.lastError.length > 0
                implicitHeight: errText.implicitHeight + 18
                radius: Appearance.rounding.normal
                color: Appearance.colors.colErrorContainer
                StyledText {
                    id: errText
                    anchors.fill: parent
                    anchors.margins: 9
                    wrapMode: Text.Wrap
                    text: PhoneMicService.lastError
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnErrorContainer
                }
            }

            // Primary Start / Stop button
            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 46
                enabled: (PhoneMicService.available && PhoneMicService.deviceReachable) || PhoneMicService.active || PhoneMicService.connecting
                buttonRadius: Appearance.rounding.normal
                colBackground: PhoneMicService.active ? Appearance.colors.colErrorContainer : Appearance.colors.colPrimaryContainer
                colBackgroundHover: PhoneMicService.active ? Appearance.colors.colErrorContainerHover : Appearance.colors.colPrimaryContainerHover
                colRipple: PhoneMicService.active ? Appearance.colors.colErrorContainerActive : Appearance.colors.colPrimaryContainerActive
                onClicked: PhoneMicService.toggle()

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10
                    MaterialSymbol {
                        text: PhoneMicService.active ? "stop_circle" : "mic"
                        fill: 1
                        iconSize: 22
                        color: PhoneMicService.active ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnPrimaryContainer
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: PhoneMicService.connecting
                            ? Translation.tr("Setting up audio routing…")
                            : (PhoneMicService.active ? Translation.tr("Stop Microphone") : Translation.tr("Start Microphone"))
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: PhoneMicService.active ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnPrimaryContainer
                    }
                }
            }

            // Mute button
            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 38
                enabled: PhoneMicService.active
                buttonRadius: Appearance.rounding.normal
                colBackground: PhoneMicService.muted ? Appearance.colors.colTertiaryContainer : Appearance.colors.colLayer1
                colBackgroundHover: PhoneMicService.muted ? Appearance.colors.colTertiaryContainerHover : Appearance.colors.colLayer2Hover
                colRipple: PhoneMicService.muted ? Appearance.colors.colTertiaryContainerActive : Appearance.colors.colLayer2Active
                onClicked: PhoneMicService.toggleMute()

                contentItem: RowLayout {
                    anchors.centerIn: parent
                    spacing: 8
                    MaterialSymbol {
                        text: PhoneMicService.muted ? "mic_off" : "mic"
                        iconSize: 18
                        color: PhoneMicService.muted ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        text: PhoneMicService.muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: PhoneMicService.muted ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnLayer1
                    }
                }
            }

            // Level & Routing
            GroupedList {
                Layout.fillWidth: true

                ConfigSlider {
                    text: Translation.tr("Input gain (%)")
                    buttonIcon: "volume_up"
                    from: 0
                    to: 200
                    value: root.micCfg?.micGain ?? 100
                    usePercentTooltip: false
                    onMoved: PhoneMicService.setGain(value)
                }

                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "star"
                    text: Translation.tr("Use as default input now")
                    enabled: PhoneMicService.active
                    checked: PhoneMicService.isDefaultInput
                    onCheckedChanged: {
                        if (checked === PhoneMicService.isDefaultInput) return
                        if (checked) PhoneMicService.setAsDefaultInput()
                        else PhoneMicService.restoreDefaultInput()
                    }
                }

                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "star_border"
                    text: Translation.tr("Make default input on start")
                    checked: root.micCfg?.setAsDefault ?? false
                    onCheckedChanged: {
                        if (checked !== (Config.options.phone.microphone.setAsDefault ?? false))
                            Config.options.phone.microphone.setAsDefault = checked
                    }
                }
            }
        }
    }
}
