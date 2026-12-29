pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.services
import qs.modules.common

/**
 * Small PowerToys-style desktop utilities.
 *
 * Find My Mouse polls the pointer for a couple of seconds and lets a layer
 * overlay draw highlight rings at the sampled positions.
 * Screen Ruler is a draggable measuring strip on the focused screen.
 * Awake and Always-On-Top are exposed here for IPC/keybind convenience; the
 * actual work is already done by Idle and Hyprland's window pin dispatcher.
 */
Singleton {
    id: root

    property bool findMouseActive: false
    property bool rulerActive: false
    property var cursorSamples: []

    // Screen Ruler is the PowerToys-style measure tool. Its overlay is
    // destroyed on every toggle, so the selected mode and detection settings
    // live here and survive a close/reopen.
    property string rulerMode: "none"
    property bool rulerContinuous: false
    property int rulerTolerance: 30

    readonly property int findMouseDuration: 2500

    function findMouse(): void {
        if (root.findMouseActive) return;
        root.cursorSamples = [];
        root.findMouseActive = true;
        findMouseProc.running = true;
        findMouseTimer.restart();
    }

    function stopFindMouse(): void {
        findMouseProc.running = false;
        root.findMouseActive = false;
    }

    function toggleRuler(): void {
        root.rulerActive = !root.rulerActive;
    }

    function closeRuler(): void {
        root.rulerActive = false;
    }

    function setRulerMode(mode: string): void {
        root.rulerMode = mode;
    }

    function copyRulerMeasurement(text: string): void {
        if (text.length > 0) Quickshell.clipboardText = text;
    }

    function toggleAwake(): void {
        Idle.toggleInhibit();
    }

    function toggleAlwaysOnTop(): void {
        Quickshell.execDetached(["bash", "-c", "hyprctl dispatch 'hl.dsp.window.pin()'"]);
    }

    Timer {
        id: findMouseTimer
        interval: root.findMouseDuration
        repeat: false
        onTriggered: root.stopFindMouse()
    }

    Process {
        id: findMouseProc
        // Uses zero-fork Rust UNIX socket stream when qscrow-core is built, else falls back to hyprctl.
        command: CoreBinary.command(
            ["cursor-stream", "60", "40"],
            ["bash", "-c", "for i in $(seq 1 60); do hyprctl cursorpos 2>/dev/null; sleep 0.04; done"]
        )
        stdout: SplitParser {
            onRead: (line) => {
                const trimmed = line.trim();
                if (trimmed.length === 0) return;
                const parts = trimmed.split(",");
                if (parts.length < 2) return;
                const px = Number(parts[0].trim());
                const py = Number(parts[1].trim());
                if (isNaN(px) || isNaN(py)) return;
                const next = root.cursorSamples.concat([{ x: px, y: py }]);
                root.cursorSamples = next.slice(-8);
            }
        }
    }

    IpcHandler {
        target: "utilities"

        function findMouse(): void { root.findMouse() }
        function ruler(): void { root.toggleRuler() }
        function closeRuler(): void { root.closeRuler() }
        function setRulerMode(mode: string): void { root.setRulerMode(mode) }
        function awake(): void { root.toggleAwake() }
        function alwaysOnTop(): void { root.toggleAlwaysOnTop() }
    }

    CompositorGlobalShortcut {
        name: "findMouse"
        description: "Find My Mouse — highlight the pointer"
        onPressed: root.findMouse()
    }

    CompositorGlobalShortcut {
        name: "screenRuler"
        description: "Toggle the screen ruler"
        onPressed: root.toggleRuler()
    }

    /**
     * The ALT+F4 Hyprland bind is non-consuming and must never close the
     * window (ALT+F4 is reserved for Windows VMs). Its old raw code called
     * hl.exec_cmd(), which is a no-op on Hyprland 0.57.2, so the "wrong close
     * keybind" hint never appeared. The bind now dispatches this global
     * shortcut instead, and the notification is sent from QML — the same
     * bridge pattern used for the generated runCommand:<id> shortcuts.
     */
    function wrongCloseKeybind(): void {
        Quickshell.execDetached([
            "notify-send", "Wrong close keybind",
            "Super+Q to close. Use Alt+F4 for Windows VMs", "-a", "Hyprland"
        ]);
    }

    CompositorGlobalShortcut {
        name: "wrongCloseKeybind"
        description: "ALT+F4 hint — use Super+Q to close"
        onPressed: root.wrongCloseKeybind()
    }
}
