pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.modules.common
import qs.services

/**
 * Quake-style dropdown scratchpad terminal (inspired by JaKooLit's Dropterminal.sh).
 * Toggles a persistent floating terminal window between the active workspace
 * and a hidden Hyprland special workspace (`special:qscrow_dropdown`).
 */
Singleton {
    id: root

    readonly property string windowClass: "qscrow-dropdown-term"
    readonly property string specialWorkspace: "special:qscrow_dropdown"
    property bool isOpen: false
    property string _pendingAction: "" // "toggle" | "hide"

    function _buildLaunchArgs() {
        const custom = String(Config.options?.dropdownTerminal?.command ?? "").trim();
        if (custom.length > 0) {
            return ["bash", "-c", custom];
        }
        const term = String(Config.options?.apps?.terminal ?? "kitty").trim();
        const bin = term.split(/\s+/)[0] || "kitty";
        if (bin.endsWith("kitty")) {
            return [bin, "--class", root.windowClass, "--title", "Dropdown Terminal"];
        }
        if (bin.endsWith("foot")) {
            return [bin, "--app-id", root.windowClass, "--title", "Dropdown Terminal"];
        }
        if (bin.endsWith("alacritty")) {
            return [bin, "--class", root.windowClass, "--title", "Dropdown Terminal"];
        }
        if (bin.endsWith("wezterm")) {
            return [bin, "start", "--class", root.windowClass];
        }
        if (bin.endsWith("ghostty")) {
            return [bin, `--class=${root.windowClass}`, "--title=Dropdown Terminal"];
        }
        return ["kitty", "--class", root.windowClass, "--title", "Dropdown Terminal"];
    }

    function toggle() {
        if (WM.compositor !== "hyprland") {
            Quickshell.execDetached(root._buildLaunchArgs());
            return;
        }
        if (probeProc.running) return;
        root._pendingAction = "toggle";
        probeProc.running = true;
    }

    function hide() {
        if (WM.compositor !== "hyprland") return;
        if (probeProc.running) return;
        root._pendingAction = "hide";
        probeProc.running = true;
    }

    Process {
        id: probeProc
        command: ["bash", "-c", "printf '{\"clients\":'; hyprctl clients -j 2>/dev/null || printf '[]'; printf ',\"ws\":'; hyprctl activeworkspace -j 2>/dev/null || printf '{}'; printf '}'"]

        stdout: StdioCollector {
            onStreamFinished: {
                const action = root._pendingAction;
                root._pendingAction = "";
                let data = null;
                try {
                    data = JSON.parse(text);
                } catch (e) {
                    console.log("[DropdownTerminal] probe parse error:", e);
                    return;
                }
                const clients = Array.isArray(data?.clients) ? data.clients : [];
                const activeWsId = data?.ws?.id ?? (Hyprland.focusedMonitor?.activeWorkspace?.id ?? 1);
                const activeWsName = String(data?.ws?.name ?? activeWsId);

                const match = clients.find(c =>
                    c && (c.class === root.windowClass || c.initialClass === root.windowClass)
                );

                if (action === "hide") {
                    if (match && match.workspace?.name !== root.specialWorkspace) {
                        Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${root.specialWorkspace}", follow = false, window = "address:${match.address}" })`);
                    }
                    root.isOpen = false;
                    return;
                }

                // Toggle
                if (!match) {
                    Quickshell.execDetached(root._buildLaunchArgs());
                    root.isOpen = true;
                    return;
                }

                const onCurrentWs = (match.workspace?.id === activeWsId)
                    || (String(match.workspace?.name ?? "") === activeWsName);

                if (onCurrentWs) {
                    Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${root.specialWorkspace}", follow = false, window = "address:${match.address}" })`);
                    root.isOpen = false;
                } else {
                    const targetWs = activeWsId > 0 ? String(activeWsId) : activeWsName;
                    Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${targetWs}", follow = false, window = "address:${match.address}" })`);
                    if (!match.floating) {
                        Hyprland.dispatch(`hl.dsp.window.float({ window = "address:${match.address}" })`);
                    }
                    Hyprland.dispatch(`hl.dsp.focus({ window = "address:${match.address}" })`);
                    root.isOpen = true;
                }
            }
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "closewindow" && root.isOpen) {
                // Re-sync state lazily on next toggle; clear open flag if no matching window remains
                const hasMatch = (HyprlandData.windowList ?? []).some(w =>
                    w && (w.class === root.windowClass || w.initialClass === root.windowClass)
                );
                if (!hasMatch) root.isOpen = false;
            }
        }
    }

    CompositorGlobalShortcut {
        name: "dropdownTerminalToggle"
        description: "Toggle Quake-style dropdown terminal"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.toggle();
        }
    }

    IpcHandler {
        target: "dropdownTerminal"
        function toggle(): void { root.toggle(); }
        function hide(): void { root.hide(); }
    }
}
