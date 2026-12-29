pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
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
 * Hyprland Window Inspector modal (inspired by Caelestia WindowInfo).
 * Shows live ScreencopyView preview, complete client metadata (class, initialClass,
 * title, PID, address, geometry, flags) and one-click copy/rule/control actions.
 */
Scope {
    id: root

    function targetWindowData() {
        const addr = String(GlobalStates.windowInfoAddress ?? "").trim();
        if (addr && HyprlandData.windowByAddress[addr])
            return HyprlandData.windowByAddress[addr];
        const active = ToplevelManager.activeToplevel?.HyprlandToplevel?.address;
        const activeAddr = active ? `0x${active}` : "";
        if (activeAddr && HyprlandData.windowByAddress[activeAddr])
            return HyprlandData.windowByAddress[activeAddr];
        return HyprlandData.activeWindow ?? null;
    }

    function targetToplevel(addr) {
        if (!addr) return ToplevelManager.activeToplevel;
        const stripped = addr.startsWith("0x") ? addr.slice(2) : addr;
        for (const tl of ToplevelManager.toplevels.values) {
            if (tl?.HyprlandToplevel?.address === stripped)
                return tl;
        }
        return null;
    }

    function copyText(label, value) {
        if (!value) return;
        Quickshell.execDetached(["bash", "-c", "printf '%s' \"$1\" | wl-copy", "_", String(value)]);
        ToastService.show(Translation.tr("Copied %1").arg(label), String(value), "content_copy", "success");
    }

    function forceKillPid(pid, label) {
        const num = parseInt(pid, 10);
        if (!num || num <= 1) return;
        Quickshell.execDetached(["kill", "-9", String(num)]);
        ToastService.show(
            Translation.tr("Force Killed"),
            label ? `${label} (PID ${num})` : `PID ${num}`,
            "dangerous",
            "warning"
        );
    }

    Process {
        id: activeKillProc
        command: ["hyprctl", "activewindow", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (parsed && parsed.pid > 1) {
                        root.forceKillPid(parsed.pid, parsed.class || parsed.title || "");
                    }
                } catch (e) {}
            }
        }
    }

    IpcHandler {
        target: "windowInfo"
        function toggle(): void {
            if (GlobalStates.windowInfoOpen) {
                GlobalStates.windowInfoOpen = false;
            } else {
                GlobalStates.openWindowInfo("");
            }
        }
        function open(address: string): void {
            GlobalStates.openWindowInfo(address ?? "");
        }
        function close(): void {
            GlobalStates.windowInfoOpen = false;
        }
        function forceKill(): void {
            if (!activeKillProc.running) activeKillProc.running = true;
        }
    }

    Loader {
        id: inspectorLoader
        active: GlobalStates.windowInfoOpen

        sourceComponent: PanelWindow {
            id: win
            screen: Quickshell.screens.find(s => s.name === (Hyprland.focusedMonitor?.name ?? "")) ?? Quickshell.screens[0]
            visible: true
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:windowInfo"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            readonly property var info: root.targetWindowData()
            readonly property string addr: info?.address ?? ""
            readonly property var toplevel: root.targetToplevel(addr)
            readonly property string winClass: info?.class ?? ""
            readonly property string winInitClass: info?.initialClass ?? ""
            readonly property string winTitle: info?.title ?? Translation.tr("No active window")

            Component.onCompleted: {
                HyprlandData.updateWindowList();
                keyScope.forceActiveFocus();
            }

            Rectangle {
                anchors.fill: parent
                color: ColorUtils.applyAlpha(Appearance.m3colors.m3scrim, 0.42)
                MouseArea {
                    anchors.fill: parent
                    onClicked: GlobalStates.windowInfoOpen = false
                }
            }

            Item {
                id: keyScope
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        GlobalStates.windowInfoOpen = false;
                        event.accepted = true;
                    }
                }

                Rectangle {
                    id: card
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 64, 720)
                    implicitHeight: cardLayout.implicitHeight + 32
                    radius: Appearance.rounding.verylarge
                    color: Appearance.colors.colLayer0
                    border.width: 1
                    border.color: Appearance.colors.colOutlineVariant

                    WindowGlass {
                        anchors.fill: parent
                        cardRadius: parent.radius
                        tint: parent.color
                    }

                    // Prevent backdrop click-through on card surface
                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: cardLayout
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: 16
                        }
                        spacing: 12

                        // Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Image {
                                Layout.preferredWidth: 26
                                Layout.preferredHeight: 26
                                source: win.winClass
                                    ? SystemAppearance.iconPath(AppSearch.guessIcon(win.winClass), "")
                                    : ""
                                fillMode: Image.PreserveAspectFit
                                visible: source !== "" && status === Image.Ready
                            }
                            MaterialSymbol {
                                text: "info"
                                iconSize: 22
                                color: Appearance.colors.colPrimary
                                visible: !win.winClass
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                StyledText {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Window Inspector")
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnLayer0
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: win.winTitle
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                }
                            }
                            RippleButton {
                                implicitWidth: 32
                                implicitHeight: 32
                                buttonRadius: 16
                                colBackground: Appearance.colors.colLayer2
                                onClicked: GlobalStates.windowInfoOpen = false
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 18
                                    color: Appearance.colors.colOnLayer2
                                }
                            }
                        }

                        // Preview + Details split
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 14

                            // Live Screencopy preview
                            Rectangle {
                                Layout.preferredWidth: 260
                                Layout.preferredHeight: 195
                                Layout.alignment: Qt.AlignTop
                                radius: Appearance.rounding.normal
                                color: Appearance.colors.colLayer1
                                border.width: 1
                                border.color: Appearance.colors.colOutlineVariant
                                clip: true

                                Loader {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    active: !!win.toplevel
                                    sourceComponent: ScreencopyView {
                                        captureSource: win.toplevel
                                        live: true
                                        paintCursor: false
                                        anchors.fill: parent
                                    }
                                }

                                StyledText {
                                    visible: !win.toplevel
                                    anchors.centerIn: parent
                                    text: Translation.tr("No preview")
                                    color: Appearance.colors.colSubtext
                                    font.pixelSize: Appearance.font.pixelSize.small
                                }
                            }

                            // Metadata list
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: detailsCol.implicitHeight + 16
                                radius: Appearance.rounding.normal
                                color: Appearance.colors.colLayer1

                                ColumnLayout {
                                    id: detailsCol
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        top: parent.top
                                        margins: 10
                                    }
                                    spacing: 6

                                    InfoLine { label: Translation.tr("Class"); value: win.winClass || "—"; copyable: true }
                                    InfoLine { label: Translation.tr("Initial Class"); value: win.winInitClass || "—"; copyable: true }
                                    InfoLine { label: Translation.tr("PID"); value: win.info?.pid ? String(win.info.pid) : "—"; copyable: true }
                                    InfoLine { label: Translation.tr("Address"); value: win.addr || "—"; copyable: true }
                                    InfoLine {
                                        label: Translation.tr("Workspace")
                                        value: win.info?.workspace ? `${win.info.workspace.name ?? win.info.workspace.id} (mon ${win.info.monitor ?? "?"})` : "—"
                                    }
                                    InfoLine {
                                        label: Translation.tr("Geometry")
                                        value: (win.info?.size && win.info?.at)
                                            ? `${win.info.size[0]}×${win.info.size[1]} @ (${win.info.at[0]}, ${win.info.at[1]})`
                                            : "—"
                                    }
                                    InfoLine {
                                        label: Translation.tr("Flags")
                                        value: {
                                            if (!win.info) return "—";
                                            const flags = [];
                                            if (win.info.floating) flags.push("floating");
                                            if (win.info.pinned) flags.push("pinned");
                                            if (win.info.fullscreen) flags.push("fullscreen");
                                            if (win.info.xwayland) flags.push("XWayland");
                                            else flags.push("Wayland");
                                            return flags.join(" · ");
                                        }
                                    }
                                }
                            }
                        }

                        // Action row
                        Flow {
                            Layout.fillWidth: true
                            spacing: 8

                            ActionPill {
                                symbolName: "content_copy"
                                label: Translation.tr("Copy class")
                                enabled: win.winClass.length > 0
                                onClicked: root.copyText("class", win.winClass)
                            }
                            ActionPill {
                                symbolName: "code"
                                label: Translation.tr("Copy rule")
                                enabled: win.winClass.length > 0
                                onClicked: root.copyText("windowrule", `windowrule = float, class:^(${win.winClass})$`)
                            }
                            ActionPill {
                                symbolName: "picture_in_picture_alt"
                                label: win.info?.floating ? Translation.tr("Tile") : Translation.tr("Float")
                                enabled: win.addr.length > 0
                                onClicked: {
                                    Hyprland.dispatch(`hl.dsp.window.float({ window = "address:${win.addr}" })`);
                                    Qt.callLater(HyprlandData.updateWindowList);
                                }
                            }
                            ActionPill {
                                symbolName: "keep"
                                label: win.info?.pinned ? Translation.tr("Unpin") : Translation.tr("Pin")
                                enabled: win.addr.length > 0
                                onClicked: {
                                    Hyprland.dispatch(`hl.dsp.window.pin({ window = "address:${win.addr}" })`);
                                    Qt.callLater(HyprlandData.updateWindowList);
                                }
                            }
                            ActionPill {
                                symbolName: "open_in_new"
                                label: Translation.tr("Focus")
                                enabled: win.addr.length > 0
                                onClicked: {
                                    WM.focusWindow(win.addr);
                                    GlobalStates.windowInfoOpen = false;
                                }
                            }
                            ActionPill {
                                symbolName: "close"
                                label: Translation.tr("Close")
                                destructive: true
                                enabled: win.addr.length > 0
                                onClicked: {
                                    WM.closeWindow(win.addr);
                                    GlobalStates.windowInfoOpen = false;
                                }
                            }
                            ActionPill {
                                symbolName: "dangerous"
                                label: Translation.tr("Force Kill")
                                destructive: true
                                enabled: (win.info?.pid ?? 0) > 1
                                onClicked: {
                                    root.forceKillPid(win.info.pid, win.winClass || win.winTitle);
                                    GlobalStates.windowInfoOpen = false;
                                }
                            }
                        }
                    }
                }
            }

            component InfoLine: RowLayout {
                id: infoRow
                property string label: ""
                property string value: ""
                property bool copyable: false
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    Layout.preferredWidth: 88
                    text: infoRow.label
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    text: infoRow.value
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.family: Appearance.font.family.monospace
                    color: Appearance.colors.colOnLayer1
                }
                RippleButton {
                    visible: infoRow.copyable && infoRow.value !== "—"
                    implicitWidth: 22
                    implicitHeight: 22
                    buttonRadius: 11
                    colBackground: "transparent"
                    onClicked: root.copyText(infoRow.label, infoRow.value)
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "content_copy"
                        iconSize: 14
                        color: Appearance.colors.colSubtext
                    }
                }
            }

            component ActionPill: RippleButton {
                id: pillBtn
                property string symbolName: ""
                property string label: ""
                property bool destructive: false
                implicitHeight: 32
                implicitWidth: pillRow.implicitWidth + 20
                buttonRadius: 16
                colBackground: destructive ? Appearance.colors.colErrorContainer : Appearance.colors.colSecondaryContainer
                colBackgroundHover: destructive ? Appearance.colors.colError : Appearance.colors.colSecondaryContainerHover
                contentItem: Row {
                    id: pillRow
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: pillBtn.symbolName
                        iconSize: 16
                        color: pillBtn.destructive ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSecondaryContainer
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: pillBtn.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        color: pillBtn.destructive ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSecondaryContainer
                    }
                }
            }
        }
    }
}
