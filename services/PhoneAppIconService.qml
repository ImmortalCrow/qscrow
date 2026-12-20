pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Launcher icons for the Android apps listed in the phone panel.
 *
 * Stops cleanly and stays dormant if optional Python dependencies
 * (`pyaxmlparser`, `PIL`) are missing on the host system.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.phone?.scrcpy?.appMode?.showAppIcons ?? true
    readonly property string deviceId: KdeConnectService.activeDeviceId || "default"

    // package name -> icon file path, "" for apps whose icon cannot be resolved
    property var icons: ({})
    property bool available: true
    property string unavailableReason: ""

    readonly property var pending: new Set()
    property int outstanding: 0
    property int batchSize: 0
    readonly property bool fetching: root.outstanding > 0
    readonly property int fetched: Math.max(0, root.batchSize - root.outstanding)

    function iconFor(packageName: string): string {
        return root.icons[packageName] ?? ""
    }

    function fetchMissing(packages: var): void {
        if (!root.enabled || !root.available) return
        if (!KdeConnectService.adbReachable) return
        if (!iconProc.running || !iconProc.processId) return

        const wanted = Array.from(packages ?? []).filter(name => name && !root.icons[name] && !root.pending.has(name))
        if (wanted.length === 0) return

        wanted.forEach(name => {
            root.pending.add(name)
            root._sendToDevice({
                "cmd": "fetch",
                "package": name,
                "deviceId": root.deviceId
            })
        })
        root.batchSize += wanted.length
        root.outstanding = root.pending.size
    }

    function loadCached(): void {
        if (!root.available) return
        root._send({
            "cmd": "cached",
            "deviceId": root.deviceId
        })
    }

    function clearCache(): void {
        root.icons = ({})
        root._resetProgress()
        if (!root.available) return
        root._send({
            "cmd": "clear",
            "deviceId": root.deviceId
        })
    }

    function _send(message: var): void {
        if (!root.available || !iconProc.running || !iconProc.processId) return
        message.target_args = KdeConnectService.adbTargetArgs() || []
        try {
            iconProc.write(JSON.stringify(message) + "\n")
        } catch (e) {
            console.warn("[PhoneAppIconService] write failed:", e)
        }
    }

    function _sendToDevice(message: var): void {
        if (!root.available || !iconProc.running) return
        KdeConnectService.withAdbTarget(args => {
            if (!root.available || !iconProc.running || !iconProc.processId) return
            message.target_args = args || []
            try {
                iconProc.write(JSON.stringify(message) + "\n")
            } catch (e) {
                console.warn("[PhoneAppIconService] write failed:", e)
            }
        })
    }

    function _resetProgress(): void {
        root.pending.clear()
        root.outstanding = 0
        root.batchSize = 0
    }

    function _settle(packageName: string): void {
        root.pending.delete(packageName)
        root.outstanding = root.pending.size
        if (root.outstanding === 0) root.batchSize = 0
    }

    function _store(packageName: string, path: string): void {
        root._settle(packageName)
        const next = Object.assign({}, root.icons)
        next[packageName] = path
        root.icons = next
    }

    onDeviceIdChanged: {
        root.icons = ({})
        root._resetProgress()
        root.loadCached()
    }

    Process {
        id: iconProc
        stdinEnabled: true
        command: ProcUtils.pdeath(["python3", Quickshell.shellPath("scripts/phone/android_icon_extractor.py")])
        running: root.enabled && root.available && (Config.options?.sidebar?.phone?.enable ?? true)

        onStarted: {
            Qt.callLater(() => root.loadCached())
        }

        onExited: {
            root._resetProgress()
        }

        stdout: SplitParser {
            onRead: data => {
                const raw = String(data || "").trim()
                if (!raw) return
                try {
                    const msg = JSON.parse(raw)
                    if (msg.event === "icon") {
                        if (msg.retry) root._settle(msg.package)
                        else root._store(msg.package, msg.path || "")
                    } else if (msg.event === "cached") {
                        root.icons = Object.assign({}, root.icons, msg.icons || {})
                    } else if (msg.event === "cleared") {
                        root.icons = ({})
                    } else if (msg.event === "unavailable") {
                        root.available = false
                        root.unavailableReason = msg.reason || ""
                        root._resetProgress()
                    }
                } catch (e) {
                    console.warn("[PhoneAppIconService] JSON error:", e)
                }
            }
        }

        stderr: SplitParser {
            onRead: data => {
                if (String(data || "").trim().length > 0)
                    console.warn("[PhoneAppIconService stderr]", data)
            }
        }
    }
}
