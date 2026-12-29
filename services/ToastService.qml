pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common

/**
 * Fullscreen-aware lightweight status toast queue (inspired by Caelestia Toaster).
 * Shows transient shell feedback pills (GameMode, Idle Inhibit, Bad Apple, layout switch, etc.)
 * without cluttering the notification center.
 */
Singleton {
    id: root

    property var toasts: []
    property int _nextId: 1

    readonly property bool enabled: Config.options?.toasts?.enable ?? true
    readonly property string fullscreenPolicy: Config.options?.toasts?.fullscreenPolicy ?? "important"
    readonly property int maxVisible: Math.max(1, Math.min(5, Config.options?.toasts?.maxVisible ?? 3))

    function hasFullscreenWindow() {
        try {
            const wsList = Hyprland.workspaces?.values ?? [];
            for (let i = 0; i < wsList.length; i++) {
                const ws = wsList[i];
                if (!ws || !ws.active) continue;
                const tops = ws.toplevels?.values ?? [];
                for (let j = 0; j < tops.length; j++) {
                    if (tops[j]?.wayland?.fullscreen)
                        return true;
                }
            }
        } catch (e) {}
        return false;
    }

    function shouldDisplay(type) {
        if (!root.enabled) return false;
        if (!root.hasFullscreenWindow()) return true;
        if (root.fullscreenPolicy === "all") return true;
        if (root.fullscreenPolicy === "important")
            return type === "warning" || type === "error";
        return false;
    }

    function show(title, body = "", icon = "info", type = "info", durationMs = 2600) {
        const t = String(title ?? "").trim();
        if (!t) return;
        const normalizedType = ["info", "success", "warning", "error"].includes(type) ? type : "info";
        if (!root.shouldDisplay(normalizedType)) return;

        const id = root._nextId++;
        const now = Date.now();
        const item = {
            id: id,
            title: t,
            body: String(body ?? "").trim(),
            icon: String(icon ?? "info"),
            type: normalizedType,
            expiresAt: now + Math.max(1000, Math.min(10000, durationMs))
        };
        const next = root.toasts.slice();
        next.unshift(item);
        if (next.length > root.maxVisible)
            next.length = root.maxVisible;
        root.toasts = next;
        pruneTimer.restart();
    }

    function dismiss(id) {
        root.toasts = root.toasts.filter(t => t.id !== id);
    }

    function clear() {
        root.toasts = [];
    }

    Timer {
        id: pruneTimer
        interval: 250
        repeat: true
        running: root.toasts.length > 0
        onTriggered: {
            const now = Date.now();
            const remaining = root.toasts.filter(t => t.expiresAt > now);
            if (remaining.length !== root.toasts.length)
                root.toasts = remaining;
        }
    }

    IpcHandler {
        target: "toast"
        function push(title: string, body: string, icon: string, type: string): void {
            root.show(title, body ?? "", icon || "info", type || "info");
        }
        function clear(): void {
            root.clear();
        }
    }
}
