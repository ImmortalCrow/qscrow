pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common

/**
 * Retired/dormant Phone Microphone service stub.
 *
 * The previous DroidCam/scrcpy mic service swapped the system default
 * PipeWire sink to a null-sink (`DroidCam-Mic`) and polled `pactl` every
 * 120ms, risking system-wide audio loss on crashes. Kept as a zero-overhead
 * backwards-compatible singleton with a one-shot startup guard to restore
 * any leftover `DroidCam-Mic` default sink from a prior session.
 */
Singleton {
    id: root

    readonly property bool available: false
    readonly property bool running: false
    readonly property bool connecting: false
    readonly property bool muted: false
    readonly property bool monitorEnabled: false
    readonly property string pulseSource: ""
    readonly property string activeIp: ""
    readonly property int activePort: 4748
    readonly property int micGain: 100
    property string lastError: ""
    readonly property bool defaultOverridden: false
    readonly property real peakVolumePercent: 0.0
    readonly property real peakVolumeDb: -96.0
    readonly property string previousDefaultSource: ""
    readonly property int elapsedMs: 0
    readonly property int sessionPid: 0
    readonly property int sessionStartedAt: 0
    readonly property bool pactlPresent: false
    readonly property bool scrcpyPresent: false
    readonly property bool droidcamCliPresent: false
    readonly property string detectedDistro: "arch"
    readonly property var missingDeps: []

    signal stateChanged()
    signal errorOccurred(string message)
    signal criticalDepMissing(string depName, string message)

    Component.onCompleted: {
        GlobalStates.phoneMicRunning = false
        Qt.callLater(root._recoverLeftoverSinkIfAny)
    }

    function _recoverLeftoverSinkIfAny(): void {
        const saved = String(Persistent.states?.phoneMic?.originalDefaultSink ?? "").trim()
        if (saved.length === 0 || saved === "DroidCam-Mic") return
        if (!/^[A-Za-z0-9_.:@-]+$/.test(saved)) return
        restoreSinkProc.targetSink = saved
        restoreSinkProc.running = true
    }

    Process {
        id: restoreSinkProc
        property string targetSink: ""
        running: false
        command: ["pactl", "get-default-sink"]
        stdout: StdioCollector {
            onStreamFinished: {
                const current = String(this.text).trim()
                if (current === "DroidCam-Mic" && restoreSinkProc.targetSink.length > 0) {
                    Quickshell.execDetached(["pactl", "set-default-sink", restoreSinkProc.targetSink])
                }
                if (Persistent.states?.phoneMic) {
                    Persistent.states.phoneMic.originalDefaultSink = ""
                }
            }
        }
    }

    function refresh(): void {}

    function startMic(): void {
        root.lastError = Translation.tr("Phone microphone routing is disabled for audio stability")
        root.errorOccurred(root.lastError)
    }

    function stopMic(): void {
        GlobalStates.phoneMicRunning = false
    }

    function toggleMic(): void { root.startMic() }
    function toggleMute(): void {}
    function setGain(percent: int): void {}
    function overrideDefaultSource(): void {}
    function restoreDefaultSource(): void {}
    function toggleMonitor(): void {}

    IpcHandler {
        target: "phoneMic"
        function status(): string {
            return JSON.stringify({
                available: false,
                running: false,
                connecting: false,
                muted: false,
                lastError: root.lastError
            })
        }
        function toggle(): void { root.toggleMic() }
        function mute(): void {}
    }
}
