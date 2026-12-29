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
 * Window Pop-Out / Instant Sticky PiP (inspired by Omarchy's Super + O).
 * Pops the active tiled window into a floating, resized, sticky (pinned across
 * all workspaces) window, and toggles it cleanly back to tiled on second press.
 */
Singleton {
    id: root

    function toggle() {
        if (WM.compositor !== "hyprland") return;
        if (probeProc.running) return;
        probeProc.running = true;
    }

    Process {
        id: probeProc
        command: ["bash", "-c", "printf '{\"win\":'; hyprctl activewindow -j 2>/dev/null || printf '{}'; printf ',\"mon\":'; hyprctl monitors -j 2>/dev/null || printf '[]'; printf '}'"]

        stdout: StdioCollector {
            onStreamFinished: {
                let data = null;
                try {
                    data = JSON.parse(text);
                } catch (e) {
                    return;
                }
                const win = data?.win;
                if (!win || !win.address) return;

                const addr = String(win.address);
                const label = String(win.class || win.title || "Window");
                const mons = Array.isArray(data?.mon) ? data.mon : [];
                const activeMon = mons.find(m => m && m.focused) ?? mons[0];
                const monW = (activeMon?.width ?? 1920) / (activeMon?.scale ?? 1);
                const monH = (activeMon?.height ?? 1080) / (activeMon?.scale ?? 1);

                if (win.pinned) {
                    // Pop back in: unpin + return to tiled
                    const lua = [
                        `hl.dispatch(hl.dsp.window.pin({ window = "address:${addr}" }))`,
                        win.floating ? `hl.dispatch(hl.dsp.window.float({ window = "address:${addr}" }))` : ""
                    ].filter(s => s.length > 0).join("; ");
                    Quickshell.execDetached(["hyprctl", "eval", lua]);
                    ToastService.show(Translation.tr("Window Docked"), label, "pip_exit", "info", 1600);
                } else {
                    // Pop out: float + resize nicely + center + pin sticky across workspaces
                    const targetW = Math.max(560, Math.min(1100, Math.round(monW * 0.46)));
                    const targetH = Math.max(380, Math.min(760, Math.round(monH * 0.50)));
                    const parts = [];
                    if (!win.floating) {
                        parts.push(`hl.dispatch(hl.dsp.window.float({ window = "address:${addr}" }))`);
                    }
                    parts.push(`hl.dispatch(hl.dsp.window.resize({ x = ${targetW}, y = ${targetH}, relative = false }))`);
                    parts.push(`hl.dispatch(hl.dsp.window.center({}))`);
                    parts.push(`hl.dispatch(hl.dsp.window.pin({ window = "address:${addr}" }))`);
                    parts.push(`hl.dispatch(hl.dsp.window.bring_to_top({}))`);
                    Quickshell.execDetached(["hyprctl", "eval", parts.join("; ")]);
                    ToastService.show(Translation.tr("Window Popped Out (Sticky)"), label, "picture_in_picture_alt", "info", 1800);
                }
            }
        }
    }

    CompositorGlobalShortcut {
        name: "windowPopoutToggle"
        description: "Pop out / dock active window as sticky floating PiP"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.toggle();
        }
    }

    IpcHandler {
        target: "windowPopout"
        function toggle(): void { root.toggle(); }
    }
}
