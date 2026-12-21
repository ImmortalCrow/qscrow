pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

Singleton {
    id: root

    property bool available: false
    property bool ready: false
    property string sourcePath: ""
    property string lastError: ""

    Connections {
        target: KdeConnectService
        ignoreUnknownSignals: true
        function onActiveDeviceIdChanged() {
            root.refresh()
        }
    }

    property var contacts: []
    property string searchQuery: ""
    property var filteredContacts: []

    readonly property int count: contacts ? contacts.length : 0
    property int hiddenCount: 0

    readonly property bool hideUnnamed: Config.options?.phone?.contacts?.hideUnnamed ?? true
    onHideUnnamedChanged: root._updateFilteredContacts()

    function refresh(): void {
        if (!root._enabled) return
        root._forceEmit = true
        root._readOnce()
    }

    function setSearchQuery(query: string): void {
        root.searchQuery = query
        root._updateFilteredContacts()
    }

    function contactById(id: string): var {
        if (!contacts) return null
        for (let i = 0; i < contacts.length; i++) {
            if (contacts[i].id === id) return contacts[i]
        }
        return null
    }

    function contactByNumber(number: string): var {
        const digits = String(number ?? "").replace(/\D/g, "")
        if (digits.length < 6)
            return null
        const tail = digits.slice(-9)
        for (const contact of (root.contacts ?? [])) {
            for (const phone of (contact.phones ?? [])) {
                const other = String(phone.value ?? phone ?? "").replace(/\D/g, "")
                if (other.length >= 6 && other.slice(-9) === tail)
                    return contact
            }
        }
        return null
    }

    function copyPhone(number: string): void {
        if (!number) return
        Quickshell.clipboardText = String(number)
        KdeConnectService.dispatchActionFeedback(Translation.tr("Phone number copied"), true)
    }

    /** Sends an SMS directly over KDE Connect (works over Wi-Fi without ADB). */
    function sendSms(number: string, message: string): void {
        const cleanNum = String(number ?? "").trim()
        const cleanMsg = String(message ?? "").trim()
        if (!cleanNum) {
            KdeConnectService.dispatchActionFeedback(Translation.tr("No phone number"), false)
            return
        }
        if (!cleanMsg) {
            KdeConnectService.dispatchActionFeedback(Translation.tr("Enter a message to send"), false)
            return
        }
        KdeConnectService.sendSms(KdeConnectService.activeDeviceId, cleanNum, cleanMsg)
    }

    function _sanitizeDialNumber(number: string): string {
        return String(number ?? "").replace(/[^+0-9*#,;]/g, "")
    }

    function _shellQuoteAndroid(arg: string): string {
        return "'" + String(arg ?? "").replace(/'/g, "'\\''") + "'"
    }

    function openDialer(number: string): void {
        const displayNum = String(number ?? "").trim()
        const dialNum = root._sanitizeDialNumber(displayNum)
        if (!dialNum) {
            KdeConnectService.dispatchActionFeedback(Translation.tr("No valid phone number"), false)
            return
        }
        if (!KdeConnectService.adbReachable) {
            KdeConnectService.dispatchActionFeedback(
                Translation.tr("Dialer requires ADB (USB or Wireless Debugging)"), false)
            return
        }
        root._startIntent("android.intent.action.DIAL", "tel:" + encodeURIComponent(dialNum),
            Translation.tr("Opening dialer for %1…").arg(displayNum))
    }

    function composeSms(number: string): void {
        const displayNum = String(number ?? "").trim()
        const dialNum = root._sanitizeDialNumber(displayNum)
        if (!dialNum) {
            KdeConnectService.dispatchActionFeedback(Translation.tr("No valid phone number"), false)
            return
        }
        if (!KdeConnectService.adbReachable) {
            KdeConnectService.dispatchActionFeedback(
                Translation.tr("SMS app launch requires ADB — use Quick SMS to send via KDE Connect"), false)
            return
        }
        root._startIntent("android.intent.action.SENDTO", "sms:" + encodeURIComponent(dialNum),
            Translation.tr("Opening SMS for %1…").arg(displayNum))
    }

    function _startIntent(action: string, uri: string, feedback: string): void {
        KdeConnectService.withAdbTarget(targetArgs => {
            if (!KdeConnectService.adbReachable) {
                KdeConnectService.dispatchActionFeedback(Translation.tr("Phone is not reachable over ADB"), false)
                return
            }
            const cmd = ["timeout", "6", "adb"].concat(targetArgs || [])
                .concat(["shell", "am", "start", "-a", root._shellQuoteAndroid(action), "-d", root._shellQuoteAndroid(uri)])
            Quickshell.execDetached(cmd)
            KdeConnectService.dispatchActionFeedback(feedback, true)
        })
    }

    function toggleFavorite(contactId: string): void {
        if (!contactId) return
        let currentFavs = (Config.options?.phone?.contacts?.favoriteIds || []).slice()
        const idx = currentFavs.indexOf(contactId)
        if (idx >= 0) {
            currentFavs.splice(idx, 1)
        } else {
            currentFavs.push(contactId)
        }
        Config.options.phone.contacts.favoriteIds = currentFavs
        root._updateFilteredContacts()
    }

    function isFavorite(contactId: string): bool {
        if (!contactId) return false
        const favs = Config.options?.phone?.contacts?.favoriteIds || []
        return favs.indexOf(contactId) >= 0
    }

    function _isNameless(contact: var): bool {
        if (!contact || contact.nameless !== true) return false
        return !root.isFavorite(contact.id)
    }

    function _updateFilteredContacts(): void {
        if (!contacts) {
            filteredContacts = []
            root.hiddenCount = 0
            return
        }
        const base = root.hideUnnamed ? contacts.filter(c => !root._isNameless(c)) : contacts
        root.hiddenCount = contacts.length - base.length

        const q = searchQuery.trim().toLowerCase()
        if (!q) {
            filteredContacts = base
            return
        }
        const cleanQ = q.replace(/[\s\-\(\)\.]/g, "")
        filteredContacts = base.filter(c => {
            if (!c) return false
            if (c.displayName && c.displayName.toLowerCase().includes(q)) return true
            if (c.organization && c.organization.toLowerCase().includes(q)) return true

            if (c.phones) {
                for (let i = 0; i < c.phones.length; i++) {
                    const p = c.phones[i]
                    if (p.value && p.value.toLowerCase().includes(q)) return true
                    if (p.normalized && cleanQ && p.normalized.includes(cleanQ)) return true
                }
            }
            if (c.emails) {
                for (let i = 0; i < c.emails.length; i++) {
                    if (c.emails[i].value && c.emails[i].value.toLowerCase().includes(q)) return true
                }
            }
            return false
        })
    }

    onContactsChanged: root._updateFilteredContacts()

    IpcHandler {
        target: "phoneContacts"
        function refresh() {
            root.refresh()
        }
        function search(query: string) {
            root.setSearchQuery(query)
        }
    }

    readonly property bool _enabled: (Config.options?.sidebar?.phone?.enable ?? true)
        && (Config.options?.phone?.contacts?.enabled ?? true)
    property bool _watching: false
    property bool _forceEmit: false
    property bool _readQueued: false
    property string _lastSnapshot: ""
    property bool _usePolling: false

    // Safe single-flight read: never kill readProcess mid-flight.
    function _readOnce(): void {
        if (!root._enabled) return
        if (readProcess.running) {
            root._readQueued = true
            return
        }
        readProcess.command = [
            "python3",
            Quickshell.shellPath("scripts/kdeconnect/contacts_monitor.py"),
            "--device", KdeConnectService.activeDeviceId || "",
            "--once"
        ]
        readProcess.running = true
    }

    on_EnabledChanged: {
        if (root._enabled) {
            root._readOnce()
        } else {
            root._watching = false
            root._usePolling = false
            root._readQueued = false
        }
    }

    Component.onCompleted: {
        if (root._enabled)
            root._readOnce()
    }

    Timer {
        id: changeDebounce
        interval: 250
        repeat: false
        onTriggered: root._readOnce()
    }

    Timer {
        id: pollTimer
        interval: 5000
        repeat: true
        running: root._enabled && root._usePolling
        onTriggered: root._readOnce()
    }

    Timer {
        id: watchStartCheck
        interval: 1000
        repeat: false
        onTriggered: {
            if (root._watching && !watchProcess.running)
                root._usePolling = true
        }
    }

    Process {
        id: watchProcess
        command: ProcUtils.pdeath(["gio", "monitor", "-d", root.sourcePath])
        running: root._enabled && root._watching && !root._usePolling && root.sourcePath !== ""

        onRunningChanged: {
            if (running)
                root._usePolling = false
        }

        stdout: SplitParser {
            onRead: data => {
                if (String(data || "").trim().length > 0)
                    changeDebounce.restart()
            }
        }
    }

    Process {
        id: readProcess
        running: false

        onExited: {
            root._forceEmit = false
            if (root._readQueued) {
                root._readQueued = false
                Qt.callLater(root._readOnce)
            }
        }

        stdout: SplitParser {
            onRead: data => {
                const raw = String(data || "").trim()
                if (!raw) return
                try {
                    const msg = JSON.parse(raw)
                    if (msg.event === "ready") {
                        root.available = true
                        root.ready = true
                        root.sourcePath = msg.sourcePath || ""
                        root.lastError = ""
                        if (!root._watching) {
                            root._watching = true
                            watchStartCheck.restart()
                        }
                    } else if (msg.event === "snapshot") {
                        const payload = JSON.stringify(msg.contacts || [])
                        if (root._forceEmit || payload !== root._lastSnapshot) {
                            root._lastSnapshot = payload
                            root.contacts = msg.contacts || []
                        }
                    } else if (msg.event === "error") {
                        root.lastError = msg.message || "Unknown contacts error"
                        if (msg.code === "no_contact_source") {
                            root.ready = false
                        }
                    }
                } catch (e) {
                    console.warn("[PhoneContactsService] JSON parse error:", e)
                }
            }
        }

        stderr: SplitParser {
            onRead: data => {
                if (String(data || "").trim().length > 0) {
                    console.warn("[PhoneContactsService stderr]", data)
                }
            }
        }
    }
}
