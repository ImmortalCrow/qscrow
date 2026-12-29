pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.modules.common

/**
 * Automatic GameMode per-app target watcher (inspired by caelestia-dots-kde GameModeTargets).
 * Watches Hyprland windows for user-configured target classes (e.g., steam_app_, gamescope, lutris)
 * and automatically toggles Hyprland performance/GameMode settings while any target is open,
 * cleanly restoring them once all targets close.
 */
Singleton {
    id: root

    readonly property bool enabled: (Config.options?.gameMode?.autoEnable ?? false) && WM.compositor === "hyprland"
    readonly property var targets: Array.from(Config.options?.gameMode?.targetApps ?? [])
    property bool autoActive: false
    property string activeMatch: ""

    function matchWindow() {
        if (!root.enabled || root.targets.length === 0) return "";
        const wins = HyprlandData.windowList ?? [];
        for (let i = 0; i < wins.length; i++) {
            const w = wins[i];
            if (!w || w.mapped === false) continue;
            const cls = String(w.class ?? "").toLowerCase();
            const initCls = String(w.initialClass ?? "").toLowerCase();
            for (let j = 0; j < root.targets.length; j++) {
                const pat = String(root.targets[j] ?? "").trim().toLowerCase();
                if (!pat) continue;
                if ((cls && cls.includes(pat)) || (initCls && initCls.includes(pat)))
                    return w.class || w.initialClass || pat;
            }
        }
        return "";
    }

    function reconcile() {
        const matched = root.matchWindow();
        if (matched && !root.autoActive) {
            root.autoActive = true;
            root.activeMatch = matched;
            HyprlandConfig.setMany({
                "animations:enabled": 0,
                "decoration:shadow:enabled": 0,
                "decoration:blur:enabled": 0,
                "general:gaps_in": 0,
                "general:gaps_out": 0,
                "general:border_size": 1,
                "decoration:rounding": 0,
                "general:allow_tearing": 1
            });
            ToastService.show(Translation.tr("Auto Game Mode ON"), matched, "sports_esports", "info", 2200);
        } else if (!matched && root.autoActive) {
            const prev = root.activeMatch;
            root.autoActive = false;
            root.activeMatch = "";
            HyprlandConfig.resetMany([
                "animations:enabled",
                "decoration:shadow:enabled",
                "decoration:blur:enabled",
                "general:gaps_in",
                "general:gaps_out",
                "general:border_size",
                "decoration:rounding",
                "general:allow_tearing"
            ]);
            ToastService.show(Translation.tr("Auto Game Mode OFF"), prev, "sports_esports", "info", 2000);
        }
    }

    onEnabledChanged: reconcileTimer.restart()
    onTargetsChanged: reconcileTimer.restart()

    Connections {
        target: HyprlandData
        function onWindowListChanged() {
            if (root.enabled || root.autoActive)
                reconcileTimer.restart();
        }
    }

    Timer {
        id: reconcileTimer
        interval: 350
        repeat: false
        onTriggered: root.reconcile()
    }
}
