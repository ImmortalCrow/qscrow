pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.modules.common
import qs.modules.common.functions

/**
 * Strictly lazy Hyprland-managed real `mpv` overlay video player controller.
 *
 * - Zero processes at Quickshell startup or while idle.
 * - Spawns `scripts/overlay/mpv_overlay.py` only when a video file or URL is loaded.
 * - Keeps the borderless, non-interactive `mpv` window aligned to the VideoPlayer
 *   overlay widget's viewport rect so closing `Super + G` leaves ONLY the video.
 */
Singleton {
    id: root

    readonly property string scriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/overlay/mpv_overlay.py`
    readonly property string windowClass: "qscrow-overlay-mpv"
    readonly property string windowSelector: "class:^qscrow-overlay-mpv$"
    readonly property string hiddenWorkspace: "special:qscrow_mpv_hidden"

    // Availability probe (lazy on first widget open)
    property bool checked: false
    property bool available: false
    property string binaryPath: ""
    property string socketPath: ""

    // Widget / lifecycle state
    property bool widgetOpen: false
    property bool widgetPinned: false
    property bool hasMedia: false
    property bool _windowReady: false
    property bool _windowMapped: false
    property bool _windowHidden: false
    property bool _stoppingIntentionally: false
    property string _pendingReloadUrl: ""
    property var _pendingCommands: []

    // Tracked viewport geometry (local to Overlay window + global compositor coords)
    property var viewportRect: ({ x: 0, y: 0, globalX: 0, globalY: 0, width: 640, height: 360, valid: false })
    property real _lastAppliedX: -99999
    property real _lastAppliedY: -99999
    property real _lastAppliedW: -1
    property real _lastAppliedH: -1
    property real _lastAppliedOpacity: -1

    // Live mpv state
    readonly property bool running: mpvProc.running
    readonly property bool shouldShowWindow: running && hasMedia && widgetOpen && (GlobalStates.overlayOpen || widgetPinned)
    readonly property bool hasActiveWindow: _windowReady && shouldShowWindow

    property bool paused: false
    property real timePos: 0
    property real duration: 0
    property real speed: 1.0
    property real volume: 100
    property bool muted: false
    property string loopFile: "no" // "no" | "inf"
    property var abLoopA: null
    property var abLoopB: null
    property string mediaTitle: ""
    property string mediaPath: ""
    property bool eofReached: false
    property int videoWidth: 0
    property int videoHeight: 0
    property var aid: "auto"
    property var sid: "auto"
    property bool subVisibility: true
    property real subDelay: 0.0
    property var audioTracks: []
    property var subTracks: []
    property string hwdec: "auto-safe"
    property bool deinterlace: false
    property int videoRotate: 0
    property bool hflip: false
    property string fitMode: "fit" // "fit" | "fill" | "stretch" | "16:9" | "4:3"
    property real videoZoom: 0.0
    property string errorMessage: ""

    readonly property real windowOpacity: {
        const raw = Number(Persistent.states.overlay.videoPlayer?.opacity ?? 1.0);
        return Math.max(0.3, Math.min(1.0, isFinite(raw) ? raw : 1.0));
    }

    signal mediaLoadRequested()
    signal requestResize(real width, real height)

    // ---- Availability check (lazy) ----
    function checkAvailable(force = false) {
        if (checkProc.running) return;
        if (root.checked && !force) return;
        checkProc.exec(["python3", "-B", root.scriptPath, "--check"]);
    }

    // ---- Widget lifecycle hooks ----
    function setWidgetOpen(isOpen) {
        const next = !!isOpen;
        if (root.widgetOpen === next) return;
        root.widgetOpen = next;
        if (next) {
            if (!root.checked) root.checkAvailable();
            root._syncWindowVisibility();
        } else {
            root.stop();
        }
    }

    function setWidgetPinned(isPinned) {
        const next = !!isPinned;
        if (root.widgetPinned === next) return;
        root.widgetPinned = next;
        root._syncWindowVisibility();
    }

    function updateViewportRect(localX, localY, globalX, globalY, width, height) {
        const w = Math.max(160, Math.round(Number(width) || 0));
        const h = Math.max(120, Math.round(Number(height) || 0));
        const lx = Math.round(Number(localX) || 0);
        const ly = Math.round(Number(localY) || 0);
        const gx = Math.round(Number(globalX) || 0);
        const gy = Math.round(Number(globalY) || 0);
        const prev = root.viewportRect;
        if (prev.valid && prev.x === lx && prev.y === ly && prev.globalX === gx && prev.globalY === gy
            && prev.width === w && prev.height === h) {
            return;
        }
        root.viewportRect = { x: lx, y: ly, globalX: gx, globalY: gy, width: w, height: h, valid: w >= 160 && h >= 120 };
        if (root.hasActiveWindow) {
            if (!geomThrottleTimer.running) {
                geomThrottleTimer.start();
            }
            geomSettleTimer.restart();
        }
    }

    // ---- Hyprland 0.57.2 Lua geometry & visibility sync ----
    function _dispatchHypr(luaCmd) {
        Hyprland.dispatch(luaCmd);
    }

    function _applyGeometry(force = false) {
        if (!root.hasActiveWindow || !root.viewportRect.valid) return;
        const r = root.viewportRect;
        const sizeChanged = force || r.width !== root._lastAppliedW || r.height !== root._lastAppliedH;
        const posChanged = force || r.globalX !== root._lastAppliedX || r.globalY !== root._lastAppliedY;
        if (sizeChanged) {
            root._dispatchHypr(`hl.dsp.window.resize({ x = ${r.width}, y = ${r.height}, relative = false, window = "${root.windowSelector}" })`);
            root._lastAppliedW = r.width;
            root._lastAppliedH = r.height;
        }
        if (posChanged) {
            root._dispatchHypr(`hl.dsp.window.move({ x = ${r.globalX}, y = ${r.globalY}, relative = false, window = "${root.windowSelector}" })`);
            root._lastAppliedX = r.globalX;
            root._lastAppliedY = r.globalY;
        }
    }

    function _applyOpacity(force = false) {
        if (!root.hasActiveWindow) return;
        const op = Math.round(root.windowOpacity * 100) / 100;
        if (!force && Math.abs(op - root._lastAppliedOpacity) < 0.005) return;
        root._dispatchHypr(`hl.dsp.window.set_prop({ prop = "opacity", value = ${op}, window = "${root.windowSelector}" })`);
        root._lastAppliedOpacity = op;
    }

    function _hideWindow() {
        restorePinTimer.stop();
        if (!root._windowReady || root._windowHidden) return;
        root._windowHidden = true;
        root.setPaused(true);
        root._dispatchHypr(`hl.dsp.window.pin({ action = "unpin", window = "${root.windowSelector}" })`);
        root._dispatchHypr(`hl.dsp.window.move({ workspace = "${root.hiddenWorkspace}", follow = false, window = "${root.windowSelector}" })`);
    }

    function _restoreWindow() {
        if (!root._windowReady) return;
        restorePinTimer.stop();
        if (root._windowHidden) {
            root._windowHidden = false;
            const wsId = Number(HyprlandData.activeWorkspace?.id ?? 1) || 1;
            root._dispatchHypr(`hl.dsp.window.move({ workspace = ${wsId}, follow = false, window = "${root.windowSelector}" })`);
            restorePinTimer.restart();
            return;
        }
        root._applyGeometry(true);
        root._applyOpacity(true);
        retrySnapTimer1.restart();
        retrySnapTimer2.restart();
    }

    function _syncWindowVisibility() {
        if (!root.running || !root._windowReady) return;
        if (root.shouldShowWindow) {
            root._restoreWindow();
        } else if (root.widgetOpen) {
            root._hideWindow();
        }
    }

    // ---- Bidirectional stdin JSON transport ----
    function _sendCommand(obj) {
        const line = JSON.stringify(obj) + "\n";
        if (!mpvProc.running) return;
        if (!root._windowReady) {
            const q = root._pendingCommands.slice();
            q.push(line);
            root._pendingCommands = q;
            return;
        }
        mpvProc.write(line);
    }

    function _flushPendingCommands() {
        if (!mpvProc.running || root._pendingCommands.length === 0) return;
        const q = root._pendingCommands;
        root._pendingCommands = [];
        for (let i = 0; i < q.length; i++) {
            mpvProc.write(q[i]);
        }
    }

    function _resetPlaybackState() {
        root.hasMedia = false;
        root._windowReady = false;
        root._windowMapped = false;
        root._windowHidden = false;
        root._pendingCommands = [];
        root.paused = false;
        root.timePos = 0;
        root.duration = 0;
        root.speed = 1.0;
        root.loopFile = "no";
        root.abLoopA = null;
        root.abLoopB = null;
        root.mediaTitle = "";
        root.mediaPath = "";
        root.eofReached = false;
        root.videoWidth = 0;
        root.videoHeight = 0;
        root.aid = "auto";
        root.sid = "auto";
        root.subVisibility = true;
        root.subDelay = 0.0;
        root.audioTracks = [];
        root.subTracks = [];
        root.deinterlace = false;
        root.videoRotate = 0;
        root.hflip = false;
        root.fitMode = "fit";
        root.videoZoom = 0.0;
        root._lastAppliedX = -99999;
        root._lastAppliedY = -99999;
        root._lastAppliedW = -1;
        root._lastAppliedH = -1;
        root._lastAppliedOpacity = -1;
    }

    function _normalizeInputUrl(raw) {
        let s = String(raw ?? "").trim();
        if (s.length === 0) return "";
        if (s.startsWith("file://")) {
            s = FileUtils.trimFileProtocol(s);
            try {
                s = decodeURIComponent(s);
            } catch (e) {
                // keep original decoded fallback
            }
        }
        return s;
    }

    // ---- Public playback & mpv control API ----
    function loadMedia(urlOrPath) {
        const clean = root._normalizeInputUrl(urlOrPath);
        if (clean.length === 0) return;
        if (root.checked && !root.available) {
            root.errorMessage = Translation.tr("mpv is not installed");
            return;
        }
        if (mpvProc.running && root._stoppingIntentionally) {
            root._pendingReloadUrl = clean;
            root.errorMessage = "";
            root.hasMedia = true;
            root.mediaPath = clean;
            root.mediaLoadRequested();
            return;
        }

        root._pendingReloadUrl = "";
        root.errorMessage = "";
        root.hasMedia = true;
        root.mediaPath = clean;
        root.mediaLoadRequested();

        if (!mpvProc.running) {
            root._stoppingIntentionally = false;
            root._windowReady = false;
            root._windowMapped = false;
            root._windowHidden = false;
            root._pendingCommands = [];
            root._lastAppliedX = -99999;
            root._lastAppliedY = -99999;
            root._lastAppliedW = -1;
            root._lastAppliedH = -1;
            root._lastAppliedOpacity = -1;
            mpvProc.stdinEnabled = true;
            mpvProc.exec([
                "python3", "-B", root.scriptPath,
                "--url", clean,
                "--hwdec", root.hwdec,
                "--volume", String(Math.round(root.volume))
            ]);
        } else {
            root._sendCommand({ cmd: "load", url: clean, pause: false });
            if (root.shouldShowWindow) {
                root._restoreWindow();
            }
        }
    }

    function stop() {
        geomThrottleTimer.stop();
        geomSettleTimer.stop();
        restorePinTimer.stop();
        retrySnapTimer1.stop();
        retrySnapTimer2.stop();
        forceKillTimer.stop();
        root._pendingReloadUrl = "";
        root._stoppingIntentionally = true;
        if (mpvProc.running) {
            try {
                mpvProc.write(JSON.stringify({ cmd: "quit" }) + "\n");
            } catch (e) {
                // ignore write errors during teardown
            }
            mpvProc.stdinEnabled = false;
            forceKillTimer.restart();
        }
        root._resetPlaybackState();
        root.errorMessage = "";
    }

    function togglePause() {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "toggle_pause" });
    }

    function setPaused(val) {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "set_pause", value: !!val });
    }

    function seekAbsolute(sec) {
        if (!root.running || !root.hasMedia) return;
        const target = Math.max(0, Number(sec) || 0);
        root._sendCommand({ cmd: "seek", value: target, mode: "absolute" });
    }

    function seekRelative(delta) {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "seek", value: Number(delta) || 0, mode: "relative" });
    }

    function frameStep() {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "frame_step" });
    }

    function frameBackStep() {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "frame_back_step" });
    }

    function setSpeed(s) {
        const clamped = Math.max(0.25, Math.min(4.0, Math.round((Number(s) || 1.0) * 100) / 100));
        root.speed = clamped;
        if (root.running) root._sendCommand({ cmd: "set_speed", value: clamped });
    }

    function toggleLoop() {
        const next = root.loopFile === "inf" ? "no" : "inf";
        root.loopFile = next;
        if (root.running) root._sendCommand({ cmd: "set_loop", value: next });
    }

    function cycleAbLoop() {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "ab_loop" });
    }

    function clearAbLoop() {
        if (!root.running) return;
        root._sendCommand({ cmd: "clear_ab_loop" });
    }

    function setVolume(v) {
        const clamped = Math.max(0, Math.min(150, Math.round(Number(v) || 0)));
        root.volume = clamped;
        if (root.running) root._sendCommand({ cmd: "set_volume", value: clamped });
    }

    function toggleMute() {
        if (!root.running) {
            root.muted = !root.muted;
            return;
        }
        root._sendCommand({ cmd: "toggle_mute" });
    }

    function setFitMode(mode) {
        const clean = String(mode ?? "fit");
        root.fitMode = clean;
        if (root.running) root._sendCommand({ cmd: "set_fit_mode", mode: clean });
    }

    function setZoom(z) {
        const clamped = Math.max(-0.5, Math.min(1.5, Math.round((Number(z) || 0.0) * 100) / 100));
        root.videoZoom = clamped;
        if (root.running) root._sendCommand({ cmd: "set_zoom", value: clamped });
    }

    function cycleRotate() {
        const next = (root.videoRotate + 90) % 360;
        root.videoRotate = next;
        if (root.running) root._sendCommand({ cmd: "set_rotate", value: next });
    }

    function toggleHflip() {
        const next = !root.hflip;
        root.hflip = next;
        if (root.running) root._sendCommand({ cmd: "set_hflip", value: next });
    }

    function toggleHwdec() {
        const next = root.hwdec === "no" ? "auto-safe" : "no";
        root.hwdec = next;
        if (root.running) root._sendCommand({ cmd: "set_hwdec", value: next });
    }

    function toggleDeinterlace() {
        const next = !root.deinterlace;
        root.deinterlace = next;
        if (root.running) root._sendCommand({ cmd: "set_deinterlace", value: next });
    }

    function setAudioTrack(id) {
        if (!root.running) return;
        root._sendCommand({ cmd: "set_track", kind: "audio", id: id });
    }

    function setSubTrack(id) {
        if (!root.running) return;
        root._sendCommand({ cmd: "set_track", kind: "sub", id: id });
    }

    function toggleSubVisibility() {
        const next = !root.subVisibility;
        root.subVisibility = next;
        if (root.running) root._sendCommand({ cmd: "set_sub_visibility", value: next });
    }

    function adjustSubDelay(delta) {
        const next = Math.max(-30.0, Math.min(30.0, Math.round((root.subDelay + (Number(delta) || 0)) * 100) / 100));
        root.subDelay = Math.abs(next) < 0.005 ? 0.0 : next;
        if (root.running) root._sendCommand({ cmd: "set_sub_delay", value: root.subDelay });
    }

    function addSubtitleFile(path) {
        const clean = root._normalizeInputUrl(path);
        if (clean.length === 0 || !root.running) return;
        root._sendCommand({ cmd: "sub_add", path: clean });
    }

    function setWindowOpacity(op) {
        const clamped = Math.max(0.3, Math.min(1.0, Math.round((Number(op) || 1.0) * 100) / 100));
        if (Persistent.states.overlay.videoPlayer) {
            Persistent.states.overlay.videoPlayer.opacity = clamped;
        }
        root._applyOpacity(true);
    }

    function matchVideoAspectSize() {
        if (root.videoWidth <= 0 || root.videoHeight <= 0) return;
        const aspect = root.videoWidth / root.videoHeight;
        const targetW = Math.max(380, Math.min(1280, Math.round(root.viewportRect.width || 640)));
        let targetH = Math.round(targetW / aspect);
        if (targetH < 240) {
            targetH = 240;
        } else if (targetH > 720) {
            targetH = 720;
        }
        const finalW = Math.max(380, Math.min(1280, Math.round(targetH * aspect)));
        root.requestResize(finalW, targetH);
    }

    function applySizePreset(w, h) {
        root.requestResize(Math.round(w), Math.round(h));
    }

    function openFileDialog() {
        if (filePickerProc.running) return;
        const home = Quickshell.env("HOME") || "/";
        filePickerProc.mode = "media";
        filePickerProc.exec([
            "bash", "-c",
            'if command -v kdialog >/dev/null 2>&1; then kdialog --title "$1" --getopenfilename "$2" "$3" 2>/dev/null; else zenity --file-selection --title="$1" --filename="$2/" --file-filter="$4" 2>/dev/null; fi',
            "mpv-open-file",
            Translation.tr("Open Video or Media"),
            home,
            "Video & Media (*.mp4 *.mkv *.webm *.mov *.avi *.m4v *.flv *.ts *.ogv *.mp3 *.flac *.opus *.m4a *.wav)",
            "Video & Media | *.mp4 *.mkv *.webm *.mov *.avi *.m4v *.flv *.ts *.ogv *.mp3 *.flac *.opus *.m4a *.wav"
        ]);
    }

    function openSubtitleDialog() {
        if (filePickerProc.running || !root.running) return;
        const home = Quickshell.env("HOME") || "/";
        filePickerProc.mode = "subtitle";
        filePickerProc.exec([
            "bash", "-c",
            'if command -v kdialog >/dev/null 2>&1; then kdialog --title "$1" --getopenfilename "$2" "$3" 2>/dev/null; else zenity --file-selection --title="$1" --filename="$2/" --file-filter="$4" 2>/dev/null; fi',
            "mpv-open-sub",
            Translation.tr("Load Subtitle File"),
            home,
            "Subtitles (*.srt *.ass *.ssa *.vtt *.sub)",
            "Subtitles | *.srt *.ass *.ssa *.vtt *.sub"
        ]);
    }

    function isSubtitleFile(path) {
        return /\.(srt|ass|ssa|vtt|sub)$/i.test(String(path ?? "").trim());
    }

    function formatTime(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        const hrs = Math.floor(s / 3600);
        const mins = Math.floor((s % 3600) / 60);
        const secs = s % 60;
        const pad = n => (n < 10 ? "0" + n : String(n));
        return hrs > 0 ? `${hrs}:${pad(mins)}:${pad(secs)}` : `${pad(mins)}:${pad(secs)}`;
    }

    // ---- Reactive visibility & Hyprland window-map sync ----
    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            root._syncWindowVisibility();
        }
    }

    Connections {
        target: HyprlandData
        function onWindowListChanged() {
            if (!root.running || !root.hasMedia) return;
            const list = HyprlandData.windowList ?? [];
            const found = list.some(w => String(w?.class ?? "") === root.windowClass);
            if (found) {
                const justMapped = !root._windowMapped;
                root._windowMapped = true;
                if (root.hasActiveWindow && justMapped) {
                    root._applyGeometry(true);
                    root._applyOpacity(true);
                    retrySnapTimer1.restart();
                }
            } else {
                root._windowMapped = false;
            }
        }
    }

    onWindowOpacityChanged: {
        if (root.hasActiveWindow) root._applyOpacity(false);
    }

    // ---- Timers (zero active timers while idle) ----
    Timer {
        id: geomThrottleTimer
        interval: 30
        repeat: false
        onTriggered: root._applyGeometry(false)
    }

    Timer {
        id: geomSettleTimer
        interval: 90
        repeat: false
        onTriggered: root._applyGeometry(true)
    }

    Timer {
        id: restorePinTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (!root.hasActiveWindow || root._windowHidden) return;
            root._dispatchHypr(`hl.dsp.window.pin({ action = "pin", window = "${root.windowSelector}" })`);
            root._applyGeometry(true);
            root._applyOpacity(true);
            retrySnapTimer1.restart();
        }
    }

    Timer {
        id: retrySnapTimer1
        interval: 150
        repeat: false
        onTriggered: {
            root._applyGeometry(true);
            root._applyOpacity(true);
        }
    }

    Timer {
        id: retrySnapTimer2
        interval: 400
        repeat: false
        onTriggered: {
            root._applyGeometry(true);
            root._applyOpacity(true);
        }
    }

    Timer {
        id: forceKillTimer
        interval: 800
        repeat: false
        onTriggered: {
            if (mpvProc.running) {
                mpvProc.running = false;
            }
            root._dispatchHypr(`hl.dsp.window.close({ window = "${root.windowSelector}" })`);
        }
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
                    root.available = data.installed === true;
                    root.binaryPath = String(data.binary ?? "");
                    root.socketPath = String(data.socket ?? "");
                } catch (e) {
                    root.checked = true;
                    root.available = false;
                    root.binaryPath = "";
                    root.socketPath = "";
                }
            }
        }
    }

    Process {
        id: filePickerProc
        property string mode: "media"
        stdout: StdioCollector {
            id: pickerOut
            onStreamFinished: {
                const picked = String(pickerOut.text ?? "").trim();
                if (picked.length === 0) return;
                if (filePickerProc.mode === "subtitle") {
                    root.addSubtitleFile(picked);
                } else {
                    root.loadMedia(picked);
                }
            }
        }
    }

    Process {
        id: mpvProc
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                const raw = String(line ?? "").trim();
                if (raw.length === 0) return;
                try {
                    const ev = JSON.parse(raw);
                    switch (ev.type) {
                    case "ready":
                        root.socketPath = String(ev.socket ?? root.socketPath);
                        root._windowReady = true;
                        root._flushPendingCommands();
                        root._syncWindowVisibility();
                        break;
                    case "state": {
                        const prevHadVideo = root.videoWidth > 0 && root.videoHeight > 0;
                        if (ev.pause !== undefined) root.paused = Boolean(ev.pause);
                        if (ev.time_pos !== undefined) root.timePos = Number(ev.time_pos) || 0;
                        if (ev.duration !== undefined) root.duration = Number(ev.duration) || 0;
                        if (ev.speed !== undefined) root.speed = Number(ev.speed) || 1.0;
                        if (ev.volume !== undefined) root.volume = Number(ev.volume) || 0;
                        if (ev.mute !== undefined) root.muted = Boolean(ev.mute);
                        if (ev.loop_file !== undefined) root.loopFile = String(ev.loop_file) === "inf" ? "inf" : "no";
                        if (ev.ab_loop_a !== undefined) root.abLoopA = ev.ab_loop_a === null ? null : Number(ev.ab_loop_a);
                        if (ev.ab_loop_b !== undefined) root.abLoopB = ev.ab_loop_b === null ? null : Number(ev.ab_loop_b);
                        if (ev.media_title !== undefined) root.mediaTitle = String(ev.media_title ?? "");
                        if (ev.path !== undefined) root.mediaPath = String(ev.path ?? root.mediaPath);
                        if (ev.eof_reached !== undefined) root.eofReached = Boolean(ev.eof_reached);
                        if (ev.video_width !== undefined) root.videoWidth = Number(ev.video_width) || 0;
                        if (ev.video_height !== undefined) root.videoHeight = Number(ev.video_height) || 0;
                        if (ev.aid !== undefined) root.aid = ev.aid;
                        if (ev.sid !== undefined) root.sid = ev.sid;
                        if (ev.sub_visibility !== undefined) root.subVisibility = Boolean(ev.sub_visibility);
                        if (ev.sub_delay !== undefined) root.subDelay = Number(ev.sub_delay) || 0.0;
                        if (Array.isArray(ev.audio_tracks)) root.audioTracks = ev.audio_tracks;
                        if (Array.isArray(ev.sub_tracks)) root.subTracks = ev.sub_tracks;
                        if (ev.hwdec !== undefined) root.hwdec = String(ev.hwdec ?? "auto-safe");
                        if (ev.deinterlace !== undefined) root.deinterlace = Boolean(ev.deinterlace);
                        if (ev.video_rotate !== undefined) root.videoRotate = Number(ev.video_rotate) || 0;
                        if (ev.hflip !== undefined) root.hflip = Boolean(ev.hflip);
                        if (ev.fit_mode !== undefined) root.fitMode = String(ev.fit_mode ?? "fit");
                        if (ev.video_zoom !== undefined) root.videoZoom = Number(ev.video_zoom) || 0.0;
                        if (!prevHadVideo && root.videoWidth > 0 && root.videoHeight > 0 && root.hasActiveWindow) {
                            root._applyGeometry(true);
                            root._applyOpacity(true);
                            retrySnapTimer1.restart();
                        }
                        break;
                    }
                    case "error":
                        root.errorMessage = String(ev.message ?? Translation.tr("mpv overlay error"));
                        break;
                    case "exited":
                        break;
                    }
                } catch (e) {
                    // ignore malformed event
                }
            }
        }
        stderr: StdioCollector {
            id: mpvErr
        }
        onExited: (exitCode, exitStatus) => {
            void exitStatus;
            forceKillTimer.stop();
            geomThrottleTimer.stop();
            geomSettleTimer.stop();
            restorePinTimer.stop();
            retrySnapTimer1.stop();
            retrySnapTimer2.stop();
            const wasIntentional = root._stoppingIntentionally;
            const pendingUrl = root._pendingReloadUrl;
            root._stoppingIntentionally = false;
            root._pendingReloadUrl = "";
            root._resetPlaybackState();
            if (pendingUrl.length > 0 && root.widgetOpen) {
                Qt.callLater(() => root.loadMedia(pendingUrl));
                return;
            }
            if (!wasIntentional && exitCode !== 0 && root.errorMessage.length === 0) {
                const detail = String(mpvErr.text ?? "").trim();
                root.errorMessage = detail.length > 0
                    ? detail.split("\n").slice(-1)[0]
                    : Translation.tr("mpv exited (%1)").arg(exitCode);
            }
        }
    }
}
