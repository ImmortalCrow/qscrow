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
 * Safe Close Guard (inspired by HyDE's dontkillsteam.sh).
 * Strictly opt-in: when enabled, pressing Super + Q on protected apps (e.g. Steam,
 * Vesktop, Discord) hides their window to a background special workspace instead
 * of terminating active downloads or voice calls.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.ready && (Config.options?.safeClose?.enable ?? false)
    readonly property var protectedApps: Config.ready ? (Config.options?.safeClose?.protectedApps ?? ["steam", "vesktop", "discord"]) : ["steam", "vesktop", "discord"]

    function closeActiveWindow() {
        if (WM.compositor !== "hyprland") return;
        if (!root.enabled) {
            Hyprland.dispatch("hl.dsp.window.close({})");
            return;
        }
        if (activeWinProc.running) return;
        activeWinProc.running = true;
    }

    Process {
        id: activeWinProc
        command: ["hyprctl", "activewindow", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let win = null;
                try {
                    win = JSON.parse(text);
                } catch (e) {
                    Hyprland.dispatch("hl.dsp.window.close({})");
                    return;
                }
                if (!win || !win.address) return;
                const haystack = `${win.class ?? ""} ${win.initialClass ?? ""}`.toLowerCase();
                const isProtected = (root.protectedApps ?? []).some(tok => {
                    const clean = String(tok ?? "").trim().toLowerCase();
                    return clean.length > 0 && haystack.includes(clean);
                });

                if (isProtected) {
                    Hyprland.dispatch(`hl.dsp.window.move({ workspace = "special:qscrow_tray", follow = false, window = "address:${win.address}" })`);
                    ToastService.show(
                        Translation.tr("Kept Running in Background"),
                        Translation.tr("%1 hidden instead of killed · click tray icon to restore").arg(win.class || win.title || "App"),
                        "shield",
                        "info",
                        2400
                    );
                } else {
                    Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${win.address}" })`);
                }
            }
        }
    }

    CompositorGlobalShortcut {
        name: "safeCloseWindow"
        description: "Close window safely (hides protected apps instead of killing)"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.closeActiveWindow();
        }
    }

    IpcHandler {
        target: "safeClose"
        function close(): void { root.closeActiveWindow(); }
    }
}
