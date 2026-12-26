pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Two-card navigation row for Contacts (search / direct SMS / dial / copy)
 * and Android Apps (scrcpy App Mode launcher).
 */
Item {
    id: root
    implicitHeight: navGrid.implicitHeight
    height: implicitHeight

    signal requestOpenSubPage(url subPageUrl)

    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)
    readonly property int runningAppCount: (PhoneScrcpyService.sessions ?? []).filter(s => s && s.type === "app").length

    GridLayout {
        id: navGrid
        anchors.left: parent.left
        anchors.right: parent.right
        columns: 2
        rowSpacing: 8
        columnSpacing: 8

        // Contacts Card
        Rectangle {
            id: contactsCard
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.minimumWidth: 0
            implicitHeight: 54
            radius: Appearance.rounding.normal
            color: contactsMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer1
            border.width: 1
            border.color: contactsMouse.containsMouse
                ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                : root.surfaceBorder

            Behavior on color { ColorAnimation { duration: 120 } }
            Behavior on border.color { ColorAnimation { duration: 120 } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 9

                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: 10
                    color: Qt.alpha(Appearance.colors.colPrimary, 0.18)
                    border.width: 1
                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.40)

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "contacts"
                        iconSize: 18
                        fill: 1
                        color: Appearance.colors.colPrimary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Contacts & SMS")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: PhoneContactsService.ready
                            ? (PhoneContactsService.count === 1
                                ? Translation.tr("1 contact")
                                : Translation.tr("%1 contacts").arg(String(PhoneContactsService.count)))
                            : Translation.tr("Tap to browse")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    text: "chevron_right"
                    iconSize: 17
                    color: Appearance.colors.colSubtext
                }
            }

            MouseArea {
                id: contactsMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.requestOpenSubPage(Qt.resolvedUrl("PhoneContactsPage.qml"))
            }
        }

        // Android Apps Card
        Rectangle {
            id: appsCard
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.minimumWidth: 0
            implicitHeight: 54
            radius: Appearance.rounding.normal
            color: appsMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer1
            border.width: 1
            border.color: appsMouse.containsMouse
                ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                : root.surfaceBorder

            Behavior on color { ColorAnimation { duration: 120 } }
            Behavior on border.color { ColorAnimation { duration: 120 } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 9

                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: 10
                    color: root.runningAppCount > 0
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colSecondaryContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "apps"
                        iconSize: 18
                        fill: 1
                        color: root.runningAppCount > 0
                            ? Appearance.colors.colOnPrimary
                            : Appearance.colors.colOnSecondaryContainer
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Android Apps")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.runningAppCount > 0
                            ? Translation.tr("%1 running").arg(String(root.runningAppCount))
                            : (KdeConnectService.adbReachable
                                ? Translation.tr("App Mode ready")
                                : Translation.tr("Requires ADB"))
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    text: "chevron_right"
                    iconSize: 17
                    color: Appearance.colors.colSubtext
                }
            }

            MouseArea {
                id: appsMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.requestOpenSubPage(Qt.resolvedUrl("PhoneAppsPage.qml"))
            }
        }

        // Phone Webcam Card
        Rectangle {
            id: webcamCard
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.minimumWidth: 0
            implicitHeight: 54
            radius: Appearance.rounding.normal
            color: webcamMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer1
            border.width: 1
            border.color: PhoneCameraService.active
                ? Appearance.colors.colPrimary
                : (webcamMouse.containsMouse
                    ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                    : root.surfaceBorder)

            Behavior on color { ColorAnimation { duration: 120 } }
            Behavior on border.color { ColorAnimation { duration: 120 } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 9

                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: 10
                    color: PhoneCameraService.active
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colSecondaryContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "videocam"
                        iconSize: 18
                        fill: 1
                        color: PhoneCameraService.active
                            ? Appearance.colors.colOnPrimary
                            : Appearance.colors.colOnSecondaryContainer
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Phone Webcam")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: PhoneCameraService.active
                            ? Translation.tr("Streaming")
                            : (PhoneCameraService.available
                                ? Translation.tr("Ready")
                                : Translation.tr("Setup needed"))
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    text: "chevron_right"
                    iconSize: 17
                    color: Appearance.colors.colSubtext
                }
            }

            MouseArea {
                id: webcamMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.requestOpenSubPage(Qt.resolvedUrl("PhoneWebcamPage.qml"))
            }
        }

        // Phone Microphone Card
        Rectangle {
            id: micCard
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.minimumWidth: 0
            implicitHeight: 54
            radius: Appearance.rounding.normal
            color: micMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer1
            border.width: 1
            border.color: PhoneMicService.active
                ? Appearance.colors.colPrimary
                : (micMouse.containsMouse
                    ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                    : root.surfaceBorder)

            Behavior on color { ColorAnimation { duration: 120 } }
            Behavior on border.color { ColorAnimation { duration: 120 } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 9

                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: 10
                    color: PhoneMicService.active
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colSecondaryContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: PhoneMicService.muted ? "mic_off" : "mic"
                        iconSize: 18
                        fill: 1
                        color: PhoneMicService.active
                            ? Appearance.colors.colOnPrimary
                            : Appearance.colors.colOnSecondaryContainer
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Phone Mic")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: PhoneMicService.active
                            ? (PhoneMicService.muted ? Translation.tr("Muted") : Translation.tr("Streaming"))
                            : (KdeConnectService.adbReachable
                                ? Translation.tr("Ready")
                                : Translation.tr("Requires ADB"))
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    text: "chevron_right"
                    iconSize: 17
                    color: Appearance.colors.colSubtext
                }
            }

            MouseArea {
                id: micMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.requestOpenSubPage(Qt.resolvedUrl("PhoneMicPage.qml"))
            }
        }
    }
}
