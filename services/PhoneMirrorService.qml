pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.services

/**
 * Retired sidebar-embedded mirror service + safe ADB navigation key helpers.
 *
 * The previous Wayland `ScreencopyView` + Hyprland-Lua window-parking +
 * pointer-hole embed hack caused repeated screencopy failures, infinite retry
 * loops, missing-window-rule glitches, and sidebar lockups. Native `scrcpy`
 * windows via `PhoneScrcpyService.openMirrorWindow()` are used instead.
 *
 * All public properties and ADB key methods remain intact and safe for any
 * existing callers.
 */
Singleton {
    id: root

    readonly property string sessionId: "embed"
    readonly property string sessionType: "embed"
    readonly property string windowTitle: "ii-phone-embed-embed"

    // Legacy embed lease properties (inert: never spawns ScreencopyView or
    // touches Hyprland window placement / policiesPointerHole).
    property bool wanted: false
    property bool touchWanted: false
    property rect touchRect: Qt.rect(0, 0, 0, 0)
    property string layerNamespace: ""
    property string screenName: ""
    property int cornerRadius: 0

    readonly property bool running: false
    readonly property bool launching: false
    readonly property string lastError: ""
    readonly property bool available: false
    readonly property var toplevel: null
    readonly property bool attached: false

    // Phone geometry (read on demand for window aspect hints if needed)
    property int deviceWidth: 0
    property int deviceHeight: 0
    readonly property real deviceAspect: (deviceWidth > 0 && deviceHeight > 0)
        ? (deviceWidth / deviceHeight)
        : (9 / 20)

    Component.onCompleted: {
        // Ensure no stale pointer hole or hold-open lock remains from an
        // earlier reload.
        GlobalStates.policiesPointerHole = Qt.rect(0, 0, 0, 0)
    }

    function sendKey(keycode: string): void {
        if (!keycode) return
        KdeConnectService.adbSendKey(keycode)
    }

    function goHome(): void { KdeConnectService.adbHome() }
    function goBack(): void { KdeConnectService.adbBack() }
    function goRecents(): void { KdeConnectService.adbRecents() }
    function togglePower(): void { KdeConnectService.adbTogglePower() }
    function volumeUp(): void { KdeConnectService.adbChangeVolume(1) }
    function volumeDown(): void { KdeConnectService.adbChangeVolume(-1) }

    function openNotifications(): void {
        KdeConnectService.adbExpandNotifications()
    }

    function detachToWindow(): void {
        PhoneScrcpyService.openMirrorWindow()
    }

    function release(): void {
        root.wanted = false
        root.touchWanted = false
        GlobalStates.policiesPointerHole = Qt.rect(0, 0, 0, 0)
    }

    function reassertGeometry(): void {}

    property bool _sizeProbeQueued: false

    Process {
        id: deviceSizeProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const found = String(this.text || "").match(/(\d+)x(\d+)/g)
                if (!found || found.length === 0) return
                const last = found[found.length - 1].split("x")
                root.deviceWidth = parseInt(last[0], 10) || 0
                root.deviceHeight = parseInt(last[1], 10) || 0
            }
        }
        onExited: {
            if (root._sizeProbeQueued) {
                root._sizeProbeQueued = false
                root._probeDeviceSize()
            }
        }
    }

    function _probeDeviceSize(): void {
        if (!KdeConnectService.adbReachable) return
        if (deviceSizeProc.running) {
            root._sizeProbeQueued = true
            return
        }
        deviceSizeProc.command = ["timeout", "4", "adb"]
            .concat(KdeConnectService.adbTargetArgs())
            .concat(["shell", "wm", "size"])
        deviceSizeProc.running = true
    }
}
