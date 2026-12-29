pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

/**
 * Draggable Material 3 Desktop Widget displaying your live GitHub contribution
 * heatmap, yearly total, and current streak (inspired by caelestia-dots-kde GithubActivity).
 */
AbstractBackgroundWidget {
    id: root
    configEntryName: "github"
    hoverEnabled: true

    implicitWidth: 286
    implicitHeight: 194

    function levelColor(level) {
        switch (level) {
        case 1: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.72);
        case 2: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.48);
        case 3: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.22);
        case 4: return Appearance.colors.colPrimary;
        default: return ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.88);
        }
    }

    Rectangle {
        id: cardBg
        anchors.fill: parent
        radius: Appearance.rounding.verylarge
        color: Config.options.background.widgets.glass.enable
            ? ColorUtils.transparentize(Appearance.colors.colLayer1, 0.35)
            : Appearance.colors.colLayer1
        border.width: 1
        border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)

        WindowGlass {
            anchors.fill: parent
            cardRadius: parent.radius
            tint: parent.color
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    radius: 16
                    color: Appearance.colors.colPrimaryContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "code"
                        iconSize: 18
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: GithubActivityService.username
                            ? `@${GithubActivityService.username}`
                            : Translation.tr("GitHub Activity")
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: GithubActivityService.username
                            ? Translation.tr("%1 this year · %2d streak").arg(GithubActivityService.totalYear).arg(GithubActivityService.currentStreak)
                            : Translation.tr("Set username in Settings → Interface")
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                    }
                }

                RippleButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: 14
                    colBackground: Appearance.colors.colLayer2
                    downAction: () => GithubActivityService.refresh()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "refresh"
                        iconSize: 15
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledToolTip { text: Translation.tr("Refresh") }
                }

                RippleButton {
                    visible: GithubActivityService.username.length > 0
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: 14
                    colBackground: Appearance.colors.colSecondaryContainer
                    downAction: () => Qt.openUrlExternally(`https://github.com/${GithubActivityService.username}`)
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "open_in_new"
                        iconSize: 15
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledToolTip { text: Translation.tr("Open GitHub") }
                }
            }

            // 16-week contribution heatmap
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Grid {
                    visible: GithubActivityService.days.length > 0
                    anchors.centerIn: parent
                    rows: 7
                    flow: Grid.TopToBottom
                    spacing: 4

                    Repeater {
                        model: GithubActivityService.days
                        delegate: Rectangle {
                            required property var modelData
                            width: 12
                            height: 12
                            radius: 3
                            color: root.levelColor(modelData.level ?? 0)
                        }
                    }
                }

                StyledText {
                    visible: GithubActivityService.days.length === 0
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    text: GithubActivityService.loading
                        ? Translation.tr("Loading contributions...")
                        : (GithubActivityService.username
                            ? Translation.tr("No activity data yet")
                            : Translation.tr("Configure your GitHub username\nin Settings → Interface"))
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }
}
