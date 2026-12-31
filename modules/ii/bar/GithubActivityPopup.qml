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
    property bool editingUsername: false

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

    function activateBackingWindow() {
        const bw = root._backingWindow;
        if (bw && typeof bw.requestActivate === "function") {
            bw.requestActivate();
        }
    }

    function startEditing() {
        usernameInput.text = GithubActivityService.username;
        root.editingUsername = true;
        Qt.callLater(() => {
            root.activateBackingWindow();
            usernameInput.forceActiveFocus();
            usernameInput.selectAll();
        });
    }

    function commitEditing() {
        GithubActivityService.setUsername(usernameInput.text);
        root.editingUsername = false;
    }

    function cancelEditing() {
        root.editingUsername = false;
    }

    Component.onCompleted: {
        GlobalFocusGrab.addDismissable(root);
        root.visible = true;
        if (GithubActivityService.username.length === 0) {
            root.startEditing();
        }
    }
    Component.onDestruction: {
        GlobalFocusGrab.removeDismissable(root);
    }
    Connections {
        target: GlobalFocusGrab
        function onDismissed() {
            root.editingUsername = false;
            root.popupClosed();
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        implicitWidth: Math.max(264, col.implicitWidth + 28)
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
                            : Translation.tr("Enter a GitHub username below")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
                RippleButton {
                    id: editBtn
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: 14
                    colBackground: root.editingUsername
                        ? Appearance.colors.colPrimaryContainer
                        : Appearance.colors.colLayer2
                    onClicked: root.editingUsername ? root.cancelEditing() : root.startEditing()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.editingUsername ? "close" : "edit"
                        iconSize: 15
                        color: root.editingUsername
                            ? Appearance.colors.colOnPrimaryContainer
                            : Appearance.colors.colOnLayer2
                    }
                    StyledToolTip {
                        extraVisibleCondition: editBtn.hovered
                        text: root.editingUsername ? Translation.tr("Cancel") : Translation.tr("Change username")
                    }
                }
                RippleButton {
                    id: refreshBtn
                    visible: GithubActivityService.username.length > 0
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
                    StyledToolTip {
                        extraVisibleCondition: refreshBtn.hovered
                        text: Translation.tr("Refresh")
                    }
                }
            }

            // Inline username editor (syncs both bar & desktop widget via GithubActivityService)
            Rectangle {
                visible: root.editingUsername
                Layout.fillWidth: true
                implicitHeight: 34
                radius: Appearance.rounding.full
                color: Appearance.colors.colLayer1
                border.width: usernameInput.activeFocus ? 1.5 : 1
                border.color: usernameInput.activeFocus
                    ? Appearance.colors.colPrimary
                    : Appearance.colors.colLayer0Border

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 4
                    spacing: 4

                    StyledText {
                        text: "@"
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colPrimary
                    }

                    TextInput {
                        id: usernameInput
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        color: Appearance.colors.colOnSurface
                        selectionColor: Appearance.colors.colPrimary
                        selectedTextColor: Appearance.colors.colOnPrimary
                        selectByMouse: true
                        clip: true
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.small
                        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: usernameInput.text.length === 0
                            text: Translation.tr("GitHub username...")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            opacity: 0.65
                        }

                        onActiveFocusChanged: {
                            if (activeFocus) root.activateBackingWindow();
                        }
                        Keys.onReturnPressed: root.commitEditing()
                        Keys.onEnterPressed: root.commitEditing()
                        Keys.onEscapePressed: root.cancelEditing()
                    }

                    RippleButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        buttonRadius: 13
                        colBackground: Appearance.colors.colPrimary
                        onClicked: root.commitEditing()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "check"
                            iconSize: 15
                            color: Appearance.colors.colOnPrimary
                        }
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
