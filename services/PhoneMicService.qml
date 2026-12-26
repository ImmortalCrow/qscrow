pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Phone-as-Microphone via scrcpy + PipeWire null sink (DroidCam-Mic.monitor),
 * integrated with qscrow's KdeConnectService / ADB link and Config.options.phone.microphone.
 */
Singleton {
    id: root

    property bool scrcpyPresent: false
    property bool pactlPresent: false
    property bool checked: false

    readonly property bool available: root.scrcpyPresent && root.pactlPresent
    readonly property bool deviceReachable: KdeConnectService.adbReachable
    readonly property string serial: String(KdeConnectService.resolvedAdbSerial ?? "").trim()

    property bool connecting: false
    property bool active: false
    property bool muted: false
    property int gain: Config.options.phone?.microphone?.micGain ?? 100
    property bool isDefaultInput: false
    property string previousDefaultSource: ""
    property string pulseSource: ""
    property int sessionPid: 0
    property int startedAt: 0
    property string lastError: ""

    readonly property string sinkName: "DroidCam-Mic"
    readonly property string sessionScript: `${Directories.scriptPath}/phone/droidcam_session.sh`
    readonly property string setupScript: `${Directories.scriptPath}/phone/setup_droidcam_input.sh`
    readonly property string teardownScript: `${Directories.scriptPath}/phone/teardown_droidcam_input.sh`

    property int _swapChecks: 0

    function refreshCapabilities(): void {
        if (!capProc.running)
            capProc.running = true
    }

    function start(): void {
        if (root.connecting || root.active) return
        if (!root.available) {
            root.lastError = Translation.tr("scrcpy or pactl is not installed")
            return
        }
        if (!root.deviceReachable) {
            root.lastError = Translation.tr("No ADB phone connected. Connect via USB or Wireless ADB first.")
            return
        }
        root.lastError = ""
        root.connecting = true
        root._swapChecks = 0
        setupSinkProc.command = ["bash", root.setupScript]
        setupSinkProc.running = true
    }

    function stop(): void {
        swapPollTimer.stop()
        root.connecting = false
        if (root.isDefaultInput)
            root.restoreDefaultInput()
        root._restoreDefaultSink()
        stopProc.command = ["bash", root.sessionScript, "stop", "scrcpy-mic"]
        stopProc.running = true
    }

    function toggle(): void {
        if (root.active || root.connecting) root.stop()
        else root.start()
    }

    function toggleMute(): void {
        if (!root.active || root.pulseSource.length === 0) return
        root.muted = !root.muted
        Quickshell.execDetached(["pactl", "set-source-mute", root.pulseSource, root.muted ? "1" : "0"])
    }

    function setGain(percent): void {
        const clamped = Math.max(0, Math.min(200, Math.round(percent)))
        root.gain = clamped
        Config.options.phone.microphone.micGain = clamped
        if (root.active && root.pulseSource.length > 0)
            Quickshell.execDetached(["pactl", "set-source-volume", root.pulseSource, String(clamped) + "%"])
    }

    function setAsDefaultInput(): void {
        if (!root.active || root.pulseSource.length === 0) return
        getPrevSourceProc.running = true
    }

    function restoreDefaultInput(): void {
        if (root.previousDefaultSource.length > 0)
            Quickshell.execDetached(["pactl", "set-default-source", root.previousDefaultSource])
        root.isDefaultInput = false
        root.previousDefaultSource = ""
    }

    function _restoreDefaultSink(): void {
        const saved = String(Persistent.states.phoneMic.originalDefaultSink ?? "").trim()
        if (saved.length > 0 && saved !== root.sinkName) {
            Quickshell.execDetached(["pactl", "set-default-sink", saved])
        }
        Persistent.states.phoneMic.originalDefaultSink = ""
    }

    function _fail(msg): void {
        swapPollTimer.stop()
        root.connecting = false
        root.active = false
        root.lastError = msg
        root._restoreDefaultSink()
        Quickshell.execDetached(["bash", root.sessionScript, "stop", "scrcpy-mic"])
        Quickshell.execDetached(["bash", root.teardownScript])
    }

    function pollStatus(): void {
        if (!statusProc.running) {
            statusProc.command = ["bash", root.sessionScript, "status", "scrcpy-mic"]
            statusProc.running = true
        }
    }

    Timer {
        id: swapPollTimer
        interval: 250
        repeat: true
        onTriggered: {
            root._swapChecks++
            if (!checkStreamProc.running)
                checkStreamProc.running = true
        }
    }

    Timer {
        id: watchdogTimer
        interval: 3000
        repeat: true
        running: root.active
        onTriggered: root.pollStatus()
    }

    Process {
        id: capProc
        command: ["bash", "-lc", "command -v scrcpy >/dev/null 2>&1 && echo SCRCPY=1 || echo SCRCPY=0; command -v pactl >/dev/null 2>&1 && echo PACTL=1 || echo PACTL=0"]
        stdout: StdioCollector {
            onStreamFinished: {
                const text = this.text || ""
                root.scrcpyPresent = text.indexOf("SCRCPY=1") >= 0
                root.pactlPresent = text.indexOf("PACTL=1") >= 0
                root.checked = true
            }
        }
    }

    Process {
        id: setupSinkProc
        stdout: StdioCollector {
            onStreamFinished: {
                const src = (this.text || "").trim().split("\n")[0] || ""
                if (src.length === 0) {
                    root._fail(Translation.tr("Failed to create virtual microphone sink (DroidCam-Mic)"))
                    return
                }
                root.pulseSource = src
                getOrigSinkProc.running = true
            }
        }
    }

    Process {
        id: getOrigSinkProc
        command: ["pactl", "get-default-sink"]
        stdout: StdioCollector {
            onStreamFinished: {
                const orig = (this.text || "").trim()
                if (orig.length > 0 && orig !== root.sinkName)
                    Persistent.states.phoneMic.originalDefaultSink = orig
                setTempSinkProc.running = true
            }
        }
    }

    Process {
        id: setTempSinkProc
        command: ["pactl", "set-default-sink", root.sinkName]
        onExited: {
            const args = ["bash", root.sessionScript, "launch", "scrcpy-mic",
                "scrcpy", "--no-video", "--no-window", "--audio-source=mic", "--audio-buffer=50"]
            if (root.serial.length > 0) {
                args.push("-s", root.serial)
            }
            launchProc.command = args
            launchProc.running = true
        }
    }

    Process {
        id: launchProc
        stdout: StdioCollector {
            onStreamFinished: {
                const pid = parseInt((this.text || "").trim()) || 0
                if (pid > 0) {
                    root.sessionPid = pid
                    root.startedAt = Math.floor(Date.now() / 1000)
                    swapPollTimer.start()
                } else {
                    root._fail(Translation.tr("Failed to launch scrcpy audio stream"))
                }
            }
        }
    }

    Process {
        id: checkStreamProc
        command: ["pactl", "list", "sink-inputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = /scrcpy/i.test(this.text || "")
                if (found || root._swapChecks >= 14) {
                    swapPollTimer.stop()
                    root._restoreDefaultSink()
                    if (found) {
                        root.connecting = false
                        root.active = true
                        root.muted = false
                        Quickshell.execDetached(["pactl", "set-source-volume", root.pulseSource, String(root.gain) + "%"])
                        if (Config.options.phone?.microphone?.setAsDefault)
                            root.setAsDefaultInput()
                    } else {
                        root.pollStatus()
                    }
                }
            }
        }
    }

    Process {
        id: getPrevSourceProc
        command: ["pactl", "get-default-source"]
        stdout: StdioCollector {
            onStreamFinished: {
                const prev = (this.text || "").trim()
                if (prev.length > 0 && prev !== root.pulseSource)
                    root.previousDefaultSource = prev
                Quickshell.execDetached(["pactl", "set-default-source", root.pulseSource])
                root.isDefaultInput = true
            }
        }
    }

    Process {
        id: statusProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const doc = JSON.parse((this.text || "").trim())
                    const alive = doc.alive === true || doc.alive === "true"
                    if (alive) {
                        root.active = true
                        root.connecting = false
                        root.sessionPid = parseInt(doc.pid) || root.sessionPid
                        root.startedAt = parseInt(doc.started) || root.startedAt
                    } else {
                        if (root.connecting)
                            root._fail(Translation.tr("scrcpy microphone stream exited. Android 11+ is required for audio forwarding."))
                        else {
                            root.active = false
                            root.sessionPid = 0
                        }
                    }
                } catch (e) {
                    root.active = false
                    root.connecting = false
                }
            }
        }
    }

    Process {
        id: stopProc
        onExited: {
            root.active = false
            root.connecting = false
            root.muted = false
            root.sessionPid = 0
            root.startedAt = 0
            Quickshell.execDetached(["bash", root.teardownScript])
        }
    }

    Component.onCompleted: {
        root.refreshCapabilities()
        root.pollStatus()
    }
}
