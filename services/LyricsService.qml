pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.modules.common

/**
 * Per-player+track lyrics cache, active-request coordinator, and timing-offset registry.
 * State is strictly keyed by player identity + track metadata so multiple media cards
 * never share lyrics or bleed state across players.
 */
Singleton {
    id: root

    readonly property int before: 3
    readonly property int after: 3
    readonly property int total: 7
    readonly property real leadSeconds: 0.15
    readonly property int maxCacheEntries: 64

    // Incremented whenever per-track cache entries change so bound Lyrics widgets refresh.
    property int revision: 0

    property var _entries: ({})
    property var _entryOrder: []
    property var _timingOffsets: ({})
    property var _activeRequests: ({})
    property int _nextRequestId: 0

    function playerKey(player) {
        if (!player) return ""
        return String(player.dbusName || player.identity || player.desktopEntry || "unknown")
    }

    function trackKey(player) {
        if (!player) return ""
        const pKey = root.playerKey(player)
        const title = String(player.trackTitle ?? "").trim()
        const artist = String(player.trackArtist ?? "").trim()
        const duration = Math.round(Number(player.length ?? 0))
        if (!title) return ""
        return `${pKey}::${title}::${artist}::${duration}`
    }

    function entryFor(tKey, rev) {
        void rev
        if (!tKey) return null
        return root._entries[tKey] ?? null
    }

    function _setEntry(tKey, entry) {
        if (!tKey) return
        const entries = root._entries
        const order = root._entryOrder
        if (entries[tKey] === undefined) {
            order.push(tKey)
            while (order.length > root.maxCacheEntries) {
                const evicted = order.shift()
                delete entries[evicted]
                delete root._timingOffsets[evicted]
            }
        }
        entries[tKey] = entry
        root._entries = entries
        root._entryOrder = order
        root.revision += 1
    }

    function getTimingOffset(tKey, rev) {
        void rev
        if (!tKey) return 0.0
        const val = root._timingOffsets[tKey]
        return typeof val === "number" ? val : 0.0
    }

    function setTimingOffset(tKey, offset) {
        if (!tKey) return
        const offsets = root._timingOffsets
        offsets[tKey] = Math.round(Number(offset) * 10) / 10
        root._timingOffsets = offsets
        root.revision += 1
    }

    function adjustTimingOffset(tKey, delta) {
        if (!tKey) return 0.0
        const next = Math.round((root.getTimingOffset(tKey) + delta) * 10) / 10
        root.setTimingOffset(tKey, next)
        return next
    }

    function buildSlots(lines, idx) {
        let result = []
        const list = Array.isArray(lines) ? lines : []
        for (let i = 0; i < root.total; i++) {
            const lineIdx = idx - root.before + i
            if (lineIdx >= 0 && lineIdx < list.length)
                result.push(list[lineIdx].text || "♪")
            else
                result.push("")
        }
        return result
    }

    function indexAt(lines, pos) {
        if (!Array.isArray(lines) || lines.length === 0) return -1
        let low = 0
        let high = lines.length - 1
        let result = -1
        while (low <= high) {
            const mid = (low + high) >> 1
            if (lines[mid].time <= pos) {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }

    function cancelRequestForPlayer(pKey) {
        if (!pKey) return
        const existing = root._activeRequests[pKey]
        if (!existing) return
        existing.cancelled = true
        existing.running = false
        delete root._activeRequests[pKey]
        Qt.callLater(() => {
            if (existing) existing.destroy()
        })
    }

    function cancelStaleRequestForPlayer(pKey, currentTrackKey) {
        if (!pKey) return
        const existing = root._activeRequests[pKey]
        if (!existing || existing.trackKey === currentTrackKey) return
        root.cancelRequestForPlayer(pKey)
    }

    function requestLyrics(player, forceRefresh) {
        if (!player) return
        const pKey = root.playerKey(player)
        const tKey = root.trackKey(player)
        const title = String(player.trackTitle ?? "").trim()
        const artist = String(player.trackArtist ?? "").trim()
        const duration = Number(player.length ?? 0)

        if (!tKey || !title || !artist) {
            root.cancelRequestForPlayer(pKey)
            if (tKey) {
                root._setEntry(tKey, { status: "no_info", lines: [] })
            }
            return
        }

        if (!forceRefresh) {
            const cached = root._entries[tKey]
            if (cached) {
                if (cached.status === "ok" || cached.status === "not_found" || cached.status === "no_info") {
                    return
                }
                if (cached.status === "loading" && root._activeRequests[pKey]?.trackKey === tKey) {
                    return
                }
            }
        }

        // Cancel any previous in-flight request for this player so stale output cannot overwrite
        root.cancelRequestForPlayer(pKey)
        root._setEntry(tKey, { status: "loading", lines: [] })

        root._nextRequestId += 1
        const proc = fetchProcComponent.createObject(root, {
            requestId: root._nextRequestId,
            playerKey: pKey,
            trackKey: tKey,
            command: [
                "python3", "-B",
                `${Directories.scriptPath}/lyrics/lyrics.py`,
                title,
                artist,
                String(Math.floor(duration))
            ]
        })
        root._activeRequests[pKey] = proc
        proc.running = true
    }

    function restartLyrics(player) {
        const target = player ?? MprisController.activePlayer
        if (!target) return
        if (!player && !target.isPlaying) return
        root.requestLyrics(target, Boolean(player))
    }

    function _parseOutput(raw) {
        const trimmed = String(raw ?? "").trim()
        if (trimmed === "not_found") return { status: "not_found", lines: [] }
        if (trimmed === "no_info") return { status: "no_info", lines: [] }

        const parts = trimmed.split("§")
        if (parts.length < 3 || parts[parts.length - 1].trim() !== "ok") {
            return { status: "not_found", lines: [] }
        }

        const lines = []
        for (let i = 0; i < parts.length - 1; i += 2) {
            const t = parseFloat(parts[i])
            const txt = parts[i + 1] || ""
            if (!isNaN(t)) lines.push({ time: t, text: txt })
        }
        if (lines.length === 0) return { status: "not_found", lines: [] }
        return { status: "ok", lines: lines }
    }

    Component {
        id: fetchProcComponent
        Process {
            id: proc
            property int requestId: 0
            property string playerKey: ""
            property string trackKey: ""
            property bool cancelled: false
            property string outputBuffer: ""
            running: false

            stdout: SplitParser {
                onRead: data => {
                    if (!proc.cancelled) {
                        proc.outputBuffer += data
                    }
                }
            }

            onExited: (exitCode) => {
                const isCurrent = !proc.cancelled
                    && root._activeRequests[proc.playerKey] === proc
                if (root._activeRequests[proc.playerKey] === proc) {
                    delete root._activeRequests[proc.playerKey]
                }
                if (isCurrent) {
                    if (exitCode !== 0 || proc.outputBuffer.trim().length === 0) {
                        root._setEntry(proc.trackKey, { status: "not_found", lines: [] })
                    } else {
                        root._setEntry(proc.trackKey, root._parseOutput(proc.outputBuffer))
                    }
                }
                Qt.callLater(() => {
                    if (proc) proc.destroy()
                })
            }
        }
    }
}
