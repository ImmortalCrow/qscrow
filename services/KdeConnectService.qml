pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.services
import qs
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * KDE Connect + ADB bridge for the left sidebar "Phone" tab.
 *
 * - Runs `scripts/kdeconnect/monitor.py` (Gio.DBus) for real-time devices,
 *   battery, signal, notifications, remote keyboard, and pairing events.
 * - Uses direct argv calls (`kdeconnect-cli`, `qdbus6`, `busctl`, `adb`,
 *   `python3`) with strict input validation — zero shell interpolation of
 *   device IDs, notification IDs, phone numbers, URLs, or file paths.
 * - Uses single-flight Process guards (never synchronously kills & restarts
 *   running Process instances) and bounded timeouts on all ADB/D-Bus calls.
 * - Unifies scrcpy mirror state with `PhoneScrcpyService`.
 */
Singleton {
    id: root

    // ─── Core KDE Connect state ─────────────────────────────
    property bool available: false
    property bool ready: false
    readonly property bool hasDevices: devices.length > 0

    property string activeDeviceId: ""
    onActiveDeviceIdChanged: {
        if (root.activeDeviceId && root.notifications.length === 0) {
            const cached = root._getCachedNotifications(root.activeDeviceId)
            if (cached.length > 0) root.notifications = cached
        }
        root._probeAdbDeviceName()
        root._pickMdnsHost()
    }

    property var devices: []
    readonly property var activeDevice: root._findDevice(root.activeDeviceId)

    readonly property var recentDevices: root._computeRecentDevices()
    function _computeRecentDevices() {
        const phoneObj = Persistent.states?.sidebar?.policies?.phone
        const ids = phoneObj ? (phoneObj.recentDeviceIds || []) : []
        const out = []
        for (let i = 0; i < ids.length; i++) {
            const id = ids[i]
            if (id === root.activeDeviceId) continue
            const d = root._findDevice(id)
            if (d && d.paired) out.push(d)
        }
        return out.slice(0, 4)
    }

    readonly property bool activeReachable: root.activeDevice
        ? (root.activeDevice.reachable === true)
        : false
    onActiveReachableChanged: root._checkWirelessAdbLink()

    readonly property bool activeHasNotifications: root.activeDeviceId !== ""
        && root._devicePlugins(root.activeDeviceId).indexOf("kdeconnect_notifications") >= 0

    // ─── Unified scrcpy mirror state (delegated to PhoneScrcpyService) ──
    readonly property bool scrcpyAvailable: root._scrcpyAvailable || PhoneScrcpyService.available
    readonly property bool scrcpyRunning: PhoneScrcpyService.mirrorRunning
    readonly property bool scrcpyLaunching: PhoneScrcpyService.mirrorLaunching
    readonly property int scrcpyElapsedMs: PhoneScrcpyService.mirrorElapsedMs
    readonly property string scrcpyLaunchError: PhoneScrcpyService.mirrorLaunchError

    // ─── ADB state ──────────────────────────────────────────
    property bool adbPresent: false
    property bool adbReachable: false
    property int adbDeviceCount: 0
    property string resolvedAdbSerial: ""
    property string adbDeviceName: ""
    property string _adbDeviceNameFor: ""
    property string _adbDeviceNameTarget: ""

    /** "usb" | "wireless" | "" */
    readonly property string adbConnectionType: !root.adbReachable ? ""
        : (root.resolvedAdbSerial.indexOf(":") >= 0 ? "wireless" : "usb")

    /** Busy flag & feedback strings for wireless ADB pairing/connect UI. */
    property bool adbBusy: false
    property string adbLastStatus: ""
    property string adbLastError: ""

    readonly property string activeDeviceDisplayName: {
        if (root.activeDeviceId !== "" && root._adbDeviceNameFor === root.activeDeviceId
            && root.adbDeviceName !== "")
            return root.adbDeviceName
        return root.activeDevice ? root.activeDevice.name : ""
    }

    property string mdnsWirelessHost: ""
    property string pinnedAdbHost: ""
    property string _pinAttemptedFor: ""

    readonly property string resolvedWirelessHost: {
        root.devices
        root.activeDeviceId
        root.mdnsWirelessHost
        const c = Config.options?.phone?.scrcpy ?? null
        if (c) {
            c.autoWirelessIp
            c.wirelessIp
            c.wirelessPort
        }
        return root._resolveWirelessHost(root.activeDeviceId)
    }

    // ─── Notifications & pairing ────────────────────────────
    property var notifications: []
    readonly property int notificationCount: notifications.length
    readonly property string liveRelayMarker: "iilive1:"
    readonly property var liveUpdates: []
    function isLiveRelay(n) { return false }

    onNotificationsChanged: {
        if (root.ready) cacheSaveTimer.restart()
    }

    property var pendingPairRequests: []
    property var _notificationsCache: ({})

    property real _timeTick: 0
    Timer {
        interval: 30000
        repeat: true
        running: root.ready && root._enabled
        onTriggered: root._timeTick = Date.now()
    }

    readonly property var groupsByAppName: {
        const groups = {}
        notifications.forEach(n => {
            const key = n.appName || n.summary || Translation.tr("Unknown")
            if (!groups[key]) {
                groups[key] = {
                    appName: key,
                    appIcon: n.iconPath || "",
                    notifications: [],
                    time: 0
                }
            }
            groups[key].notifications.push(n)
            if (n.time > groups[key].time)
                groups[key].time = n.time
        })
        for (const key in groups) {
            groups[key].notifications.sort((a, b) => (b.time || 0) - (a.time || 0))
        }
        return groups
    }

    readonly property list<string> appNameList: {
        return Object.keys(groupsByAppName).sort((a, b) => {
            return groupsByAppName[b].time - groupsByAppName[a].time
        })
    }

    // ─── Signals ────────────────────────────────────────────
    signal devicePairingRequested(string devId, string name)
    signal deviceShareReceived(string devId, string url)
    signal callEvent(string devId, string state, string number, string contact)
    signal actionFeedback(string message, bool ok)
    signal activeDeviceLostDuringUse(string devId)
    signal activeDeviceBatteryLow(string devId, int charge)
    signal activeDeviceBatteryRecovered(string devId, int charge)
    signal criticalDepMissing(string depName, string message)
    signal adbPairResult(bool ok, string message)
    signal adbConnectResult(bool ok, string message)

    property int _previousBattery: -1
    property bool _lowBatteryNotified: false

    readonly property string _scriptPath: FileUtils.trimFileProtocol(Directories.scriptPath + "/kdeconnect/monitor.py")
    readonly property string _fetchNotifsScriptPath: FileUtils.trimFileProtocol(Directories.scriptPath + "/kdeconnect/fetch_notifications.py")

    // ─── IPC ────────────────────────────────────────────────
    IpcHandler {
        target: "kdeconnect"

        function status(): string {
            const dev = KdeConnectService.activeDevice
            return JSON.stringify({
                available: KdeConnectService.available,
                ready: KdeConnectService.ready,
                persistentReady: Persistent.ready,
                scrcpyAvailable: KdeConnectService.scrcpyAvailable,
                adbPresent: KdeConnectService.adbPresent,
                adbReachable: KdeConnectService.adbReachable,
                adbConnectionType: KdeConnectService.adbConnectionType,
                resolvedAdbSerial: KdeConnectService.resolvedAdbSerial,
                devicesCount: KdeConnectService.devices.length,
                activeDeviceId: KdeConnectService.activeDeviceId,
                activeReachable: KdeConnectService.activeReachable,
                activeName: dev ? dev.name : "(none)",
                activeBattery: dev ? dev.charge : -1,
                notificationsCount: KdeConnectService.notificationCount,
                monitorRunning: monitorProc.running,
            })
        }

        function ping(devId: string): void {
            KdeConnectService.sendPing(devId || KdeConnectService.activeDeviceId, "Ping from desktop")
        }

        function shareFile(devId: string, path: string): void {
            KdeConnectService.shareUrl(devId || KdeConnectService.activeDeviceId, root._fileUrl(path))
        }
    }

    // ─── Service lifecycle ──────────────────────────────────
    readonly property bool _phoneEnabled: Config.options?.sidebar?.phone?.enable ?? true
    readonly property bool _enabled: root._phoneEnabled
        && (Config.options?.phone?.kdeconnectEnabled ?? true)
    readonly property bool serviceEnabled: root._enabled

    on_PhoneEnabledChanged: {
        if (root._phoneEnabled) {
            if (!checkScrcpyProc.running) checkScrcpyProc.running = true
            if (!checkAdbProc.running) checkAdbProc.running = true
            if (root._adbProbeWanted) root._probeAdb()
        } else {
            adbPinTimer.stop()
            mdnsReconnectTimer.stop()
            root._adbProbeQueued = false
            root.adbReachable = false
            root.resolvedAdbSerial = ""
            root.pinnedAdbHost = ""
            root.adbDeviceCount = 0
        }
    }

    Component.onCompleted: {
        if (Persistent.ready) root._restorePersistedState()
        // Always probe ADB/scrcpy when Phone tab is enabled, even if KDE Connect is toggled off.
        if (Config.options?.sidebar?.phone?.enable ?? true) {
            checkScrcpyProc.running = true
            checkAdbProc.running = true
        }
        if (!root._enabled) return
        detectDistroProc.running = true
        checkAvailabilityProc.running = true
    }

    on_EnabledChanged: {
        if (root._enabled) {
            root._monitorBackoffMs = 4000
            detectDistroProc.running = true
            checkAvailabilityProc.running = true
            if (!checkScrcpyProc.running) checkScrcpyProc.running = true
            if (!checkAdbProc.running) checkAdbProc.running = true
        } else {
            restartTimer.stop()
            monitorProc.running = false
            root.ready = false
            root.devices = []
            root.notifications = []
            root.pendingPairRequests = []
        }
    }

    // ─── Tool & dependency detection ────────────────────────
    property bool _scrcpyAvailable: false
    property bool pythonDbusPresent: true
    property string detectedDistro: "arch"
    readonly property var scrcpyMissingDeps: {
        const deps = []
        if (!root.scrcpyAvailable)
            deps.push({
                key: "scrcpy",
                name: Translation.tr("scrcpy"),
                description: Translation.tr("Mirrors your phone screen in a native window."),
                present: false,
                installCommands: ({ arch: "sudo pacman -S scrcpy", fedora: "sudo dnf install scrcpy", debian: "sudo apt install scrcpy" })
            })
        if (!root.adbPresent)
            deps.push({
                key: "android-tools",
                name: Translation.tr("android-tools (adb)"),
                description: Translation.tr("Required for USB/Wireless ADB, screenshot, remote keys, and app launching."),
                present: false,
                installCommands: ({ arch: "sudo pacman -S android-tools", fedora: "sudo dnf install android-tools", debian: "sudo apt install android-tools-adb" })
            })
        return deps
    }

    Process {
        id: checkAvailabilityProc
        running: false
        command: ["sh", "-c", "command -v kdeconnect-cli >/dev/null 2>&1"]
        onExited: (code, status) => {
            root.available = (code === 0)
            if (root.available && root._enabled) {
                root.startMonitor()
            } else if (!root.available && root._enabled) {
                root.criticalDepMissing("kdeconnect-cli",
                    Translation.tr("KDE Connect is not installed — phone integration requires it"))
            }
        }
    }

    Process {
        id: checkScrcpyProc
        running: false
        command: ["sh", "-c", "command -v scrcpy >/dev/null 2>&1"]
        onExited: (code, status) => {
            root._scrcpyAvailable = (code === 0)
        }
    }

    Process {
        id: checkAdbProc
        running: false
        command: ["sh", "-c", "command -v adb >/dev/null 2>&1"]
        onExited: (code, status) => {
            root.adbPresent = (code === 0)
            if (root._adbProbeWanted) Qt.callLater(root._probeAdb)
        }
    }

    Process {
        id: detectDistroProc
        running: false
        command: ["sh", "-c",
            "if [ -f /etc/arch-release ]; then echo arch; " +
            "elif [ -f /etc/fedora-release ]; then echo fedora; " +
            "elif [ -f /etc/debian_version ]; then echo debian; " +
            "else echo unknown; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = String(this.text).trim()
                if (d.length > 0) root.detectedDistro = d
            }
        }
    }

    // ─── KDE Connect D-Bus monitor ──────────────────────────
    property int _monitorBackoffMs: 4000
    property bool _monitorRestartPending: false

    function startMonitor() {
        if (!root._enabled || !root.available) return
        if (monitorProc.running) return
        monitorProc.command = ProcUtils.pdeath(["python3", root._scriptPath])
        monitorProc.running = true
    }

    Process {
        id: monitorProc
        running: false

        stdout: SplitParser {
            onRead: line => {
                const s = String(line || "").trim()
                if (s.length === 0) return
                let ev
                try {
                    ev = JSON.parse(s)
                } catch (e) {
                    console.warn("[KdeConnect] Bad JSON:", e.message)
                    return
                }
                try {
                    root._handleEvent(ev)
                } catch (e) {
                    console.warn("[KdeConnect] Event handler error:", ev?.event, e.message)
                }
            }
        }

        stderr: SplitParser {
            onRead: line => {
                const s = String(line || "")
                if (s.indexOf("Introspect error") < 0 && s.indexOf("UnknownObject") < 0 && s.trim().length > 0)
                    console.warn("[KdeConnect] monitor stderr:", s)
            }
        }

        onExited: (code, status) => {
            root.ready = false
            if (root._monitorRestartPending) {
                root._monitorRestartPending = false
                if (root._enabled && root.available) {
                    Qt.callLater(root.startMonitor)
                }
                return
            }
            if (root._enabled && root.available) {
                restartTimer.interval = root._monitorBackoffMs
                root._monitorBackoffMs = Math.min(30000, root._monitorBackoffMs * 2)
                restartTimer.restart()
            }
        }
    }

    Timer {
        id: restartTimer
        interval: 4000
        repeat: false
        onTriggered: {
            if (root._enabled && root.available) root.startMonitor()
        }
    }

    function _handleEvent(ev) {
        if (!ev || !ev.event) return
        switch (ev.event) {
        case "ready":
            root.ready = true
            root._monitorBackoffMs = 4000
            break
        case "fatal":
            root.ready = false
            console.warn("[KdeConnect] monitor fatal:", ev.error, ev.message ?? "")
            if (ev.error === "missing_deps") {
                const msg = ev.message || Translation.tr("Missing Python dependency")
                root.criticalDepMissing("python-gobject", msg)
            }
            break
        case "device_added_signal":
            break
        case "device_added":
            root._mergeDevice(ev)
            root._sanitiseActiveDevice()
            break
        case "device_removed":
            root._removeDevice(ev.id)
            root._sanitiseActiveDevice()
            break
        case "device_props": {
            const changed = ev.changed ?? {}
            root._applyDeviceProps(ev.id, changed)
            if ("isReachable" in changed || "isPaired" in changed || "pairState" in changed) {
                root._sanitiseActiveDevice()
            }
            break
        }
        case "device_visibility":
            root._patchDevice(ev.id, { "reachable": !!ev.reachable })
            root._sanitiseActiveDevice()
            break
        case "battery":
            root._patchDevice(ev.id, { "charge": ev.charge, "charging": ev.charging })
            if (ev.id === root.activeDeviceId) {
                const charge = ev.charge ?? -1
                const charging = !!ev.charging
                if (charge >= 0 && charge < 20 && !charging
                    && !root._lowBatteryNotified && root._previousBattery >= 20) {
                    root.activeDeviceBatteryLow(ev.id, charge)
                    root._lowBatteryNotified = true
                } else if ((charge >= 25 || charging) && root._lowBatteryNotified) {
                    root.activeDeviceBatteryRecovered(ev.id, charge)
                    root._lowBatteryNotified = false
                }
                root._previousBattery = charge
            }
            break
        case "connectivity":
            root._patchDevice(ev.id, { "signalType": ev.type, "signalStrength": ev.strength })
            break
        case "sync_notifications":
            if (ev.id === root.activeDeviceId) {
                root.notifications = root._normaliseNotifications(ev.notifications ?? [])
            }
            break
        case "notif_cleared":
            if (ev.id === root.activeDeviceId) {
                root.notifications = []
            }
            break
        case "notif_posted":
        case "notif_updated":
        case "notif_removed":
            break
        case "share_received":
            root.deviceShareReceived(ev.id, ev.url)
            break
        case "remote_keyboard": {
            const map = Object.assign({}, root._remoteKeyboardStates)
            map[ev.id] = !!ev.active
            root._remoteKeyboardStates = map
            break
        }
        case "call":
            root.callEvent(ev.id, ev.state ?? "", ev.number ?? "", ev.contact ?? "")
            break
        case "pairing_request":
            root._addPairingRequest(ev.id, ev.name ?? "")
            break
        }
    }

    function _mergeDevice(ev) {
        const devices = root.devices.slice()
        const idx = devices.findIndex(d => d.id === ev.id)
        const normalized = {
            id: String(ev.id ?? ""),
            name: String(ev.name ?? ""),
            type: String(ev.type ?? "phone"),
            icon: String(ev.icon ?? "phone"),
            reachable: !!ev.reachable,
            paired: !!ev.paired,
            charge: ev.charge ?? -1,
            charging: !!ev.charging,
            signalType: String(ev.signalType ?? ""),
            signalStrength: ev.signalStrength ?? 0,
            supportedPlugins: Array.isArray(ev.supported_plugins) ? ev.supported_plugins : [],
            loadedPlugins: Array.isArray(ev.loaded_plugins) ? ev.loaded_plugins : [],
            reachableAddresses: Array.isArray(ev.reachableAddresses) ? ev.reachableAddresses : [],
        }
        if (idx < 0) devices.push(normalized)
        else devices[idx] = Object.assign({}, devices[idx], normalized)
        root.devices = devices
        if (normalized.paired) root._removePairingRequest(ev.id)
    }

    function _patchDevice(id, patch) {
        const devices = root.devices.slice()
        const idx = devices.findIndex(d => d.id === id)
        if (idx < 0) return
        const prev = devices[idx]
        const merged = Object.assign({}, prev, patch)

        if (id === root.activeDeviceId && prev.reachable === true && merged.reachable === false) {
            if (root.scrcpyRunning) {
                root.activeDeviceLostDuringUse(id)
            }
        }

        if (id === root.activeDeviceId && merged.charge !== undefined) {
            const newCharge = merged.charge
            if (newCharge >= 0 && newCharge < 20 && !merged.charging
                && !root._lowBatteryNotified && root._previousBattery >= 20) {
                root.activeDeviceBatteryLow(id, newCharge)
                root._lowBatteryNotified = true
            } else if ((newCharge >= 25 || merged.charging) && root._lowBatteryNotified) {
                root.activeDeviceBatteryRecovered(id, newCharge)
                root._lowBatteryNotified = false
            }
            root._previousBattery = newCharge
        }

        devices[idx] = merged
        root.devices = devices
        if (patch.paired === true) root._removePairingRequest(id)
    }

    function _addPairingRequest(id, name) {
        if (!id) return
        const list = root.pendingPairRequests.slice()
        if (!list.find(p => p.id === id)) {
            list.push({ id: id, name: name })
            root.pendingPairRequests = list
            root.devicePairingRequested(id, name)
        }
    }

    function _removePairingRequest(id) {
        if (!id) return
        const list = root.pendingPairRequests.filter(p => p.id !== id)
        if (list.length !== root.pendingPairRequests.length)
            root.pendingPairRequests = list
    }

    function _applyDeviceProps(id, changed) {
        if (!changed) return
        const patch = {}
        if ("name" in changed) patch.name = String(changed.name)
        if ("type" in changed) patch.type = String(changed.type)
        if ("iconName" in changed) patch.icon = String(changed.iconName)
        if ("isReachable" in changed) patch.reachable = !!changed.isReachable
        if ("isPaired" in changed) patch.paired = !!changed.isPaired
        if ("pairState" in changed && patch.paired === undefined) {
            patch.paired = (changed.pairState === 1)
        }
        if ("loadedPlugins" in changed && Array.isArray(changed.loadedPlugins))
            patch.loadedPlugins = changed.loadedPlugins.slice(0)
        if ("supportedPlugins" in changed && Array.isArray(changed.supportedPlugins))
            patch.supportedPlugins = changed.supportedPlugins.slice(0)
        if ("reachableAddresses" in changed && Array.isArray(changed.reachableAddresses))
            patch.reachableAddresses = changed.reachableAddresses.slice(0)
        root._patchDevice(id, patch)
    }

    function _removeDevice(id) {
        root.devices = root.devices.filter(d => d.id !== id)
        root._removePairingRequest(id)
    }

    function dispatchActionFeedback(message, ok) {
        root.actionFeedback(String(message ?? ""), !!ok)
    }

    function _findDevice(id) {
        if (!id) return null
        return root.devices.find(d => d.id === id) || null
    }

    function _devicePlugins(id) {
        const d = root._findDevice(id)
        return d ? (d.supportedPlugins || []) : []
    }

    function _validDbusSeg(s) {
        const str = String(s ?? "")
        return str.length > 0 && str.indexOf("/") < 0 && str.indexOf("..") < 0 && !/\s/.test(str)
    }

    function _sanitiseActiveDevice() {
        const current = root._findDevice(root.activeDeviceId)
        if (current && current.reachable && current.paired) return
        const fallback = root.devices.find(d => d.reachable && d.paired)
            || (current && current.paired ? current : null)
            || root.devices.find(d => d.paired)
            || null
        const nextId = fallback ? fallback.id : ""
        if (nextId !== root.activeDeviceId) {
            root.activeDeviceId = nextId
            root._persistActiveDeviceId(nextId)
            requestNotificationsRefresh()
        }
    }

    function selectDevice(id) {
        if (!id || id === root.activeDeviceId) return
        root.activeDeviceId = id
        root._persistActiveDeviceId(id)
        requestNotificationsRefresh()
    }

    function _persistActiveDeviceId(id) {
        if (!Persistent.ready) return
        try {
            const phoneObj = Persistent.states?.sidebar?.policies?.phone
            if (phoneObj && phoneObj.activeDeviceId !== undefined) {
                phoneObj.activeDeviceId = id
            }
            if (id && phoneObj && phoneObj.recentDeviceIds !== undefined) {
                const list = (phoneObj.recentDeviceIds || []).slice()
                const idx = list.indexOf(id)
                if (idx !== -1) list.splice(idx, 1)
                list.unshift(id)
                if (list.length > 5) list.length = 5
                phoneObj.recentDeviceIds = list
            }
        } catch (e) {
            console.warn("[KdeConnect] Could not persist activeDeviceId:", e.message)
        }
    }

    // ─── Notifications normalization & refresh ──────────────
    function _normaliseNotifications(list) {
        if (!Array.isArray(list)) return []
        const existing = {}
        for (let i = 0; i < root.notifications.length; i++) {
            const n = root.notifications[i]
            if (n && n.publicId) {
                existing[n.publicId] = {
                    time: n.time,
                    ticker: n.ticker || "",
                    body: n.body || "",
                }
            }
        }
        const seenText = new Set()
        const deduped = list.slice().reverse().filter(n => {
            if (!n) return false
            const sig = (n.appName ?? "") + "\u0002"
                + root._phoneSignature(n.summary ?? n.title, n.body ?? n.text ?? n.ticker)
            if (seenText.has(sig)) return false
            seenText.add(sig)
            return true
        }).reverse()

        return deduped.filter(n => !root.isIgnoredNotification(n)).map(n => {
            const ticker = n.ticker ?? ""
            const appName = n.appName ?? ""
            const title = n.summary ?? n.title ?? ""
            const body = n.body ?? n.text ?? ""
            const publicId = n.publicId ?? n.key ?? ""

            let time
            const prev = existing[publicId]
            if (prev) {
                const contentChanged = (ticker !== prev.ticker) || (body !== prev.body)
                time = contentChanged ? Date.now() : prev.time
            } else if (typeof n.time === "number") {
                time = n.time
            } else if (n.time) {
                time = parseInt(n.time, 10) || Date.now()
            } else {
                time = Date.now()
            }
            return {
                publicId: publicId,
                appName: appName,
                summary: title || appName,
                body: body || ticker,
                ticker: ticker,
                time: time,
                dismissable: n.dismissable !== undefined
                    ? Boolean(n.dismissable)
                    : (n.isCancel !== false),
                iconPath: n.iconPath ?? "",
                image: root._extractNotificationImage(n),
                actions: (n.actions ?? []).map(a => ({
                    key: a.key ?? "",
                    label: a.label ?? a.text ?? "",
                })),
                replyId: n.replyId ?? "",
                replyPlaceholder: n.replyPlaceholder ?? Translation.tr("Reply"),
                package: n.package ?? "",
                live: false,
            }
        })
    }

    function _extractNotificationImage(n) {
        const internalId = n.internalId ?? ""
        if (internalId.indexOf("com.google.android.youtube") >= 0) {
            const segments = internalId.split("|")
            if (segments.length >= 4) {
                const videoId = segments[3].split("::")[0]
                if (videoId && videoId.length === 11) {
                    return "https://i.ytimg.com/vi/" + videoId + "/hqdefault.jpg"
                }
            }
        }
        return ""
    }

    property bool _notifRefreshQueued: false

    function requestNotificationsRefresh() {
        if (!root.activeDeviceId || !root._validDbusSeg(root.activeDeviceId)) {
            root.notifications = []
            return
        }
        if (refresher.running) {
            root._notifRefreshQueued = true
            return
        }
        refresher.command = ["python3", root._fetchNotifsScriptPath, root.activeDeviceId]
        refresher.running = true
    }

    Process {
        id: refresher
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const text = String(this.text || "").trim()
                if (text.length === 0) return
                try {
                    const parsed = JSON.parse(text)
                    if (!Array.isArray(parsed)) return
                    root.notifications = root._normaliseNotifications(parsed)
                } catch (e) {
                    console.warn("[KdeConnect] Failed to parse notifications:", e)
                }
            }
        }
        onExited: {
            if (root._notifRefreshQueued) {
                root._notifRefreshQueued = false
                Qt.callLater(root.requestNotificationsRefresh)
            }
        }
    }

    function discardAllNotifications() {
        const devId = root.activeDeviceId
        if (!root._validDbusSeg(devId)) return
        const ids = []
        for (let i = 0; i < root.notifications.length; i++) {
            const n = root.notifications[i]
            if (n && n.dismissable !== false && root._validDbusSeg(n.publicId)) {
                ids.push(n.publicId)
            }
        }
        if (ids.length > 0) {
            Quickshell.execDetached(["python3", root._fetchNotifsScriptPath, "--dismiss", devId].concat(ids))
        }
        root.notifications = []
    }

    function discardNotification(publicId) {
        const devId = root.activeDeviceId
        if (!root._validDbusSeg(devId) || !root._validDbusSeg(publicId)) return
        Quickshell.execDetached(["python3", root._fetchNotifsScriptPath, "--dismiss", devId, String(publicId)])
        const idx = root.notifications.findIndex(n => n.publicId === publicId)
        if (idx >= 0) {
            const next = root.notifications.slice()
            next.splice(idx, 1)
            root.notifications = next
        }
    }

    function sendAction(devId, key, action) {
        const target = devId || root.activeDeviceId
        if (!root._validDbusSeg(target) || !key) return
        Quickshell.execDetached([
            "busctl", "--user", "--", "call",
            "org.kde.kdeconnect",
            "/modules/kdeconnect/devices/" + target + "/notifications",
            "org.kde.kdeconnect.device.notifications",
            "sendAction", "ss", String(key), String(action ?? "")
        ])
    }

    function replyNotification(publicId, message) {
        const msg = String(message ?? "").trim()
        if (!publicId || !msg) return
        const devId = root.activeDeviceId
        if (!root._validDbusSeg(devId)) return
        const notif = root.notifications.find(n => n.publicId === publicId)
        if (!notif || !notif.replyId) {
            root.actionFeedback(Translation.tr("Notification does not support direct reply"), false)
            return
        }
        Quickshell.execDetached([
            "busctl", "--user", "--", "call",
            "org.kde.kdeconnect",
            "/modules/kdeconnect/devices/" + devId + "/notifications",
            "org.kde.kdeconnect.device.notifications",
            "sendReply", "ss", String(notif.replyId), msg
        ])
        replyRefreshTimer.restart()
        root.actionFeedback(Translation.tr("Reply sent"), true)
    }

    Timer {
        id: replyRefreshTimer
        interval: 900
        repeat: false
        onTriggered: root.requestNotificationsRefresh()
    }

    // ─── KDE Connect actions (direct argv — zero shell injection) ──

    function _resolveTargetDev(devId) {
        const target = String(devId || root.activeDeviceId || "")
        if (!root._validDbusSeg(target)) return ""
        return target
    }

    function findMyPhone(devId) {
        const target = root._resolveTargetDev(devId)
        if (!target) {
            root.actionFeedback(Translation.tr("No device selected"), false)
            return
        }
        Quickshell.execDetached(["kdeconnect-cli", "-d", target, "--ring"])
    }

    function sendPing(devId, message) {
        const target = root._resolveTargetDev(devId)
        if (!target) return
        const msg = String(message ?? "").trim()
        if (msg.length > 0)
            Quickshell.execDetached(["kdeconnect-cli", "-d", target, "--ping-msg", msg])
        else
            Quickshell.execDetached(["kdeconnect-cli", "-d", target, "--ping"])
    }

    function shareUrl(devId, url) {
        const target = root._resolveTargetDev(devId)
        const raw = String(url ?? "").trim()
        if (!target || !raw) return
        const normalized = root._normalizeFileUrl(raw)
        if (normalized.startsWith("file://")) {
            root._registerOutgoingShare(target, normalized)
        }
        Quickshell.execDetached(["kdeconnect-cli", "-d", target, "--share", normalized])
    }

    /** Normalizes a web URL (adds https:// if missing scheme) and opens/shares on phone. */
    function openUrlOnPhone(devId, url) {
        const target = root._resolveTargetDev(devId)
        let raw = String(url ?? "").trim()
        if (!target) {
            root.actionFeedback(Translation.tr("No device selected"), false)
            return
        }
        if (!raw) {
            root.actionFeedback(Translation.tr("Enter a URL to open on phone"), false)
            return
        }
        if (!/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(raw)) {
            raw = "https://" + raw
        }
        Quickshell.execDetached(["kdeconnect-cli", "-d", target, "--share", raw])
        root.actionFeedback(Translation.tr("Sent link to phone"), true)
    }

    function shareText(devId, text) {
        const target = root._resolveTargetDev(devId)
        const raw = String(text ?? "")
        if (!target || raw.length === 0) return
        Quickshell.execDetached(["kdeconnect-cli", "-d", target, "--share-text", raw])
    }

    function sendClipboard(devId) {
        const target = root._resolveTargetDev(devId)
        if (!target) return
        Quickshell.execDetached(["kdeconnect-cli", "-d", target, "--send-clipboard"])
    }

    /** Sends an SMS directly over KDE Connect (works over Wi-Fi, no ADB needed). */
    function sendSms(devId, phoneNumber, message) {
        const target = root._resolveTargetDev(devId)
        const num = String(phoneNumber ?? "").trim()
        const msg = String(message ?? "").trim()
        if (!target || !root.activeReachable) {
            root.actionFeedback(Translation.tr("Phone is offline — connect via KDE Connect"), false)
            return
        }
        if (!num || !msg) {
            root.actionFeedback(Translation.tr("Phone number and message are required"), false)
            return
        }
        if (smsProc.running) {
            root.actionFeedback(Translation.tr("Already sending an SMS…"), false)
            return
        }
        smsProc.targetNumber = num
        smsProc.command = ["timeout", "10", "kdeconnect-cli", "-d", target, "--destination", num, "--send-sms", msg]
        smsProc.running = true
    }

    Process {
        id: smsProc
        property string targetNumber: ""
        running: false
        stderr: StdioCollector {}
        onExited: (code, status) => {
            if (code === 0) {
                root.actionFeedback(Translation.tr("SMS sent to %1").arg(smsProc.targetNumber), true)
            } else {
                const err = String(stderr.text || "").trim().split("\n")[0]
                root.actionFeedback(err || Translation.tr("Failed to send SMS (check SMS permission on phone)"), false)
            }
        }
    }

    function acceptPairing(devId) {
        if (!root._validDbusSeg(devId)) return
        Quickshell.execDetached([
            "busctl", "--user", "--", "call",
            "org.kde.kdeconnect",
            "/modules/kdeconnect/devices/" + devId,
            "org.kde.kdeconnect.device",
            "acceptPairing"
        ])
        root._removePairingRequest(devId)
        root.actionFeedback(Translation.tr("Pairing accepted"), true)
    }

    function declinePairing(devId) {
        if (!root._validDbusSeg(devId)) return
        Quickshell.execDetached([
            "busctl", "--user", "--", "call",
            "org.kde.kdeconnect",
            "/modules/kdeconnect/devices/" + devId,
            "org.kde.kdeconnect.device",
            "cancelPairing"
        ])
        root._removePairingRequest(devId)
        root.actionFeedback(Translation.tr("Pairing declined"), false)
    }

    /** Triggers KDE Connect network discovery + restarts monitor safely + probes ADB. */
    function refreshDevices() {
        if (root.available) {
            Quickshell.execDetached(["kdeconnect-cli", "--refresh"])
        }
        if (root.adbPresent) {
            root._probeAdb()
        }
        if (monitorProc.running) {
            root._monitorRestartPending = true
            monitorProc.running = false
        } else if (root._enabled && root.available) {
            root.startMonitor()
        }
        root.actionFeedback(Translation.tr("Refreshing devices…"), true)
    }

    function mountSftp(devId) {
        const target = root._resolveTargetDev(devId)
        if (!target) return
        Quickshell.execDetached(["kdeconnect-cli", "-d", target, "--mount"])
    }

    function unmountSftp(devId) {
        const target = root._resolveTargetDev(devId)
        if (!target) return
        Quickshell.execDetached([
            "busctl", "--user", "--", "call",
            "org.kde.kdeconnect",
            "/modules/kdeconnect/devices/" + target + "/sftp",
            "org.kde.kdeconnect.device.sftp",
            "unmount"
        ])
    }

    function browseFiles(devId) {
        const target = root._resolveTargetDev(devId)
        if (!target) return
        mountSftp(target)
        sftpOpenTimer.devId = target
        sftpOpenTimer.restart()
    }

    Timer {
        id: sftpOpenTimer
        property string devId: ""
        interval: 800
        repeat: false
        onTriggered: {
            if (!root._validDbusSeg(devId) || sftpMountPointProc.running) return
            sftpMountPointProc.command = ["timeout", "5", "kdeconnect-cli", "-d", devId, "--get-mount-point"]
            sftpMountPointProc.running = true
        }
    }

    Process {
        id: sftpMountPointProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const mp = String(this.text || "").trim()
                if (!mp || !mp.startsWith("/")) {
                    root.actionFeedback(Translation.tr("Could not mount phone storage (check SFTP plugin)"), false)
                    return
                }
                Quickshell.execDetached(["gio", "open", mp])
            }
        }
    }

    function sendFile(devId) {
        const target = root._resolveTargetDev(devId)
        if (!target) return
        if (filePicker.running) return
        filePicker.targetDevId = target
        filePicker.command = [
            "sh", "-c",
            "if command -v kdialog >/dev/null 2>&1; then " +
            "  kdialog --getopenfilename \"$HOME\" --multiple 2>/dev/null | tr '\\n' '|'; " +
            "elif command -v zenity >/dev/null 2>&1; then " +
            "  zenity --file-selection --multiple --separator '|' 2>/dev/null; " +
            "fi"
        ]
        filePicker.running = true
    }

    Process {
        id: filePicker
        property string targetDevId: ""
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const txt = String(this.text || "").trim()
                if (!txt) return
                const paths = txt.split("|").map(s => s.trim()).filter(s => s.length > 0)
                for (let i = 0; i < paths.length; i++) {
                    root.shareUrl(filePicker.targetDevId || root.activeDeviceId, root._fileUrl(paths[i]))
                }
            }
        }
    }

    // ─── ADB probing, wireless pairing & connect ────────────

    readonly property bool _hasPairedOrActivePhone: root.activeDeviceId !== ""
        || (root.devices ?? []).some(d => d && d.paired)
    readonly property bool _adbProbeWanted: root.adbPresent && root._phoneEnabled && (
        root._hasPairedOrActivePhone
        || root.adbReachable
        || root.scrcpyRunning
        || root.scrcpyLaunching
        || (GlobalStates?.sidebarLeftOpen ?? false)
    )
    readonly property bool _adbFastPolling: (GlobalStates?.sidebarLeftOpen ?? false)
        || root.activeReachable
        || root.adbReachable
        || root.scrcpyRunning
        || root.scrcpyLaunching

    on_AdbProbeWantedChanged: {
        if (root._adbProbeWanted) Qt.callLater(root._probeAdb)
    }

    Timer {
        id: adbProber
        interval: root._adbFastPolling ? 30000 : 120000
        repeat: true
        running: root._adbProbeWanted
        onTriggered: root._probeAdb()
    }

    property bool _adbProbeQueued: false

    function probeAdb() {
        root._probeAdb()
    }

    function _probeAdb() {
        if (!root.adbPresent) return
        if (adbProbeProc.running) {
            root._adbProbeQueued = true
            return
        }
        const c = Config.options?.phone?.scrcpy ?? null
        const useWl = !!(c && c.useWireless)
        const wantIp = useWl ? root._kdeConnectIp(root.activeDeviceId) : ""
        const fallback = useWl ? root._resolveWirelessHost(root.activeDeviceId) : ""
        adbProbeProc.command = [
            "bash", "-c",
            "USE_WL=\"$1\"; WANT_IP=\"$2\"; FALLBACK=\"$3\"; " +
            "if ! command -v adb >/dev/null 2>&1; then exit 1; fi; " +
            "for S in $(timeout 4 adb devices 2>/dev/null | awk '$2==\"device\" && index($1, \":\") {print $1}'); do " +
            "  timeout 3 adb -s \"$S\" shell true >/dev/null 2>&1 || timeout 3 adb disconnect \"$S\" >/dev/null 2>&1; " +
            "done; " +
            "IP=''; PINOK=''; " +
            "if [ \"$USE_WL\" = \"1\" ]; then " +
            "  if command -v avahi-browse >/dev/null 2>&1; then " +
            "    IP=$(timeout 3 avahi-browse -rpt _adb-tls-connect._tcp 2>/dev/null | awk -F';' -v want=\"$WANT_IP\" " +
            "      '/^=/ && $3==\"IPv4\" && $8!=\"\" && $9!=\"\" { if (want != \"\" && $8 == want) { print $8\":\"$9; found=1; exit } if (f==\"\") f=$8\":\"$9 } END { if (!found && f!=\"\") print f }'); " +
            "  fi; " +
            "  if [ -n \"$IP\" ]; then echo \"MDNS:$IP\"; else IP=\"$FALLBACK\"; fi; " +
            "  if [ -n \"$IP\" ]; then " +
            "    BASE=${IP%:*}; PIN=\"$BASE:5555\"; " +
            "    timeout 3 adb connect \"$PIN\" >/dev/null 2>&1; " +
            "    PINOK=$(timeout 3 adb devices 2>/dev/null | awk -v p=\"$PIN\" '$1==p && $2==\"device\" {print p}'); " +
            "    for S in $(timeout 3 adb devices 2>/dev/null | awk 'NF>1 && $1!=\"List\" {print $1}' | grep \"^${BASE}:\"); do " +
            "      [ \"$S\" = \"$IP\" ] || [ \"$S\" = \"$PIN\" ] || timeout 2 adb disconnect \"$S\" >/dev/null 2>&1; " +
            "    done; " +
            "    if [ -n \"$PINOK\" ]; then echo \"PINNED:$PIN\"; else timeout 3 adb connect \"$IP\" >/dev/null 2>&1; fi; " +
            "  fi; " +
            "fi; " +
            "DEVS=$(timeout 4 adb devices 2>/dev/null); " +
            "SERIAL=$(printf '%s\\n' \"$DEVS\" | awk '$2==\"device\" {print $1}' | grep -v ':' | head -n1); " +
            "[ -z \"$SERIAL\" ] && SERIAL=\"$PINOK\"; " +
            "[ -z \"$SERIAL\" ] && SERIAL=$(printf '%s\\n' \"$DEVS\" | awk '$2==\"device\" {print $1}' | head -n1); " +
            "COUNT=$(printf '%s\\n' \"$DEVS\" | awk '$2==\"device\"' | wc -l); " +
            "echo \"COUNT:$COUNT\"; " +
            "if [ -n \"$SERIAL\" ]; then echo \"SERIAL:$SERIAL\"; exit 0; fi; " +
            "exit 1",
            "_",
            useWl ? "1" : "0",
            wantIp,
            fallback
        ]
        adbProbeProc.running = true
    }

    Process {
        id: adbProbeProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root._phoneEnabled) return
                const lines = String(this.text || "").split("\n")
                let serial = ""
                let mdns = ""
                let pinned = ""
                let count = 0
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim()
                    if (line.startsWith("SERIAL:")) serial = line.substring(7).trim()
                    else if (line.startsWith("MDNS:")) mdns = line.substring(5).trim()
                    else if (line.startsWith("PINNED:")) pinned = line.substring(7).trim()
                    else if (line.startsWith("COUNT:")) count = parseInt(line.substring(6).trim(), 10) || 0
                }
                root.adbDeviceCount = count
                root.pinnedAdbHost = pinned
                root.resolvedAdbSerial = serial
                if (mdns.indexOf(":") > 0) root.mdnsWirelessHost = mdns
            }
        }
        onExited: (code, status) => {
            if (!root._phoneEnabled) {
                root.adbReachable = false
                root.resolvedAdbSerial = ""
                root.pinnedAdbHost = ""
                root.adbDeviceCount = 0
                root._adbProbeQueued = false
                root._flushAdbTargetCallbacks()
                return
            }
            const now = (code === 0)
            if (now !== root.adbReachable) {
                root.adbReachable = now
            }
            root._flushAdbTargetCallbacks()
            if (root._adbProbeQueued) {
                root._adbProbeQueued = false
                Qt.callLater(root._probeAdb)
            }
        }
    }

    onAdbReachableChanged: if (root.adbReachable) root._probeAdbDeviceName()

    readonly property string _activeKdeConnectIp: root._kdeConnectIp(root.activeDeviceId)
    on_ActiveKdeConnectIpChanged: root._checkWirelessAdbLink()

    function _checkWirelessAdbLink() {
        if (!root._adbProbeWanted) return
        if (root._adbTargetResolving) return
        root._probeAdb()
    }

    Process {
        id: adbDeviceNameProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const name = String(this.text || "").trim()
                if (name === "" || name === "null") return
                root.adbDeviceName = name
                root._adbDeviceNameFor = root._adbDeviceNameTarget
            }
        }
    }

    function _probeAdbDeviceName() {
        if (!root.adbReachable || root.activeDeviceId === "" || adbDeviceNameProc.running) return
        root._adbDeviceNameTarget = root.activeDeviceId
        adbDeviceNameProc.command = ["timeout", "4", "adb"]
            .concat(root.adbTargetArgs())
            .concat(["shell", "settings", "get", "global", "device_name"])
        adbDeviceNameProc.running = true
    }

    // ─── Wireless ADB Pair / Connect / Disconnect ───────────

    /** Pairs Android 11+ Wireless Debugging (`adb pair <ip:port> <code>`). */
    function adbPair(hostPort, pairingCode) {
        const host = String(hostPort ?? "").trim()
        const code = String(pairingCode ?? "").trim().replace(/\s+/g, "")
        if (!root.adbPresent) {
            const msg = Translation.tr("adb is not installed")
            root.adbLastError = msg
            root.adbPairResult(false, msg)
            root.actionFeedback(msg, false)
            return
        }
        if (!/^[A-Za-z0-9._-]+:[0-9]{1,5}$/.test(host)) {
            const msg = Translation.tr("Enter pairing IP:port (e.g. 192.168.1.50:37123)")
            root.adbLastError = msg
            root.adbPairResult(false, msg)
            root.actionFeedback(msg, false)
            return
        }
        if (!/^[0-9]{4,8}$/.test(code)) {
            const msg = Translation.tr("Enter the 6-digit Wi-Fi pairing code")
            root.adbLastError = msg
            root.adbPairResult(false, msg)
            root.actionFeedback(msg, false)
            return
        }
        if (adbPairProc.running) {
            root.actionFeedback(Translation.tr("ADB pairing already in progress…"), false)
            return
        }
        root.adbBusy = true
        root.adbLastError = ""
        root.adbLastStatus = Translation.tr("Pairing with %1…").arg(host)
        adbPairProc.command = ["timeout", "15", "adb", "pair", host, code]
        adbPairProc.running = true
    }

    Process {
        id: adbPairProc
        running: false
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onExited: (code, status) => {
            root.adbBusy = false
            const out = (String(stdout.text || "") + "\n" + String(stderr.text || "")).trim()
            const ok = (code === 0) && /successfully paired/i.test(out)
            const summary = out.split("\n").filter(l => l.trim().length > 0).slice(-1)[0]
                || (ok ? Translation.tr("Paired successfully") : Translation.tr("Pairing failed or timed out"))
            if (ok) {
                root.adbLastStatus = summary
                root.adbLastError = ""
                if (Config.options?.phone?.scrcpy) Config.options.phone.scrcpy.useWireless = true
                root._probeAdb()
            } else {
                root.adbLastError = summary
                root.adbLastStatus = ""
            }
            root.adbPairResult(ok, summary)
            root.actionFeedback(summary, ok)
        }
    }

    /** Connects Wireless ADB (`adb connect <ip:port>`). Accepts `ip` (defaults `:5555`) or `ip:port`. */
    function adbConnect(hostPort) {
        let host = String(hostPort ?? "").trim()
        if (!root.adbPresent) {
            const msg = Translation.tr("adb is not installed")
            root.adbLastError = msg
            root.adbConnectResult(false, msg)
            root.actionFeedback(msg, false)
            return
        }
        if (!host) {
            host = root.resolvedWirelessHost
        }
        if (host && host.indexOf(":") < 0) {
            host = host + ":" + (Config.options?.phone?.scrcpy?.wirelessPort || "5555")
        }
        if (!/^[A-Za-z0-9._-]+:[0-9]{1,5}$/.test(host)) {
            const msg = Translation.tr("Enter device IP:port (e.g. 192.168.1.50:5555)")
            root.adbLastError = msg
            root.adbConnectResult(false, msg)
            root.actionFeedback(msg, false)
            return
        }
        if (adbConnectProc.running) {
            root.actionFeedback(Translation.tr("ADB connection already in progress…"), false)
            return
        }
        root.adbBusy = true
        root.adbLastError = ""
        root.adbLastStatus = Translation.tr("Connecting to %1…").arg(host)
        adbConnectProc.targetHost = host
        adbConnectProc.command = ["timeout", "10", "adb", "connect", host]
        adbConnectProc.running = true
    }

    Process {
        id: adbConnectProc
        property string targetHost: ""
        running: false
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onExited: (code, status) => {
            root.adbBusy = false
            const out = (String(stdout.text || "") + "\n" + String(stderr.text || "")).trim()
            const ok = (code === 0) && /connected to/i.test(out) && !/failed|cannot|refused|unable/i.test(out)
            const summary = out.split("\n").filter(l => l.trim().length > 0).slice(-1)[0]
                || (ok ? Translation.tr("Connected to %1").arg(adbConnectProc.targetHost)
                       : Translation.tr("Could not connect to %1").arg(adbConnectProc.targetHost))
            if (ok) {
                root.adbLastStatus = summary
                root.adbLastError = ""
                const parts = adbConnectProc.targetHost.split(":")
                if (Config.options?.phone?.scrcpy && parts.length === 2) {
                    Config.options.phone.scrcpy.useWireless = true
                    Config.options.phone.scrcpy.wirelessIp = parts[0]
                    Config.options.phone.scrcpy.wirelessPort = parts[1]
                }
                root._probeAdb()
            } else {
                root.adbLastError = summary
                root.adbLastStatus = ""
            }
            root.adbConnectResult(ok, summary)
            root.actionFeedback(summary, ok)
        }
    }

    /** Disconnects a wireless ADB target (or all wireless targets if hostPort empty). */
    function adbDisconnect(hostPort) {
        if (!root.adbPresent) return
        const host = String(hostPort ?? "").trim()
        const cmd = host ? ["timeout", "6", "adb", "disconnect", host] : ["timeout", "6", "adb", "disconnect"]
        Quickshell.execDetached(cmd)
        root.adbLastStatus = Translation.tr("Disconnected wireless ADB")
        root.adbLastError = ""
        Qt.callLater(root._probeAdb)
        root.actionFeedback(Translation.tr("Disconnected wireless ADB"), true)
    }

    // ─── On-demand ADB target resolution ────────────────────
    property var _adbTargetCallbacks: []
    property bool _adbTargetResolving: false

    function withAdbTarget(callback) {
        if (typeof callback !== "function") return
        root._adbTargetCallbacks = root._adbTargetCallbacks.concat([callback])
        if (root._adbTargetResolving) return
        root._adbTargetResolving = true
        adbTargetWatchdog.restart()
        root._probeAdb()
    }

    Timer {
        id: adbTargetWatchdog
        interval: 6000
        repeat: false
        onTriggered: root._flushAdbTargetCallbacks()
    }

    function _flushAdbTargetCallbacks() {
        adbTargetWatchdog.stop()
        if (root._adbTargetCallbacks.length === 0) {
            root._adbTargetResolving = false
            return
        }
        const pending = root._adbTargetCallbacks
        root._adbTargetCallbacks = []
        root._adbTargetResolving = false
        const args = root.adbTargetArgs()
        for (let i = 0; i < pending.length; i++) {
            try { pending[i](args) } catch (e) { console.warn("[KdeConnect] ADB callback error:", e) }
        }
    }

    // ─── mDNS discovery of Android 11+ wireless debugging ───
    readonly property bool _mdnsBrowseWanted: root._adbProbeWanted
        && !!(Config.options?.phone?.scrcpy?.useWireless)
        && !!(Config.options?.phone?.scrcpy?.autoWirelessIp)
    property var _mdnsServices: ({})

    on_MdnsBrowseWantedChanged: {
        mdnsBrowseRestart.stop()
        mdnsBrowseProc.running = root._mdnsBrowseWanted
    }

    Process {
        id: mdnsBrowseProc
        running: false
        command: ["avahi-browse", "-rp", "_adb-tls-connect._tcp"]
        stdout: SplitParser {
            onRead: data => {
                const lines = String(data || "").split("\n")
                for (let i = 0; i < lines.length; i++) root._onMdnsLine(lines[i])
            }
        }
        onRunningChanged: {
            if (running) return
            root._mdnsServices = ({})
            root._pickMdnsHost()
        }
        onExited: if (root._mdnsBrowseWanted) mdnsBrowseRestart.restart()
    }

    Timer {
        id: mdnsBrowseRestart
        interval: 15000
        onTriggered: mdnsBrowseProc.running = root._mdnsBrowseWanted
    }

    function _onMdnsLine(line) {
        const f = String(line).trim().split(";")
        if (f.length < 4) return
        const key = f[1] + ";" + f[2] + ";" + f[3]
        if (f[0] === "=" && f.length >= 9) {
            if (f[2] !== "IPv4" || !f[7] || !f[8]) return
            root._mdnsServices[key] = f[7] + ":" + f[8]
        } else if (f[0] === "-") {
            if (!(key in root._mdnsServices)) return
            delete root._mdnsServices[key]
        } else {
            return
        }
        root._pickMdnsHost()
    }

    function _pickMdnsHost() {
        const want = root._kdeConnectIp(root.activeDeviceId)
        let first = ""
        for (const k in root._mdnsServices) {
            const host = root._mdnsServices[k]
            if (want && host.split(":")[0] === want) {
                root.mdnsWirelessHost = host
                return
            }
            if (!first) first = host
        }
        root.mdnsWirelessHost = first
    }

    property string _lastMdnsProbedHost: ""
    onMdnsWirelessHostChanged: {
        if (root.mdnsWirelessHost === "" || root.mdnsWirelessHost === root._lastMdnsProbedHost) return
        mdnsReconnectTimer.restart()
    }

    Timer {
        id: mdnsReconnectTimer
        interval: 500
        repeat: false
        onTriggered: {
            if (root._adbTargetResolving) {
                mdnsReconnectTimer.restart()
                return
            }
            root._lastMdnsProbedHost = root.mdnsWirelessHost
            root._probeAdb()
        }
    }

    // ─── Optional ADB port 5555 pinning ─────────────────────
    readonly property bool _wantsAdbPin: root._phoneEnabled
        && root.adbReachable
        && !!(Config.options?.phone?.scrcpy?.useWireless)
        && !!(Config.options?.phone?.scrcpy?.pinAdbPort)
        && root.pinnedAdbHost === ""
        && !root.scrcpyRunning
        && root.resolvedAdbSerial.indexOf(":") > 0

    on_WantsAdbPinChanged: {
        if (root._wantsAdbPin) adbPinTimer.restart()
        else adbPinTimer.stop()
    }

    Timer {
        id: adbPinTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (!root._wantsAdbPin || adbPinProc.running) return
            const serial = root.resolvedAdbSerial
            const ip = serial.split(":")[0]
            if (!ip || ip === root._pinAttemptedFor) return
            root._pinAttemptedFor = ip
            adbPinProc.command = [
                "bash", "-c",
                "S=\"$1\"; IP=\"${S%:*}\"; " +
                "timeout 5 adb -s \"$S\" tcpip 5555 >/dev/null 2>&1 || exit 1; " +
                "for i in 1 2 3 4 5; do sleep 1; " +
                "  timeout 3 adb connect \"$IP:5555\" >/dev/null 2>&1; " +
                "  timeout 3 adb devices 2>/dev/null | grep -q \"^$IP:5555[[:space:]]\\+device\" && exit 0; " +
                "done; exit 1",
                "_", serial
            ]
            adbPinProc.running = true
        }
    }

    Process {
        id: adbPinProc
        running: false
        onExited: (code, status) => {
            if (code === 0) root._pinAttemptedFor = ""
            root._probeAdb()
        }
    }

    // ─── Notification open on phone ─────────────────────────
    function openNotificationIntent(publicId) {
        const notif = root.notifications.find(n => n.publicId === publicId)
        if (!notif) return

        const pkg = String(notif.package || "").trim()
        const appName = notif.appName || notif.summary || Translation.tr("the app")

        PhoneScrcpyService.openMirrorWindow()
        if (!pkg || !/^[A-Za-z0-9._-]+$/.test(pkg)) {
            root.actionFeedback(Translation.tr("Opening mirror — tap the app on screen"), true)
            return
        }

        root.withAdbTarget(targetArgs => {
            if (!root.adbReachable) {
                root.actionFeedback(Translation.tr("Could not open %1 — ADB unreachable").arg(appName), false)
                return
            }
            const cmd = ["timeout", "6", "adb"].concat(targetArgs || [])
                .concat(["shell", "monkey", "-p", pkg, "-c", "android.intent.category.LAUNCHER", "1"])
            Quickshell.execDetached(cmd)
            root.actionFeedback(Translation.tr("Opening %1 on phone…").arg(appName), true)
        })
    }

    // ─── ADB quick actions (target-resolved, safe argv, offline-guarded) ──

    function _runAdbKey(keycode, feedbackOk) {
        if (!root.adbPresent) {
            root.actionFeedback(Translation.tr("adb is not installed"), false)
            return
        }
        if (!root.adbReachable) {
            root.actionFeedback(Translation.tr("Phone not reachable over ADB"), false)
            return
        }
        const cmd = ["timeout", "5", "adb"]
            .concat(root.adbTargetArgs())
            .concat(["shell", "input", "keyevent", String(keycode)])
        Quickshell.execDetached(cmd)
        if (feedbackOk) root.actionFeedback(feedbackOk, true)
    }

    function adbSendKey(keycode) {
        if (!keycode) return
        root._runAdbKey(keycode, "")
    }

    function adbScreenshot() {
        if (!root.adbPresent) {
            root.actionFeedback(Translation.tr("adb is not installed"), false)
            return
        }
        if (screenshotProc.running) {
            root.actionFeedback(Translation.tr("Screenshot already in progress…"), false)
            return
        }
        const ts = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss")
        root.withAdbTarget(targetArgs => {
            if (!root.adbReachable) {
                root.actionFeedback(Translation.tr("Phone not reachable over ADB"), false)
                return
            }
            const serial = (targetArgs && targetArgs.length >= 2) ? targetArgs[1] : ""
            screenshotProc.command = [
                "bash", "-c",
                "TS=\"$1\"; SERIAL=\"$2\"; " +
                "DIR=\"$HOME/Pictures/PhoneScreenshots\"; mkdir -p \"$DIR\"; " +
                "FILE=\"$DIR/phone-$TS.png\"; " +
                "if [ -n \"$SERIAL\" ]; then timeout 10 adb -s \"$SERIAL\" exec-out screencap -p > \"$FILE\" 2>/dev/null; " +
                "else timeout 10 adb exec-out screencap -p > \"$FILE\" 2>/dev/null; fi; " +
                "if [ -s \"$FILE\" ]; then " +
                "  if command -v wl-copy >/dev/null 2>&1; then wl-copy --type image/png < \"$FILE\" 2>/dev/null || true; fi; " +
                "  printf '%s' \"$FILE\"; exit 0; " +
                "else rm -f \"$FILE\"; exit 1; fi",
                "_", ts, serial
            ]
            screenshotProc.running = true
            root.actionFeedback(Translation.tr("Capturing phone screenshot…"), true)
        })
    }

    Process {
        id: screenshotProc
        running: false
        stdout: StdioCollector {}
        onExited: (code, status) => {
            const file = String(stdout.text || "").trim()
            if (code === 0 && file.length > 0) {
                root.actionFeedback(Translation.tr("Screenshot saved & copied"), true)
                Quickshell.execDetached([
                    "notify-send", "-a", "Phone", "-i", file,
                    Translation.tr("Phone screenshot saved"), file
                ])
            } else {
                root.actionFeedback(Translation.tr("Phone screenshot failed (check ADB)"), false)
            }
        }
    }

    function enableWirelessAdb() {
        if (!root.adbPresent) {
            root.actionFeedback(Translation.tr("adb is not installed"), false)
            return
        }
        if (enableWirelessProc.running) return
        root.adbBusy = true
        enableWirelessProc.command = [
            "bash", "-c",
            "USB=$(timeout 4 adb devices 2>/dev/null | awk '$2==\"device\" && !index($1, \":\") {print $1; exit}'); " +
            "if [ -z \"$USB\" ]; then echo 'NO_USB'; exit 1; fi; " +
            "timeout 6 adb -s \"$USB\" tcpip 5555 >/dev/null 2>&1 || exit 2; " +
            "echo \"OK:$USB\"; exit 0"
        ]
        enableWirelessProc.running = true
        root.actionFeedback(Translation.tr("Enabling wireless ADB (port 5555)…"), true)
    }

    Process {
        id: enableWirelessProc
        running: false
        stdout: StdioCollector {}
        onExited: (code, status) => {
            root.adbBusy = false
            const out = String(stdout.text || "").trim()
            if (code === 0) {
                if (Config.options?.phone?.scrcpy) Config.options.phone.scrcpy.useWireless = true
                root.adbLastStatus = Translation.tr("Wireless ADB enabled on port 5555")
                root.adbLastError = ""
                root.actionFeedback(Translation.tr("Wireless ADB enabled on port 5555 — you can unplug USB"), true)
                root._probeAdb()
            } else if (out === "NO_USB") {
                const msg = Translation.tr("Plug your phone in via USB with USB Debugging enabled first")
                root.adbLastError = msg
                root.actionFeedback(msg, false)
            } else {
                const msg = Translation.tr("Could not enable wireless ADB on port 5555")
                root.adbLastError = msg
                root.actionFeedback(msg, false)
            }
        }
    }

    function adbTogglePower() { root._runAdbKey("26", Translation.tr("Toggled phone screen")) }
    function adbLockScreen() {
        // Prefer KDE Connect lock if reachable, otherwise ADB SLEEP (223).
        if (root.adbReachable) {
            root._runAdbKey("223", Translation.tr("Locked phone screen"))
        } else if (root.activeReachable && root._validDbusSeg(root.activeDeviceId)) {
            Quickshell.execDetached(["kdeconnect-cli", "-d", root.activeDeviceId, "--lock"])
            root.actionFeedback(Translation.tr("Sent lock to phone"), true)
        } else {
            root.actionFeedback(Translation.tr("Phone is offline"), false)
        }
    }
    function adbWakeScreen() { root._runAdbKey("224", Translation.tr("Woke phone screen")) }
    function adbChangeVolume(direction) {
        const str = String(direction ?? "").trim().toLowerCase()
        const num = Number(direction)
        const isUp = (str === "up" || str === "+") || (!Number.isNaN(num) && str !== "" && num > 0)
        root._runAdbKey(isUp ? "24" : "25", "")
    }
    function adbToggleMute() { root._runAdbKey("164", Translation.tr("Toggled phone mute")) }
    function adbMediaPlayPause() { root._runAdbKey("85", "") }
    function adbMediaNext() { root._runAdbKey("87", "") }
    function adbMediaPrev() { root._runAdbKey("88", "") }
    function adbHome() { root._runAdbKey("3", "") }
    function adbBack() { root._runAdbKey("4", "") }
    function adbRecents() { root._runAdbKey("187", "") }

    function adbExpandNotifications() {
        if (!root.adbReachable) return
        Quickshell.execDetached(["timeout", "5", "adb"]
            .concat(root.adbTargetArgs())
            .concat(["shell", "cmd", "statusbar", "expand-notifications"]))
    }

    // ─── Outgoing file transfer tracking ────────────────────
    readonly property int outgoingTransferTimeoutMs: 10 * 60 * 1000
    property var pendingOutgoingTransfers: []

    function _fileUrl(path) {
        const clean = String(path).replace(/^file:\/\//, "").replace(/\/+$/, "")
        return "file:///" + clean.replace(/^\/+/, "")
            .split("/")
            .map(seg => encodeURIComponent(seg))
            .join("/")
    }

    function _normalizeFileUrl(url) {
        const raw = String(url)
        if (!raw.startsWith("file://")) return raw
        const body = raw.slice(7)
        if (/%[0-9A-Fa-f]{2}/.test(body)) return raw
        if (!/[\s#?]|[^\x21-\x7E]/.test(body)) return raw
        return root._fileUrl(body)
    }

    function _registerOutgoingShare(devId, url) {
        root._reapOutgoingTransfers()
        const path = String(url).slice("file://".length)
        let fileName = ""
        try {
            fileName = decodeURIComponent(path.split("/").pop() || "")
        } catch (e) {
            fileName = path.split("/").pop() || ""
        }
        const queue = root.pendingOutgoingTransfers.slice()
        queue.push({
            devId: String(devId ?? ""),
            fileName: fileName || Translation.tr("a file"),
            startedAt: Date.now(),
        })
        root.pendingOutgoingTransfers = queue
    }

    function _reapOutgoingTransfers() {
        const now = Date.now()
        const alive = root.pendingOutgoingTransfers.filter(t => now - t.startedAt < root.outgoingTransferTimeoutMs)
        if (alive.length !== root.pendingOutgoingTransfers.length)
            root.pendingOutgoingTransfers = alive
    }

    readonly property int _phoneRepeatWindowMs: 30 * 60 * 1000
    property var _recentPhonePopups: ({})

    function _phoneSignature(summary, body) {
        const norm = s => String(s ?? "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim().toLowerCase()
        return norm(summary) + "\u0001" + norm(body)
    }

    function isRepeatedPhoneNotification(summary, body) {
        const now = Date.now()
        const seen = root._recentPhonePopups
        for (const key in seen) {
            if (now - seen[key] > root._phoneRepeatWindowMs)
                delete seen[key]
        }
        const sig = root._phoneSignature(summary, body)
        const repeated = seen[sig] !== undefined
        seen[sig] = now
        return repeated
    }

    function isIgnoredNotification(notification) {
        if (!notification) return true
        const summary = String(notification.summary ?? notification.title ?? "").trim()
        const body = String(notification.body ?? notification.text ?? "").trim()
        const ticker = String(notification.ticker ?? "").trim()
        const pkg = String(notification.package ?? "").trim().toLowerCase()

        if (pkg === "com.android.systemui" || pkg === "android") return true

        const summaryLower = summary.toLowerCase()
        if (summaryLower === "system ui" || summaryLower === "systemui"
            || summaryLower === "com.android.systemui" || summaryLower === "android system"
            || summaryLower === "sistema android" || summaryLower === "iu do sistema"
            || summaryLower === "interface do sistema" || summaryLower === "system-ui"
            || summaryLower === "android-system" || summaryLower === "system"
            || summaryLower === "android") {
            return true
        }

        const placeholderRegex = /^\d+\s+(?:more\s+notifications?|notificaç(?:ão|ões)\s+a\s+mais|outras?\s+notificaç(?:ão|ões)|weitere\s+benachrichtigung(?:en)?|nouvelles?\s+notifications?|notificaciones?\s+más|notifications?\s+de\s+plus)/i
        if (placeholderRegex.test(body) || placeholderRegex.test(summary) || placeholderRegex.test(ticker))
            return true

        const unlockRegex = /^(?:unlock\s+to\s+view|desbloqueie\s+para\s+ver|desbloquear\s+para\s+ver|zum\s+anzeigen\s+entsperren|déverrouiller\s+pour\s+afficher)/i
        if (unlockRegex.test(body) || unlockRegex.test(summary) || unlockRegex.test(ticker))
            return true

        if (!summary && !body && !ticker) return true
        return false
    }

    function considerTransferNotification(notification) {
        if (root.pendingOutgoingTransfers.length === 0) return false
        const appName = String(notification?.appName ?? "")
        if (!/kdeconnect/i.test(appName)) return false
        const text = String(notification?.summary ?? "") + " " + String(notification?.body ?? "")
        if (!/transfer/i.test(text)) return false
        root._reapOutgoingTransfers()
        const queue = root.pendingOutgoingTransfers.slice()
        const transfer = queue.shift()
        root.pendingOutgoingTransfers = queue
        if (!transfer) return false
        const device = root._findDevice(transfer.devId)
        const deviceName = device?.name ?? Translation.tr("your device")
        const failed = /fail|falh|error|erro/i.test(text)
        Quickshell.execDetached([
            "notify-send", "-a", "KDE Connect", "-i", "smartphone",
            "-u", failed ? "critical" : "normal",
            failed ? Translation.tr("File transfer failed") : Translation.tr("File sent"),
            failed
                ? Translation.tr("Could not send %1 to %2").arg(transfer.fileName).arg(deviceName)
                : Translation.tr("%1 was sent to %2").arg(transfer.fileName).arg(deviceName)
        ])
        return true
    }

    // ─── Wireless host resolution & ADB target args ─────────

    function _kdeConnectIp(devId) {
        const dev = root._findDevice(devId || root.activeDeviceId)
        if (!dev) return ""
        const addrs = dev.reachableAddresses || []
        for (let i = 0; i < addrs.length; i++) {
            const a = String(addrs[i]).trim()
            if (a.length > 0) return a
        }
        return ""
    }

    function _resolveWirelessHost(devId) {
        const c = Config.options?.phone?.scrcpy ?? null
        if (!c) return ""
        if (c.autoWirelessIp && root.mdnsWirelessHost.indexOf(":") > 0) {
            const mip = root.mdnsWirelessHost.split(":")[0]
            const kip = root._kdeConnectIp(devId)
            if (!kip || mip === kip) return root.mdnsWirelessHost
        }
        const port = (c.wirelessPort && String(c.wirelessPort).trim() !== "")
            ? String(c.wirelessPort).trim() : "5555"
        let ip = ""
        if (c.autoWirelessIp) ip = root._kdeConnectIp(devId)
        if (!ip) ip = (c.wirelessIp || "").trim()
        if (!ip) return ""
        return (ip.indexOf(":") < 0) ? (ip + ":" + port) : ip
    }

    function adbTargetArgs() {
        if (root.adbDeviceCount === 1) return []
        if (root.resolvedAdbSerial) return ["-s", root.resolvedAdbSerial]
        const scrcpyConfig = Config.options?.phone?.scrcpy
        if (!scrcpyConfig?.useWireless) return []
        const host = root.resolvedWirelessHost
        return host ? ["-s", host] : []
    }

    // ─── Unified scrcpy convenience wrappers ────────────────

    function promptWirelessConnect(devId) {
        const c = Config.options?.phone?.scrcpy ?? null
        const host = root._resolveWirelessHost(devId)
        if (c && c.autoWirelessIp && host) {
            c.useWireless = true
            root.adbConnect(host)
            return
        }
        if (wirelessPromptProc.running) return
        const prevIp = (c?.wirelessIp || "").trim()
        const prevPort = (c?.wirelessPort || "5555").trim() || "5555"
        const prevVal = prevIp ? (prevIp + ":" + prevPort) : "192.168.1.50:5555"
        wirelessPromptProc.command = [
            "sh", "-c",
            "if command -v kdialog >/dev/null 2>&1; then " +
            "  kdialog --inputbox 'Enter Device IP and Port (IP:PORT):' \"$1\" 2>/dev/null; " +
            "elif command -v zenity >/dev/null 2>&1; then " +
            "  zenity --entry --title='Wireless ADB' --text='Enter Device IP and Port (IP:PORT):' --entry-text=\"$1\" 2>/dev/null; " +
            "fi",
            "_", prevVal
        ]
        wirelessPromptProc.running = true
    }

    Process {
        id: wirelessPromptProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const txt = String(this.text || "").trim()
                if (!txt) return
                root.adbConnect(txt)
            }
        }
    }

    function launchScrcpy(devId, mode, deepLink) {
        if (mode === "wireless" && Config.options?.phone?.scrcpy) {
            Config.options.phone.scrcpy.useWireless = true
        } else if (mode === "usb" && Config.options?.phone?.scrcpy) {
            Config.options.phone.scrcpy.useWireless = false
        }
        if (deepLink && deepLink.package) {
            PhoneScrcpyService.launchApp(deepLink.package)
        } else {
            PhoneScrcpyService.openMirrorWindow()
        }
    }

    function killScrcpy() {
        PhoneScrcpyService.stopMirroring()
    }

    function focusScrcpyWindow() {
        PhoneScrcpyService.focusMirror()
    }

    // ─── Persisted state & notification cache ───────────────
    function _restorePersistedState() {
        root._initNotificationsCache()
        const persistedId = Persistent.states?.sidebar?.policies?.phone?.activeDeviceId ?? ""
        if (!root.activeDeviceId && persistedId) {
            root.activeDeviceId = persistedId
        }
        root._sanitiseActiveDevice()
        const cached = root._getCachedNotifications(root.activeDeviceId)
        if (cached.length > 0 && root.notifications.length === 0) {
            root.notifications = cached
        }
    }

    Connections {
        target: Persistent
        ignoreUnknownSignals: true
        function onReadyChanged() {
            if (Persistent.ready) root._restorePersistedState()
        }
    }

    Timer {
        id: cacheSaveTimer
        interval: 2000
        repeat: false
        onTriggered: root._saveNotificationsCache()
    }

    function _initNotificationsCache() {
        try {
            const raw = Persistent.states?.sidebar?.policies?.phone?.cachedNotificationsJson ?? ""
            root._notificationsCache = raw ? JSON.parse(raw) : {}
        } catch (e) {
            root._notificationsCache = {}
        }
    }

    function _saveNotificationsCache() {
        if (!root.activeDeviceId) return
        const slim = root.notifications.map(n => ({
            publicId: n.publicId,
            appName: n.appName,
            summary: n.summary,
            body: n.body,
            ticker: n.ticker,
            time: n.time,
            package: n.package,
            replyId: n.replyId,
            replyPlaceholder: n.replyPlaceholder,
            dismissable: n.dismissable,
            iconPath: n.iconPath,
            image: n.image,
            actions: (n.actions || []).map(a => ({ key: a.key, label: a.label }))
        }))
        root._notificationsCache[root.activeDeviceId] = {
            timestamp: Date.now(),
            notifications: slim
        }
        if (Persistent.states?.sidebar?.policies?.phone) {
            Persistent.states.sidebar.policies.phone.cachedNotificationsJson =
                JSON.stringify(root._notificationsCache)
        }
    }

    function _getCachedNotifications(devId) {
        if (!devId) return []
        const entry = root._notificationsCache[devId]
        return entry && Array.isArray(entry.notifications)
            ? root._normaliseNotifications(entry.notifications)
            : []
    }

    // ─── Remote Keyboard ────────────────────────────────────
    property var _remoteKeyboardStates: ({})
    readonly property bool remoteKeyboardActive: root.activeDeviceId.length > 0
        && root._remoteKeyboardStates[root.activeDeviceId] === true

    readonly property var remoteSpecialKeys: ({
        "backspace": 1, "tab": 2, "left": 4, "up": 5, "right": 6, "down": 7,
        "pageup": 8, "pagedown": 9, "home": 10, "end": 11, "enter": 12,
        "delete": 13, "escape": 14
    })

    function sendRemoteText(text: string): void {
        if (!text || !root._validDbusSeg(root.activeDeviceId)) return
        root._sendRemoteKey(text, 0, false, false, false)
    }

    function sendRemoteKey(key: string, shift: bool, ctrl: bool, alt: bool): void {
        const special = root.remoteSpecialKeys[key] ?? 0
        root._sendRemoteKey(special > 0 ? "" : key, special, shift, ctrl, alt)
    }

    function _sendRemoteKey(key, special, shift, ctrl, alt) {
        if (!root._validDbusSeg(root.activeDeviceId)) return
        Quickshell.execDetached([
            "busctl", "--user", "--", "call",
            "org.kde.kdeconnect",
            "/modules/kdeconnect/devices/" + root.activeDeviceId + "/remotekeyboard",
            "org.kde.kdeconnect.device.remotekeyboard",
            "sendKeyPress", "sibbbb",
            String(key ?? ""), String(special), String(!!shift), String(!!ctrl), String(!!alt), "false"
        ])
    }

    // ─── KDE Connect Run Commands sync ──────────────────────
    readonly property string _runCommandsKey: root.ready && root._enabled && root._validDbusSeg(root.activeDeviceId)
        ? root.activeDeviceId + ":" + ((Config.options?.phone?.remoteCommands ?? true) ? "enable" : "disable")
        : ""
    on_RunCommandsKeyChanged: if (root._runCommandsKey.length > 0) runCommandsDebounce.restart()

    Timer {
        id: runCommandsDebounce
        interval: 1500
        repeat: false
        onTriggered: {
            if (root._runCommandsKey.length === 0 || runCommandsProc.running) return
            const parts = root._runCommandsKey.split(":")
            runCommandsProc.command = [
                "python3",
                Quickshell.shellPath("scripts/phone/kdeconnect_runcommands.py"),
                parts[0], parts[1]
            ]
            runCommandsProc.running = true
        }
    }

    Process {
        id: runCommandsProc
        running: false
        stderr: SplitParser {
            onRead: line => {
                if (String(line || "").trim().length > 0)
                    console.warn("[KdeConnectService] run commands:", line)
            }
        }
    }

    function openExtendedUnlockSettings() {
        if (!root.adbReachable) {
            root.actionFeedback(Translation.tr("Phone not reachable over ADB"), false)
            return
        }
        if (trustSettingsProc.running) return
        const serial = root.adbTargetArgs().length >= 2 ? root.adbTargetArgs()[1] : ""
        trustSettingsProc.command = [
            "bash", "-c",
            "S=\"$1\"; " +
            "run_adb() { if [ -n \"$S\" ]; then timeout 5 adb -s \"$S\" \"$@\"; else timeout 5 adb \"$@\"; fi; }; " +
            "run_adb shell input keyevent 224 >/dev/null 2>&1; " +
            "run_adb shell am start -n com.google.android.gms/.trustagent.TrustAgentSearchEntryPointActivity >/dev/null 2>&1 " +
            "|| run_adb shell am start -a android.settings.SECURITY_SETTINGS >/dev/null 2>&1",
            "_", serial
        ]
        trustSettingsProc.running = true
    }

    Process {
        id: trustSettingsProc
        running: false
    }
}
