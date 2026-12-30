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
 * Compositor-independent source of the active keyboard layout, with:
 * - Automatic multi-keyboard layout synchronization on Hyprland so built-in
 *   laptop keyboards (PS/2 & internal USB-HID ITE controllers), external USB/BT
 *   keyboards, and dual-endpoint gaming keyboards never drift out of sync when
 *   toggling layouts (e.g. via Alt+Shift).
 * - Optional per-window keyboard layout memory (inspired by JaKooLit's Hyprland-Dots).
 *
 * Hyprland: synced via `activelayout` IPC events + `hyprctl devices -j` /
 * `hyprctl switchxkblayout all <idx>`. Niri: reuses services/NiriXkb.qml.
 */
Singleton {
    id: root

    readonly property bool isNiri: WM.compositor === "niri"

    property string hyprlandCode: ""
    property string hyprlandName: ""
    property var hyprlandLayoutNames: []
    property string mainDeviceName: ""

    // Echo suppression state (prevents feedback loops while still allowing rapid
    // user switches to a *different* keymap name).
    property var _keymapToIndex: ({})
    property var _indexToKeymap: ({})
    property bool _syncingAll: false
    property int _lastSyncedIdx: -1
    property string _lastSyncedKeymap: ""
    property string _pendingSyncDevice: ""
    property string _pendingSyncKeymap: ""
    property bool _refreshQueued: false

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

    function isVirtualKeyboard(name) {
        const n = String(name ?? "").toLowerCase();
        if (!n) return true;
        return n.includes("ydotool")
            || n.includes("wtype")
            || n.includes("dotool")
            || n.includes("virtual")
            || n.includes("fcitx");
    }

    function _syncAllKeyboards(idx, keymapName) {
        if (root.isNiri || idx < 0) return;
        root._syncingAll = true;
        root._lastSyncedIdx = idx;
        root._lastSyncedKeymap = keymapName || root._indexToKeymap[idx] || "";
        syncEchoTimer.restart();
        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", String(idx)]);
    }

    function _requestDevicesRefresh() {
        if (root.isNiri) return;
        if (devicesProc.running) {
            root._refreshQueued = true;
        } else {
            devicesProc.running = true;
        }
    }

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
        const updatedCode = String(list[idx]).trim();
        const km = root._indexToKeymap[idx] || "";
        root.hyprlandCode = updatedCode;
        if (km) root.hyprlandName = km;
        root._syncAllKeyboards(idx, km);
        if (!silent) {
            ToastService.show(Translation.tr("Keyboard layout"), updatedCode.toUpperCase(), "keyboard", "info", 1800);
        }
        postSwitchRefreshTimer.restart();
        return [updatedCode];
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
        id: syncEchoTimer
        interval: 280
        repeat: false
        onTriggered: root._syncingAll = false
    }

    Timer {
        id: autoSwitchGuardTimer
        interval: 260
        repeat: false
        onTriggered: root._autoSwitching = false
    }

    Timer {
        id: postSwitchRefreshTimer
        interval: 120
        repeat: false
        onTriggered: root._requestDevicesRefresh()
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
                    const allKeyboards = (parsed.keyboards ?? []).filter(k => k && k.layout);
                    if (allKeyboards.length === 0) return;

                    const realKeyboards = allKeyboards.filter(k => !root.isVirtualKeyboard(k.name));
                    const pool = realKeyboards.length > 0 ? realKeyboards : allKeyboards;

                    // Cache any observed keymap -> layout index mappings across all keyboards.
                    const km2idx = Object.assign({}, root._keymapToIndex);
                    const idx2km = Object.assign({}, root._indexToKeymap);
                    for (let i = 0; i < pool.length; i++) {
                        const kb = pool[i];
                        const km = String(kb.active_keymap ?? "").trim();
                        const kIdx = Number(kb.active_layout_index ?? -1);
                        if (km.length > 0 && kIdx >= 0) {
                            km2idx[km] = kIdx;
                            idx2km[kIdx] = km;
                        }
                    }
                    root._keymapToIndex = km2idx;
                    root._indexToKeymap = idx2km;

                    const pendingDev = root._pendingSyncDevice;
                    const pendingKm = root._pendingSyncKeymap;
                    root._pendingSyncDevice = "";
                    root._pendingSyncKeymap = "";

                    // Prefer the keyboard that just triggered activelayout; otherwise main keyboard.
                    let active = null;
                    if (pendingDev.length > 0) {
                        active = pool.find(k => k.name === pendingDev) ?? null;
                    }
                    if (!active && pendingKm.length > 0) {
                        active = pool.find(k => String(k.active_keymap ?? "").trim() === pendingKm) ?? null;
                    }
                    if (!active) {
                        active = pool.find(k => k.main) ?? pool[0];
                    }

                    const mainKb = pool.find(k => k.main) ?? active;
                    root.mainDeviceName = mainKb.name ?? "";

                    const codes = (active.layout ?? "").split(",").map(s => s.trim()).filter(s => s.length > 0);
                    const idx = Math.max(0, Math.min(active.active_layout_index ?? 0, Math.max(0, codes.length - 1)));
                    const activeKeymap = (active.active_keymap && active.active_keymap.length > 0)
                        ? active.active_keymap
                        : (codes[idx] ?? "");

                    root.hyprlandCode = codes.length > 0 ? codes[idx] : "";
                    root.hyprlandName = activeKeymap;
                    root.hyprlandLayoutNames = codes;

                    // Self-heal any multi-keyboard desync (built-in laptop ITE/AT keyboard,
                    // external USB/BT keyboards, dual-HID endpoints, or hot-plugged keyboards).
                    if (codes.length > 1 && realKeyboards.length > 1) {
                        const desynced = realKeyboards.some(k => {
                            const kCodes = (k.layout ?? "").split(",").map(s => s.trim()).filter(s => s.length > 0);
                            return kCodes.length > idx && Number(k.active_layout_index ?? 0) !== idx;
                        });
                        if (desynced && (!root._syncingAll || root._lastSyncedIdx !== idx)) {
                            root._syncAllKeyboards(idx, activeKeymap);
                        }
                    }
                } catch (e) {
                    console.log("[KeyboardLayouts] devices parse error: " + e);
                } finally {
                    if (root._refreshQueued) {
                        root._refreshQueued = false;
                        devicesProc.running = true;
                    }
                }
            }
        }
    }

    Timer {
        id: refreshTimer
        interval: 15000
        repeat: true
        running: !root.isNiri
        onTriggered: root._requestDevicesRefresh()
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
            if (event.name === "activelayout") {
                const raw = String(event.data ?? "");
                const commaIdx = raw.indexOf(",");
                if (commaIdx < 0) {
                    root._requestDevicesRefresh();
                    return;
                }
                const deviceName = raw.substring(0, commaIdx).trim();
                const keymapName = raw.substring(commaIdx + 1).trim();

                if (root.isVirtualKeyboard(deviceName)) return;

                // Ignore echo events caused by our own `hyprctl switchxkblayout all`,
                // while still honoring rapid user switches to a *different* keymap.
                if (root._syncingAll) {
                    if (keymapName.length > 0 && keymapName === root._lastSyncedKeymap) {
                        return;
                    }
                    if (root._lastSyncedKeymap.length === 0 && keymapName.length > 0) {
                        root._lastSyncedKeymap = keymapName;
                        return;
                    }
                }

                // Fast path: cached keymap -> immediately update UI & sync all keyboards.
                const cachedIdx = root._keymapToIndex.hasOwnProperty(keymapName)
                    ? root._keymapToIndex[keymapName]
                    : -1;
                if (cachedIdx >= 0 && cachedIdx < root.hyprlandLayoutNames.length) {
                    root.hyprlandCode = String(root.hyprlandLayoutNames[cachedIdx]).trim();
                    root.hyprlandName = keymapName;
                    root._syncAllKeyboards(cachedIdx, keymapName);
                    postSwitchRefreshTimer.restart();
                    return;
                }

                // Uncached keymap: query `hyprctl devices -j` with this device as authoritative.
                root._pendingSyncDevice = deviceName;
                root._pendingSyncKeymap = keymapName;
                root._requestDevicesRefresh();
            } else if (event.name === "configreloaded") {
                root._keymapToIndex = ({});
                root._indexToKeymap = ({});
                root._requestDevicesRefresh();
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
        if (!root.isNiri) root._requestDevicesRefresh();
        const initAddr = ToplevelManager.activeToplevel?.HyprlandToplevel?.address ?? "";
        if (initAddr) root.activeWindowAddr = String(initAddr).replace(/^0x/i, "").trim();
    }
}
