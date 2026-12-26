pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common

/**
 * Phone-as-Webcam via scrcpy + v4l2loopback, integrated with qscrow's
 * KdeConnectService / ADB link and Config.options.phone.webcam.
 */
Singleton {
    id: root

    property bool scrcpyPresent: false
    property bool v4l2LoopbackPresent: false
    property string loopbackDevice: ""
    property bool checked: false

    readonly property bool available: root.scrcpyPresent && root.v4l2LoopbackPresent && root.loopbackDevice.length > 0
    readonly property bool deviceReachable: KdeConnectService.adbReachable
    readonly property string serial: String(KdeConnectService.resolvedAdbSerial ?? "").trim()

    property bool connecting: false
    property bool active: false
    onActiveChanged: GlobalStates.phoneCameraRunning = root.active
    property int sessionPid: 0
    property int startedAt: 0
    property string lastError: ""
    readonly property bool previewRunning: previewProc.running

    readonly property string sessionScript: `${Directories.scriptPath}/phone/droidcam_session.sh`

    function refreshCapabilities(): void {
        if (!capProc.running)
            capProc.running = true
    }

    function _captureOrientation(conf): string {
        const c = conf ?? {}
        const rot = Number(c.rotateDegrees ?? 0)
        const upright = ((rot % 360) + 360) % 360
        return c.mirrorHorizontally ? ("flip" + ((360 - upright) % 360)) : String(upright)
    }

    function _buildScrcpyArgs(dev): var {
        const c = Config.options.phone?.webcam ?? {}
        const facing = String(c.cameraFacing ?? "front").trim()
        const res = String(c.resolution ?? "1280x720").trim() || "1280x720"
        const fps = Number(c.fps ?? 30)
        const bitrate = String(c.bitrate ?? "4M").trim()
        const args = [
            "scrcpy",
            "--video-source=camera",
            "--camera-size=" + res,
            "--v4l2-sink=" + dev,
            "--capture-orientation=" + root._captureOrientation(c),
            "--no-window", "--no-control", "--no-audio"
        ]
        if (facing === "front" || facing === "back" || facing === "external")
            args.push("--camera-facing=" + facing)
        if (fps > 0)
            args.push("--camera-fps=" + String(fps))
        if (bitrate.length > 0)
            args.push("--video-bit-rate=" + bitrate)
        if (root.serial.length > 0)
            args.push("-s", root.serial)
        return args
    }

    function start(): void {
        if (root.connecting || root.active) return
        if (!root.scrcpyPresent) {
            root.lastError = Translation.tr("scrcpy is not installed")
            return
        }
        if (!root.v4l2LoopbackPresent || root.loopbackDevice.length === 0) {
            root.lastError = Translation.tr("No v4l2loopback device found. Load it with: sudo modprobe v4l2loopback video_nr=10 card_label=\"Phone Webcam\" exclusive_caps=1")
            return
        }
        if (!root.deviceReachable) {
            root.lastError = Translation.tr("No ADB phone connected. Connect via USB or Wireless ADB first.")
            return
        }
        root.lastError = ""
        root.connecting = true
        const scrcpyArgs = root._buildScrcpyArgs(root.loopbackDevice)
        launchProc.command = ["bash", root.sessionScript, "launch", "video"].concat(scrcpyArgs)
        launchProc.running = true
    }

    function stop(): void {
        root.closePreview()
        root.connecting = false
        stopProc.command = ["bash", root.sessionScript, "stop", "video"]
        stopProc.running = true
    }

    function toggle(): void {
        if (root.active || root.connecting) root.stop()
        else root.start()
    }

    function flip(): void {
        const cur = String(Config.options.phone.webcam.cameraFacing ?? "front")
        Config.options.phone.webcam.cameraFacing = (cur === "front") ? "back" : "front"
        if (root.active) {
            root.stop()
            restartTimer.restart()
        }
    }

    function applyAndRestart(): void {
        if (root.active) {
            root.stop()
            restartTimer.restart()
        }
    }

    function openPreview(): void {
        if (previewProc.running || root.loopbackDevice.length === 0) return
        previewProc.command = [
            "mpv",
            "--title=Phone Webcam Preview",
            "--no-audio",
            "--profile=low-latency",
            "--untimed",
            "--demuxer-lavf-format=video4linux2",
            "av://v4l2:" + root.loopbackDevice
        ]
        previewProc.running = true
    }

    function closePreview(): void {
        if (previewProc.running)
            previewProc.running = false
    }

    function pollStatus(): void {
        if (!statusProc.running) {
            statusProc.command = ["bash", root.sessionScript, "status", "video"]
            statusProc.running = true
        }
    }

    Timer {
        id: restartTimer
        interval: 600
        repeat: false
        onTriggered: root.start()
    }

    Timer {
        id: watchdogTimer
        interval: 3000
        repeat: true
        running: root.active || root.connecting
        onTriggered: root.pollStatus()
    }

    Process {
        id: capProc
        command: ["bash", "-lc", "command -v scrcpy >/dev/null 2>&1 && echo SCRCPY=1 || echo SCRCPY=0; v4l2-ctl --list-devices 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const text = this.text || ""
                root.scrcpyPresent = text.indexOf("SCRCPY=1") >= 0
                let inLoopback = false
                let dev = ""
                const lines = text.split("\n")
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].replace(/\s+$/, "")
                    if (line.length === 0) continue
                    if (/^\s+\/dev\/video\d+/.test(line)) {
                        if (inLoopback) { dev = line.trim(); break }
                        continue
                    }
                    inLoopback = /platform:v4l2loopback/.test(line)
                }
                root.loopbackDevice = dev
                root.v4l2LoopbackPresent = dev.length > 0
                root.checked = true
            }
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
                    verifyTimer.restart()
                } else {
                    root.connecting = false
                    root.active = false
                    root.lastError = Translation.tr("Failed to launch scrcpy camera stream")
                }
            }
        }
    }

    Timer {
        id: verifyTimer
        interval: 1500
        repeat: false
        onTriggered: root.pollStatus()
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
                            root.lastError = Translation.tr("scrcpy camera stream exited immediately. Ensure USB/ADB debugging is unlocked and v4l2loopback has exclusive_caps=1.")
                        root.active = false
                        root.connecting = false
                        root.sessionPid = 0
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
            root.sessionPid = 0
            root.startedAt = 0
        }
    }

    Process {
        id: previewProc
    }

    Component.onCompleted: {
        root.refreshCapabilities()
        root.pollStatus()
    }
}
