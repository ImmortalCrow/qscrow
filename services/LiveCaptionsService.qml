pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions

/**
 * Lazy, pin-gated Live Captions service with a non-blocking multi-stage fallback chain.
 *
 * Non-blocking design while pinned and not paused:
 * - Local ASR (`livecaptions` / `libaprilasr.so` + `.april` model + `parec`) runs
 *   immediately as the active live fallback while lookup proceeds in the background —
 *   captions are never hidden or stalled on "Fetching...".
 * - Reuses `LyricsService`'s shared cache directly (local `rox`/embedded/sidecar lyrics,
 *   online synced lyrics, YouTube English/auto-translated captions, local video `.srt`/subs,
 *   plain lyrics, fuzzy AMV/loop lyrics) so media cards/sidebar and Live Captions never
 *   duplicate network or local lookups.
 * - Adds Live-Captions-only capabilities on top:
 *     - Live `mpv` IPC subtitle streaming (`caption_sources.py --mpv-stream`).
 *     - Hard 6s Stage 1/LyricsService cap → `caption_sources.py --resolve` with ASR cue.
 *     - Brief (<=8s) warm-ASR `--align` drift correction for plain/looped lyrics.
 *     - Optional Stage 5 Shazam (`songrec`) fallback when enabled & installed.
 *     - `forceLiveCaptions` override and strict lazy pin-gated lifecycle (0% CPU/RAM unpinned).
 */
