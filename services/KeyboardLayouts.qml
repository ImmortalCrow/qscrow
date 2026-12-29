pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.modules.common
import qs.services

/**
 * Compositor-independent source of the active keyboard layout, with optional
 * per-window keyboard layout memory (inspired by JaKooLit's Hyprland-Dots).
 *
 * Hyprland: polled from `hyprctl devices -j` because Quickshell 0.3.2
 * does not export a HyprlandXkb type. Niri: reuses services/NiriXkb.qml.
 */
Singleton {
    id: root

    readonly property bool isNiri: WM.compositor === "niri"

    property string hyprlandCode: ""
    property string hyprlandName: ""
    property var hyprlandLayoutNames: []
    property string mainDeviceName: ""

    // Per-window keyboard layout memory (window address -> layout code)
    readonly property bool perWindowEnabled: Config.ready && (Config.options?.keyboard?.perWindowLayout ?? false)
    readonly property bool resetNewWindowLayout: Config.ready && (Config.options?.keyboard?.resetNewWindowLayout ?? false)
    property var windowLayouts: ({})
    property string activeWindowAddr: ""
    property bool _autoSwitching: false

    readonly property string currentLayoutCode: root.isNiri
        ? (NiriXkb.currentLayoutCode ?? "")
        : root.hyprlandCode
    readonly property string currentLayoutName: root.isNiri
        ? (NiriXkb.currentLayoutName ?? "")
        : root.hyprlandName
    readonly property var layoutNames: root.isNiri
        ? (NiriXkb.layoutNames ?? [])
        : root.hyprlandLayoutNames

    function switchToLayout(code, fallbackCodes, silent) {
        const target = (code ?? "").trim().toLowerCase();
        if (target.length === 0) return [];
        const list = (root.layoutNames && root.layoutNames.length > 0)
            ? root.layoutNames
            : (fallbackCodes ?? []);
        let idx = -1;
        for (let i = 0; i < list.length; i++) {
            if (String(list[i]).trim().toLowerCase() === target) {
                idx = i;
                break;
            }
        }
        if (idx < 0) return [];
        if (root.isNiri) {
            Quickshell.execDetached(["niri", "msg", "action", "switch-layout", String(idx)]);
            return [list[idx]];
        }
        // Optimistically update pill & menu immediately; confirm from hyprctl devices -j.
        root.hyprlandCode = String(list[idx]).trim();
        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", String(idx)]);
        if (!silent) {
            ToastService.show(Translation.tr("Keyboard layout"), root.hyprlandCode.toUpperCase(), "keyboard", "info", 1800);
        }
        postSwitchRefreshTimer.restart();
        return [list[idx]];
    }

    function _recordWindowLayout(addr, code) {
        const cleanAddr = String(addr ?? "").trim();
        const cleanCode = String(code ?? "").trim().toLowerCase();
        if (!cleanAddr || !cleanCode) return;
        const map = Object.assign({}, root.windowLayouts);
        map[cleanAddr] = cleanCode;
        const keys = Object.keys(map);
        if (keys.length > 200) {
            delete map[keys[0]];
        }
        root.windowLayouts = map;
    }

    function _handleActiveWindowChange(rawAddr) {
        if (!root.perWindowEnabled) return;
        if ((root.layoutNames?.length ?? 0) < 2) return;
        const addr = String(rawAddr ?? "").replace(/^0x/i, "").trim();
        if (!addr || addr === root.activeWindowAddr) return;

        // Save layout of the window we are leaving
        if (root.activeWindowAddr && root.currentLayoutCode && !root._autoSwitching) {
            root._recordWindowLayout(root.activeWindowAddr, root.currentLayoutCode);
        }

        root.activeWindowAddr = addr;
        const remembered = root.windowLayouts[addr];
        if (remembered) {
            if (remembered.toLowerCase() !== (root.currentLayoutCode ?? "").toLowerCase()) {
                root._autoSwitching = true;
                autoSwitchGuardTimer.restart();
                root.switchToLayout(remembered, null, true);
            }
        } else if (root.resetNewWindowLayout && root.layoutNames.length > 0) {
            const defCode = String(root.layoutNames[0]).trim();
            root._recordWindowLayout(addr, defCode);
            if (defCode.toLowerCase() !== (root.currentLayoutCode ?? "").toLowerCase()) {
                root._autoSwitching = true;
                autoSwitchGuardTimer.restart();
                root.switchToLayout(defCode, null, true);
            }
        } else if (root.currentLayoutCode) {
            root._recordWindowLayout(addr, root.currentLayoutCode);
        }
    }

    onCurrentLayoutCodeChanged: {
        if (root.perWindowEnabled && !root._autoSwitching && root.activeWindowAddr && root.currentLayoutCode) {
            root._recordWindowLayout(root.activeWindowAddr, root.currentLayoutCode);
        }
    }

    Timer {
        id: autoSwitchGuardTimer
        interval: 260
        repeat: false
        onTriggered: root._autoSwitching = false
    }

    Timer {
        id: postSwitchRefreshTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (!root.isNiri && !devicesProc.running)
                devicesProc.running = true;
        }
    }

    Process {
        id: devicesProc
        running: false
        command: ["hyprctl", "devices", "-j"]

        stdout: StdioCollector {
            id: devicesCollector
            onStreamFinished: {
                if (root.isNiri) return;
                try {
                    const parsed = JSON.parse(devicesCollector.text);
                    const keyboards = (parsed.keyboards ?? []).filter(k => k && k.layout);
                    if (keyboards.length === 0) return;

                    // Prefer the "main" keyboard; fall back to the first one.
                    let active = keyboards.find(k => k.main);
                    if (!active) active = keyboards[0];
                    root.mainDeviceName = active.name ?? "";

                    const codes = (active.layout ?? "").split(",").map(s => s.trim()).filter(s => s.length > 0);
                    const idx = Math.max(0, Math.min(active.active_layout_index ?? 0, Math.max(0, codes.length - 1)));
                    root.hyprlandCode = codes.length > 0 ? codes[idx] : "";
                    root.hyprlandName = active.active_keymap && active.active_keymap.length > 0
                        ? active.active_keymap
                        : root.hyprlandCode;
                    root.hyprlandLayoutNames = codes;
                } catch (e) {
                    console.log("[KeyboardLayouts] devices parse error: " + e);
                }
            }
        }
    }

    Timer {
        id: refreshTimer
        interval: 15000
        repeat: true
        running: !root.isNiri
        onTriggered: {
            if (!devicesProc.running) devicesProc.running = true;
        }
    }

    Connections {
        target: ToplevelManager
        function onActiveToplevelChanged() {
            const addr = ToplevelManager.activeToplevel?.HyprlandToplevel?.address ?? "";
            if (addr) root._handleActiveWindowChange(addr);
        }
    }

    Connections {
        target: Hyprland
        enabled: !root.isNiri
        function onRawEvent(event) {
            if ((event.name === "activelayout" || event.name === "configreloaded") && !devicesProc.running) {
                devicesProc.running = true;
            } else if (event.name === "activewindowv2") {
                const addr = String(event.data ?? "").trim();
                if (addr) root._handleActiveWindowChange(addr);
            } else if (event.name === "closewindow") {
                const closed = String(event.data ?? "").replace(/^0x/i, "").trim();
                if (closed && root.windowLayouts[closed]) {
                    const map = Object.assign({}, root.windowLayouts);
                    delete map[closed];
                    root.windowLayouts = map;
                }
            }
        }
    }

    Component.onCompleted: {
        if (!root.isNiri) devicesProc.running = true;
        const initAddr = ToplevelManager.activeToplevel?.HyprlandToplevel?.address ?? "";
        if (initAddr) root.activeWindowAddr = String(initAddr).replace(/^0x/i, "").trim();
    }
}
