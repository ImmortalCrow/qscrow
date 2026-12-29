pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

PopupWindow {
    id: root

    signal popupClosed()
    readonly property bool hovered: popupHover.hovered

    color: "transparent"
    implicitWidth: card.implicitWidth + Appearance.sizes.elevationMargin * 2
    implicitHeight: card.implicitHeight + Appearance.sizes.elevationMargin * 2

    function levelColor(level) {
        switch (level) {
        case 1: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.72);
        case 2: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.48);
        case 3: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.22);
        case 4: return Appearance.colors.colPrimary;
        default: return Appearance.colors.colLayer2;
        }
    }

    Component.onCompleted: {
        GlobalFocusGrab.addDismissable(root);
        root.visible = true;
    }
    Component.onDestruction: {
        GlobalFocusGrab.removeDismissable(root);
    }
    Connections {
        target: GlobalFocusGrab
        function onDismissed() {
            root.popupClosed();
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        implicitWidth: Math.max(250, col.implicitWidth + 28)
        implicitHeight: col.implicitHeight + 24
        radius: Appearance.rounding.large
        color: Appearance.colors.colUiPopupBackground
        border.width: 1
        border.color: Appearance.colors.colLayer0Border

        WindowGlass {
            anchors.fill: parent
            cardRadius: parent.radius
            tint: parent.color
        }

        HoverHandler {
            id: popupHover
        }

        ColumnLayout {
            id: col
            anchors.centerIn: parent
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: "code"
                    iconSize: 20
                    color: Appearance.colors.colPrimary
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    StyledText {
                        text: GithubActivityService.username
                            ? `@${GithubActivityService.username}`
                            : Translation.tr("GitHub Activity")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurface
                    }
                    StyledText {
                        text: GithubActivityService.username
                            ? Translation.tr("%1 contributions · %2d streak").arg(GithubActivityService.totalYear).arg(GithubActivityService.currentStreak)
                            : Translation.tr("Set username in Settings → Interface")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
                RippleButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: 14
                    colBackground: Appearance.colors.colLayer2
                    onClicked: GithubActivityService.refresh()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "refresh"
                        iconSize: 16
                        color: Appearance.colors.colOnLayer2
                    }
                }
            }

            // 16-week (7 rows x 16 cols) Material You heatmap
            Grid {
                visible: GithubActivityService.days.length > 0
                rows: 7
                flow: Grid.TopToBottom
                spacing: 3

                Repeater {
                    model: GithubActivityService.days
                    delegate: Rectangle {
                        required property var modelData
                        width: 11
                        height: 11
                        radius: 3
                        color: root.levelColor(modelData.level ?? 0)
                    }
                }
            }

            RippleButton {
                visible: GithubActivityService.username.length > 0
                Layout.fillWidth: true
                implicitHeight: 32
                buttonRadius: 16
                colBackground: Appearance.colors.colSecondaryContainer
                onClicked: {
                    Qt.openUrlExternally(`https://github.com/${GithubActivityService.username}`);
                    root.popupClosed();
                }
                contentItem: StyledText {
                    anchors.centerIn: parent
                    text: Translation.tr("Open GitHub Profile")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }
        }
    }
}
