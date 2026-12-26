pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Phone-as-Webcam sub-page (scrcpy --video-source=camera -> v4l2loopback).
 */
Item {
    id: root
    signal goBack()

    readonly property var webcamCfg: Config.options.phone?.webcam
    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)

    Component.onCompleted: PhoneCameraService.refreshCapabilities()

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
                text: Translation.tr("Phone Webcam")
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                text: PhoneCameraService.active
                    ? Translation.tr("Streaming to %1").arg(PhoneCameraService.loopbackDevice)
                    : (PhoneCameraService.available
                        ? Translation.tr("Ready (%1)").arg(PhoneCameraService.loopbackDevice)
                        : Translation.tr("v4l2loopback not loaded"))
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
            }
        }

        RippleButton {
            implicitWidth: 34
            implicitHeight: 34
            buttonRadius: Appearance.rounding.full
            colBackground: Appearance.colors.colLayer1
            colBackgroundHover: Appearance.colors.colLayer2Hover
            colRipple: Appearance.colors.colLayer2Active
            onClicked: PhoneCameraService.refreshCapabilities()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "refresh"
                iconSize: 18
                color: Appearance.colors.colOnLayer1
            }
            StyledToolTip { text: Translation.tr("Re-check v4l2loopback devices") }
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

            // v4l2loopback notice
            Rectangle {
                Layout.fillWidth: true
                visible: PhoneCameraService.checked && !PhoneCameraService.v4l2LoopbackPresent
                implicitHeight: noticeCol.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colSecondaryContainer
                border.width: 1
                border.color: root.surfaceBorder

                ColumnLayout {
                    id: noticeCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 4
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Virtual camera device not loaded")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: Translation.tr("Run once in a terminal to create a virtual webcam node:\nsudo modprobe v4l2loopback video_nr=10 card_label=\"Phone Webcam\" exclusive_caps=1")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.family: Appearance.font.family.monospace
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                }
            }

            // Error notice
            Rectangle {
                Layout.fillWidth: true
                visible: PhoneCameraService.lastError.length > 0
                implicitHeight: errText.implicitHeight + 18
                radius: Appearance.rounding.normal
                color: Appearance.colors.colErrorContainer
                StyledText {
                    id: errText
                    anchors.fill: parent
                    anchors.margins: 9
                    wrapMode: Text.Wrap
                    text: PhoneCameraService.lastError
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnErrorContainer
                }
            }

            // Primary Start / Stop button
            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 46
                enabled: (PhoneCameraService.available && PhoneCameraService.deviceReachable) || PhoneCameraService.active || PhoneCameraService.connecting
                buttonRadius: Appearance.rounding.normal
                colBackground: PhoneCameraService.active ? Appearance.colors.colErrorContainer : Appearance.colors.colPrimaryContainer
                colBackgroundHover: PhoneCameraService.active ? Appearance.colors.colErrorContainerHover : Appearance.colors.colPrimaryContainerHover
                colRipple: PhoneCameraService.active ? Appearance.colors.colErrorContainerActive : Appearance.colors.colPrimaryContainerActive
                onClicked: PhoneCameraService.toggle()

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10
                    MaterialSymbol {
                        text: PhoneCameraService.active ? "stop_circle" : "videocam"
                        fill: 1
                        iconSize: 22
                        color: PhoneCameraService.active ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnPrimaryContainer
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: PhoneCameraService.connecting
                            ? Translation.tr("Connecting…")
                            : (PhoneCameraService.active ? Translation.tr("Stop Camera") : Translation.tr("Start Camera"))
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: PhoneCameraService.active ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnPrimaryContainer
                    }
                }
            }

            // Flip + Preview row
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 38
                    buttonRadius: Appearance.rounding.normal
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    onClicked: PhoneCameraService.flip()
                    contentItem: RowLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "cameraswitch"; iconSize: 18; color: Appearance.colors.colOnLayer1 }
                        StyledText {
                            text: Translation.tr("Flip (%1)").arg(root.webcamCfg?.cameraFacing ?? "front")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 38
                    enabled: PhoneCameraService.previewRunning || PhoneCameraService.active
                    buttonRadius: Appearance.rounding.normal
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    onClicked: PhoneCameraService.previewRunning ? PhoneCameraService.closePreview() : PhoneCameraService.openPreview()
                    contentItem: RowLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: PhoneCameraService.previewRunning ? "visibility_off" : "visibility"; iconSize: 18; color: Appearance.colors.colOnLayer1 }
                        StyledText {
                            text: PhoneCameraService.previewRunning ? Translation.tr("Close Preview") : Translation.tr("Preview")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }
            }

            // Settings card
            GroupedList {
                Layout.fillWidth: true

                ConfigSelectionArray {
                    text: Translation.tr("Lens")
                    icon: "photo_camera"
                    currentValue: root.webcamCfg?.cameraFacing ?? "front"
                    onSelected: v => {
                        Config.options.phone.webcam.cameraFacing = v
                        PhoneCameraService.applyAndRestart()
                    }
                    options: [
                        { displayName: Translation.tr("Front"), icon: "photo_camera_front", value: "front" },
                        { displayName: Translation.tr("Back"), icon: "photo_camera_back", value: "back" }
                    ]
                }

                ConfigSelectionArray {
                    text: Translation.tr("Resolution")
                    icon: "high_quality"
                    currentValue: root.webcamCfg?.resolution ?? "1280x720"
                    onSelected: v => {
                        Config.options.phone.webcam.resolution = v
                        PhoneCameraService.applyAndRestart()
                    }
                    options: [
                        { displayName: "720p", icon: "hd", value: "1280x720" },
                        { displayName: "1080p", icon: "hd", value: "1920x1080" }
                    ]
                }

                ConfigSelectionArray {
                    text: Translation.tr("Frame rate")
                    icon: "speed"
                    currentValue: root.webcamCfg?.fps ?? 30
                    onSelected: v => {
                        Config.options.phone.webcam.fps = v
                        PhoneCameraService.applyAndRestart()
                    }
                    options: [
                        { displayName: "30 fps", icon: "30fps", value: 30 },
                        { displayName: "60 fps", icon: "60fps", value: 60 }
                    ]
                }

                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "flip"
                    text: Translation.tr("Mirror horizontally")
                    checked: root.webcamCfg?.mirrorHorizontally ?? false
                    onCheckedChanged: {
                        if (checked !== (Config.options.phone.webcam.mirrorHorizontally ?? false)) {
                            Config.options.phone.webcam.mirrorHorizontally = checked
                            PhoneCameraService.applyAndRestart()
                        }
                    }
                }
            }
        }
    }
}