Singleton {
    id: root

    readonly property string scriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/captions/live_captions.py`
    readonly property string fallbackScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/captions/caption_sources.py`
    readonly property string installCommand: "yay -S livecaptions"
    readonly property int maxHistoryEntries: 80
    readonly property int visibleLineLimit: 3
    readonly property int stage1TimeoutMs: 6000
    readonly property int alignWindowMs: 8000

    property bool pinned: false
    property bool paused: false
    property bool checked: false
    property bool installed: false
    property var missingDeps: []
    property var availableModels: []
    property string binaryPath: ""

    // Optional fallback capability probe (lazy, runs only once pinned)
    property bool _sourceChecked: false
    property bool shazamAvailable: false
    property string shazamCmd: ""

    // idle | paused | checking | missing | loading | listening | slow | error
    // | local_lyrics | lyrics | youtube_subs | mpv_subs | browser_subs | plain_lyrics | fuzzy_lyrics | shazam_lyrics
    property string status: "idle"
    property string errorMessage: ""
    property string modelName: ""
    property string modelLanguage: ""
    property int sampleRate: 16000
    property real audioLevel: 0

    property string partialText: ""
    property var history: []

    // Internal process lifecycle guards
    property bool _stoppingIntentionally: false
    property bool _pendingRestart: false
    property bool _mpvStoppingIntentionally: false
    property bool _nudgingPosition: false

    // Live-Captions-only fallback state (scoped strictly to current `_lookupKey`)
    property string _lookupKey: ""
    property int _trackStartHistoryLen: 0
    property bool _stage1TimedOut: false
    property bool _fallbackAttempted: false
    property var _fallbackResult: null
    property real _fallbackOffsetSeconds: 0.0
    property string _mpvSubText: ""
    property bool _mpvStreamActive: false

    // Brief live ASR-cue auto-offset alignment window for unaligned plain/looped lyrics
    property bool _alignWindowActive: false
    property bool _alignAttempted: false
    property bool _alignTriggeredForTrack: false

    // Paced lyrics/caption display state (active only while pinned + playing + paced source active)
    property int lyricsActiveIndex: -1
    property string lyricsPrevLine: ""
    property string lyricsCurrentLine: ""
    property string lyricsNextLine: ""
    property bool lyricsHasCurrentLine: false
    property real _lyricsBasePosition: 0
    property real _lyricsBaseTime: Date.now()

    readonly property bool running: captionProc.running
    readonly property bool checking: checkProc.running
    readonly property string source: Config.options.overlay.liveCaptions.source === "mic" ? "mic" : "desktop"
    readonly property int fontSize: Config.options.overlay.liveCaptions.fontSize
    readonly property bool uppercase: Config.options.overlay.liveCaptions.uppercase
    readonly property bool filterProfanity: Config.options.overlay.liveCaptions.filterProfanity
    readonly property bool showHistory: Config.options.overlay.liveCaptions.showHistory
    readonly property bool forceLiveCaptions: Config.options.overlay.liveCaptions.forceLiveCaptions
    readonly property bool enableShazamFallback: Config.options.overlay.liveCaptions.enableShazamFallback
    readonly property string modelPath: Config.options.overlay.liveCaptions.modelPath

    // ---- MPRIS + shared LyricsService bindings ----
    readonly property var activePlayer: MprisController.activePlayer
    readonly property bool musicPlaying: Boolean(activePlayer && activePlayer.isPlaying)
    readonly property string _trackTitle: String(activePlayer?.trackTitle ?? "").trim()
    readonly property string activeTrackArtist: String(activePlayer?.trackArtist ?? "").trim()
    readonly property string activeMediaUrl: String(activePlayer?.metadata?.["xesam:url"] ?? "").trim()
    readonly property string activeEmbeddedLyrics: String(
        activePlayer?.metadata?.["xesam:asText"]
        ?? activePlayer?.metadata?.["xesam:lyrics"]
        ?? ""
    ).trim()
    readonly property string activeArtUrl: String(
        activePlayer?.trackArtUrl
        ?? activePlayer?.metadata?.["mpris:artUrl"]
        ?? ""
    ).trim()
    readonly property string activeTrackId: String(activePlayer?.metadata?.["mpris:trackid"] ?? "").trim()
    readonly property bool isMpvPlayer: /mpv/i.test(String(activePlayer?.dbusName ?? activePlayer?.identity ?? ""))

    readonly property string activePlayerKey: LyricsService.playerKey(activePlayer)
    // Shares LyricsService's stable trackKey (already excludes volatile `length` and normalizes YouTube IDs)
    readonly property string activeTrackKey: LyricsService.trackKey(activePlayer)
    readonly property string activeLookupKey: activeTrackKey.length > 0
        ? activeTrackKey
        : (activePlayerKey.length > 0 ? `${activePlayerKey}::untitled` : "")
    readonly property bool hasLyricsLookupInfo: activeEmbeddedLyrics.length > 0
        || activeMediaUrl.length > 0
        || activeArtUrl.length > 0
        || (_trackTitle.length > 0 && (activeTrackArtist.length > 0 || _trackTitle.indexOf(" - ") >= 0))

    readonly property var lyricsEntry: activeTrackKey.length > 0
        ? LyricsService.entryFor(activeTrackKey, LyricsService.revision)
        : null
    readonly property string lyricsEntryStatus: String(lyricsEntry?.status ?? "")
    readonly property string lyricsEntrySource: String(lyricsEntry?.source ?? "none")
    readonly property var lyricsLines: Array.isArray(lyricsEntry?.lines) ? lyricsEntry.lines : []
    readonly property bool sharedLyricsReady: lyricsEntryStatus === "ok" && lyricsLines.length > 0
    readonly property real lyricsTimingOffset: activeTrackKey.length > 0
        ? LyricsService.getTimingOffset(activeTrackKey, LyricsService.revision)
        : 0.0

    // Live-Captions-only fallback result (mpv IPC socket, browser bridge, ASR-cue fallback, or Shazam)
    readonly property bool _hasCurrentFallback: _fallbackResult !== null
        && _fallbackResult.found === true
        && _lookupKey.length > 0
        && _lookupKey === activeLookupKey
    readonly property string fallbackSource: _hasCurrentFallback ? String(_fallbackResult.source ?? "none") : "none"
    readonly property string fallbackSocket: _hasCurrentFallback ? String(_fallbackResult.socket ?? "") : ""
    readonly property var fallbackLines: _hasCurrentFallback && Array.isArray(_fallbackResult.lines) ? _fallbackResult.lines : []

    // Active resolved non-ASR caption source (strictly requires pinned + !paused + !forceLiveCaptions + musicPlaying)
    readonly property string activeCaptionSource: {
        if (!pinned || paused || forceLiveCaptions || !musicPlaying) return "asr";
        // Live `mpv` IPC socket stream or browser bridge
        if (_hasCurrentFallback) {
            if (fallbackSource === "mpv_subs" && fallbackSocket.length > 0 && _mpvStreamActive) return "mpv_subs";
            if (fallbackSource === "browser_subs") return "browser_subs";
        }
        // Shared LyricsService result (local_lyrics, synced_lyrics, youtube_subs, mpv_subs local file, plain_lyrics, fuzzy_lyrics)
        if (sharedLyricsReady) {
            const src = lyricsEntrySource;
            if (src === "local_lyrics" || src === "synced_lyrics" || src === "youtube_subs"
                || src === "mpv_subs" || src === "plain_lyrics" || src === "fuzzy_lyrics") {
                return src;
            }
            return "synced_lyrics";
        }
        // LiveCaptions-only fallback result (e.g. shazam_lyrics, or fallback after 6s timeout)
        if (_hasCurrentFallback && fallbackLines.length > 0) {
            if (fallbackSource === "local_lyrics" || fallbackSource === "synced_lyrics"
                || fallbackSource === "youtube_subs" || fallbackSource === "mpv_subs"
                || fallbackSource === "plain_lyrics" || fallbackSource === "fuzzy_lyrics"
                || fallbackSource === "shazam_lyrics") {
                return fallbackSource;
            }
        }
        return "asr";
    }

    // Active paced entry object compatible with `LyricsService.effectiveIndexAt` / `nextBoundaryDelayMs`
    readonly property var _activePacedEntry: {
        if (!usingPacedLines) return null;
        if (sharedLyricsReady) return lyricsEntry;
        if (_hasCurrentFallback) {
            return {
                status: "ok",
                source: fallbackSource,
                synced: Boolean(_fallbackResult.synced),
                isLoopOrAmv: Boolean(_fallbackResult.isLoopOrAmv),
                matchedDuration: Number(_fallbackResult.matchedDuration) || 0.0,
                lines: fallbackLines
            };
        }
        return null;
    }

    // Live subtitle stream (`mpv` IPC socket or browser bridge) vs paced 3-line lyric/caption arrays
    readonly property bool usingLiveSubStream: (activeCaptionSource === "mpv_subs" && fallbackSocket.length > 0 && _mpvStreamActive)
        || activeCaptionSource === "browser_subs"
    readonly property bool usingPacedLines: !usingLiveSubStream && (
        activeCaptionSource === "local_lyrics"
        || activeCaptionSource === "synced_lyrics"
        || activeCaptionSource === "youtube_subs"
        || activeCaptionSource === "mpv_subs"
        || activeCaptionSource === "plain_lyrics"
        || activeCaptionSource === "fuzzy_lyrics"
        || activeCaptionSource === "shazam_lyrics"
    )
    readonly property bool usingLyricsSource: activeCaptionSource === "local_lyrics"
        || activeCaptionSource === "synced_lyrics"
        || activeCaptionSource === "plain_lyrics"
        || activeCaptionSource === "fuzzy_lyrics"
        || activeCaptionSource === "shazam_lyrics"
    readonly property bool usingVideoSubs: activeCaptionSource === "youtube_subs"
        || activeCaptionSource === "mpv_subs"
        || activeCaptionSource === "browser_subs"
    readonly property bool fallbackIsLoop: Boolean(_activePacedEntry?.isLoopOrAmv)
    readonly property real effectiveTimingOffset: {
        const sum = Math.round((lyricsTimingOffset + _fallbackOffsetSeconds) * 100) / 100;
        return Math.abs(sum) < 0.005 ? 0.0 : sum;
    }
    readonly property bool lyricsModeActive: usingPacedLines
    readonly property bool altSourceReady: usingPacedLines || usingLiveSubStream
    // Keep ASR running if no alt source is ready OR briefly during the <=8s live cue-alignment window
    readonly property bool asrDesired: pinned && !paused && (!altSourceReady || _alignWindowActive)

    // ---- Casing-formatted display properties ----
    readonly property string displayPartialText: formatAsrText(partialText)
    readonly property var displayHistory: {
        const out = [];
        for (let i = 0; i < history.length; i++) {
            const line = formatAsrText(history[i]);
            if (line.length > 0) out.push(line);
        }
        return out;
    }

    readonly property string displayLyricsPrevLine: formatLyricText(lyricsPrevLine)
    readonly property string displayLyricsCurrentLine: formatLyricText(lyricsCurrentLine)
    readonly property string displayLyricsNextLine: formatLyricText(lyricsNextLine)
    readonly property string displayVideoSubText: formatLyricText(_mpvSubText)

    readonly property string lastLine: {
        if (usingPacedLines) {
            return lyricsHasCurrentLine ? displayLyricsCurrentLine.trim() : "";
        }
        if (usingLiveSubStream) {
            const subLines = displayVideoSubText.split("\n").map(s => s.trim()).filter(s => s.length > 0);
            return subLines.length > 0 ? subLines[subLines.length - 1] : "";
        }
        const partial = displayPartialText.trim();
        if (partial.length > 0) return partial;
        const lines = displayHistory;
        for (let i = lines.length - 1; i >= 0; i--) {
            const line = String(lines[i] ?? "").trim();
            if (line.length > 0) return line;
        }
        return "";
    }

    readonly property string fullTranscript: {
        const lines = displayHistory.slice();
        if (displayPartialText.length > 0) lines.push(displayPartialText);
        return lines.join("\n");
    }

    readonly property string recentSubtitleText: {
        const hasPartial = displayPartialText.trim().length > 0;
        // Strict 3-line budget: 1 finalized line + up to 2 partial lines, or up to 3 finalized lines.
        const maxHistoryLines = hasPartial ? 1 : visibleLineLimit;
        const tail = displayHistory.slice(-maxHistoryLines);
        return tail.join("\n");
    }

    function _sentenceCase(text) {
        const raw = String(text ?? "");
        if (raw.length === 0) return "";
        const lower = raw.toLowerCase();
        let result = lower.replace(/(^|[.!?]\s+)(["'“‘(\[]*)([a-z])/g, (match, prefix, quotes, ch) => {
            return prefix + quotes + ch.toUpperCase();
        });
        const lang = root.modelLanguage.toLowerCase();
        const isEnglish = lang.length === 0 || lang.startsWith("en");
        if (isEnglish) {
            result = result.replace(/\bi(?=['’](?:m|ve|ll|d)\b|\b)/g, "I");
        }
        return result;
    }

    function formatAsrText(text) {
        const s = String(text ?? "");
        if (s.length === 0) return "";
        if (root.uppercase) return s.toUpperCase();
        if (/[A-Z]/.test(s) && !/[a-z]/.test(s)) {
            return root._sentenceCase(s);
        }
        return s;
    }

    function formatLyricText(text) {
        const s = String(text ?? "");
        if (s.length === 0) return "";
        return root.uppercase ? s.toUpperCase() : s;
    }

    function _recentAsrCue() {
        const startIdx = Math.max(0, Math.min(root.history.length, root._trackStartHistoryLen));
        const recent = root.history.slice(Math.max(startIdx, root.history.length - 2));
        const parts = [];
        for (let i = 0; i < recent.length; i++) {
            const line = String(recent[i] ?? "").trim();
            if (line.length > 0) parts.push(line);
        }
        const partial = String(root.partialText ?? "").trim();
        if (partial.length > 0) parts.push(partial);
        const joined = parts.join(" ").trim();
        if (joined.length === 0) return "";
        const words = joined.split(/\s+/);
        return words.slice(-24).join(" ");
    }

    function _nudgePlayerPosition() {
        if (!root.activePlayer) return;
        root._nudgingPosition = true;
        root.activePlayer.positionChanged();
        root._nudgingPosition = false;
    }

    // ---- Shared LyricsService position sync & pacing ----
    function _currentRawPosition() {
        return root.musicPlaying
            ? root._lyricsBasePosition + (Date.now() - root._lyricsBaseTime) / 1000
            : root._lyricsBasePosition;
    }

    function _currentLyricsPosition() {
        return root._currentRawPosition() + root.lyricsTimingOffset + root._fallbackOffsetSeconds;
    }

    function _resetLyricsSync() {
        lyricsBoundaryTimer.stop();
        lyricsReadPositionTimer.stop();
        seekDebounceTimer.stop();
        root.lyricsActiveIndex = -1;
        root.lyricsPrevLine = "";
        root.lyricsCurrentLine = "";
        root.lyricsNextLine = "";
        root.lyricsHasCurrentLine = false;
    }

    function _updateLyricsWindow() {
        lyricsBoundaryTimer.stop();
        const entry = root._activePacedEntry;
        const lines = Array.isArray(entry?.lines) ? entry.lines : [];
        if (!root.usingPacedLines || lines.length === 0) {
            root._resetLyricsSync();
            return;
        }

        const pos = root._currentLyricsPosition();
        const trackDuration = Number(root.activePlayer?.length ?? 0);
        const isLoop = Boolean(entry?.isLoopOrAmv);
        const idx = LyricsService.effectiveIndexAt(entry, pos, trackDuration);
        root.lyricsActiveIndex = idx;

        if (idx >= 0 && idx < lines.length) {
            const prevIdx = idx > 0 ? idx - 1 : (isLoop && lines.length > 1 ? lines.length - 1 : -1);
            const nextIdx = (idx + 1 < lines.length) ? idx + 1 : (isLoop && lines.length > 1 ? 0 : -1);
            root.lyricsPrevLine = prevIdx >= 0 ? (String(lines[prevIdx]?.text ?? "").trim() || "♪") : "";
            const currentRaw = String(lines[idx]?.text ?? "").trim();
            root.lyricsHasCurrentLine = currentRaw.length > 0;
            root.lyricsCurrentLine = currentRaw || "♪";
            root.lyricsNextLine = nextIdx >= 0 ? (String(lines[nextIdx]?.text ?? "").trim() || "♪") : "";
        } else {
            root.lyricsPrevLine = "";
            root.lyricsHasCurrentLine = false;
            root.lyricsCurrentLine = "♪";
            root.lyricsNextLine = String(lines[0]?.text ?? "").trim() || "♪";
        }

        if (!root.musicPlaying) return;
        const delayMs = LyricsService.nextBoundaryDelayMs(entry, idx, pos, trackDuration);
        if (delayMs > 0) {
            lyricsBoundaryTimer.interval = delayMs;
            lyricsBoundaryTimer.start();
        }
    }

    function _resyncLyrics() {
        if (!root.usingPacedLines || !root.activePlayer) {
            root._resetLyricsSync();
            return;
        }
        root._nudgePlayerPosition();
        lyricsReadPositionTimer.restart();
    }

    function _maybeRequestSharedLyrics() {
        if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying || !root.activePlayer) return;
        if (!root.hasLyricsLookupInfo || root._stage1TimedOut) return;
        if (root.sharedLyricsReady) {
            root._resyncLyrics();
            return;
        }
        if (root.lyricsEntry === null) {
            LyricsService.requestLyrics(root.activePlayer, false);
        }
    }

    // ---- Live-Captions-only fallback & live ASR-cue alignment ----
    function _appendMetadataFlags(cmd) {
        const player = root.activePlayer;
        const length = Number(player?.length ?? 0);
        const position = Number(player?.position ?? 0);
        const dbusName = String(player?.dbusName ?? "").trim();

        cmd.push(
            "--title", root._trackTitle,
            "--artist", root.activeTrackArtist,
            "--length", String(isFinite(length) ? length : 0),
            "--position", String(isFinite(position) ? position : 0),
            "--dbus-name", dbusName
        );
        if (root.activeMediaUrl.length > 0) cmd.push("--url", root.activeMediaUrl);
        if (root.activeArtUrl.length > 0) cmd.push("--art-url", root.activeArtUrl);
        if (root.activeTrackId.length > 0) cmd.push("--track-id", root.activeTrackId);
        if (root.activeEmbeddedLyrics.length > 0) cmd.push("--embedded-lyrics", root.activeEmbeddedLyrics);
    }

    function _stopResolveProc() {
        fallbackStartDebounce.stop();
        resolveProc.cancelled = true;
        resolveProc.targetKey = "";
        if (resolveProc.running) {
            resolveProc.running = false;
        }
    }

    function _stopMpvStream() {
        root._mpvStreamActive = false;
        root._mpvSubText = "";
        if (mpvStreamProc.running) {
            root._mpvStoppingIntentionally = true;
            mpvStreamProc.running = false;
        }
    }

    function _stopAlignProc() {
        alignProc.cancelled = true;
        alignProc.targetKey = "";
        if (alignProc.running) {
            alignProc.running = false;
        }
    }

    function _endAlignWindow(shouldSync = false) {
        alignWindowTimer.stop();
        root._stopAlignProc();
        const wasActive = root._alignWindowActive;
        root._alignWindowActive = false;
        if (shouldSync && wasActive && root.pinned && !root.paused) {
            root.syncMode();
        }
    }

    function _resetTrackFallbackState(nextKey) {
        stage1TimeoutTimer.stop();
        lyricsFetchDebounce.stop();
        root._stopResolveProc();
        root._stopMpvStream();
        root._endAlignWindow(false);
        root._lookupKey = nextKey;
        root._trackStartHistoryLen = root.history.length;
        root._stage1TimedOut = false;
        root._fallbackAttempted = false;
        root._fallbackResult = null;
        root._fallbackOffsetSeconds = 0.0;
        root._alignAttempted = false;
        root._alignTriggeredForTrack = false;
    }

    function _startFallbackResolve() {
        if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying) return;
        // Allow mpv IPC probe even if shared lyrics aren't ready yet; otherwise skip if already ready
        if (root.altSourceReady && !root.isMpvPlayer) return;
        const key = root.activeLookupKey;
        if (!key) return;
        if (root._lookupKey !== key) {
            root._resetTrackFallbackState(key);
        }
        if (root._fallbackAttempted || resolveProc.running) return;

        root._fallbackAttempted = true;
        const asrCue = root._recentAsrCue();

        const cmd = ["python3", "-B", root.fallbackScriptPath, "--resolve"];
        root._appendMetadataFlags(cmd);
        cmd.push("--timeout", "8.0");
        if (asrCue.length > 0) {
            cmd.push("--asr-cue", asrCue);
        }
        if (root.enableShazamFallback) {
            cmd.push("--enable-shazam");
            if (root.shazamCmd.length > 0) {
                cmd.push("--shazam-cmd", root.shazamCmd);
            }
        }

        resolveProc.cancelled = false;
        resolveProc.targetKey = key;
        resolveProc.exec(cmd);
    }

    function _startMpvStream(socketPath, sid) {
        root._stopMpvStream();
        if (!socketPath) return;
        const cmd = [
            "python3", "-B", root.fallbackScriptPath,
            "--mpv-stream",
            "--socket", socketPath
        ];
        if (sid !== null && sid !== undefined && String(sid).length > 0) {
            cmd.push("--select-sid", String(sid));
        }
        root._mpvStoppingIntentionally = false;
        // Keep _mpvStreamActive false until mpvStreamProc emits {"type": "ready"} so ASR is never killed prematurely
        root._mpvStreamActive = false;
        mpvStreamProc.exec(cmd);
    }

    function _maybeArmAlignWindowForEntry(entry, alignmentConfidence) {
        if (root._alignTriggeredForTrack || !entry || !captionProc.running) return;
        const src = String(entry.source ?? "");
        const needsAlign = (src === "plain_lyrics" || src === "fuzzy_lyrics")
            && (entry.synced === false || Boolean(entry.isLoopOrAmv))
            && (Number(alignmentConfidence) || 0) < 0.45;
        if (!needsAlign) return;
        root._alignTriggeredForTrack = true;
        root._alignWindowActive = true;
        root._alignAttempted = false;
        alignWindowTimer.restart();
    }

    function _maybeTriggerLiveAlign() {
        if (!root._alignWindowActive || root._alignAttempted || alignProc.running) return;
        if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying || !root.usingPacedLines) return;
        const cue = root._recentAsrCue();
        if (cue.length === 0) return;
        const words = cue.split(/\s+/).filter(w => w.length > 0);
        if (words.length < 4) return;

        const entry = root._activePacedEntry;
        const lines = Array.isArray(entry?.lines) ? entry.lines : [];
        if (lines.length === 0) return;

        root._alignAttempted = true;
        const pos = Math.max(0, root._currentRawPosition());
        const trackDur = Number(root.activePlayer?.length ?? 0);
        const isLoop = Boolean(entry?.isLoopOrAmv);
        const matchedDur = Number(entry?.matchedDuration) || 0;
        const dur = (isLoop && matchedDur > 0)
            ? matchedDur
            : (trackDur > 0 ? trackDur : Math.max(30, lines.length * 3.5));

        const cmd = [
            "python3", "-B", root.fallbackScriptPath,
            "--align",
            "--position", String(isFinite(pos) ? pos : 0),
            "--duration", String(isFinite(dur) ? dur : 0),
            "--asr-cue", cue,
            "--lines-json", JSON.stringify(lines)
        ];
        if (isLoop) {
            cmd.push("--is-loop");
        }
        alignProc.cancelled = false;
        alignProc.targetKey = root._lookupKey;
        alignProc.exec(cmd);
    }

    function _driveBackgroundLookup() {
        if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying) {
            stage1TimeoutTimer.stop();
            lyricsFetchDebounce.stop();
            root._stopResolveProc();
            return;
        }

        const key = root.activeLookupKey;
        if (!key) return;
        if (root._lookupKey !== key) {
            root._resetTrackFallbackState(key);
        }

        // Reconnect cached mpv IPC socket stream cleanly after playback/pause/force resume
        if (!root._mpvStreamActive && !mpvStreamProc.running
            && root._hasCurrentFallback && root.fallbackSource === "mpv_subs" && root.fallbackSocket.length > 0) {
            stage1TimeoutTimer.stop();
            lyricsFetchDebounce.stop();
            root._startMpvStream(root.fallbackSocket, root._fallbackResult.sid);
            return;
        }

        // If already displaying a ready source, stop background lookup timers
        if (root.altSourceReady) {
            stage1TimeoutTimer.stop();
            lyricsFetchDebounce.stop();
            root._stopResolveProc();
            if (root.activeCaptionSource !== "mpv_subs") {
                root._stopMpvStream();
            }
            // Arm <=8s warm-ASR cue align if LyricsService resolved plain/looped lyrics while ASR is already warm
            if (root.sharedLyricsReady) {
                root._maybeArmAlignWindowForEntry(root.lyricsEntry, 0.0);
            }
            return;
        }

        // Live `mpv` player: probe mpv IPC directly via caption_sources.py (also falls back to local subs/lyrics)
        if (root.isMpvPlayer) {
            stage1TimeoutTimer.stop();
            lyricsFetchDebounce.stop();
            if (!root._fallbackAttempted && !resolveProc.running && !fallbackStartDebounce.running) {
                root._nudgePlayerPosition();
                fallbackStartDebounce.restart();
            }
            return;
        }

        // Unified shared LyricsService lookup (local rox/file <50ms -> synced/YouTube -> plain -> fuzzy), capped at 6s
        const sharedLookupActive = root.hasLyricsLookupInfo
            && !root._stage1TimedOut
            && (root.lyricsEntry === null || root.lyricsEntryStatus === "loading");
        if (sharedLookupActive) {
            if (!stage1TimeoutTimer.running) {
                stage1TimeoutTimer.restart();
            }
            if (root.lyricsEntry === null && !lyricsFetchDebounce.running) {
                lyricsFetchDebounce.restart();
            }
            return;
        }

        // Shared LyricsService missed or hit 6s timeout -> run LiveCaptions-only fallback (ASR cue + optional Shazam)
        stage1TimeoutTimer.stop();
        lyricsFetchDebounce.stop();
        const shouldRunExtraFallback = root.enableShazamFallback
            || root._stage1TimedOut
            || root._recentAsrCue().length > 0;
        if (shouldRunExtraFallback && !root._fallbackAttempted && !resolveProc.running && !fallbackStartDebounce.running) {
            root._nudgePlayerPosition();
            fallbackStartDebounce.restart();
        }
    }

    // ---- Centralized mode / backend state machine ----
    function syncMode(forceRetry = false) {
        if (!root.pinned) {
            root._resetTrackFallbackState("");
            root._resetLyricsSync();
            root.stopBackend();
            root.status = "idle";
            root.errorMessage = "";
            return;
        }

        if (root.paused) {
            stage1TimeoutTimer.stop();
            lyricsFetchDebounce.stop();
            root._stopResolveProc();
            root._stopMpvStream();
            root._endAlignWindow(false);
            root._resetLyricsSync();
            root.stopBackend();
            root.status = "paused";
            return;
        }

        // Lazily probe fallback source capabilities once pinned (zero unpinned work)
        if (!root._sourceChecked && !sourceCheckProc.running) {
            sourceCheckProc.exec(["python3", "-B", root.fallbackScriptPath, "--check"]);
        }

        // Drive background shared LyricsService + LiveCaptions-only fallback whenever music is playing & not forced
        if (root.forceLiveCaptions) {
            stage1TimeoutTimer.stop();
            lyricsFetchDebounce.stop();
            root._stopResolveProc();
            root._stopMpvStream();
            root._endAlignWindow(false);
        } else {
            root._driveBackgroundLookup();
        }

        // If a paced lyrics/caption source is READY, display it (and stop ASR unless brief align window is active)
        if (root.usingPacedLines) {
            if (!root._alignWindowActive) {
                root.stopBackend();
            } else if (!captionProc.running) {
                // Never cold-boot a 330MB ASR model solely for an 8s align window
                root._endAlignWindow(false);
            }
            root.errorMessage = "";
            const nextStatus = root.activeCaptionSource === "synced_lyrics" ? "lyrics" : root.activeCaptionSource;
            const entering = root.status !== nextStatus;
            root.status = nextStatus;
            if (entering || root.lyricsCurrentLine.length === 0) {
                root._resyncLyrics();
            } else {
                root._updateLyricsWindow();
            }
            return;
        }

        // If a live subtitle stream (`mpv_subs` socket or `browser_subs`) is READY, stop ASR and display it
        if (root.usingLiveSubStream) {
            root._endAlignWindow(false);
            root._resetLyricsSync();
            root.stopBackend();
            root.errorMessage = "";
            root.status = root.activeCaptionSource;
            return;
        }

        // ASR active live fallback (runs continuously while fetching or when no alt source hit)
        root._endAlignWindow(false);
        root._resetLyricsSync();

        if (checkProc.running) {
            if (!captionProc.running) root.status = "checking";
            return;
        }
        if (!root.checked) {
            root.checkDependencies();
            return;
        }
        if (!root.installed) {
            root.stopBackend();
            root.status = "missing";
            return;
        }
        if (root.status === "error" && !forceRetry) {
            return;
        }
        if (root._stoppingIntentionally) {
            root._pendingRestart = true;
            root.status = "loading";
            return;
        }
        if (!captionProc.running) {
            root.startBackend();
        } else if (root.status === "checking" || root.status === "local_lyrics" || root.status === "lyrics"
            || root.status === "youtube_subs" || root.status === "mpv_subs" || root.status === "browser_subs"
            || root.status === "plain_lyrics" || root.status === "fuzzy_lyrics" || root.status === "shazam_lyrics") {
            root.status = root.modelName.length > 0 ? "listening" : "loading";
        }
    }

    function setPinned(isPinned) {
        const nextPinned = !!isPinned;
        if (root.pinned === nextPinned) {
            root.syncMode();
            return;
        }
        root.pinned = nextPinned;
        root.syncMode();
    }

    function checkDependencies(autoStartAfter = false) {
        void autoStartAfter;
        if (!sourceCheckProc.running) {
            sourceCheckProc.exec(["python3", "-B", root.fallbackScriptPath, "--check"]);
        }
        if (checkProc.running) return;
        if (!captionProc.running && (root.asrDesired || root.status === "missing" || root.status === "error")) {
            root.status = "checking";
            root.errorMessage = "";
        }
        checkProc.exec(["python3", "-B", root.scriptPath, "--check"]);
    }

    function startBackend() {
        if (!root.asrDesired) return;
        if (!root.installed) {
            root.status = "missing";
            return;
        }
        if (captionProc.running) {
            root._stoppingIntentionally = true;
            root._pendingRestart = true;
            captionProc.running = false;
            return;
        }
        root._stoppingIntentionally = false;
        root._pendingRestart = false;
        root.errorMessage = "";
        root.audioLevel = 0;
        root.status = "loading";

        const cmd = [
            "python3", "-B", root.scriptPath,
            "--source", root.source
        ];
        if (root.modelPath.length > 0) {
            cmd.push("--model", root.modelPath);
        }
        if (root.uppercase) cmd.push("--uppercase");
        if (root.filterProfanity) cmd.push("--filter-profanity");

        captionProc.exec(cmd);
    }

    function retryBackend() {
        root.errorMessage = "";
        if (root.status === "error") root.status = "idle";
        root.syncMode(true);
    }

    function stopBackend() {
        restartDebounce.stop();
        root._pendingRestart = false;
        if (captionProc.running) {
            root._stoppingIntentionally = true;
            captionProc.running = false;
        }
        root.audioLevel = 0;
        if (root.partialText.length > 0) {
            commitLine(root.partialText);
            root.partialText = "";
        }
    }

    function teardown() {
        root.pinned = false;
        root.paused = false;
        root._resetTrackFallbackState("");
        root._resetLyricsSync();
        root.stopBackend();
        if (checkProc.running) checkProc.running = false;
        if (sourceCheckProc.running) sourceCheckProc.running = false;
        root.status = "idle";
        root.errorMessage = "";
    }

    function togglePause() {
        if (!root.pinned) return;
        root.paused = !root.paused;
        root.syncMode();
    }

    function delayLyrics() {
        root._endAlignWindow(true);
        if (root.activeTrackKey.length > 0) {
            LyricsService.adjustTimingOffset(root.activeTrackKey, -0.5);
        } else {
            const clamped = Math.max(-30.0, Math.min(30.0, root._fallbackOffsetSeconds - 0.5));
            const rounded = Math.round(clamped * 100) / 100;
            root._fallbackOffsetSeconds = Math.abs(rounded) < 0.005 ? 0.0 : rounded;
            if (root.usingPacedLines) root._updateLyricsWindow();
        }
    }

    function advanceLyrics() {
        root._endAlignWindow(true);
        if (root.activeTrackKey.length > 0) {
            LyricsService.adjustTimingOffset(root.activeTrackKey, 0.5);
        } else {
            const clamped = Math.max(-30.0, Math.min(30.0, root._fallbackOffsetSeconds + 0.5));
            const rounded = Math.round(clamped * 100) / 100;
            root._fallbackOffsetSeconds = Math.abs(rounded) < 0.005 ? 0.0 : rounded;
            if (root.usingPacedLines) root._updateLyricsWindow();
        }
    }

    function syncLyrics() {
        root._fallbackOffsetSeconds = 0.0;
        root._endAlignWindow(true);
        if (root.activeTrackKey.length > 0) {
            LyricsService.resetAndResync(root.activeTrackKey);
        }
        if (root.usingPacedLines) {
            root._resyncLyrics();
        }
    }

    function _scheduleAsrRestartIfActive() {
        if (!root.asrDesired || !root.installed) return;
        if (captionProc.running || root.status === "loading" || root.status === "listening" || root.status === "slow" || root.status === "error") {
            restartDebounce.restart();
        }
    }

    function setSource(nextSource) {
        const clean = nextSource === "mic" ? "mic" : "desktop";
        if (Config.options.overlay.liveCaptions.source === clean) return;
        Config.options.overlay.liveCaptions.source = clean;
        root._scheduleAsrRestartIfActive();
    }

    function setModelPath(path) {
        const clean = String(path ?? "").trim();
        if (Config.options.overlay.liveCaptions.modelPath === clean) return;
        Config.options.overlay.liveCaptions.modelPath = clean;
        root._scheduleAsrRestartIfActive();
    }

    function setUppercase(enabled) {
        const val = !!enabled;
        if (Config.options.overlay.liveCaptions.uppercase === val) return;
        Config.options.overlay.liveCaptions.uppercase = val;
        root._scheduleAsrRestartIfActive();
    }

    function setFilterProfanity(enabled) {
        const val = !!enabled;
        if (Config.options.overlay.liveCaptions.filterProfanity === val) return;
        Config.options.overlay.liveCaptions.filterProfanity = val;
        root._scheduleAsrRestartIfActive();
    }

    function setForceLiveCaptions(enabled) {
        const val = !!enabled;
        if (Config.options.overlay.liveCaptions.forceLiveCaptions === val) return;
        Config.options.overlay.liveCaptions.forceLiveCaptions = val;
    }

    function setEnableShazamFallback(enabled) {
        const val = !!enabled;
        if (Config.options.overlay.liveCaptions.enableShazamFallback === val) return;
        Config.options.overlay.liveCaptions.enableShazamFallback = val;
        if (val && root.pinned && !root.paused && !root.forceLiveCaptions && root.musicPlaying && !root.altSourceReady) {
            root._fallbackAttempted = false;
            root.syncMode();
        }
    }

    function adjustFontSize(delta) {
        const next = Math.max(13, Math.min(36, Config.options.overlay.liveCaptions.fontSize + delta));
        Config.options.overlay.liveCaptions.fontSize = next;
    }

    function toggleHistory() {
        Config.options.overlay.liveCaptions.showHistory = !Config.options.overlay.liveCaptions.showHistory;
    }

    function clearTranscript() {
        root.history = [];
        root.partialText = "";
        root._trackStartHistoryLen = 0;
    }

    function copyLastLine() {
        const text = root.lastLine;
        if (text.length === 0) return false;
        Quickshell.clipboardText = text;
        return true;
    }

    function copyTranscript() {
        const text = root.fullTranscript.trim();
        if (text.length === 0) return false;
        Quickshell.clipboardText = text;
        return true;
    }

    function openExternalApp() {
        const bin = root.binaryPath || "livecaptions";
        Quickshell.execDetached([bin]);
    }

    function installInTerminal() {
        const configured = (Config.options?.apps?.terminal ?? "").trim();
        const term = configured.length > 0 ? configured : "kitty";
        const isKitty = /(?:^|\/|\s)kitty(?:\s|$)/.test(term);
        const termCmd = (isKitty && !/--hold\b/.test(term)) ? `${term} --hold` : term;
        const script = `
            if command -v yay >/dev/null 2>&1; then
                yay -S livecaptions
            elif command -v paru >/dev/null 2>&1; then
                paru -S livecaptions
            else
                echo "Please install the AUR package 'livecaptions' (e.g. yay -S livecaptions)."
            fi
        `;
        Quickshell.execDetached(["bash", "-c", `exec ${termCmd} bash -lc "$1"`, "livecaptions-install", script]);
    }

    function commitLine(text) {
        const clean = String(text ?? "").trim();
        if (clean.length === 0) return;
        const next = root.history.slice(-(root.maxHistoryEntries - 1));
        if (root.history.length >= root.maxHistoryEntries && root._trackStartHistoryLen > 0) {
            root._trackStartHistoryLen = Math.max(0, root._trackStartHistoryLen - 1);
        }
        next.push(clean);
        root.history = next;
    }

    function formatMissingLabel(dep) {
        switch (dep) {
        case "livecaptions": return Translation.tr("livecaptions binary (/usr/bin/livecaptions)");
        case "libaprilasr": return Translation.tr("libaprilasr.so ASR library");
        case "model": return Translation.tr("April ASR model (*.april)");
        case "parec": return Translation.tr("parec audio capture (pipewire-pulse / libpulse)");
        default: return dep;
        }
    }

    // ---- Reactive wiring (strictly gated on root.pinned) ----
    onActivePlayerChanged: {
        root._resetLyricsSync();
        if (!root.pinned) return;
        root._resetTrackFallbackState(root.activeLookupKey);
        root.syncMode();
    }

    onMusicPlayingChanged: {
        if (!root.pinned) return;
        if (!root.musicPlaying) {
            stage1TimeoutTimer.stop();
            lyricsFetchDebounce.stop();
            root._stopResolveProc();
            root._stopMpvStream();
            root._endAlignWindow(false);
        }
        root.syncMode();
    }

    onActiveLookupKeyChanged: {
        root._resetLyricsSync();
        if (!root.pinned) return;
        if (!root.forceLiveCaptions && root.activePlayerKey) {
            LyricsService.cancelStaleRequestForPlayer(root.activePlayerKey, root.activeTrackKey);
        }
        root._resetTrackFallbackState(root.activeLookupKey);
        root.syncMode();
    }

    onForceLiveCaptionsChanged: {
        if (!root.pinned) return;
        root.syncMode();
    }

    onHasLyricsLookupInfoChanged: {
        if (!root.pinned) return;
        root.syncMode();
    }

    onActiveArtUrlChanged: {
        if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying || !root.activePlayer) return;
        if (root.activeArtUrl.indexOf("/rox/nowplaying/") >= 0
            && (root.lyricsEntryStatus === "not_found" || root.lyricsEntryStatus === "no_info")) {
            LyricsService.requestLyrics(root.activePlayer, true);
        }
    }

    onActiveEmbeddedLyricsChanged: {
        if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying || !root.activePlayer) return;
        if (root.activeEmbeddedLyrics.length > 0
            && (root.lyricsEntryStatus === "not_found" || root.lyricsEntryStatus === "no_info")) {
            LyricsService.requestLyrics(root.activePlayer, true);
        }
    }

    onLyricsTimingOffsetChanged: {
        if (root.usingPacedLines) {
            root._updateLyricsWindow();
        }
    }

    Connections {
        target: LyricsService
        function onRevisionChanged() {
            if (!root.pinned) return;
            root.syncMode();
        }
        function onResyncRequested(tKey) {
            if (!root.pinned || tKey !== root.activeTrackKey) return;
            root._fallbackOffsetSeconds = 0.0;
            root._endAlignWindow(true);
            if (root.usingPacedLines) {
                root._resyncLyrics();
            }
        }
    }

    Connections {
        target: root.activePlayer
        function onPlaybackStateChanged() {
            if (!root.pinned) return;
            root.syncMode();
        }
        function onPositionChanged() {
            if (root._nudgingPosition || !root.pinned || !root.usingPacedLines) return;
            seekDebounceTimer.restart();
        }
    }

    // ---- Timers (zero active timers while unpinned) ----
    Timer {
        id: restartDebounce
        interval: 120
        repeat: false
        onTriggered: {
            if (root.asrDesired && root.installed) {
                root.startBackend();
            }
        }
    }

    Timer {
        id: lyricsFetchDebounce
        interval: 100
        repeat: false
        onTriggered: root._maybeRequestSharedLyrics()
    }

    Timer {
        id: stage1TimeoutTimer
        interval: root.stage1TimeoutMs
        repeat: false
        onTriggered: {
            if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying) return;
            if (root.altSourceReady) return;
            root._stage1TimedOut = true;
            root._nudgePlayerPosition();
            fallbackStartDebounce.restart();
        }
    }

    Timer {
        id: fallbackStartDebounce
        interval: 220
        repeat: false
        onTriggered: root._startFallbackResolve()
    }

    Timer {
        id: seekDebounceTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (!root.usingPacedLines || !root.activePlayer) return;
            root._lyricsBasePosition = Number(root.activePlayer.position ?? 0);
            root._lyricsBaseTime = Date.now();
            root._updateLyricsWindow();
        }
    }

    Timer {
        id: lyricsReadPositionTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (!root.usingPacedLines || !root.activePlayer) return;
            root._lyricsBasePosition = Number(root.activePlayer.position ?? 0);
            root._lyricsBaseTime = Date.now();
            root._updateLyricsWindow();
            if (root._alignWindowActive) root._maybeTriggerLiveAlign();
        }
    }

    Timer {
        id: lyricsBoundaryTimer
        repeat: false
        onTriggered: root._updateLyricsWindow()
    }

    Timer {
        id: lyricsDriftTimer
        interval: 4000
        repeat: true
        running: root.usingPacedLines && root.musicPlaying
        onTriggered: root._resyncLyrics()
    }

    Timer {
        id: alignWindowTimer
        interval: root.alignWindowMs
        repeat: false
        onTriggered: root._endAlignWindow(true)
    }

    // ---- Subprocesses ----
    Process {
        id: checkProc
        stdout: StdioCollector {
            id: checkOut
            onStreamFinished: {
                try {
                    const data = JSON.parse(checkOut.text || "{}");
                    root.checked = true;
                    root.installed = data.installed === true;
                    root.missingDeps = Array.isArray(data.missing) ? data.missing : ["livecaptions"];
                    root.availableModels = Array.isArray(data.models) ? data.models : [];
                    root.binaryPath = String(data.binary ?? "");
                } catch (e) {
                    root.checked = true;
                    root.installed = false;
                    root.missingDeps = ["livecaptions"];
                    root.availableModels = [];
                    root.binaryPath = "";
                }
                root.syncMode();
            }
        }
    }

    Process {
        id: sourceCheckProc
        stdout: StdioCollector {
            id: sourceCheckOut
            onStreamFinished: {
                try {
                    const data = JSON.parse(sourceCheckOut.text || "{}");
                    root._sourceChecked = true;
                    root.shazamAvailable = data.shazamAvailable === true;
                    root.shazamCmd = String(data.shazamCmd ?? "");
                } catch (e) {
                    root._sourceChecked = true;
                    root.shazamAvailable = false;
                    root.shazamCmd = "";
                }
            }
        }
    }

    Process {
        id: resolveProc
        property string targetKey: ""
        property bool cancelled: false

        stdout: StdioCollector {
            id: resolveOut
            onStreamFinished: {
                if (resolveProc.cancelled) return;
                const key = resolveProc.targetKey;
                if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying) return;
                if (key !== root.activeLookupKey) return;

                try {
                    const data = JSON.parse(resolveOut.text || "{}");
                    if (data.found === true) {
                        const src = String(data.source ?? "none");
                        if (root.sharedLyricsReady && !(src === "mpv_subs" && data.socket) && src !== "browser_subs") {
                            root.syncMode();
                            return;
                        }
                        root._fallbackResult = data;
                        root._fallbackOffsetSeconds = Number(data.offsetSeconds) || 0.0;

                        if (src === "mpv_subs" && data.socket) {
                            root._mpvSubText = String(data.currentText ?? "").trim();
                            root._startMpvStream(String(data.socket), data.sid);
                        } else if (src === "browser_subs") {
                            root._mpvSubText = String(data.currentText ?? "").trim();
                        } else {
                            root._maybeArmAlignWindowForEntry({
                                source: src,
                                synced: Boolean(data.synced),
                                isLoopOrAmv: Boolean(data.isLoopOrAmv)
                            }, data.alignmentConfidence);
                        }
                        root.syncMode();
                    }
                } catch (e) {
                    // Stay seamlessly on ASR if JSON parse fails
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            void exitCode;
            void exitStatus;
            if (root.pinned && !root.paused && !root.forceLiveCaptions && root.musicPlaying
                && !root.altSourceReady && !root._fallbackAttempted) {
                root.syncMode();
            }
        }
    }

    Process {
        id: alignProc
        property string targetKey: ""
        property bool cancelled: false

        stdout: StdioCollector {
            id: alignOut
            onStreamFinished: {
                if (alignProc.cancelled) return;
                const key = alignProc.targetKey;
                if (!root.pinned || root.paused || key !== root.activeLookupKey || !root.usingPacedLines) {
                    root._endAlignWindow(false);
                    return;
                }
                try {
                    const data = JSON.parse(alignOut.text || "{}");
                    if (data.matched === true && (Number(data.confidence) || 0) >= 0.35) {
                        root._fallbackOffsetSeconds = Number(data.offsetSeconds) || 0.0;
                        root._updateLyricsWindow();
                        root._endAlignWindow(true);
                        return;
                    }
                } catch (e) {
                    // Ignore malformed align output
                }
                root._endAlignWindow(true);
            }
        }
    }

    Process {
        id: mpvStreamProc
        stdout: SplitParser {
            onRead: line => {
                if (root._mpvStoppingIntentionally || !root.pinned || root.paused || root.forceLiveCaptions) return;
                const raw = String(line ?? "").trim();
                if (raw.length === 0) return;
                try {
                    const ev = JSON.parse(raw);
                    if (ev.type === "ready") {
                        root._mpvStreamActive = true;
                        root.syncMode();
                    } else if (ev.type === "sub") {
                        root._mpvSubText = String(ev.text ?? "").trim();
                        if (!root._mpvStreamActive) {
                            root._mpvStreamActive = true;
                            root.syncMode();
                        }
                    }
                } catch (e) {
                    // Ignore malformed event
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            void exitCode;
            void exitStatus;
            const wasIntentional = root._mpvStoppingIntentionally;
            root._mpvStoppingIntentionally = false;
            root._mpvStreamActive = false;
            if (wasIntentional) return;

            root._mpvSubText = "";
            if (root._fallbackResult && root._fallbackResult.source === "mpv_subs" && root.fallbackSocket.length > 0) {
                root._fallbackResult = null;
            }
            if (root.pinned && !root.paused) {
                root.syncMode();
            }
        }
    }

    Process {
        id: captionProc
        stdout: SplitParser {
            onRead: line => {
                if (root._stoppingIntentionally || !root.asrDesired) return;
                const raw = String(line ?? "").trim();
                if (raw.length === 0) return;
                try {
                    const ev = JSON.parse(raw);
                    switch (ev.type) {
                    case "ready":
                        root.modelName = String(ev.modelName ?? "");
                        root.modelLanguage = String(ev.language ?? "");
                        root.sampleRate = Number(ev.sampleRate) || 16000;
                        if (!root.altSourceReady) {
                            root.status = "listening";
                            root.errorMessage = "";
                        }
                        break;
                    case "partial":
                        root.partialText = String(ev.text ?? "");
                        if (!root.altSourceReady && (root.status === "slow" || root.status === "loading")) {
                            root.status = "listening";
                        }
                        if (root._alignWindowActive) root._maybeTriggerLiveAlign();
                        break;
                    case "final":
                        root.partialText = "";
                        root.commitLine(String(ev.text ?? ""));
                        if (!root.altSourceReady && (root.status === "slow" || root.status === "loading")) {
                            root.status = "listening";
                        }
                        if (root._alignWindowActive) root._maybeTriggerLiveAlign();
                        break;
                    case "silence":
                        if (root.partialText.length > 0) {
                            root.commitLine(root.partialText);
                            root.partialText = "";
                        }
                        break;
                    case "level":
                        root.audioLevel = Number(ev.value) || 0;
                        break;
                    case "slow":
                        if (!root.altSourceReady) root.status = "slow";
                        break;
                    case "missing":
                        root.checked = true;
                        root.installed = false;
                        root.missingDeps = Array.isArray(ev.missing) ? ev.missing : ["livecaptions"];
                        if (!root.altSourceReady) root.status = "missing";
                        break;
                    case "error":
                        root.errorMessage = String(ev.message ?? Translation.tr("Live Captions error"));
                        if (!root.altSourceReady) root.status = "error";
                        break;
                    }
                } catch (e) {
                    // Ignore malformed line
                }
            }
        }
        stderr: StdioCollector {
            id: captionErr
        }
        onExited: (exitCode, exitStatus) => {
            void exitStatus;
            root.audioLevel = 0;
            const wasIntentional = root._stoppingIntentionally;
            const wantRestart = root._pendingRestart;
            root._stoppingIntentionally = false;
            root._pendingRestart = false;

            if (wantRestart || (wasIntentional && root.asrDesired)) {
                root.syncMode(wantRestart);
                return;
            }
            if (wasIntentional) {
                return;
            }
            if (!root.pinned) {
                root.status = "idle";
                return;
            }
            if (root.paused) {
                root.status = "paused";
                return;
            }
            if (root.altSourceReady || root.status === "missing") {
                return;
            }
            if (exitCode !== 0 && root.status !== "error") {
                const detail = captionErr.text.trim();
                root.errorMessage = detail.length > 0
                    ? detail.split("\n").slice(-1)[0]
                    : Translation.tr("Caption backend exited (%1)").arg(exitCode);
                root.status = "error";
            }
        }
    }
}
