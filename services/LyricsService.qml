pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.modules.common
import qs.modules.common.functions

/**
 * Per-player+track lyrics/captions cache, active-request coordinator, timing-offset registry,
 * and shared synced/plain/loop pacing helpers.
 *
 * Shared by media flash cards, desktop media widgets, Left Sidebar, Dashboard Media Page,
 * and Live Captions — strictly non-ASR (never invokes `livecaptions`, `parec`, or `songrec`).
 */
Singleton {
    id: root

    readonly property int before: 3
    readonly property int after: 3
    readonly property int total: 7
    readonly property real leadSeconds: 0.15
    readonly property int maxCacheEntries: 64
    readonly property string scriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/lyrics/lyrics.py`

    // Incremented whenever per-track cache entries or timing offsets change so bound widgets refresh.
    property int revision: 0

    signal resyncRequested(string trackKey)

    property var _entries: ({})
    property var _entryOrder: []
    property var _timingOffsets: ({})
    property var _activeRequests: ({})
    property int _nextRequestId: 0

    function cleanMediaUrl(rawUrl) {
        const u = String(rawUrl ?? "").trim()
        if (u.length === 0) return ""
        const ytMatch = u.match(/(?:youtube\.com\/(?:watch\?(?:[^#]*&)?v=|shorts\/|live\/|embed\/)|youtu\.be\/)([A-Za-z0-9_-]{11})/)
        if (ytMatch && ytMatch[1]) {
            const isMusic = /music\.youtube\.com/i.test(u)
            return (isMusic ? "ytm:" : "yt:") + ytMatch[1]
        }
        return u
    }

    function playerKey(player) {
        if (!player) return ""
        return String(player.dbusName || player.identity || player.desktopEntry || "unknown")
    }

    // Stable track key excluding volatile `player.length` so browser duration jitter never invalidates cache.
    function trackKey(player) {
        if (!player) return ""
        const pKey = root.playerKey(player)
        const title = String(player.trackTitle ?? "").trim()
        const artist = String(player.trackArtist ?? "").trim()
        const cleanUrl = root.cleanMediaUrl(player.metadata?.["xesam:url"] ?? "")
        const artUrl = String(player.trackArtUrl ?? player.metadata?.["mpris:artUrl"] ?? "").trim()
        const embedded = String(player.metadata?.["xesam:asText"] ?? player.metadata?.["xesam:lyrics"] ?? "").trim()
        if (!title && !cleanUrl && !artUrl && !embedded) return ""
        return `${pKey}::${title}::${artist}::${cleanUrl}`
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
        const clamped = Math.max(-30.0, Math.min(30.0, Number(offset) || 0.0))
        let rounded = Math.round(clamped * 100) / 100
        if (Math.abs(rounded) < 0.005) rounded = 0.0
        const offsets = root._timingOffsets
        if (rounded === 0.0) {
            delete offsets[tKey]
        } else {
            offsets[tKey] = rounded
        }
        root._timingOffsets = offsets
        root.revision += 1
    }

    function adjustTimingOffset(tKey, delta) {
        if (!tKey) return 0.0
        const next = root.getTimingOffset(tKey) + (Number(delta) || 0.0)
        root.setTimingOffset(tKey, next)
        return root.getTimingOffset(tKey)
    }

    function resetAndResync(tKey) {
        if (!tKey) return
        const offsets = root._timingOffsets
        if (offsets[tKey] !== undefined) {
            delete offsets[tKey]
            root._timingOffsets = offsets
        }
        root.revision += 1
        root.resyncRequested(tKey)
    }

    function formatTimingOffset(offset) {
        const num = Math.round((Number(offset) || 0.0) * 100) / 100
        if (Math.abs(num) < 0.005) return ""
        const hasTwoDecimals = Math.abs(num * 10 - Math.round(num * 10)) > 0.001
        return (num > 0 ? "+" : "") + num.toFixed(hasTwoDecimals ? 2 : 1) + "s"
    }

    function buildSlots(lines, idx, isLoop = false) {
        let result = []
        const list = Array.isArray(lines) ? lines : []
        const len = list.length
        for (let i = 0; i < root.total; i++) {
            const rawIdx = idx - root.before + i
            if (isLoop && len > 1 && idx >= 0) {
                const wrapped = ((rawIdx % len) + len) % len
                result.push(list[wrapped]?.text || "♪")
            } else if (rawIdx >= 0 && rawIdx < len) {
                result.push(list[rawIdx]?.text || "♪")
            } else {
                result.push("")
            }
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

    function _syncPeriod(entry) {
        const lines = Array.isArray(entry?.lines) ? entry.lines : []
        if (lines.length === 0) return 0
        const matchedDur = Number(entry?.matchedDuration) || 0
        if (matchedDur > 0) return matchedDur
        const lastTime = Number(lines[lines.length - 1]?.time ?? 0)
        return lastTime >= 0 ? (lastTime + 4.0) : 0
    }

    function _plainPassDuration(entry, trackDuration) {
        const lines = Array.isArray(entry?.lines) ? entry.lines : []
        const isLoop = Boolean(entry?.isLoopOrAmv)
        const matchedDur = Number(entry?.matchedDuration) || 0
        if (isLoop && matchedDur > 0) return matchedDur
        const dur = Number(trackDuration) || 0
        if (dur > 0) return dur
        return Math.max(30, lines.length * 3.5)
    }

    function effectiveIndexAt(entry, pos, trackDuration) {
        const lines = Array.isArray(entry?.lines) ? entry.lines : []
        if (lines.length === 0) return -1

        const isSynced = entry?.synced !== false
        const isLoop = Boolean(entry?.isLoopOrAmv)

        if (isSynced) {
            let effPos = Number(pos) || 0
            if (isLoop) {
                const period = root._syncPeriod(entry)
                if (period > 0) {
                    effPos = ((effPos % period) + period) % period
                }
            }
            return root.indexAt(lines, effPos + root.leadSeconds)
        }

        // Plain / unsynced lyrics paced proportionally across track or matched loop duration
        const passDuration = root._plainPassDuration(entry, trackDuration)
        const rawPos = Number(pos) || 0
        const effPos = isLoop
            ? (((rawPos % passDuration) + passDuration) % passDuration)
            : Math.max(0, rawPos)
        const secPerLine = passDuration / lines.length
        let idx = Math.floor(effPos / secPerLine)
        if (isLoop) {
            idx = ((idx % lines.length) + lines.length) % lines.length
        } else {
            idx = Math.max(0, Math.min(lines.length - 1, idx))
        }
        return idx
    }

    function nextBoundaryDelayMs(entry, idx, pos, trackDuration) {
        const lines = Array.isArray(entry?.lines) ? entry.lines : []
        if (lines.length === 0) return -1

        const isSynced = entry?.synced !== false
        const isLoop = Boolean(entry?.isLoopOrAmv)

        if (isSynced) {
            let effPos = Number(pos) || 0
            let period = 0
            if (isLoop) {
                period = root._syncPeriod(entry)
                if (period > 0) {
                    effPos = ((effPos % period) + period) % period
                }
            }
            const next = lines[idx + 1]
            if (next) {
                const delayMs = (next.time - root.leadSeconds - effPos) * 1000
                return Math.max(16, Math.ceil(delayMs))
            }
            if (isLoop && period > 0) {
                const firstTime = Math.max(0, Number(lines[0]?.time ?? 0) - root.leadSeconds)
                const delayMs = (period - effPos + firstTime) * 1000
                return Math.max(50, Math.ceil(delayMs))
            }
            return -1
        }

        // Plain / unsynced lyrics boundary scheduling (guaranteed >= 50ms, never 1ms busy-loop)
        if (!isLoop && idx >= lines.length - 1) return -1
        const passDuration = root._plainPassDuration(entry, trackDuration)
        const rawPos = Number(pos) || 0
        const effPos = isLoop
            ? (((rawPos % passDuration) + passDuration) % passDuration)
            : Math.max(0, rawPos)
        const secPerLine = passDuration / lines.length
        const nextBoundary = (idx + 1) * secPerLine
        const delayMs = (nextBoundary - effPos) * 1000
        return Math.max(50, Math.ceil(delayMs))
    }

    function cancelRequestForPlayer(pKey) {
        if (!pKey) return
        const existing = root._activeRequests[pKey]
        if (!existing) return
        const staleTrackKey = existing.trackKey
        existing.cancelled = true
        existing.running = false
        delete root._activeRequests[pKey]
        if (staleTrackKey && root._entries[staleTrackKey]?.status === "loading") {
            const entries = root._entries
            delete entries[staleTrackKey]
            root._entries = entries
            root._entryOrder = root._entryOrder.filter(k => k !== staleTrackKey)
            root.revision += 1
        }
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
        const mediaUrl = String(player.metadata?.["xesam:url"] ?? "").trim()
        const artUrl = String(player.trackArtUrl ?? player.metadata?.["mpris:artUrl"] ?? "").trim()
        const trackId = String(player.metadata?.["mpris:trackid"] ?? "").trim()
        const embeddedLyrics = String(player.metadata?.["xesam:asText"] ?? player.metadata?.["xesam:lyrics"] ?? "").trim()
        const dbusName = String(player.dbusName ?? "").trim()

        const hasInfo = embeddedLyrics.length > 0
            || mediaUrl.length > 0
            || artUrl.length > 0
            || (title.length > 0 && (artist.length > 0 || title.indexOf(" - ") >= 0))

        if (!tKey || !hasInfo) {
            root.cancelRequestForPlayer(pKey)
            if (tKey) {
                root._setEntry(tKey, {
                    status: "no_info",
                    source: "none",
                    synced: false,
                    isLoopOrAmv: false,
                    matchedDuration: 0.0,
                    lines: []
                })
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
        root._setEntry(tKey, {
            status: "loading",
            source: "none",
            synced: false,
            isLoopOrAmv: false,
            matchedDuration: 0.0,
            lines: []
        })

        const cmd = [
            "python3", "-B",
            root.scriptPath,
            "--json",
            "--title", title,
            "--artist", artist,
            "--duration", String(isFinite(duration) ? duration : 0),
            "--dbus-name", dbusName,
            "--timeout", "8.0"
        ]
        if (mediaUrl.length > 0) cmd.push("--url", mediaUrl)
        if (artUrl.length > 0) cmd.push("--art-url", artUrl)
        if (trackId.length > 0) cmd.push("--track-id", trackId)
        if (embeddedLyrics.length > 0) cmd.push("--embedded-lyrics", embeddedLyrics)

        root._nextRequestId += 1
        const proc = fetchProcComponent.createObject(root, {
            requestId: root._nextRequestId,
            playerKey: pKey,
            trackKey: tKey,
            command: cmd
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
        const emptyNotFound = {
            status: "not_found",
            source: "none",
            synced: false,
            isLoopOrAmv: false,
            matchedDuration: 0.0,
            lines: []
        }
        if (trimmed.length === 0 || trimmed === "not_found") return emptyNotFound
        if (trimmed === "no_info") {
            return {
                status: "no_info",
                source: "none",
                synced: false,
                isLoopOrAmv: false,
                matchedDuration: 0.0,
                lines: []
            }
        }

        if (trimmed.startsWith("{")) {
            try {
                const data = JSON.parse(trimmed)
                const st = String(data.status ?? "not_found")
                if (st === "no_info") {
                    return {
                        status: "no_info",
                        source: "none",
                        synced: false,
                        isLoopOrAmv: false,
                        matchedDuration: 0.0,
                        lines: []
                    }
                }
                const rawLines = Array.isArray(data.lines) ? data.lines : []
                const lines = []
                for (let i = 0; i < rawLines.length; i++) {
                    const item = rawLines[i]
                    const t = Number(item?.time)
                    const txt = String(item?.text ?? "")
                    if (!isNaN(t)) lines.push({ time: t, text: txt })
                }
                if (st !== "ok" || lines.length === 0) return emptyNotFound
                return {
                    status: "ok",
                    source: String(data.source ?? "synced_lyrics"),
                    synced: data.synced !== false,
                    isLoopOrAmv: Boolean(data.isLoopOrAmv),
                    matchedDuration: Number(data.matchedDuration) || 0.0,
                    lines: lines
                }
            } catch (e) {
                return emptyNotFound
            }
        }

        // Legacy delimiter fallback
        const parts = trimmed.split("§")
        if (parts.length < 3 || parts[parts.length - 1].trim() !== "ok") {
            return emptyNotFound
        }
        const lines = []
        for (let i = 0; i < parts.length - 1; i += 2) {
            const t = parseFloat(parts[i])
            const txt = parts[i + 1] || ""
            if (!isNaN(t)) lines.push({ time: t, text: txt })
        }
        if (lines.length === 0) return emptyNotFound
        return {
            status: "ok",
            source: "synced_lyrics",
            synced: true,
            isLoopOrAmv: false,
            matchedDuration: 0.0,
            lines: lines
        }
    }

    Component {
        id: fetchProcComponent
        Process {
            id: proc
            property int requestId: 0
            property string playerKey: ""
            property string trackKey: ""
            property bool cancelled: false
            property bool _streamFinished: false
            property bool _exited: false
            property int _exitCode: 0
            property bool _finalized: false
            running: false

            function _tryFinalize() {
                if (proc._finalized || (!proc.cancelled && (!proc._exited || !proc._streamFinished))) return
                proc._finalized = true
                const isCurrent = !proc.cancelled
                    && root._activeRequests[proc.playerKey] === proc
                if (root._activeRequests[proc.playerKey] === proc) {
                    delete root._activeRequests[proc.playerKey]
                }
                if (isCurrent) {
                    const outText = String(outCollector.text ?? "").trim()
                    if (proc._exitCode !== 0 || outText.length === 0) {
                        root._setEntry(proc.trackKey, {
                            status: "not_found",
                            source: "none",
                            synced: false,
                            isLoopOrAmv: false,
                            matchedDuration: 0.0,
                            lines: []
                        })
                    } else {
                        root._setEntry(proc.trackKey, root._parseOutput(outText))
                    }
                }
                Qt.callLater(() => {
                    if (proc) proc.destroy()
                })
            }

            stdout: StdioCollector {
                id: outCollector
                onStreamFinished: {
                    proc._streamFinished = true
                    proc._tryFinalize()
                }
            }

            onExited: (exitCode) => {
                proc._exitCode = exitCode
                proc._exited = true
                proc._tryFinalize()
            }
        }
    }
}
