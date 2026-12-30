pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

StyledPopup {
    id: root
    keepOpenOnHover: true

    property url gifUrl: ""
    property string greetingText: ""
    property string period: "morning"
    property string periodLabel: ""
    property string periodIcon: "wb_twilight"
    property string periodSubtext: ""

    ColumnLayout {
        id: mainLayout
        implicitWidth: 300
        spacing: 8

        ClippingRectangle {
            Layout.fillWidth: true
            implicitHeight: 170
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2

            AnimatedImage {
                anchors.fill: parent
                source: root.gifUrl
                playing: status === AnimatedImage.Ready && root.active
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
            }

            // Bottom gradient scrim so text stays legible across bright & dark sky GIFs
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#26000000" }
                    GradientStop { position: 0.45; color: "transparent" }
                    GradientStop { position: 1.0; color: "#CC000000" }
                }
            }

            // Top-right time-of-day badge
            Rectangle {
                anchors {
                    top: parent.top
                    right: parent.right
                    margins: 10
                }
                radius: Appearance.rounding.full
                color: "#88000000"
                border.width: 1
                border.color: "#33FFFFFF"
                implicitWidth: periodBadgeRow.implicitWidth + 16
                implicitHeight: periodBadgeRow.implicitHeight + 8

                RowLayout {
                    id: periodBadgeRow
                    anchors.centerIn: parent
                    spacing: 5

                    MaterialSymbol {
                        text: root.periodIcon
                        iconSize: 14
                        fill: 1
                        color: "#FFFFFF"
                    }

                    StyledText {
                        text: `${root.periodLabel} · ${DateTime.time}`
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                        color: "#FFFFFF"
                    }
                }
            }

            // Bottom-left greeting title & subtitle
            ColumnLayout {
                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    margins: 12
                }
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.greetingText
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.DemiBold
                    color: "#FFFFFF"
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.periodSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: "#D9FFFFFF"
                    elide: Text.ElideRight
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 5

                MaterialSymbol {
                    text: "calendar_today"
                    iconSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    Layout.fillWidth: true
                    text: DateTime.collapsedCalendarFormat
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }
            }

            RowLayout {
                spacing: 4

                MaterialSymbol {
                    text: "timelapse"
                    iconSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    text: DateTime.uptime
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }
}
