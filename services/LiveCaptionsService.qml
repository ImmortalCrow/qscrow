pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions

/**
 * Lazy, pin-gated Live Captions service.
 *
 * Source priority while pinned and not paused:
 * 1. Synced lyrics from `LyricsService` whenever an MPRIS song is actively playing
 *    and has lyrics (keeps the ASR backend completely stopped: 0% CPU / 0 MB model RAM).
 * 2. Local ASR backend (`livecaptions` / `libaprilasr.so` + `.april` model + `parec`)
 *    when nothing is playing, playback is paused/stopped, or the playing track has no lyrics.
 *
 * Zero startup work, zero background polling, and zero RAM/CPU usage while unpinned or closed.
 */
Singleton {
    id: root

    readonly property string scriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/captions/live_captions.py`
    readonly property string installCommand: "yay -S livecaptions"
    readonly property int maxHistoryEntries: 80
    readonly property int visibleLineLimit: 3

    property bool pinned: false
    property bool paused: false
    property bool checked: false
    property bool installed: false
    property var missingDeps: []
    property var availableModels: []
    property string binaryPath: ""

    // idle | paused | lyrics_loading | lyrics | checking | missing | loading | listening | slow | error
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

    // Lyrics position sync state (active only while pinned + playing + synced)
    property bool _lyricsGraceActive: false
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
    readonly property string modelPath: Config.options.overlay.liveCaptions.modelPath

    // ---- MPRIS + LyricsService bindings ----
    readonly property var activePlayer: MprisController.activePlayer
    readonly property bool musicPlaying: Boolean(activePlayer && activePlayer.isPlaying)
    readonly property string _trackTitle: String(activePlayer?.trackTitle ?? "").trim()
    readonly property string activeTrackArtist: String(activePlayer?.trackArtist ?? "").trim()
    readonly property string activePlayerKey: LyricsService.playerKey(activePlayer)
    readonly property string activeTrackKey: LyricsService.trackKey(activePlayer)
    readonly property bool hasLyricsMetadata: activeTrackKey.length > 0 && _trackTitle.length > 0 && activeTrackArtist.length > 0

    readonly property var lyricsEntry: activeTrackKey.length > 0
        ? LyricsService.entryFor(activeTrackKey, LyricsService.revision)
        : null
    readonly property string lyricsEntryStatus: String(lyricsEntry?.status ?? "")
    readonly property var lyricsLines: Array.isArray(lyricsEntry?.lines) ? lyricsEntry.lines : []
    readonly property bool trackHasLyrics: lyricsEntryStatus === "ok" && lyricsLines.length > 0
    readonly property real lyricsTimingOffset: activeTrackKey.length > 0
        ? LyricsService.getTimingOffset(activeTrackKey, LyricsService.revision)
        : 0.0

    readonly property bool lyricsModeActive: pinned && !paused && !forceLiveCaptions && musicPlaying && trackHasLyrics
    readonly property bool lyricsPending: pinned && !paused && !forceLiveCaptions && musicPlaying && !trackHasLyrics && (
        (hasLyricsMetadata && (lyricsEntry === null || lyricsEntryStatus === "loading"))
        || _lyricsGraceActive
    )
    readonly property bool asrDesired: pinned && !paused && !lyricsModeActive && !lyricsPending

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

    readonly property string lastLine: {
        if (lyricsModeActive) {
            return lyricsHasCurrentLine ? displayLyricsCurrentLine.trim() : "";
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
        // Preserve normal mixed-case output from backend; restore sentence casing live for
        // any ALL-CAPS lines that were recorded while --uppercase was enabled.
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

    // ---- Lyrics position sync (mirrors Lyrics.qml zero-waste interpolation) ----
    function _currentLyricsPosition() {
        const base = root.musicPlaying
            ? root._lyricsBasePosition + (Date.now() - root._lyricsBaseTime) / 1000
            : root._lyricsBasePosition;
        return base + root.lyricsTimingOffset;
    }

    function _resetLyricsSync() {
        lyricsBoundaryTimer.stop();
        lyricsReadPositionTimer.stop();
        root.lyricsActiveIndex = -1;
        root.lyricsPrevLine = "";
        root.lyricsCurrentLine = "";
        root.lyricsNextLine = "";
        root.lyricsHasCurrentLine = false;
    }

    function _updateLyricsWindow() {
        lyricsBoundaryTimer.stop();
        if (!root.lyricsModeActive) {
            root._resetLyricsSync();
            return;
        }
        const lines = root.lyricsLines;
        const pos = root._currentLyricsPosition();
        const idx = LyricsService.indexAt(lines, pos + LyricsService.leadSeconds);
        root.lyricsActiveIndex = idx;

        if (idx >= 0 && idx < lines.length) {
            root.lyricsPrevLine = idx > 0 ? (String(lines[idx - 1]?.text ?? "").trim() || "♪") : "";
            const currentRaw = String(lines[idx]?.text ?? "").trim();
            root.lyricsHasCurrentLine = currentRaw.length > 0;
            root.lyricsCurrentLine = currentRaw || "♪";
            root.lyricsNextLine = (idx + 1 < lines.length)
                ? (String(lines[idx + 1]?.text ?? "").trim() || "♪")
                : "";
        } else {
            root.lyricsPrevLine = "";
            root.lyricsHasCurrentLine = false;
            root.lyricsCurrentLine = "♪";
            root.lyricsNextLine = lines.length > 0 ? (String(lines[0]?.text ?? "").trim() || "♪") : "";
        }

        const next = lines[idx + 1];
        if (!root.musicPlaying || !next) return;
        const delayMs = (next.time - LyricsService.leadSeconds - pos) * 1000;
        lyricsBoundaryTimer.interval = Math.max(1, Math.ceil(delayMs));
        lyricsBoundaryTimer.start();
    }

    function _resyncLyrics() {
        if (!root.lyricsModeActive || !root.activePlayer) {
            root._resetLyricsSync();
            return;
        }
        root.activePlayer.positionChanged();
        lyricsReadPositionTimer.restart();
    }

    function _maybeRequestLyrics() {
        if (!root.pinned || root.paused || root.forceLiveCaptions || !root.musicPlaying || !root.activePlayer) return;
        if (!root.hasLyricsMetadata) return;
        if (root.trackHasLyrics) {
            root._resyncLyrics();
            return;
        }
        if (root.lyricsEntry === null) {
            LyricsService.requestLyrics(root.activePlayer, false);
        }
    }

    function _armTrackMetadataGrace() {
        if (root.pinned && !root.paused && !root.forceLiveCaptions && root.musicPlaying && root._trackTitle.length > 0 && root.activeTrackArtist.length === 0) {
            root._lyricsGraceActive = true;
            lyricsGraceTimer.restart();
        } else {
            root._lyricsGraceActive = false;
            lyricsGraceTimer.stop();
        }
    }

    // ---- Centralized mode / backend state machine ----
    function syncMode(forceRetry = false) {
        if (!root.pinned) {
            lyricsFetchDebounce.stop();
            lyricsGraceTimer.stop();
            root._lyricsGraceActive = false;
            root._resetLyricsSync();
            root.stopBackend();
            root.status = "idle";
            root.errorMessage = "";
            return;
        }

        if (root.paused) {
            lyricsFetchDebounce.stop();
            lyricsGraceTimer.stop();
            root._lyricsGraceActive = false;
            root._resetLyricsSync();
            root.stopBackend();
            root.status = "paused";
            return;
        }

        if (root.lyricsModeActive) {
            lyricsFetchDebounce.stop();
            lyricsGraceTimer.stop();
            root._lyricsGraceActive = false;
            root.stopBackend();
            root.errorMessage = "";
            const enteringLyrics = root.status !== "lyrics";
            root.status = "lyrics";
            if (enteringLyrics || root.lyricsCurrentLine.length === 0) {
                root._resyncLyrics();
            } else {
                root._updateLyricsWindow();
            }
            return;
        }

        if (root.lyricsPending) {
            root._resetLyricsSync();
            root.stopBackend();
            root.errorMessage = "";
            root.status = "lyrics_loading";
            if (root.hasLyricsMetadata && root.lyricsEntry === null && !lyricsFetchDebounce.running) {
                lyricsFetchDebounce.restart();
            }
            return;
        }

        // ASR mode desired
        lyricsFetchDebounce.stop();
        lyricsGraceTimer.stop();
        root._lyricsGraceActive = false;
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
        } else if (root.status === "checking") {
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
        if (nextPinned) {
            root._armTrackMetadataGrace();
        }
        root.syncMode();
    }

    function checkDependencies(autoStartAfter = false) {
        void autoStartAfter;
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
        lyricsFetchDebounce.stop();
        lyricsGraceTimer.stop();
        root._lyricsGraceActive = false;
        root._resetLyricsSync();
        root.stopBackend();
        root.status = "idle";
        root.errorMessage = "";
    }

    function togglePause() {
        if (!root.pinned) return;
        root.paused = !root.paused;
        if (!root.paused) {
            root._armTrackMetadataGrace();
        }
        root.syncMode();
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
        root._armTrackMetadataGrace();
        root.syncMode();
    }

    onMusicPlayingChanged: {
        if (!root.pinned) return;
        root._armTrackMetadataGrace();
        root.syncMode();
    }

    onActiveTrackKeyChanged: {
        root._resetLyricsSync();
        if (!root.pinned) return;
        if (!root.forceLiveCaptions && root.activePlayerKey) {
            LyricsService.cancelStaleRequestForPlayer(root.activePlayerKey, root.activeTrackKey);
        }
        root._armTrackMetadataGrace();
        root.syncMode();
    }

    onForceLiveCaptionsChanged: {
        if (!root.pinned) return;
        if (!root.forceLiveCaptions) {
            root._armTrackMetadataGrace();
        }
        root.syncMode();
    }

    onHasLyricsMetadataChanged: {
        if (!root.pinned) return;
        if (root.hasLyricsMetadata) {
            root._lyricsGraceActive = false;
            lyricsGraceTimer.stop();
        }
        root.syncMode();
    }

    onLyricsTimingOffsetChanged: {
        if (root.lyricsModeActive) {
            root._updateLyricsWindow();
        }
    }

    Connections {
        target: LyricsService
        function onRevisionChanged() {
            if (!root.pinned) return;
            root.syncMode();
        }
    }

    Connections {
        target: root.activePlayer
        function onPlaybackStateChanged() {
            if (!root.pinned) return;
            root._armTrackMetadataGrace();
            root.syncMode();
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
        id: lyricsGraceTimer
        interval: 200
        repeat: false
        onTriggered: {
            root._lyricsGraceActive = false;
            if (root.pinned) root.syncMode();
        }
    }

    Timer {
        id: lyricsFetchDebounce
        interval: 180
        repeat: false
        onTriggered: root._maybeRequestLyrics()
    }

    Timer {
        id: lyricsReadPositionTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (!root.lyricsModeActive || !root.activePlayer) return;
            root._lyricsBasePosition = Number(root.activePlayer.position ?? 0);
            root._lyricsBaseTime = Date.now();
            root._updateLyricsWindow();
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
        running: root.lyricsModeActive
        onTriggered: root._resyncLyrics()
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
                        root.status = "listening";
                        root.errorMessage = "";
                        break;
                    case "partial":
                        root.partialText = String(ev.text ?? "");
                        if (root.status === "slow" || root.status === "loading") root.status = "listening";
                        break;
                    case "final":
                        root.partialText = "";
                        root.commitLine(String(ev.text ?? ""));
                        if (root.status === "slow" || root.status === "loading") root.status = "listening";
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
                        root.status = "slow";
                        break;
                    case "missing":
                        root.checked = true;
                        root.installed = false;
                        root.missingDeps = Array.isArray(ev.missing) ? ev.missing : ["livecaptions"];
                        root.status = "missing";
                        break;
                    case "error":
                        root.errorMessage = String(ev.message ?? Translation.tr("Live Captions error"));
                        root.status = "error";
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
            if (root.lyricsModeActive || root.lyricsPending || root.status === "missing") {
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
