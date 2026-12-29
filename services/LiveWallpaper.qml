pragma Singleton

import qs
import qs.modules.common
import qs.services
import Quickshell
import Quickshell.Io
import QtQuick

/*
 * Control surface for the mpvpaper live wallpaper.
 *
 * switchwall.sh gives every output an mpv IPC socket, so the wallpaper can be
 * paused and resumed instead of only being killed and relaunched. Commands go
 * to every socket at once: one wallpaper, however many screens.
 */
Singleton {
    id: root

    readonly property string socketPrefix:
        `${Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"}/mpvpaper-`

    // A live wallpaper is running and reachable
    property bool available: false

    // Pause reasons are kept apart so one cannot cancel another: resuming from
    // battery or closing the launcher must not undo a manual pause.
    property bool manualPaused: false
    property bool powerPaused: false
    property bool uiPaused: false
    property bool manualPausedBeforeUi: false
    property bool mpvReportedPaused: false
    readonly property bool paused: root.manualPaused || root.powerPaused || root.uiPaused

    readonly property bool pauseOnBattery: Config.options?.background.liveWallpaper.pauseOnBattery ?? false
    readonly property real pauseBelowPercent: Config.options?.background.liveWallpaper.pauseBelowPercent ?? 0

    readonly property string pySend: `import socket, sys
sk = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
sk.settimeout(2)
sk.connect(sys.argv[1])
sk.sendall((sys.argv[2] + chr(10)).encode())
sk.close()`
    readonly property string pyQuery: `import socket, sys
sk = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
sk.settimeout(2)
sk.connect(sys.argv[1])
sk.sendall((sys.argv[2] + chr(10)).encode())
try:
    sys.stdout.write(sk.recv(65536).decode())
except Exception:
    pass
sk.close()`

    function sendCommand(json) {
        if (!root.available) return;
        commandProc.command = ["bash", "-c",
            `for s in "${root.socketPrefix}"*.sock; do [ -S "$s" ] || continue; `
            + `python3 -c "$1" "$s" "$2" >/dev/null 2>&1; done`,
            "_", root.pySend, json];
        commandProc.running = false;
        commandProc.running = true;
    }

    function applyPauseState() {
        root.sendCommand(`{"command":["set_property","pause",${root.paused}]}`);
    }

    // Re-assert unpause briefly after closing Overview or starting mpvpaper
    // in case a prior pause IPC command was still in flight.
    Timer {
        id: resumeVerifyTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (root.available && !root.paused) {
                root.applyPauseState();
            }
        }
    }

    onAvailableChanged: {
        if (root.available) {
            // Fresh mpvpaper detected (or reconnected): never stay stuck from a prior auto-pause.
            if (!root.paused) {
                root.applyPauseState();
                resumeVerifyTimer.restart();
            }
        } else {
            root.mpvReportedPaused = false;
        }
    }

    onPausedChanged: {
        if (!root.available) return;
        root.applyPauseState();
        if (!root.paused) {
            resumeVerifyTimer.restart();
        } else {
            resumeVerifyTimer.stop();
        }
    }

    function setPaused(value) {
        root.manualPaused = Boolean(value);
        root.applyPauseState();
    }

    function toggle() { root.setPaused(!root.manualPaused); }
    function pause()  { root.setPaused(true); }
    function resume() { root.setPaused(false); }

    function refresh() {
        pollProc.running = false;
        pollProc.running = true;
    }

    // Pause while the full-screen Overview/launcher is open so typing stays
    // smooth, then restore the user's prior manual pause state on close.
    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen) {
                root.manualPausedBeforeUi = root.manualPaused;
                root.uiPaused = true;
            } else {
                root.uiPaused = false;
                root.manualPaused = root.manualPausedBeforeUi;
                if (!root.paused && root.available) {
                    root.applyPauseState();
                    resumeVerifyTimer.restart();
                }
            }
        }
    }

    Process { id: commandProc }

    // Checks whether an mpvpaper IPC socket is alive. IMPORTANT: never copy
    // `reply.data === true` into `root.manualPaused`, because `mpvpaper -p`
    // auto-pauses whenever a window covers the screen — copying that into
    // `manualPaused` permanently locked live wallpapers static!
    Process {
        id: pollProc
        running: true
        command: ["bash", "-c",
            `for s in "${root.socketPrefix}"*.sock; do [ -S "$s" ] || continue; `
            + `out=$(python3 -c "$1" "$s" '{"command":["get_property","pause"]}' 2>/dev/null | head -1); `
            + `[ -n "$out" ] && { printf '%s\n' "$out"; exit 0; }; done; exit 0`,
            "_", root.pyQuery]
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.trim();
                if (line === "") {
                    root.available = false;
                    return;
                }
                try {
                    const reply = JSON.parse(line);
                    root.available = reply.error === "success";
                    if (root.available) {
                        root.mpvReportedPaused = reply.data === true;
                    }
                } catch (e) {
                    root.available = false;
                }
            }
        }
    }

    Timer {
        running: root.available || Images.isVideoPath(Config.options.background.wallpaperPath)
        repeat: true
        interval: 4000
        onTriggered: pollProc.running = true
    }

    // Policies: a laptop on battery has better things to do than loop a video
    readonly property bool shouldPauseForPower: root.available
        && Battery.available && !Battery.isPluggedIn
        && (root.pauseOnBattery
            || (root.pauseBelowPercent > 0 && Battery.percentage * 100 <= root.pauseBelowPercent))

    onShouldPauseForPowerChanged: root.powerPaused = root.shouldPauseForPower

    IpcHandler {
        target: "livewallpaper"

        function status(): string {
            return JSON.stringify({
                available: root.available,
                paused: root.paused,
                manualPaused: root.manualPaused,
                powerPaused: root.powerPaused,
                uiPaused: root.uiPaused
            });
        }

        function toggle(): void { root.toggle(); }
        function pause(): void  { root.pause(); }
        function resume(): void { root.resume(); }
    }
}
