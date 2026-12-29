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
 * Any-App Slide-In Sidepad Drawer (inspired by ML4W's sidepad).
 * Docks any user-chosen app (e.g. Obsidian, Vesktop, Nautilus, Firefox WebApp,
 * or a scratch terminal) as a floating edge-aligned drawer that toggles in/out
 * across workspaces on Super + Shift + D, keeping its session alive in
 * `special:qscrow_sidepad`.
 */
Singleton {
    id: root

    readonly property string specialWorkspace: "special:qscrow_sidepad"
    readonly property string configuredCommand: String(Config.options?.sidepad?.command ?? "kitty --class qscrow-sidepad").trim() || "kitty --class qscrow-sidepad"
    readonly property string configuredClass: String(Config.options?.sidepad?.windowClass ?? "").trim()
    readonly property string side: (Config.options?.sidepad?.side === "left") ? "left" : "right"
    readonly property int widthPercent: Math.max(25, Math.min(75, Config.options?.sidepad?.widthPercent ?? 42))

    property bool isOpen: false
    property bool _dockAfterSpawn: false

    function _matchToken() {
        if (root.configuredClass.length > 0) return root.configuredClass.toLowerCase();
        // Extract --class=<x> or --class <x> if present, else executable basename
        const m = root.configuredCommand.match(/--class(?:=|\s+)([^\s"']+)/);
        if (m && m[1]) return m[1].toLowerCase();
        const bin = root.configuredCommand.split(/\s+/)[0] || "";
        return bin.split("/").pop().toLowerCase();
    }

    function toggle() {
        if (WM.compositor !== "hyprland") {
            Quickshell.execDetached(["bash", "-c", root.configuredCommand]);
            return;
        }
        if (probeProc.running) return;
        root._dockAfterSpawn = false;
        probeProc.running = true;
    }

    function _dockWindow(match, activeWsId, activeWsName, activeMon) {
        const targetWs = activeWsId > 0 ? String(activeWsId) : activeWsName;
        const monX = activeMon?.x ?? 0;
        const monY = activeMon?.y ?? 0;
        const scale = activeMon?.scale ?? 1;
        const monW = Math.round((activeMon?.width ?? 1920) / scale);
        const monH = Math.round((activeMon?.height ?? 1080) / scale);

        const marginX = 14;
        const topReserve = 56;
        const bottomMargin = 16;
        const w = Math.max(360, Math.round(monW * (root.widthPercent / 100)));
        const h = Math.max(360, monH - topReserve - bottomMargin);
        const x = root.side === "left"
            ? (monX + marginX)
            : (monX + monW - w - marginX);
        const y = monY + topReserve;

        const parts = [
            `hl.dispatch(hl.dsp.window.move({ workspace = "${targetWs}", follow = false, window = "address:${match.address}" }))`
        ];
        if (!match.floating) {
            parts.push(`hl.dispatch(hl.dsp.window.float({ window = "address:${match.address}" }))`);
        }
        parts.push(`hl.dispatch(hl.dsp.focus({ window = "address:${match.address}" }))`);
        parts.push(`hl.dispatch(hl.dsp.window.resize({ x = ${w}, y = ${h}, relative = false }))`);
        parts.push(`hl.dispatch(hl.dsp.window.move({ x = ${x}, y = ${y}, relative = false, window = "address:${match.address}" }))`);
        parts.push(`hl.dispatch(hl.dsp.window.bring_to_top({}))`);

        Quickshell.execDetached(["hyprctl", "eval", parts.join("; ")]);
        root.isOpen = true;
    }

    Timer {
        id: postSpawnDockTimer
        interval: 650
        repeat: false
        onTriggered: {
            if (!probeProc.running) {
                root._dockAfterSpawn = true;
                probeProc.running = true;
            }
        }
    }

    Process {
        id: probeProc
        command: ["bash", "-c", "printf '{\"clients\":'; hyprctl clients -j 2>/dev/null || printf '[]'; printf ',\"ws\":'; hyprctl activeworkspace -j 2>/dev/null || printf '{}'; printf ',\"mons\":'; hyprctl monitors -j 2>/dev/null || printf '[]'; printf '}'"]

        stdout: StdioCollector {
            onStreamFinished: {
                const dockOnly = root._dockAfterSpawn;
                root._dockAfterSpawn = false;
                let data = null;
                try {
                    data = JSON.parse(text);
                } catch (e) {
                    return;
                }
                const clients = Array.isArray(data?.clients) ? data.clients : [];
                const activeWsId = data?.ws?.id ?? (Hyprland.focusedMonitor?.activeWorkspace?.id ?? 1);
                const activeWsName = String(data?.ws?.name ?? activeWsId);
                const mons = Array.isArray(data?.mons) ? data.mons : [];
                const activeMon = mons.find(m => m && m.focused) ?? mons[0];
                const needle = root._matchToken();
                if (!needle) return;

                const match = clients.find(c => {
                    if (!c) return false;
                    const cls = String(c.class ?? "").toLowerCase();
                    const initCls = String(c.initialClass ?? "").toLowerCase();
                    return cls.includes(needle) || initCls.includes(needle);
                });

                if (!match) {
                    if (!dockOnly) {
                        Quickshell.execDetached(["bash", "-c", root.configuredCommand]);
                        root.isOpen = true;
                        postSpawnDockTimer.restart();
                    }
                    return;
                }

                if (dockOnly) {
                    root._dockWindow(match, activeWsId, activeWsName, activeMon);
                    return;
                }

                const onCurrentWs = (match.workspace?.id === activeWsId)
                    || (String(match.workspace?.name ?? "") === activeWsName);

                if (onCurrentWs) {
                    Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${root.specialWorkspace}", follow = false, window = "address:${match.address}" })`);
                    root.isOpen = false;
                } else {
                    root._dockWindow(match, activeWsId, activeWsName, activeMon);
                }
            }
        }
    }

    CompositorGlobalShortcut {
        name: "sidepadToggle"
        description: "Toggle Sidepad edge drawer"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.toggle();
        }
    }

    IpcHandler {
        target: "sidepad"
        function toggle(): void { root.toggle(); }
    }
}
