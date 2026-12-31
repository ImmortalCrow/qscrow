pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * macOS-style Stage Manager workspace stacks (inspired by pocket-dots StageWindow.qml).
 * Push the pointer to the configured screen edge (middle band, away from corners)
 * to reveal angled live-snapshot stacks of your other populated workspaces; click
 * any stack to jump straight to it. Uses single-frame snapshot captures (`live: false`)
 * so it stays fast with zero GPU/dmabuf churn.
 */
Scope {
    id: root

    readonly property bool enabled: Boolean(Config.options?.stageManager?.enable)
        && WM.compositor === "hyprland"
        && !GlobalStates.screenLocked
    readonly property string edge: (Config.options?.stageManager?.edge === "right") ? "right" : "left"
    readonly property int maxStacks: 5

    function toggleEnabled() {
        if (!Config.options?.stageManager) return;
        const next = !Config.options.stageManager.enable;
        Config.options.stageManager.enable = next;
        ToastService.show(
            Translation.tr("Stage Manager"),
            next ? Translation.tr("Enabled (%1 edge)").arg(root.edge) : Translation.tr("Disabled"),
            "view_carousel",
            "info",
            1800
        );
    }

    CompositorGlobalShortcut {
        name: "stageManagerToggle"
        description: "Toggle macOS-style Stage Manager edge stacks"
        onPressed: root.toggleEnabled()
    }

    IpcHandler {
        target: "stageManager"
        function toggle(): void { root.toggleEnabled(); }
    }

    Variants {
        model: root.enabled ? Quickshell.screens : []

        delegate: PanelWindow {
            id: stageWin
            required property var modelData

            screen: modelData
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:stageManager"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            readonly property bool onRight: root.edge === "right"
            readonly property HyprlandMonitor mon: Hyprland.monitorFor(modelData)
            readonly property int activeWsId: mon?.activeWorkspace?.id ?? -1
            readonly property bool blockedByOverlay: GlobalStates.overviewOpen
                || GlobalStates.sidebarLeftOpen
                || GlobalStates.sidebarRightOpen
                || GlobalStates.settingsOpen
                || GlobalStates.windowSwitcherOpen
                || GlobalStates.wallpaperSelectorOpen
                || GlobalStates.screenLocked

            property bool revealed: false
            property int captureGen: 0

            // Build list of other populated workspaces on this monitor (up to maxStacks)
            readonly property var workspaceStacks: {
                if (!stageWin.revealed) return [];
                const _gen = stageWin.captureGen;
                void _gen;
                const monName = stageWin.modelData?.name ?? "";
                const activeId = stageWin.activeWsId;
                const allWs = Array.from(Hyprland.workspaces.values);
                const toplevels = Array.from(ToplevelManager.toplevels.values);
                const winList = HyprlandData.windowList ?? [];

                const result = [];
                for (let i = 0; i < allWs.length; i++) {
                    const ws = allWs[i];
                    if (!ws || ws.id <= 0 || ws.id === activeId) continue;
                    if (ws.monitor && ws.monitor.name !== monName) continue;
                    const wsWins = winList.filter(w => w && !w.hidden && w.mapped !== false && w.workspace?.id === ws.id);
                    if (wsWins.length === 0) continue;

                    // Pick most recently focused window in this workspace
                    wsWins.sort((a, b) => (a.focusHistoryID ?? 999) - (b.focusHistoryID ?? 999));
                    const lead = wsWins[0];
                    let matchedToplevel = null;
                    const leadTitle = String(lead.title ?? "");
                    const leadClass = String(lead.class ?? "").toLowerCase();
                    for (let j = 0; j < toplevels.length; j++) {
                        const tl = toplevels[j];
                        if (!tl) continue;
                        if (String(tl.title ?? "") === leadTitle && String(tl.appId ?? "").toLowerCase() === leadClass) {
                            matchedToplevel = tl;
                            break;
                        }
                    }
                    if (!matchedToplevel && leadTitle.length > 0) {
                        matchedToplevel = toplevels.find(tl => tl && String(tl.title ?? "") === leadTitle) ?? null;
                    }

                    const icons = [];
                    const seenCls = new Set();
                    for (let k = 0; k < wsWins.length && icons.length < 4; k++) {
                        const cls = String(wsWins[k].class ?? "");
                        if (cls && !seenCls.has(cls)) {
                            seenCls.add(cls);
                            icons.push(SystemAppearance.iconPath(AppSearch.guessIcon(cls), ""));
                        }
                    }

                    result.push({
                        id: ws.id,
                        name: ws.name || String(ws.id),
                        count: wsWins.length,
                        leadTitle: leadTitle || String(lead.class ?? Translation.tr("Workspace %1").arg(ws.id)),
                        leadClass: String(lead.class ?? ""),
                        leadIcon: icons[0] ?? "",
                        icons: icons,
                        toplevel: matchedToplevel
                    });
                }
                result.sort((a, b) => a.id - b.id);
                return result.slice(0, root.maxStacks);
            }

            readonly property int panelW: 224
            readonly property int triggerW: 6

            anchors {
                left: !stageWin.onRight
                right: stageWin.onRight
            }
            implicitWidth: stageWin.revealed ? stageWin.panelW : stageWin.triggerW
            implicitHeight: stageWin.revealed
                ? Math.min(stageWin.modelData.height - 140, Math.max(160, stackCol.implicitHeight + 28))
                : Math.round(stageWin.modelData.height * 0.52)

            onBlockedByOverlayChanged: {
                if (blockedByOverlay) {
                    dwellTimer.stop();
                    hideTimer.stop();
                    stageWin.revealed = false;
                }
            }

            Timer {
                id: dwellTimer
                interval: 160
                repeat: false
                onTriggered: {
                    if (!stageWin.blockedByOverlay && edgeHover.hovered) {
                        HyprlandData.updateWindowList();
                        stageWin.captureGen += 1;
                        stageWin.revealed = true;
                    }
                }
            }

            Timer {
                id: hideTimer
                interval: 260
                repeat: false
                onTriggered: {
                    if (!panelHover.hovered && !edgeHover.hovered) {
                        stageWin.revealed = false;
                    }
                }
            }

            // Invisible edge trigger sensor (active when collapsed)
            Item {
                id: triggerArea
                anchors {
                    top: parent.top
                    bottom: parent.bottom
                    left: stageWin.onRight ? undefined : parent.left
                    right: stageWin.onRight ? parent.right : undefined
                }
                width: stageWin.triggerW

                HoverHandler {
                    id: edgeHover
                    enabled: !stageWin.blockedByOverlay
                    onHoveredChanged: {
                        if (hovered) {
                            hideTimer.stop();
                            if (!stageWin.revealed) dwellTimer.restart();
                        } else {
                            dwellTimer.stop();
                            if (stageWin.revealed) hideTimer.restart();
                        }
                    }
                }
            }

            // Revealed workspace stack strip
            Item {
                id: stripWrap
                anchors.fill: parent
                visible: stageWin.revealed
                opacity: stageWin.revealed ? 1 : 0
                Behavior on opacity {
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }

                HoverHandler {
                    id: panelHover
                    onHoveredChanged: {
                        if (hovered) hideTimer.stop();
                        else hideTimer.restart();
                    }
                }

                ColumnLayout {
                    id: stackCol
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        right: parent.right
                        leftMargin: stageWin.onRight ? 8 : 12
                        rightMargin: stageWin.onRight ? 12 : 8
                    }
                    spacing: 12

                    Repeater {
                        model: stageWin.workspaceStacks
                        delegate: Item {
                            id: cardSlot
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 122

                            readonly property bool cardHovered: cardArea.containsMouse

                            // Subtle macOS Stage Manager inward perspective tilt
                            transform: Rotation {
                                origin.x: stageWin.onRight ? cardSlot.width : 0
                                origin.y: cardSlot.height / 2
                                axis { x: 0; y: 1; z: 0 }
                                angle: cardSlot.cardHovered
                                    ? (stageWin.onRight ? -4 : 4)
                                    : (stageWin.onRight ? -11 : 11)
                                Behavior on angle {
                                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                }
                            }

                            // Back stack shadow card when workspace has > 1 window
                            Rectangle {
                                visible: cardSlot.modelData.count > 1
                                anchors.fill: cardSurface
                                anchors.topMargin: -5
                                anchors.leftMargin: stageWin.onRight ? 8 : 4
                                anchors.rightMargin: stageWin.onRight ? 4 : 8
                                anchors.bottomMargin: 5
                                radius: Appearance.rounding.normal
                                color: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.35)
                                border.width: 1
                                border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.45)
                            }

                            StyledRectangularShadow {
                                target: cardSurface
                            }

                            Rectangle {
                                id: cardSurface
                                anchors.fill: parent
                                radius: Appearance.rounding.normal
                                color: Appearance.colors.colLayer1
                                border.width: cardSlot.cardHovered ? 2 : 1
                                border.color: cardSlot.cardHovered
                                    ? Appearance.colors.colPrimary
                                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)
                                clip: true

                                // Window snapshot preview (single-frame capture, zero 60fps churn)
                                Item {
                                    id: previewClip
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    layer.enabled: true
                                    layer.effect: OpacityMask {
                                        maskSource: Rectangle {
                                            width: previewClip.width
                                            height: previewClip.height
                                            radius: Math.max(4, cardSurface.radius - 2)
                                        }
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        color: Appearance.colors.colLayer2
                                    }

                                    ScreencopyView {
                                        id: wsSnap
                                        anchors.fill: parent
                                        captureSource: stageWin.revealed ? cardSlot.modelData.toplevel : null
                                        live: false
                                    }

                                    // Fallback icon if capture hasn't populated
                                    Image {
                                        anchors.centerIn: parent
                                        width: 40
                                        height: 40
                                        source: cardSlot.modelData.leadIcon
                                        sourceSize: Qt.size(40, 40)
                                        fillMode: Image.PreserveAspectFit
                                        visible: !wsSnap.hasContent && source !== ""
                                    }

                                    // Bottom legibility scrim
                                    Rectangle {
                                        anchors {
                                            left: parent.left
                                            right: parent.right
                                            bottom: parent.bottom
                                        }
                                        height: 44
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: "transparent" }
                                            GradientStop { position: 1.0; color: "#D8000000" }
                                        }
                                    }

                                    // Top-left workspace number badge
                                    Rectangle {
                                        anchors {
                                            top: parent.top
                                            left: parent.left
                                            margins: 6
                                        }
                                        implicitWidth: wsBadgeRow.implicitWidth + 10
                                        implicitHeight: 20
                                        radius: 10
                                        color: "#B8000000"

                                        RowLayout {
                                            id: wsBadgeRow
                                            anchors.centerIn: parent
                                            spacing: 4
                                            StyledText {
                                                text: cardSlot.modelData.name
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: "#FFFFFF"
                                            }
                                            StyledText {
                                                visible: cardSlot.modelData.count > 1
                                                text: `· ${cardSlot.modelData.count}`
                                                font.pixelSize: 10
                                                color: "#D0FFFFFF"
                                            }
                                        }
                                    }

                                    // Bottom app icons + lead title
                                    RowLayout {
                                        anchors {
                                            left: parent.left
                                            right: parent.right
                                            bottom: parent.bottom
                                            margins: 7
                                        }
                                        spacing: 5

                                        Row {
                                            spacing: -5
                                            Repeater {
                                                model: cardSlot.modelData.icons
                                                delegate: Image {
                                                    required property string modelData
                                                    width: 18
                                                    height: 18
                                                    source: modelData
                                                    sourceSize: Qt.size(18, 18)
                                                    fillMode: Image.PreserveAspectFit
                                                    visible: source !== ""
                                                }
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: cardSlot.modelData.leadTitle
                                            elide: Text.ElideRight
                                            font.pixelSize: 10
                                            font.weight: Font.Medium
                                            color: "#FFFFFF"
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: cardArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    WM.switchWorkspace(cardSlot.modelData.id);
                                    stageWin.revealed = false;
                                }
                            }
                        }
                    }

                    // Empty-state hint when all windows are on the current workspace
                    Rectangle {
                        visible: stageWin.workspaceStacks.length === 0
                        Layout.fillWidth: true
                        implicitHeight: 84
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colLayer1
                        border.width: 1
                        border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                text: "view_carousel"
                                iconSize: 22
                                color: Appearance.colors.colPrimary
                                opacity: 0.8
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Translation.tr("No other active workspaces")
                                font.pixelSize: 11
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }
            }
        }
    }
}
