import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import Qt5Compat.GraphicalEffects

Item {
    id: root
    required property PwNode node
    // Bounds the per-stream device popup is clamped to (set by the mixer content)
    property Item clampItem: null
    PwObjectTracker {
        objects: [root.node]
    }

    // Live level for the meter. Gated on visibility so a closed mixer holds
    // no capture streams, and never monitor another peak detector's stream
    // (Audio.isPeakMonitorNode) - that is a self-feeding recreate loop.
    PwNodePeakMonitor {
        id: peakMonitor
        node: root.node
        enabled: root.visible && !Audio.isPeakMonitorNode(root.node)
    }

    implicitHeight: rowLayout.implicitHeight

    RowLayout {
        id: rowLayout
        anchors.fill: parent
        spacing: 6

        MouseArea {
            property real size: 36
            Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
            Layout.preferredWidth: size
            Layout.preferredHeight: size

            cursorShape: Qt.PointingHandCursor
            onClicked: root.node.audio.muted = !root.node.audio.muted

            hoverEnabled: true
            property bool hovered: containsMouse
            StyledToolTip {
                text: root.node?.audio.muted ? Translation.tr("Click to unmute") : Translation.tr("Click to mute")
            }

            Image {
                id: iconImg
                anchors.fill: parent
                visible: false
                sourceSize.width: parent.size
                sourceSize.height: parent.size
                source: {
                    let icon;
                    icon = AppSearch.guessIcon(root.node?.properties["application.icon-name"] ?? "");
                    if (AppSearch.iconExists(icon))
                        return SystemAppearance.iconPath(icon, "image-missing");
                    icon = AppSearch.guessIcon(root.node?.properties["node.name"] ?? "");
                    return SystemAppearance.iconPath(icon, "image-missing");
                }
            }

            Desaturate {
                anchors.fill: iconImg
                source: iconImg
                desaturation: root.node?.audio.muted ? 1.0 : 0.0
                visible: iconImg.source !== ""
                opacity: root.node?.audio.muted ? 0.4 : 1.0

                Behavior on opacity {
                    NumberAnimation {
                        duration: 150
                    }
                }
                Behavior on desaturation {
                    NumberAnimation {
                        duration: 150
                    }
                }
            }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: root.node?.audio.muted ?? false
                text: root.node?.isSink ? "volume_off" : "mic_off"
                iconSize: 22
                color: Appearance.colors.colOnLayer1
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: -4

            RowLayout {
                id: titleRow
                Layout.fillWidth: true
                spacing: 6

                StyledText {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                    text: {
                        if (!root.node) return "";
                        // application.name -> description -> name
                        const app = Audio.appNodeDisplayName(root.node);
                        const media = root.node?.properties?.["media.name"];
                        return media != undefined ? `${app} • ${media}` : app;
                    }
                }

                StreamDeviceSelector {
                    Layout.alignment: Qt.AlignVCenter
                    node: root.node
                    clampItem: root.clampItem
                }
            }

            StyledSlider {
                id: slider
                from: 0
                to: Audio.maxVolume
                usePercentTooltip: false
                tooltipContent: `${Math.round(value * 100)}%`
                value: Math.min(Audio.maxVolume, root.node?.audio.volume ?? 0)
                onMoved: root.node.audio.volume = Math.min(Audio.maxVolume, Math.max(0, value))
                configuration: StyledSlider.Configuration.S
            }

            // Level meter under the slider (pavucontrol convention)
            VolumeLevelMeter {
                Layout.fillWidth: true
                // The column's spacing is -4; net a4 px gap under the slider
                Layout.topMargin: 8
                peak: peakMonitor.peak
                muted: root.node?.audio.muted ?? false
            }
        }
    }
}
