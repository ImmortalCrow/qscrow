pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import qs.services

/**
 * Live Hyprland Tiling Layout Switcher supporting all 4 Hyprland-Lua built-in
 * layouts: Dwindle, Master, Scrolling, and Monocle.
 */
Singleton {
    id: root

    readonly property var layouts: [
        { id: "dwindle",   name: Translation.tr("Dwindle"),   icon: "dashboard",        desc: Translation.tr("Binary split tiling") },
        { id: "master",    name: Translation.tr("Master"),    icon: "view_sidebar",     desc: Translation.tr("Master + stack column") },
        { id: "scrolling", name: Translation.tr("Scrolling"), icon: "view_carousel",    desc: Translation.tr("Niri-style scrollable columns") },
        { id: "monocle",   name: Translation.tr("Monocle"),   icon: "crop_square",      desc: Translation.tr("Full-pane stacked focus") }
    ]

    property string layout: "dwindle"
    readonly property bool isMaster: layout === "master"
    readonly property bool isCustom: layout !== "dwindle"
    readonly property var activeSpec: layouts.find(l => l.id === layout) ?? layouts[0]

    function refresh() {
        if (WM.compositor !== "hyprland") return;
        if (!probeProc.running) probeProc.running = true;
    }

    function setLayout(mode) {
        if (WM.compositor !== "hyprland") return;
        const clean = String(mode ?? "").trim().toLowerCase();
        const spec = root.layouts.find(l => l.id === clean);
        if (!spec) return;
        root.layout = spec.id;
        Quickshell.execDetached([
            "hyprctl", "eval",
            `hl.config({ general = { layout = "${spec.id}" } })`
        ]);
        ToastService.show(
            Translation.tr("Tiling: %1").arg(spec.name),
            spec.desc,
            spec.icon,
            "info",
            2000
        );
    }

    function cycle() {
        const idx = root.layouts.findIndex(l => l.id === root.layout);
        const next = root.layouts[(idx + 1) % root.layouts.length];
        root.setLayout(next.id);
    }

    // Backwards-compatible alias: cycles all 4 layouts
    function toggle() {
        root.cycle();
    }

    Process {
        id: probeProc
        command: ["hyprctl", "getoption", "general:layout", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (parsed?.str) root.layout = String(parsed.str).trim().toLowerCase();
                } catch (e) {}
            }
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") root.refresh();
        }
    }

    Component.onCompleted: root.refresh()

    IpcHandler {
        target: "tiling"
        function toggle(): void { root.cycle(); }
        function cycle(): void { root.cycle(); }
        function set(mode: string): void { root.setLayout(mode); }
        function get(): string { return root.layout; }
    }
}
