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
 *   overlay widget's unscaled viewport rect so closing `Super + G` leaves ONLY the video.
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
    readonly property bool widgetInOpenList: Persistent.states.overlay.open.includes("videoPlayer")
    readonly property bool filePickerOpen: filePickerProc.running
    property bool widgetOpen: false
    property bool widgetPinned: false
    property bool textInputActive: false
    property bool hasMedia: false
    property bool _windowReady: false
    property bool _windowMapped: false
    property bool _windowHidden: false
    property bool _stoppingIntentionally: false
    property string _pendingReloadUrl: ""
    property var _pendingCommands: []

    // Brief OSD toast (shown inside VideoPlayerContent ONLY while GlobalStates.overlayOpen is true)
    property string osdText: ""

    // Tracked viewport geometry (unscaled local to Overlay window + global compositor coords)
    property var viewportRect: ({ x: 0, y: 0, globalX: 0, globalY: 0, width: 640, height: 360, valid: false })
    property real _lastAppliedX: -99999
    property real _lastAppliedY: -99999
    property real _lastAppliedW: -1
    property real _lastAppliedH: -1
    property real _lastAppliedOpacity: -1

    // Live mpv state
    readonly property bool running: mpvProc.running
    readonly property bool shouldShowWindow: running && hasMedia && widgetInOpenList && (GlobalStates.overlayOpen || widgetPinned)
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
    property real videoScaleX: 1.0
    property real videoScaleY: 1.0
    property real videoPanX: 0.0
    property real videoPanY: 0.0
    property int contrast: 0
    property int brightness: 0
    property int gamma: 0
    property int saturation: 0
    property string errorMessage: ""

    readonly property real windowOpacity: {
        const raw = Number(Persistent.states.overlay.videoPlayer?.opacity ?? 1.0);
        return Math.max(0.3, Math.min(1.0, isFinite(raw) ? raw : 1.0));
    }

    signal mediaLoadRequested(bool firstLoad)
    signal requestResize(real width, real height)

    function showOsd(msg) {
        if (!GlobalStates.overlayOpen) return;
        root.osdText = String(msg ?? "");
        if (root.osdText.length > 0) {
            osdTimer.restart();
        } else {
            osdTimer.stop();
        }
    }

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
            root.textInputActive = false;
            root.stop();
        }
    }

    function setWidgetPinned(isPinned) {
        const next = !!isPinned;
        if (root.widgetPinned === next) return;
        root.widgetPinned = next;
        if (root.running && root._windowReady && !root._windowHidden) {
            root._setHyprPinned(next);
        }
        root._syncWindowVisibility();
    }

    function updateViewportRect(localX, localY, globalX, globalY, width, height) {
        const w = Math.max(32, Math.round(Number(width) || 0));
        const h = Math.max(24, Math.round(Number(height) || 0));
        const lx = Math.round(Number(localX) || 0);
        const ly = Math.round(Number(localY) || 0);
        const gx = Math.round(Number(globalX) || 0);
        const gy = Math.round(Number(globalY) || 0);
        const prev = root.viewportRect;
        if (prev.valid && prev.x === lx && prev.y === ly && prev.globalX === gx && prev.globalY === gy
            && prev.width === w && prev.height === h) {
            return;
        }
        root.viewportRect = { x: lx, y: ly, globalX: gx, globalY: gy, width: w, height: h, valid: w >= 32 && h >= 24 };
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

    function _activeWorkspaceId() {
        return Number(Hyprland.focusedMonitor?.activeWorkspace?.id ?? HyprlandData.activeWorkspace?.id ?? 1) || 1;
    }

    function _findHyprWindow() {
        const list = HyprlandData.windowList ?? [];
        for (let i = 0; i < list.length; i++) {
            if (String(list[i]?.class ?? "") === root.windowClass) return list[i];
        }
        return null;
    }

    // Hyprland 0.57.2's hl.dsp.window.pin is a pure TOGGLE (ignores action="pin"/"unpin").
    // Inspect live HyprlandData.windowList and only toggle when actual state differs from wantPinned.
    function _setHyprPinned(wantPinned) {
        const target = !!wantPinned;
        if (pinToggleCooldownTimer.running) return false;
        const win = root._findHyprWindow();
        if (!win) {
            HyprlandData.updateWindowList();
            return false;
        }
        if (Boolean(win.pinned) === target) return false;
        pinToggleCooldownTimer.restart();
        root._dispatchHypr(`hl.dsp.window.pin({ window = "${root.windowSelector}" })`);
        HyprlandData.updateWindowList();
        return true;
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
        restoreMoveTimer.stop();
        restorePinTimer.stop();
        retrySnapTimer1.stop();
        retrySnapTimer2.stop();
        hideMoveTimer.stop();
        hideVerifyTimer.stop();
        if (!root._windowReady) return;
        root._windowHidden = true;
        root.setPaused(true);
        const toggled = root._setHyprPinned(false);
        if (toggled) {
            hideMoveTimer.restart();
        } else {
            root._dispatchHypr(`hl.dsp.window.move({ workspace = "${root.hiddenWorkspace}", follow = false, window = "${root.windowSelector}" })`);
            HyprlandData.updateWindowList();
        }
        hideVerifyTimer.restart();
    }

    function _restoreWindow() {
        if (!root._windowReady) return;
        hideMoveTimer.stop();
        hideVerifyTimer.stop();
        restoreMoveTimer.stop();
        restorePinTimer.stop();
        if (root._windowHidden) {
            // Delay slightly when restoring on Super+G reopen so HyprlandFocusGrab settles first
            if (GlobalStates.overlayOpen) {
                restoreMoveTimer.restart();
            } else {
                root._executeRestoreMove();
            }
            return;
        }
        root._setHyprPinned(root.widgetPinned);
        if (!root.widgetPinned && GlobalStates.overlayOpen) {
            const win = root._findHyprWindow();
            const wsId = root._activeWorkspaceId();
            if (win && !win.pinned && Number(win?.workspace?.id ?? 0) !== wsId) {
                root._dispatchHypr(`hl.dsp.window.move({ workspace = ${wsId}, follow = false, window = "${root.windowSelector}" })`);
                HyprlandData.updateWindowList();
            }
        }
        root._applyGeometry(true);
        root._applyOpacity(true);
        retrySnapTimer1.restart();
        retrySnapTimer2.restart();
    }

    function _executeRestoreMove() {
        const wantVisible = root.running && root.hasMedia && root.widgetInOpenList && (GlobalStates.overlayOpen || root.widgetPinned);
        if (!wantVisible || !root._windowHidden) return;
        root._windowHidden = false;
        const wsId = root._activeWorkspaceId();
        root._dispatchHypr(`hl.dsp.window.move({ workspace = ${wsId}, follow = false, window = "${root.windowSelector}" })`);
        HyprlandData.updateWindowList();
        restorePinTimer.restart();
    }

    function _syncWindowVisibility() {
        if (!root.running || !root._windowReady) return;
        // Compute desired visibility live (never rely on stale declarative shouldShowWindow during signal dispatch)
        const wantVisible = root.running && root.hasMedia && root.widgetInOpenList && (GlobalStates.overlayOpen || root.widgetPinned);
        if (wantVisible) {
            root._restoreWindow();
        } else if (root.widgetInOpenList) {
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
        root.videoScaleX = 1.0;
        root.videoScaleY = 1.0;
        root.videoPanX = 0.0;
        root.videoPanY = 0.0;
        root.contrast = 0;
        root.brightness = 0;
        root.gamma = 0;
        root.saturation = 0;
        root.osdText = "";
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
                // keep fallback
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
        const firstLoad = !root.hasMedia;
        if (mpvProc.running && root._stoppingIntentionally) {
            root._pendingReloadUrl = clean;
            root.errorMessage = "";
            root.hasMedia = true;
            root.mediaPath = clean;
            root.mediaLoadRequested(firstLoad);
            return;
        }

        root._pendingReloadUrl = "";
        root.errorMessage = "";
        root.hasMedia = true;
        root.mediaPath = clean;
        root.mediaLoadRequested(firstLoad);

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
        hideMoveTimer.stop();
        hideVerifyTimer.stop();
        pinToggleCooldownTimer.stop();
        restoreMoveTimer.stop();
        restorePinTimer.stop();
        retrySnapTimer1.stop();
        retrySnapTimer2.stop();
        forceKillTimer.stop();
        seekSuppressTimer.stop();
        osdTimer.stop();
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
        root.showOsd(root.paused ? Translation.tr("Play") : Translation.tr("Paused"));
    }

    function setPaused(val) {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "set_pause", value: !!val });
    }

    function seekAbsolute(sec) {
        if (!root.running || !root.hasMedia) return;
        const maxDur = root.duration > 0 ? root.duration : Math.max(0, Number(sec) || 0);
        const target = Math.max(0, Math.min(maxDur, Number(sec) || 0));
        root.timePos = target;
        seekSuppressTimer.restart();
        root._sendCommand({ cmd: "seek", value: target, mode: "absolute" });
    }

    function seekRelative(delta) {
        if (!root.running || !root.hasMedia) return;
        const d = Number(delta) || 0;
        root._sendCommand({ cmd: "seek", value: d, mode: "relative" });
        root.showOsd(`${d >= 0 ? "+" : ""}${d}s`);
    }

    function frameStep() {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "frame_step" });
        root.showOsd(Translation.tr("Frame +1"));
    }

    function frameBackStep() {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "frame_back_step" });
        root.showOsd(Translation.tr("Frame -1"));
    }

    function setSpeed(s) {
        const clamped = Math.max(0.25, Math.min(4.0, Math.round((Number(s) || 1.0) * 100) / 100));
        root.speed = clamped;
        if (root.running) root._sendCommand({ cmd: "set_speed", value: clamped });
        root.showOsd(Translation.tr("Speed: %1×").arg(clamped.toFixed(2).replace(/0$/, "")));
    }

    function toggleLoop() {
        const next = root.loopFile === "inf" ? "no" : "inf";
        root.loopFile = next;
        if (root.running) root._sendCommand({ cmd: "set_loop", value: next });
        root.showOsd(next === "inf" ? Translation.tr("Loop File: On") : Translation.tr("Loop File: Off"));
    }

    function cycleAbLoop() {
        if (!root.running || !root.hasMedia) return;
        root._sendCommand({ cmd: "ab_loop" });
        if (root.abLoopA === null) root.showOsd(Translation.tr("A-B Loop: A set"));
        else if (root.abLoopB === null) root.showOsd(Translation.tr("A-B Loop: A-B active"));
        else root.showOsd(Translation.tr("A-B Loop: Cleared"));
    }

    function clearAbLoop() {
        if (!root.running) return;
        root._sendCommand({ cmd: "clear_ab_loop" });
        root.showOsd(Translation.tr("A-B Loop: Cleared"));
    }

    function setVolume(v) {
        const clamped = Math.max(0, Math.min(150, Math.round(Number(v) || 0)));
        root.volume = clamped;
        if (root.running) root._sendCommand({ cmd: "set_volume", value: clamped });
        root.showOsd(Translation.tr("Volume: %1%").arg(clamped));
    }

    function toggleMute() {
        if (!root.running) {
            root.muted = !root.muted;
            return;
        }
        root._sendCommand({ cmd: "toggle_mute" });
        root.showOsd(root.muted ? Translation.tr("Unmuted") : Translation.tr("Muted"));
    }

    function setFitMode(mode) {
        const clean = String(mode ?? "fit");
        root.fitMode = clean;
        if (root.running) root._sendCommand({ cmd: "set_fit_mode", mode: clean });
        root.showOsd(Translation.tr("Fit: %1").arg(clean));
    }

    function setZoom(z) {
        const raw = Number(z);
        const clamped = Math.max(-3.0, Math.min(4.0, isFinite(raw) ? raw : 0.0));
        let rounded = Math.round(clamped * 1000) / 1000;
        if (Math.abs(rounded) < 0.0005) rounded = 0.0;
        root.videoZoom = rounded;
        if (root.running) root._sendCommand({ cmd: "set_zoom", value: rounded });
        root.showOsd(Translation.tr("Zoom: %1").arg((rounded > 0 ? "+" : "") + rounded.toFixed(2)));
    }

    function resetZoom() {
        root.videoZoom = 0.0;
        if (root.running) root._sendCommand({ cmd: "reset_zoom" });
        root.showOsd(Translation.tr("Zoom: 0.00"));
    }

    function setScaleX(v) {
        const raw = Number(v);
        const clamped = Math.max(0.25, Math.min(4.0, isFinite(raw) ? raw : 1.0));
        const rounded = Math.round(clamped * 1000) / 1000;
        root.videoScaleX = rounded;
        if (root.running) root._sendCommand({ cmd: "set_scale_x", value: rounded });
        root.showOsd(Translation.tr("Scale X: %1×").arg(rounded.toFixed(2)));
    }

    function setScaleY(v) {
        const raw = Number(v);
        const clamped = Math.max(0.25, Math.min(4.0, isFinite(raw) ? raw : 1.0));
        const rounded = Math.round(clamped * 1000) / 1000;
        root.videoScaleY = rounded;
        if (root.running) root._sendCommand({ cmd: "set_scale_y", value: rounded });
        root.showOsd(Translation.tr("Scale Y: %1×").arg(rounded.toFixed(2)));
    }

    function resetScaleX() {
        root.setScaleX(1.0);
    }

    function resetScaleY() {
        root.setScaleY(1.0);
    }

    function resetScale() {
        root.videoScaleX = 1.0;
        root.videoScaleY = 1.0;
        if (root.running) root._sendCommand({ cmd: "reset_scale" });
        root.showOsd(Translation.tr("Scale: 1.00×"));
    }

    function setPanX(v) {
        const raw = Number(v);
        const clamped = Math.max(-1.0, Math.min(1.0, isFinite(raw) ? raw : 0.0));
        let rounded = Math.round(clamped * 1000) / 1000;
        if (Math.abs(rounded) < 0.0005) rounded = 0.0;
        root.videoPanX = rounded;
        if (root.running) root._sendCommand({ cmd: "set_pan_x", value: rounded });
        root.showOsd(Translation.tr("Pan X: %1").arg((rounded > 0 ? "+" : "") + rounded.toFixed(2)));
    }

    function setPanY(v) {
        const raw = Number(v);
        const clamped = Math.max(-1.0, Math.min(1.0, isFinite(raw) ? raw : 0.0));
        let rounded = Math.round(clamped * 1000) / 1000;
        if (Math.abs(rounded) < 0.0005) rounded = 0.0;
        root.videoPanY = rounded;
        if (root.running) root._sendCommand({ cmd: "set_pan_y", value: rounded });
        root.showOsd(Translation.tr("Pan Y: %1").arg((rounded > 0 ? "+" : "") + rounded.toFixed(2)));
    }

    function resetPan() {
        root.videoPanX = 0.0;
        root.videoPanY = 0.0;
        if (root.running) root._sendCommand({ cmd: "reset_pan" });
        root.showOsd(Translation.tr("Pan: 0.00, 0.00"));
    }

    function resetView() {
        root.videoZoom = 0.0;
        root.videoScaleX = 1.0;
        root.videoScaleY = 1.0;
        root.videoPanX = 0.0;
        root.videoPanY = 0.0;
        if (root.running) root._sendCommand({ cmd: "reset_view" });
        root.showOsd(Translation.tr("View reset (Zoom 0 / Scale 1× / Pan 0)"));
    }

    function setContrast(v) {
        const clamped = Math.max(-100, Math.min(100, Math.round(Number(v) || 0)));
        root.contrast = clamped;
        if (root.running) root._sendCommand({ cmd: "set_contrast", value: clamped });
        root.showOsd(Translation.tr("Contrast: %1").arg((clamped > 0 ? "+" : "") + clamped));
    }

    function setBrightness(v) {
        const clamped = Math.max(-100, Math.min(100, Math.round(Number(v) || 0)));
        root.brightness = clamped;
        if (root.running) root._sendCommand({ cmd: "set_brightness", value: clamped });
        root.showOsd(Translation.tr("Brightness: %1").arg((clamped > 0 ? "+" : "") + clamped));
    }

    function setGamma(v) {
        const clamped = Math.max(-100, Math.min(100, Math.round(Number(v) || 0)));
        root.gamma = clamped;
        if (root.running) root._sendCommand({ cmd: "set_gamma", value: clamped });
        root.showOsd(Translation.tr("Gamma: %1").arg((clamped > 0 ? "+" : "") + clamped));
    }

    function setSaturation(v) {
        const clamped = Math.max(-100, Math.min(100, Math.round(Number(v) || 0)));
        root.saturation = clamped;
        if (root.running) root._sendCommand({ cmd: "set_saturation", value: clamped });
        root.showOsd(Translation.tr("Saturation: %1").arg((clamped > 0 ? "+" : "") + clamped));
    }

    function resetEq() {
        root.contrast = 0;
        root.brightness = 0;
        root.gamma = 0;
        root.saturation = 0;
        if (root.running) root._sendCommand({ cmd: "reset_eq" });
        root.showOsd(Translation.tr("Picture EQ reset"));
    }

    function cycleRotate() {
        const next = (root.videoRotate + 90) % 360;
        root.videoRotate = next;
        if (root.running) root._sendCommand({ cmd: "set_rotate", value: next });
        root.showOsd(Translation.tr("Rotate: %1°").arg(next));
    }

    function toggleHflip() {
        const next = !root.hflip;
        root.hflip = next;
        if (root.running) root._sendCommand({ cmd: "set_hflip", value: next });
        root.showOsd(next ? Translation.tr("H-Flip: On") : Translation.tr("H-Flip: Off"));
    }

    function toggleHwdec() {
        const next = root.hwdec === "no" ? "auto-safe" : "no";
        root.hwdec = next;
        if (root.running) root._sendCommand({ cmd: "set_hwdec", value: next });
        root.showOsd(next === "no" ? Translation.tr("HWDec: Off") : Translation.tr("HWDec: Auto"));
    }

    function toggleDeinterlace() {
        const next = !root.deinterlace;
        root.deinterlace = next;
        if (root.running) root._sendCommand({ cmd: "set_deinterlace", value: next });
        root.showOsd(next ? Translation.tr("Deinterlace: On") : Translation.tr("Deinterlace: Off"));
    }

    function setAudioTrack(id) {
        if (!root.running) return;
        root._sendCommand({ cmd: "set_track", kind: "audio", id: id });
        root.showOsd(id === "no" ? Translation.tr("Audio: Off") : Translation.tr("Audio track #%1").arg(id));
    }

    function cycleAudioTrack() {
        const tracks = root.audioTracks;
        if (!Array.isArray(tracks) || tracks.length === 0) return;
        const ids = tracks.map(t => Number(t.id));
        const cur = Number(root.aid);
        const idx = ids.indexOf(cur);
        const nextId = idx >= 0 && idx + 1 < ids.length ? ids[idx + 1] : (String(root.aid) === "no" ? ids[0] : "no");
        root.setAudioTrack(nextId);
    }

    function setSubTrack(id) {
        if (!root.running) return;
        root._sendCommand({ cmd: "set_track", kind: "sub", id: id });
        root.showOsd(id === "no" ? Translation.tr("Subtitles: Off") : Translation.tr("Subtitle track #%1").arg(id));
    }

    function cycleSubTrack(reverse = false) {
        const tracks = root.subTracks;
        if (!Array.isArray(tracks) || tracks.length === 0) return;
        const ids = ["no"].concat(tracks.map(t => Number(t.id)));
        const curVal = (String(root.sid) === "no" || root.sid === false) ? "no" : Number(root.sid);
        let idx = ids.indexOf(curVal);
        if (idx < 0) idx = 0;
        const nextIdx = (idx + (reverse ? -1 : 1) + ids.length) % ids.length;
        root.setSubTrack(ids[nextIdx]);
    }

    function toggleSubVisibility() {
        const next = !root.subVisibility;
        root.subVisibility = next;
        if (root.running) root._sendCommand({ cmd: "set_sub_visibility", value: next });
        root.showOsd(next ? Translation.tr("Subtitles: Visible") : Translation.tr("Subtitles: Hidden"));
    }

    function adjustSubDelay(delta) {
        const next = Math.max(-30.0, Math.min(30.0, Math.round((root.subDelay + (Number(delta) || 0)) * 100) / 100));
        root.subDelay = Math.abs(next) < 0.005 ? 0.0 : next;
        if (root.running) root._sendCommand({ cmd: "set_sub_delay", value: root.subDelay });
        root.showOsd(Translation.tr("Sub delay: %1s").arg((root.subDelay >= 0 ? "+" : "") + root.subDelay.toFixed(1)));
    }

    function addSubtitleFile(path) {
        const clean = root._normalizeInputUrl(path);
        if (clean.length === 0 || !root.running) return;
        root._sendCommand({ cmd: "sub_add", path: clean });
        root.showOsd(Translation.tr("Loaded external subtitle"));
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
        const targetW = Math.max(48, Math.min(1280, Math.round(root.viewportRect.width || 640)));
        let targetH = Math.round(targetW / aspect);
        if (targetH < 36) {
            targetH = 36;
        } else if (targetH > 720) {
            targetH = 720;
        }
        const finalW = Math.max(48, Math.min(1280, Math.round(targetH * aspect)));
        root.requestResize(finalW, targetH);
    }

    function applySizePreset(w, h) {
        root.requestResize(Math.round(w), Math.round(h));
    }

    // ---- Native mpv keyboard shortcuts (active ONLY while Super+G open & !textInputActive) ----
    function handleKeyPress(event) {
        if (!GlobalStates.overlayOpen || !root.running || !root.hasMedia || root.textInputActive) return false;
        const key = event.key;
        const mods = event.modifiers;
        const vk = Number(event.nativeVirtualKey ?? 0);
        const sc = Number(event.nativeScanCode ?? 0);
        const isKeypad = (mods & Qt.KeypadModifier) !== 0
            || (vk >= 0xff80 && vk <= 0xffbd)
            || (sc >= 79 && sc <= 91);
        const isAlt = (mods & Qt.AltModifier) !== 0;
        const isShift = (mods & Qt.ShiftModifier) !== 0;
        const isCtrl = (mods & Qt.ControlModifier) !== 0;

        // Numpad shortcuts (isolated completely — NEVER fall through into top-row 1–8 EQ or seek!)
        if (isKeypad) {
            // Ctrl + Numpad 2/8/4/6 -> Pan Y / Pan X
            if (isCtrl) {
                if (key === Qt.Key_4 || key === Qt.Key_Left) { root.setPanX(root.videoPanX - 0.05); return true; }
                if (key === Qt.Key_6 || key === Qt.Key_Right) { root.setPanX(root.videoPanX + 0.05); return true; }
                if (key === Qt.Key_8 || key === Qt.Key_Up) { root.setPanY(root.videoPanY - 0.05); return true; }
                if (key === Qt.Key_2 || key === Qt.Key_Down) { root.setPanY(root.videoPanY + 0.05); return true; }
                if (key === Qt.Key_5 || key === Qt.Key_Clear) { root.resetPan(); return true; }
                return true;
            }
            // Standard MPC/mpv numpad scale & zoom (works with NumLock ON and OFF):
            // 2/8 = video-scale-y, 4/6 = video-scale-x, 1/9/+/- = video-zoom, 0 = zoom 0, 5 = reset view
            if (key === Qt.Key_2 || key === Qt.Key_Down) { root.setScaleY(root.videoScaleY - 0.05); return true; }
            if (key === Qt.Key_8 || key === Qt.Key_Up) { root.setScaleY(root.videoScaleY + 0.05); return true; }
            if (key === Qt.Key_4 || key === Qt.Key_Left) { root.setScaleX(root.videoScaleX - 0.05); return true; }
            if (key === Qt.Key_6 || key === Qt.Key_Right) { root.setScaleX(root.videoScaleX + 0.05); return true; }
            if (key === Qt.Key_9 || key === Qt.Key_PageUp || key === Qt.Key_Plus) { root.setZoom(root.videoZoom + 0.1); return true; }
            if (key === Qt.Key_1 || key === Qt.Key_End || key === Qt.Key_Minus) { root.setZoom(root.videoZoom - 0.1); return true; }
            if (key === Qt.Key_5 || key === Qt.Key_Clear) { root.resetView(); return true; }
            if (key === Qt.Key_0 || key === Qt.Key_Insert) { root.resetZoom(); return true; }
            // Consume any other numpad key (e.g. KP_3, KP_7, KP_Decimal) so it NEVER triggers EQ 1–8
            return true;
        }

        if (isCtrl) return false;

        // Alt+ shortcuts for non-numpad keyboards (Zoom, Scale X/Y with Shift, Pan, Reset View)
        if (isAlt) {
            if (key === Qt.Key_Plus || key === Qt.Key_Equal) { root.setZoom(root.videoZoom + 0.1); return true; }
            if (key === Qt.Key_Minus) { root.setZoom(root.videoZoom - 0.1); return true; }
            if (key === Qt.Key_0) { root.resetZoom(); return true; }
            if (key === Qt.Key_Backspace) { root.resetView(); return true; }
            if (isShift) {
                if (key === Qt.Key_Left) { root.setScaleX(root.videoScaleX - 0.05); return true; }
                if (key === Qt.Key_Right) { root.setScaleX(root.videoScaleX + 0.05); return true; }
                if (key === Qt.Key_Up) { root.setScaleY(root.videoScaleY + 0.05); return true; }
                if (key === Qt.Key_Down) { root.setScaleY(root.videoScaleY - 0.05); return true; }
            } else {
                if (key === Qt.Key_Left) { root.setPanX(root.videoPanX - 0.05); return true; }
                if (key === Qt.Key_Right) { root.setPanX(root.videoPanX + 0.05); return true; }
                if (key === Qt.Key_Up) { root.setPanY(root.videoPanY - 0.05); return true; }
                if (key === Qt.Key_Down) { root.setPanY(root.videoPanY + 0.05); return true; }
            }
            return false;
        }

        // Top-row Picture EQ 1–8 & Volume 9/0, / * (strictly non-keypad)
        switch (key) {
        case Qt.Key_1: root.setContrast(root.contrast - 5); return true;
        case Qt.Key_2: root.setContrast(root.contrast + 5); return true;
        case Qt.Key_3: root.setBrightness(root.brightness - 5); return true;
        case Qt.Key_4: root.setBrightness(root.brightness + 5); return true;
        case Qt.Key_5: root.setGamma(root.gamma - 5); return true;
        case Qt.Key_6: root.setGamma(root.gamma + 5); return true;
        case Qt.Key_7: root.setSaturation(root.saturation - 5); return true;
        case Qt.Key_8: root.setSaturation(root.saturation + 5); return true;
        case Qt.Key_9:
        case Qt.Key_Slash: root.setVolume(root.volume - 5); return true;
        case Qt.Key_0:
        case Qt.Key_Asterisk: root.setVolume(root.volume + 5); return true;
        case Qt.Key_M: root.toggleMute(); return true;
        case Qt.Key_Space:
        case Qt.Key_P: root.togglePause(); return true;
        case Qt.Key_Left: root.seekRelative(isShift ? -1 : -5); return true;
        case Qt.Key_Right: root.seekRelative(isShift ? 1 : 5); return true;
        case Qt.Key_Up: root.seekRelative(60); return true;
        case Qt.Key_Down: root.seekRelative(-60); return true;
        case Qt.Key_Comma: root.frameBackStep(); return true;
        case Qt.Key_Period: root.frameStep(); return true;
        case Qt.Key_BracketLeft: root.setSpeed(root.speed - 0.1); return true;
        case Qt.Key_BracketRight: root.setSpeed(root.speed + 0.1); return true;
        case Qt.Key_BraceLeft: root.setSpeed(root.speed / 2.0); return true;
        case Qt.Key_BraceRight: root.setSpeed(root.speed * 2.0); return true;
        case Qt.Key_Backspace: root.setSpeed(1.0); return true;
        case Qt.Key_L:
            if (isShift) root.toggleLoop();
            else root.cycleAbLoop();
            return true;
        case Qt.Key_NumberSign: root.cycleAudioTrack(); return true;
        case Qt.Key_J: root.cycleSubTrack(isShift); return true;
        case Qt.Key_V: root.toggleSubVisibility(); return true;
        case Qt.Key_Z: root.adjustSubDelay(-0.1); return true;
        case Qt.Key_X: root.adjustSubDelay(0.1); return true;
        case Qt.Key_D: root.toggleDeinterlace(); return true;
        default: return false;
        }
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

    // ---- Reactive lifecycle & Hyprland window-map sync ----
    onShouldShowWindowChanged: {
        root._syncWindowVisibility();
    }

    onWidgetInOpenListChanged: {
        if (!root.widgetInOpenList && (root.running || root.hasMedia)) {
            root.stop();
        }
    }

    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            if (!GlobalStates.overlayOpen) {
                root.osdText = "";
                osdTimer.stop();
            }
            root._syncWindowVisibility();
        }
    }

    Connections {
        target: HyprlandData
        function onWindowListChanged() {
            if (!root.running || !root.hasMedia) return;
            const win = root._findHyprWindow();
            if (win) {
                const justMapped = !root._windowMapped;
                root._windowMapped = true;
                if (root._windowHidden) {
                    if (win.pinned) {
                        if (root._setHyprPinned(false)) {
                            hideMoveTimer.restart();
                        }
                        return;
                    }
                    const wsName = String(win?.workspace?.name ?? "");
                    if (wsName !== root.hiddenWorkspace) {
                        root._dispatchHypr(`hl.dsp.window.move({ workspace = "${root.hiddenWorkspace}", follow = false, window = "${root.windowSelector}" })`);
                    }
                    return;
                }
                if (root.hasActiveWindow) {
                    if (Boolean(win.pinned) !== root.widgetPinned) {
                        root._setHyprPinned(root.widgetPinned);
                    } else if (!root.widgetPinned && GlobalStates.overlayOpen) {
                        const wsId = root._activeWorkspaceId();
                        if (Number(win?.workspace?.id ?? 0) !== wsId) {
                            root._dispatchHypr(`hl.dsp.window.move({ workspace = ${wsId}, follow = false, window = "${root.windowSelector}" })`);
                        }
                    }
                    if (justMapped) {
                        root._applyGeometry(true);
                        root._applyOpacity(true);
                        retrySnapTimer1.restart();
                    }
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
        id: osdTimer
        interval: 1400
        repeat: false
        onTriggered: root.osdText = ""
    }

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
        id: pinToggleCooldownTimer
        interval: 180
        repeat: false
        onTriggered: {
            if (root.running && root._windowReady && !root._windowHidden) {
                root._setHyprPinned(root.widgetPinned);
            }
        }
    }

    Timer {
        id: hideMoveTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (!root._windowHidden || !root.running) return;
            root._dispatchHypr(`hl.dsp.window.move({ workspace = "${root.hiddenWorkspace}", follow = false, window = "${root.windowSelector}" })`);
            HyprlandData.updateWindowList();
        }
    }

    Timer {
        id: hideVerifyTimer
        interval: 260
        repeat: false
        onTriggered: {
            if (!root._windowHidden || !root.running) return;
            const win = root._findHyprWindow();
            if (win?.pinned) {
                root._setHyprPinned(false);
                hideMoveTimer.restart();
                return;
            }
            if (!win || String(win?.workspace?.name ?? "") !== root.hiddenWorkspace) {
                root._dispatchHypr(`hl.dsp.window.move({ workspace = "${root.hiddenWorkspace}", follow = false, window = "${root.windowSelector}" })`);
                HyprlandData.updateWindowList();
            }
        }
    }

    Timer {
        id: seekSuppressTimer
        interval: 350
        repeat: false
    }

    Timer {
        id: restoreMoveTimer
        interval: 140
        repeat: false
        onTriggered: root._executeRestoreMove()
    }

    Timer {
        id: restorePinTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root.hasActiveWindow || root._windowHidden) return;
            root._setHyprPinned(root.widgetPinned);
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
                        if (ev.time_pos !== undefined && !seekSuppressTimer.running) root.timePos = Number(ev.time_pos) || 0;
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
                        if (ev.video_zoom !== undefined) {
                            const z = Number(ev.video_zoom) || 0.0;
                            root.videoZoom = Math.abs(z) < 0.0005 ? 0.0 : z;
                        }
                        if (ev.video_scale_x !== undefined) root.videoScaleX = Number(ev.video_scale_x) || 1.0;
                        if (ev.video_scale_y !== undefined) root.videoScaleY = Number(ev.video_scale_y) || 1.0;
                        if (ev.video_pan_x !== undefined) {
                            const px = Number(ev.video_pan_x) || 0.0;
                            root.videoPanX = Math.abs(px) < 0.0005 ? 0.0 : px;
                        }
                        if (ev.video_pan_y !== undefined) {
                            const py = Number(ev.video_pan_y) || 0.0;
                            root.videoPanY = Math.abs(py) < 0.0005 ? 0.0 : py;
                        }
                        if (ev.contrast !== undefined) root.contrast = Math.round(Number(ev.contrast) || 0);
                        if (ev.brightness !== undefined) root.brightness = Math.round(Number(ev.brightness) || 0);
                        if (ev.gamma !== undefined) root.gamma = Math.round(Number(ev.gamma) || 0);
                        if (ev.saturation !== undefined) root.saturation = Math.round(Number(ev.saturation) || 0);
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
            hideMoveTimer.stop();
            hideVerifyTimer.stop();
            pinToggleCooldownTimer.stop();
            restoreMoveTimer.stop();
            restorePinTimer.stop();
            retrySnapTimer1.stop();
            retrySnapTimer2.stop();
            seekSuppressTimer.stop();
            osdTimer.stop();
            const wasIntentional = root._stoppingIntentionally;
            const pendingUrl = root._pendingReloadUrl;
            root._stoppingIntentionally = false;
            root._pendingReloadUrl = "";
            root._resetPlaybackState();
            if (pendingUrl.length > 0 && root.widgetInOpenList) {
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
