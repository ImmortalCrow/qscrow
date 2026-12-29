pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.services

/**
 * Persistent Dock visibility & pin/auto-hide controls (inspired by ML4W Dock shortcuts).
 * Lives as a Singleton outside Dock.qml so toggling the Dock back ON works even when
 * Dock.qml is unloaded.
 */
Singleton {
    id: root

    function toggleVisible() {
        if (!Config.ready) return;
        const next = !Config.options.dock.enable;
        Config.options.dock.enable = next;
        ToastService.show(
            Translation.tr("Dock"),
            next ? Translation.tr("Shown") : Translation.tr("Hidden"),
            "dock_to_bottom",
            "info",
            1600
        );
    }

    function togglePinned() {
        if (!Config.ready) return;
        if (!Config.options.dock.enable) {
            Config.options.dock.enable = true;
        }
        const next = !Config.options.dock.pinnedOnStartup;
        Config.options.dock.pinnedOnStartup = next;
        ToastService.show(
            Translation.tr("Dock Auto-Hide"),
            next ? Translation.tr("Pinned (always visible)") : Translation.tr("Auto-hide on hover"),
            next ? "keep" : "keep_off",
            "info",
            1800
        );
    }

    CompositorGlobalShortcut {
        name: "dockToggle"
        description: "Toggle Dock visibility"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.toggleVisible();
        }
    }

    CompositorGlobalShortcut {
        name: "dockTogglePin"
        description: "Toggle Dock pin / auto-hide"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.togglePinned();
        }
    }

    IpcHandler {
        target: "dock"
        function toggle(): void { root.toggleVisible(); }
        function togglePin(): void { root.togglePinned(); }
    }
}
