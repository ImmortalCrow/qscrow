pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets

/**
 * Draggable & Resizable Material 3 Desktop Widget displaying your live GitHub
 * contribution heatmap, yearly total, and streaks (inspired by caelestia-dots-kde).
 * Supports 3 sizes via ResizeHandler:
 *   - "1x2" (Compact):  286 x 140 — compact header + 16-week mini heatmap
 *   - "2x2" (Standard): 286 x 204 — header + 16-week heatmap + legend
 *   - "2x3" (Extended): 468 x 244 — header + 26-week (6-month) heatmap + weekday labels + stats
 * Username edits here sync immediately with the top-bar GitHub pill via GithubActivityService.
 */
AbstractBackgroundWidget {
    id: root
    configEntryName: "github"
    hoverEnabled: true

    property bool editingUsername: false
    property string sizeMode: root.configEntry?.sizeMode ?? "2x2"

    readonly property bool isCompact: sizeMode === "1x2"
    readonly property bool isExtended: sizeMode === "2x3"

    readonly property real baseWidth: isExtended ? 468 : 286
    readonly property real baseHeight: isExtended ? 244 : (isCompact ? 140 : 204)

    property real widgetWidth: baseWidth
    property real widgetHeight: baseHeight + (root.editingUsername ? 40 : 0)

    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight

    Behavior on widgetWidth {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }
    Behavior on widgetHeight {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    readonly property color colText: Appearance.colors.colOnPrimaryContainer
    readonly property color colSubtle: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.32)
    readonly property color colChipBg: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.90)

    readonly property var visibleDays: root.isExtended
        ? (GithubActivityService.allDays.length > 0 ? GithubActivityService.allDays : GithubActivityService.days)
        : GithubActivityService.days

    function modeForDrag(dx, dy, startWidth) {
        const targetW = startWidth + dx;
        if (targetW >= 372) return "2x3";
        if (root.sizeMode === "1x2") {
            return dy > 26 ? "2x2" : "1x2";
        }
        return dy < -26 ? "1x2" : "2x2";
    }

    function levelColor(level) {
        switch (level) {
        case 1: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.72);
        case 2: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.48);
        case 3: return ColorUtils.transparentize(Appearance.colors.colPrimary, 0.22);
        case 4: return Appearance.colors.colPrimary;
        default: return ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.86);
        }
    }

    function ensureInputFocus() {
        if (!root.editingUsername || GlobalStates.screenLocked) return;
        usernameInput.forceActiveFocus();
        GlobalStates.desktopWidgetKeyboardFocus = true;
    }

    function startEditing() {
        usernameInput.text = GithubActivityService.username;
        root.editingUsername = true;
        if (!GlobalStates.screenLocked) {
            GlobalStates.desktopWidgetKeyboardFocus = true;
        }
        Qt.callLater(root.ensureInputFocus);
    }

    function commitEditing() {
        GithubActivityService.setUsername(usernameInput.text);
        root.editingUsername = false;
        GlobalStates.desktopWidgetKeyboardFocus = false;
    }

    function cancelEditing() {
        root.editingUsername = false;
        GlobalStates.desktopWidgetKeyboardFocus = false;
    }

    Component.onDestruction: {
        if (root.editingUsername) {
            GlobalStates.desktopWidgetKeyboardFocus = false;
        }
    }

    WidgetCard {
        id: card
        widget: root
        implicitWidth: root.widgetWidth
        implicitHeight: root.widgetHeight

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root.isCompact ? 11 : 14
            spacing: root.isCompact ? 6 : 9

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: root.isCompact ? 26 : 32
                    Layout.preferredHeight: root.isCompact ? 26 : 32
                    radius: Layout.preferredWidth / 2
                    color: Appearance.colors.colPrimary

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "code"
                        iconSize: root.isCompact ? 15 : 18
                        color: Appearance.colors.colOnPrimary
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
                        color: root.colText
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: GithubActivityService.username
                            ? Translation.tr("%1 this year · %2d streak").arg(GithubActivityService.totalYear).arg(GithubActivityService.currentStreak)
                            : Translation.tr("Click edit to set username")
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colSubtle
                    }
                }

                RippleButton {
                    id: widgetEditBtn
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: root.editingUsername
                        ? Appearance.colors.colPrimary
                        : root.colChipBg
                    downAction: () => root.editingUsername ? root.cancelEditing() : root.startEditing()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.editingUsername ? "close" : "edit"
                        iconSize: 14
                        color: root.editingUsername
                            ? Appearance.colors.colOnPrimary
                            : root.colText
                    }
                    StyledToolTip {
                        extraVisibleCondition: widgetEditBtn.hovered
                        text: root.editingUsername ? Translation.tr("Cancel") : Translation.tr("Change username")
                    }
                }

                RippleButton {
                    id: widgetRefreshBtn
                    visible: GithubActivityService.username.length > 0
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: root.colChipBg
                    downAction: () => GithubActivityService.refresh()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "refresh"
                        iconSize: 14
                        color: root.colText
                    }
                    StyledToolTip {
                        extraVisibleCondition: widgetRefreshBtn.hovered
                        text: Translation.tr("Refresh")
                    }
                }

                RippleButton {
                    id: widgetOpenBtn
                    visible: GithubActivityService.username.length > 0
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: Appearance.colors.colSecondaryContainer
                    downAction: () => Qt.openUrlExternally(`https://github.com/${GithubActivityService.username}`)
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "open_in_new"
                        iconSize: 14
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledToolTip {
                        extraVisibleCondition: widgetOpenBtn.hovered
                        text: Translation.tr("Open GitHub")
                    }
                }
            }

            // Inline username input (syncs with bar pill via GithubActivityService)
            Rectangle {
                visible: root.editingUsername
                Layout.fillWidth: true
                implicitHeight: 30
                radius: Appearance.rounding.full
                color: Appearance.colors.colLayer2
                border.width: usernameInput.activeFocus ? 1.5 : 1
                border.color: usernameInput.activeFocus
                    ? Appearance.colors.colPrimary
                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onPressed: mouse => {
                        root.ensureInputFocus();
                        mouse.accepted = false;
                    }
                }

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
                        color: Appearance.colors.colOnLayer2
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
                            if (activeFocus && root.editingUsername) {
                                GlobalStates.desktopWidgetKeyboardFocus = true;
                            }
                        }
                        Keys.onReturnPressed: root.commitEditing()
                        Keys.onEnterPressed: root.commitEditing()
                        Keys.onEscapePressed: root.cancelEditing()
                    }

                    RippleButton {
                        implicitWidth: 22
                        implicitHeight: 22
                        buttonRadius: 11
                        colBackground: Appearance.colors.colPrimary
                        downAction: () => root.commitEditing()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "check"
                            iconSize: 13
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }

            // Contribution heatmap (16 weeks in 1x2 / 2x2, 26 weeks with weekday labels in 2x3)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Row {
                    visible: root.visibleDays.length > 0
                    anchors.centerIn: parent
                    spacing: root.isExtended ? 6 : 0

                    // Weekday labels in extended 2x3 mode
                    Column {
                        visible: root.isExtended
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter

                        Repeater {
                            model: ["", "M", "", "W", "", "F", ""]
                            delegate: StyledText {
                                required property string modelData
                                height: 12
                                width: 12
                                horizontalAlignment: Text.AlignRight
                                verticalAlignment: Text.AlignVCenter
                                text: modelData
                                font.pixelSize: 9
                                color: root.colSubtle
                            }
                        }
                    }

                    Grid {
                        rows: 7
                        flow: Grid.TopToBottom
                        spacing: root.isCompact ? 3 : 4

                        Repeater {
                            model: root.visibleDays
                            delegate: Rectangle {
                                required property var modelData
                                width: root.isCompact ? 9 : 12
                                height: root.isCompact ? 9 : 12
                                radius: root.isCompact ? 2 : 3
                                color: root.levelColor(modelData.level ?? 0)
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: root.visibleDays.length === 0 && !root.editingUsername
                    anchors.centerIn: parent
                    spacing: 6

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: GithubActivityService.loading
                            ? Translation.tr("Loading contributions...")
                            : (GithubActivityService.username
                                ? Translation.tr("No activity data yet")
                                : Translation.tr("No GitHub username set"))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.colSubtle
                    }

                    RippleButton {
                        visible: GithubActivityService.username.length === 0
                        Layout.alignment: Qt.AlignHCenter
                        implicitHeight: 28
                        implicitWidth: setBtnLbl.implicitWidth + 24
                        buttonRadius: 14
                        colBackground: Appearance.colors.colPrimary
                        downAction: () => root.startEditing()
                        contentItem: StyledText {
                            id: setBtnLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Set Username")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }

            // Footer: legend (2x2 & 2x3) + stat chips (2x3 extended)
            RowLayout {
                visible: !root.isCompact && root.visibleDays.length > 0
                Layout.fillWidth: true
                spacing: 8

                // Extended stat pills in 2x3 mode
                RowLayout {
                    visible: root.isExtended
                    spacing: 6

                    Repeater {
                        model: [
                            { icon: "local_fire_department", label: Translation.tr("Best %1d").arg(GithubActivityService.bestStreak) },
                            { icon: "event_available", label: Translation.tr("%1 active days").arg(GithubActivityService.activeDays) }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            implicitHeight: 22
                            implicitWidth: chipRow.implicitWidth + 12
                            radius: 11
                            color: root.colChipBg

                            RowLayout {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 4
                                MaterialSymbol {
                                    text: modelData.icon
                                    iconSize: 12
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    text: modelData.label
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                    color: root.colText
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                Row {
                    spacing: 3
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Less")
                        font.pixelSize: 9
                        color: root.colSubtle
                    }
                    Repeater {
                        model: [0, 1, 2, 3, 4]
                        delegate: Rectangle {
                            required property int modelData
                            anchors.verticalCenter: parent.verticalCenter
                            width: 9
                            height: 9
                            radius: 2
                            color: root.levelColor(modelData)
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("More")
                        font.pixelSize: 9
                        color: root.colSubtle
                    }
                }
            }
        }

        ResizeHandler {
            z: 20
            anchorItem: card
            hoverActive: root.containsMouse
            locked: Config.options.background.widgetsLocked
            currentWidth: root.widgetWidth
            resizeMode: "diagonal"
            onResizedXY: (dx, dy, startWidth) => {
                root.sizeMode = root.modeForDrag(dx, dy, startWidth);
            }
            onResizeFinished: {
                if (root.configEntry)
                    root.configEntry.sizeMode = root.sizeMode;
            }
        }
    }
}
