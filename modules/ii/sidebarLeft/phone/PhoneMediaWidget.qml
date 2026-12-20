pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import Quickshell.Services.Mpris
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Compact Material 3 phone media card pinned to KDE Connect's MPRIS player.
 */
Rectangle {
    id: root

    required property var player

    readonly property bool isPlaying: root.player?.playbackState === MprisPlaybackState.Playing
    readonly property string trackTitle: (root.player?.trackTitle ?? "").trim() || Translation.tr("Unknown Title")
    readonly property string trackArtist: (root.player?.trackArtist ?? "").trim() || Translation.tr("Phone Media")
    readonly property string artUrl: root.player?.trackArtUrl ?? ""

    implicitHeight: 82
    radius: Appearance.rounding.normal
    color: Appearance.colors.colPrimaryContainer
    border.width: 1
    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.35)

    RowLayout {
        anchors {
            fill: parent
            margins: 9
        }
        spacing: 10

        ClippingRectangle {
            Layout.preferredWidth: 60
            Layout.preferredHeight: 60
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2

            MaterialSymbol {
                anchors.centerIn: parent
                visible: coverImg.status !== Image.Ready
                text: "music_note"
                iconSize: 26
                color: Appearance.colors.colOnLayer2
            }

            Image {
                id: coverImg
                anchors.fill: parent
                source: root.artUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                smooth: true
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.trackTitle
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnPrimaryContainer
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            StyledText {
                Layout.fillWidth: true
                text: root.trackArtist
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnPrimaryContainer
                opacity: 0.78
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            RowLayout {
                Layout.topMargin: 2
                spacing: 4

                RippleButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: Appearance.rounding.full
                    enabled: root.player?.canGoPrevious ?? false
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.14)
                    colRipple: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.22)
                    onClicked: root.player?.previous()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "skip_previous"
                        iconSize: 17
                        fill: 1
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                }

                RippleButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: root.isPlaying ? Appearance.rounding.small : Appearance.rounding.full
                    enabled: root.player?.canTogglePlaying ?? true
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colRipple: Appearance.colors.colPrimaryActive
                    onClicked: root.player?.togglePlaying()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.isPlaying ? "pause" : "play_arrow"
                        iconSize: 19
                        fill: 1
                        color: Appearance.colors.colOnPrimary
                    }
                }

                RippleButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: Appearance.rounding.full
                    enabled: root.player?.canGoNext ?? false
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.14)
                    colRipple: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.22)
                    onClicked: root.player?.next()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "skip_next"
                        iconSize: 17
                        fill: 1
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                }
            }
        }
    }
}
