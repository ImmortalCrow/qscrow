pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common

/**
 * Retired/dormant Phone Camera service stub.
 *
 * DroidCam (`droidcam-cli` + `v4l2loopback`) is not installed on this system
 * and previously ran periodic background shell probes every 30s. Kept as a
 * zero-overhead backwards-compatible singleton so any legacy IPC or QML
 * reference resolves cleanly without crashes or polling.
 */
Singleton {
    id: root

    readonly property bool available: false
    readonly property bool running: false
    readonly property bool connecting: false
    readonly property string videoDevice: ""
    readonly property string activeIp: ""
    readonly property int activePort: 4747
    property string lastError: ""
    readonly property int elapsedMs: 0
    readonly property bool droidcamCliPresent: false
    readonly property bool v4l2loopbackLoaded: false
    readonly property bool v4l2loopbackInstalled: false
    readonly property bool v4lUtilsPresent: false
    readonly property bool mpvPresent: false
    readonly property string detectedDistro: "arch"
    readonly property var missingDeps: []

    signal stateChanged()
    signal errorOccurred(string message)
    signal criticalDepMissing(string depName, string message)

    Component.onCompleted: {
        GlobalStates.phoneCameraRunning = false
    }

    function refresh(): void {}

    function startCamera(): void {
        root.lastError = Translation.tr("Phone webcam is disabled (droidcam-cli not installed)")
        root.errorOccurred(root.lastError)
    }

    function stopCamera(): void {
        GlobalStates.phoneCameraRunning = false
    }

    function toggleCamera(): void {
        root.startCamera()
    }

    function toggleMirror(): void {}
    function setRotation(degrees: int): void {}
    function flipCamera(): void {}
    function openExternalPreview(): void {}

    IpcHandler {
        target: "phoneCamera"
        function status(): string {
            return JSON.stringify({
                available: false,
                running: false,
                connecting: false,
                lastError: root.lastError
            })
        }
        function toggle(): void { root.toggleCamera() }
        function flip(): void {}
    }
}
