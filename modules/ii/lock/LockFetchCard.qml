pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Terminal-style system fetch card for the Lock Screen (inspired by Caelestia lock/Fetch.qml).
 * Fetches OS, kernel, host, and uptime once asynchronously on mount (zero polling).
 */
Rectangle {
    id: root

    implicitWidth: 290
    implicitHeight: mainCol.implicitHeight + 24
    radius: Appearance.rounding.large
    color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.16)
    border.width: 1
    border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

    property string osName: "Linux"
    property string kernel: ""
    property string host: ""
    property string uptimeText: ""
    property string userName: Quickshell.env("USER") || "user"

    WindowGlass {
        anchors.fill: parent
        cardRadius: parent.radius
        tint: parent.color
    }

    Process {
        id: fetchProc
        running: true
        command: [
            "bash", "-c",
            "OS=$(grep -m1 '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2- | tr -d '\"'); "
            + "K=$(uname -r); H=$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null); "
            + "U=$(uptime -p 2>/dev/null | sed 's/^up //'); "
            + "printf '%s\\n%s\\n%s\\n%s\\n' \"$OS\" \"$K\" \"$H\" \"$U\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                if (lines[0]?.trim()) root.osName = lines[0].trim();
                if (lines[1]?.trim()) root.kernel = lines[1].trim();
                if (lines[2]?.trim()) root.host = lines[2].trim();
                if (lines[3]?.trim()) root.uptimeText = lines[3].trim();
            }
        }
    }

    ColumnLayout {
        id: mainCol
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 12
        }
        spacing: 8

        // Terminal header prompt
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                implicitWidth: promptTxt.implicitWidth + 12
                implicitHeight: promptTxt.implicitHeight + 4
                radius: 6
                color: Appearance.colors.colPrimary

                StyledText {
                    id: promptTxt
                    anchors.centerIn: parent
                    text: ">"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnPrimary
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: "qscrowfetch"
                font.family: Appearance.font.family.monospace
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer1
            }

            MaterialSymbol {
                text: "terminal"
                iconSize: 16
                color: Appearance.colors.colPrimary
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3

            FetchRow { icon: "person"; label: "user"; value: `${root.userName}@${root.host || "hyprland"}` }
            FetchRow { icon: "computer"; label: "os"; value: root.osName }
            FetchRow { icon: "memory"; label: "kern"; value: root.kernel || "—" }
            FetchRow { icon: "schedule"; label: "up"; value: root.uptimeText || "—" }
            FetchRow { icon: "layers"; label: "wm"; value: "Hyprland · qscrow" }
            FetchRow {
                visible: Battery.available
                icon: Battery.isCharging ? "battery_charging_full" : "battery_std"
                label: "bat"
                value: `${Math.round((Battery.percentage ?? 0) * 100)}%${Battery.isCharging ? " (charging)" : ""}`
            }
        }

        // Material palette color swatches
        Row {
            Layout.topMargin: 2
            spacing: 6
            Repeater {
                model: [
                    Appearance.colors.colPrimary,
                    Appearance.colors.colSecondary,
                    Appearance.colors.colTertiary,
                    Appearance.colors.colPrimaryContainer,
                    Appearance.colors.colSecondaryContainer,
                    Appearance.colors.colError
                ]
                delegate: Rectangle {
                    required property color modelData
                    width: 14
                    height: 14
                    radius: 7
                    color: modelData
                }
            }
        }
    }

    component FetchRow: RowLayout {
        id: fRow
        property string icon: ""
        property string label: ""
        property string value: ""
        Layout.fillWidth: true
        spacing: 6

        MaterialSymbol {
            text: fRow.icon
            iconSize: 13
            color: Appearance.colors.colPrimary
        }
        StyledText {
            Layout.preferredWidth: 34
            text: fRow.label
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.DemiBold
            color: Appearance.colors.colPrimary
        }
        StyledText {
            Layout.fillWidth: true
            text: fRow.value
            elide: Text.ElideRight
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colOnLayer1
        }
    }
}
