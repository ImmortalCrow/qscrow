pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Fast, practical Quick Actions + Remote Controls for the Phone tab.
 *
 * Row 1 (Primary quick actions):
 *   Ring, Send Clipboard, Push URL/Text, Send File, Browse Files (SFTP), Screenshot (ADB)
 * Row 2 (Compact Remote strip):
 *   Media Prev / Play-Pause / Next (MPRIS or ADB fallback), Vol -, Mute, Vol +, Lock, Type
 *
 * Zero inline `component` declarations for full Qt 6.12 safety.
 */
Item {
    id: root
    implicitHeight: mainCol.implicitHeight
    height: mainCol.implicitHeight

    property bool pushUrlOpen: false
    property var phoneMprisPlayer: null

    signal togglePushUrl()
    signal openKeyboard()
    signal feedback(string message, bool ok)

    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)
    readonly property string devId: KdeConnectService.activeDeviceId || ""
    readonly property bool kdeOnline: KdeConnectService.available && KdeConnectService.activeReachable
    readonly property bool adbOnline: KdeConnectService.adbReachable
    readonly property var plugins: KdeConnectService.activeDevice?.supportedPlugins ?? []
    readonly property bool hasMpris: root.phoneMprisPlayer !== null
    readonly property bool mprisPlaying: root.phoneMprisPlayer?.playbackState === MprisPlaybackState.Playing

    function hasPlugin(name) {
        if (!root.kdeOnline) return false
        return root.plugins.indexOf(name) >= 0
    }

    readonly property var primaryActions: [
        {
            key: "ring",
            icon: "phone_in_talk",
            label: Translation.tr("Ring"),
            tip: Translation.tr("Ring / Find phone"),
            active: false,
            enabled: root.hasPlugin("kdeconnect_findmyphone")
        },
        {
            key: "clipboard",
            icon: "content_paste",
            label: Translation.tr("Clip"),
            tip: Translation.tr("Send desktop clipboard to phone"),
            active: false,
            enabled: root.hasPlugin("kdeconnect_clipboard")
        },
        {
            key: "url",
            icon: "link",
            label: Translation.tr("Push"),
            tip: Translation.tr("Push URL or text to phone"),
            active: root.pushUrlOpen,
            enabled: root.hasPlugin("kdeconnect_share")
        },
        {
            key: "file",
            icon: "upload_file",
            label: Translation.tr("File"),
            tip: Translation.tr("Send file to phone…"),
            active: false,
            enabled: root.hasPlugin("kdeconnect_share")
        },
        {
            key: "sftp",
            icon: "folder_shared",
            label: Translation.tr("Files"),
            tip: Translation.tr("Browse phone files (SFTP)"),
            active: false,
            enabled: root.hasPlugin("kdeconnect_sftp")
        },
        {
            key: "screenshot",
            icon: "screenshot_monitor",
            label: Translation.tr("Shot"),
            tip: Translation.tr("Capture phone screenshot via ADB"),
            active: false,
            enabled: root.adbOnline
        }
    ]

    function triggerPrimary(key) {
        if (key === "ring") {
            KdeConnectService.findMyPhone(root.devId)
            root.feedback(Translation.tr("Ringing phone…"), true)
        } else if (key === "clipboard") {
            if ((Quickshell.clipboardText ?? "").length > 0) {
                KdeConnectService.sendClipboard(root.devId)
                root.feedback(Translation.tr("Clipboard sent to phone"), true)
            } else {
                root.feedback(Translation.tr("Clipboard is empty"), false)
            }
        } else if (key === "url") {
            root.togglePushUrl()
        } else if (key === "file") {
            KdeConnectService.sendFile(root.devId)
            root.feedback(Translation.tr("Pick a file to send…"), true)
        } else if (key === "sftp") {
            KdeConnectService.browseFiles(root.devId)
            root.feedback(Translation.tr("Opening phone storage…"), true)
        } else if (key === "screenshot") {
            KdeConnectService.adbScreenshot()
        }
    }

    readonly property var remoteControls: [
        {
            key: "prev",
            icon: "skip_previous",
            tip: Translation.tr("Previous track"),
            enabled: root.hasMpris ? (root.phoneMprisPlayer?.canGoPrevious ?? true) : root.adbOnline
        },
        {
            key: "playpause",
            icon: root.mprisPlaying ? "pause" : "play_arrow",
            tip: root.mprisPlaying ? Translation.tr("Pause phone media") : Translation.tr("Play / Pause phone media"),
            enabled: root.hasMpris ? (root.phoneMprisPlayer?.canTogglePlaying ?? true) : root.adbOnline
        },
        {
            key: "next",
            icon: "skip_next",
            tip: Translation.tr("Next track"),
            enabled: root.hasMpris ? (root.phoneMprisPlayer?.canGoNext ?? true) : root.adbOnline
        },
        {
            key: "voldown",
            icon: "volume_down",
            tip: Translation.tr("Phone volume down (ADB)"),
            enabled: root.adbOnline
        },
        {
            key: "mute",
            icon: "volume_off",
            tip: Translation.tr("Toggle phone mute (ADB)"),
            enabled: root.adbOnline
        },
        {
            key: "volup",
            icon: "volume_up",
            tip: Translation.tr("Phone volume up (ADB)"),
            enabled: root.adbOnline
        },
        {
            key: "lock",
            icon: "lock",
            tip: Translation.tr("Lock phone screen (ADB)"),
            enabled: root.adbOnline
        },
        {
            key: "keyboard",
            icon: "keyboard",
            tip: Translation.tr("Type on phone (KDE Connect Remote Keyboard)"),
            enabled: root.kdeOnline
        }
    ]

    function triggerRemote(key) {
        if (key === "prev") {
            if (root.hasMpris) root.phoneMprisPlayer.previous()
            else KdeConnectService.adbMediaPrev()
        } else if (key === "playpause") {
            if (root.hasMpris) root.phoneMprisPlayer.togglePlaying()
            else KdeConnectService.adbMediaPlayPause()
        } else if (key === "next") {
            if (root.hasMpris) root.phoneMprisPlayer.next()
            else KdeConnectService.adbMediaNext()
        } else if (key === "voldown") {
            KdeConnectService.adbChangeVolume("down")
        } else if (key === "mute") {
            KdeConnectService.adbToggleMute()
        } else if (key === "volup") {
            KdeConnectService.adbChangeVolume("up")
        } else if (key === "lock") {
            KdeConnectService.adbLockScreen()
        } else if (key === "keyboard") {
            root.openKeyboard()
        }
    }

    ColumnLayout {
        id: mainCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 8

        // ─── Primary Quick Actions (6 compact tiles) ───
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: root.primaryActions
                delegate: Rectangle {
                    id: actionTile
                    required property var modelData

                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 52
                    radius: Appearance.rounding.normal
                    opacity: actionTile.modelData.enabled ? 1.0 : 0.42
                    color: actionTile.modelData.active
                        ? Appearance.colors.colPrimary
                        : (tileMouse.containsMouse && actionTile.modelData.enabled
                            ? Appearance.colors.colLayer2Hover
                            : Appearance.colors.colLayer1)
                    border.width: actionTile.modelData.active ? 0 : 1
                    border.color: (tileMouse.containsMouse && actionTile.modelData.enabled)
                        ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                        : root.surfaceBorder

                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on border.color { ColorAnimation { duration: 120 } }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: actionTile.modelData.icon
                            iconSize: 19
                            fill: actionTile.modelData.active || tileMouse.containsMouse ? 1 : 0
                            color: actionTile.modelData.active
                                ? Appearance.colors.colOnPrimary
                                : (tileMouse.containsMouse && actionTile.modelData.enabled
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colOnLayer1)
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: actionTile.modelData.label
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            color: actionTile.modelData.active
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colSubtext
                        }
                    }

                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        enabled: actionTile.modelData.enabled
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.triggerPrimary(actionTile.modelData.key)
                    }

                    StyledToolTip {
                        extraVisibleCondition: tileMouse.containsMouse
                        text: actionTile.modelData.tip
                    }
                }
            }
        }

        // ─── Compact Remote Media / Volume / Lock / Keyboard Bar ───
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 36
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: root.surfaceBorder

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 4
                anchors.rightMargin: 4
                spacing: 2

                Repeater {
                    model: root.remoteControls
                    delegate: Rectangle {
                        id: remoteBtn
                        required property var modelData

                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 28
                        radius: Appearance.rounding.small
                        opacity: remoteBtn.modelData.enabled ? 1.0 : 0.35
                        color: (remoteMouse.containsMouse && remoteBtn.modelData.enabled)
                            ? Qt.alpha(Appearance.colors.colPrimary, 0.20)
                            : "transparent"

                        Behavior on color { ColorAnimation { duration: 100 } }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: remoteBtn.modelData.icon
                            iconSize: 17
                            fill: remoteMouse.containsMouse ? 1 : 0
                            color: (remoteMouse.containsMouse && remoteBtn.modelData.enabled)
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colOnLayer1
                        }

                        MouseArea {
                            id: remoteMouse
                            anchors.fill: parent
                            enabled: remoteBtn.modelData.enabled
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.triggerRemote(remoteBtn.modelData.key)
                        }

                        StyledToolTip {
                            extraVisibleCondition: remoteMouse.containsMouse
                            text: remoteBtn.modelData.tip
                        }
                    }
                }
            }
        }
    }
}
