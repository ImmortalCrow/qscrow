pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import qs.services

/**
 * Live Hyprland Tiling Layout Switcher (Dwindle <-> Master),
 * inspired by JaKooLit's ChangeLayout.sh.
 */
Singleton {
    id: root

    property string layout: "dwindle"
    readonly property bool isMaster: layout === "master"

    function refresh() {
        if (WM.compositor !== "hyprland") return;
        if (!probeProc.running) probeProc.running = true;
    }

    function setLayout(mode) {
        if (WM.compositor !== "hyprland") return;
        const clean = String(mode ?? "").trim().toLowerCase();
        if (clean !== "dwindle" && clean !== "master") return;
        root.layout = clean;
        Quickshell.execDetached([
            "hyprctl", "eval",
            `hl.config({ general = { layout = "${clean}" } })`
        ]);
        ToastService.show(
            Translation.tr("Tiling Layout"),
            clean === "master" ? Translation.tr("Master Layout") : Translation.tr("Dwindle Layout"),
            clean === "master" ? "view_sidebar" : "dashboard",
            "info",
            2000
        );
    }

    function toggle() {
        root.setLayout(root.isMaster ? "dwindle" : "master");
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
        function toggle(): void { root.toggle(); }
        function set(mode: string): void { root.setLayout(mode); }
        function get(): string { return root.layout; }
    }
}
