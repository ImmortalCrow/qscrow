pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Peel Mode (inspired by diegoMalagrida/pocket-dots):
 *   - Super + Alt + P toggles persistent Peel Mode (stays open across peels & wallpaper
 *     switches until YOU press Super + Alt + P, Esc, or Done).
 *   - Cleanly hides bar, dock, corners, frame, toasts, and desktop widgets during Peel Mode
 *     so the full 100% screen is unobstructed (no flat cuts at bar/dock edges!).
 *   - Powered by RMBG-1.4 (studio-grade full character cutouts) + MobileSAM (click any detail,
 *     scroll wheel to expand/shrink) + Live ScreencopyView stickers (Cava, terminals, videos).
 *   - Peeled stickers pop up IMMEDIATELY right on the Peel screen so you can freely drag,
 *     scroll-resize, inspect edges, or click × to discard right away!
 */
Scope {
    id: root

    property bool open: false
    property bool capturing: false
    property var targetScreen: null
    property string targetOutput: ""
    property string shotPath: ""
    property int shotCounter: 0

    property bool eyeUp: false
    property bool hasSam: false
    property bool hasRmbg: false
    property bool scanning: false
    property bool samReady: false
    property bool busyCut: false
    property bool forceLiveMode: false
    property int peeledCount: 0

    property int hotId: -1
    property bool ctrlHeld: false
    property var multiSelectIds: []

    property var _eyeQueue: []
    property var _thingsMap: ({})     // id -> thing object
    property string _prevWallpaperPath: ""
    property real _wallChangeStartedAt: 0
    property bool _wallChangeSeen: false

    ListModel {
        id: thingsModel
    }

    // Stickers peeled in this session — popped up immediately on the Peel screen for free drag/inspect/discard!
    ListModel {
        id: sessionStickers
    }

    function _runDir() {
        const xdg = Quickshell.env("XDG_RUNTIME_DIR") || "/tmp";
        return `${xdg}/qscrow-peel`;
    }

    function _stateDir() {
        return `${FileUtils.trimFileProtocol(Directories.state)}/user/peel-stickers`;
    }

    function _ensureEye() {
        if (!eyeProc.running) {
            const venvPy = `${FileUtils.trimFileProtocol(Directories.state)}/.venv/bin/python`;
            const script = `${FileUtils.trimFileProtocol(Directories.scriptPath)}/peel/peel_eye.py`;
            eyeProc.command = [
                "bash", "-c",
                'PY=python3; [ -x "$1" ] && PY="$1"; exec "$PY" -u "$2"',
                "--", venvPy, script
            ];
            eyeProc.running = true;
        }
        idleEyeTimer.stop();
    }

    function _tellEye(arr) {
        const line = JSON.stringify(arr) + "\n";
        if (root.eyeUp && eyeProc.running) {
            eyeProc.write(line);
        } else {
            root._eyeQueue.push(line);
            root._ensureEye();
        }
    }

    function openPeel() {
        if (GlobalStates.screenLocked || root.capturing) return;
        const focusedName = WM.focusedMonitor?.name ?? "";
        const scr = Quickshell.screens.find(s => s.name === focusedName) ?? Quickshell.screens[0] ?? null;
        if (!scr) return;
        root.targetScreen = scr;
        root.targetOutput = scr.name;
        root.peeledCount = 0;
        root.forceLiveMode = false;
        sessionStickers.clear();
        root._ensureEye();
        root._captureScreen();
    }

    function _captureScreen() {
        root.capturing = true;
        root.open = false;
        root.busyCut = false;
        GlobalStates.peelHideWidgets = true; // Hides bar, dock, widgets, frame, corners, toasts!
        root.hotId = -1;
        root.ctrlHeld = false;
        root.multiSelectIds = [];
        thingsModel.clear();
        root._thingsMap = ({});
        root.scanning = true;
        root.samReady = false;
        captureWaitTimer.restart();
    }

    function closePeel() {
        captureWaitTimer.stop();
        recapturePollTimer.stop();
        recaptureSettleTimer.stop();
        GlobalStates.peelHideWidgets = false;
        root.capturing = false;
        root.open = false;
        root.hotId = -1;
        root.ctrlHeld = false;
        root.multiSelectIds = [];
        root.scanning = false;
        root.busyCut = false;
        thingsModel.clear();
        sessionStickers.clear();
        root._thingsMap = ({});
        if (root.eyeUp) root._tellEye(["rest"]);
        idleEyeTimer.restart();
    }

    function requestWallpaperPeel() {
        if (root.eyeUp) root._tellEye(["rest"]); // Cancel any in-flight scan cleanly before switching
        root._prevWallpaperPath = String(Config.options?.background?.wallpaperPath ?? "");
        root._wallChangeStartedAt = Date.now();
        root._wallChangeSeen = false;
        root.busyCut = false;
        root.hotId = -1;
        root.ctrlHeld = false;
        root.multiSelectIds = [];
        GlobalStates.peelHideWidgets = true;
        root.open = false;
        root.capturing = true;
        WallpaperSlideshow.next(true);
        recapturePollTimer.restart();
    }

    function discardSessionSticker(sessionIdx) {
        if (sessionIdx < 0 || sessionIdx >= sessionStickers.count) return;
        const item = sessionStickers.get(sessionIdx);
        const cfgIdx = item.stickerIdx;
        let tids = [];
        try { tids = JSON.parse(item.tidsJson || "[]"); } catch (e) { tids = item.tid >= 0 ? [item.tid] : []; }

        // Remove from persistent desktop stickers
        if (cfgIdx >= 0 && cfgIdx < Config.stickers.length) {
            Config.removeSticker(cfgIdx);
            for (let i = 0; i < sessionStickers.count; i++) {
                const cur = sessionStickers.get(i).stickerIdx;
                if (cur > cfgIdx) sessionStickers.setProperty(i, "stickerIdx", cur - 1);
            }
        }
        sessionStickers.remove(sessionIdx);
        root.peeledCount = Math.max(0, root.peeledCount - 1);

        // Restore all constituent objects on the current Peel screen
        for (let i = 0; i < thingsModel.count; i++) {
            if (tids.indexOf(thingsModel.get(i).tid) >= 0) {
                thingsModel.setProperty(i, "gone", false);
            }
        }
        if (root.eyeUp && tids.length > 0) root._tellEye(["restore", tids]);
    }

    function copyPathToClipboard(filePath) {
        if (!filePath) return;
        copyClipProc.command = [
            "bash", "-c",
            'command -v wl-copy >/dev/null 2>&1 && wl-copy --type image/png < "$1"',
            "--", filePath
        ];
        copyClipProc.running = true;
    }

    Process {
        id: copyClipProc
    }

    Component.onDestruction: {
        GlobalStates.peelHideWidgets = false;
    }

    Timer {
        id: captureWaitTimer
        interval: 320 // Ensure Hyprland bar/dock unmap animation finishes cleanly before grim
        onTriggered: {
            root.shotCounter++;
            const dir = root._runDir();
            const path = `${dir}/shot_${root.shotCounter % 6}.ppm`;
            root.shotPath = path;
            shootProc.command = [
                "bash", "-c",
                'mkdir -p "$1" && grim -t ppm -o "$2" "$3"',
                "--", dir, root.targetOutput, path
            ];
            shootProc.running = true;
        }
    }

    Timer {
        id: recapturePollTimer
        interval: 150
        repeat: true
        onTriggered: {
            if (!root.capturing) {
                stop();
                return;
            }
            const elapsed = Date.now() - root._wallChangeStartedAt;
            const curPath = String(Config.options?.background?.wallpaperPath ?? "");
            if (curPath !== root._prevWallpaperPath || GlobalStates.wallpaperTransitioning) {
                root._wallChangeSeen = true;
            }
            if ((root._wallChangeSeen && !GlobalStates.wallpaperTransitioning && elapsed >= 1200) || elapsed >= 4500) {
                stop();
                recaptureSettleTimer.restart();
            }
        }
    }

    Timer {
        id: recaptureSettleTimer
        interval: 400
        onTriggered: {
            if (root.capturing) root._captureScreen();
        }
    }

    Timer {
        id: idleEyeTimer
        interval: 180000 // Keep models warm for 3 min, then exit cleanly (0 idle RAM)
        onTriggered: {
            if (!root.open && !root.capturing && eyeProc.running) {
                eyeProc.running = false;
            }
        }
    }

    Process {
        id: shootProc
        onExited: (code) => {
            root.capturing = false;
            if (code !== 0) {
                GlobalStates.peelHideWidgets = false;
                return;
            }
            root.open = true;
            root._tellEye(["look", root.shotPath, root.targetOutput]);
        }
    }

    Process {
        id: eyeProc
        stdinEnabled: true
        stdout: SplitParser {
            onRead: (line) => root._handleEyeEvent(line)
        }
        onRunningChanged: {
            if (!running) {
                root.eyeUp = false;
                root.scanning = false;
                root.busyCut = false;
            }
        }
    }

    function _handleEyeEvent(line) {
        let d;
        try {
            d = JSON.parse(line);
        } catch (e) {
            return;
        }
        switch (d.ev) {
        case "up":
            root.eyeUp = true;
            root.hasSam = Boolean(d.has_sam);
            root.hasRmbg = Boolean(d.has_rmbg);
            for (const q of root._eyeQueue) eyeProc.write(q);
            root._eyeQueue = [];
            break;
        case "thing": {
            const entry = {
                tid: Number(d.id),
                bx: Number(d.x),
                by: Number(d.y),
                bw: Number(d.w),
                bh: Number(d.h),
                outline: "file://" + String(d.outline),
                kind: String(d.kind || "object"),
                addr: String(d.addr || ""),
                cls: String(d.cls || ""),
                title: String(d.title || ""),
                gone: false
            };
            root._thingsMap[entry.tid] = entry;
            thingsModel.append(entry);
            break;
        }
        case "ready":
            root.samReady = true;
            root.hasSam = Boolean(d.has_sam);
            root.hasRmbg = Boolean(d.has_rmbg);
            break;
        case "done":
            root.scanning = false;
            break;
        case "hover":
            root.hotId = Number(d.id);
            break;
        case "cut": {
            root.busyCut = false;
            const tid = Number(d.id);
            const tids = Array.isArray(d.ids) && d.ids.length > 0 ? d.ids.map(n => Number(n)) : [tid];
            for (let i = 0; i < thingsModel.count; i++) {
                if (tids.indexOf(thingsModel.get(i).tid) >= 0) {
                    thingsModel.setProperty(i, "gone", true);
                }
            }
            if (tids.indexOf(root.hotId) >= 0) root.hotId = -1;

            const sx = Number(d.x);
            const sy = Number(d.y);
            const sw = Math.max(48, Number(d.w));
            const sh = Math.max(48, Number(d.h));
            const outPath = String(d.path);

            const added = Config.addStickerWithPath(
                outPath,
                sx,
                sy,
                sw,
                sh,
                0,
                String(d.liveAddr || ""),
                String(d.liveClass || ""),
                d.liveCrop || null,
                String(d.liveKind || ""),
                String(d.liveAccent || "")
            );
            if (added) {
                const cfgIdx = Config.stickers.length - 1;
                root.peeledCount++;
                sessionStickers.append({
                    tid: tid,
                    tidsJson: JSON.stringify(tids),
                    stickerIdx: cfgIdx,
                    rawPath: outPath,
                    imgUrl: "file://" + outPath,
                    sx: sx,
                    sy: sy,
                    sw: sw,
                    sh: sh,
                    isLive: Boolean(d.liveAddr) || String(d.liveKind || "") === "cava" || String(d.liveKind || "") === "animated",
                    liveLabel: String(d.liveKind || "") === "cava" ? "CAVA" : (String(d.liveKind || "") === "animated" ? "GIF" : "LIVE")
                });
            } else {
                root.multiSelectIds = [];
            }
            break;
        }
        case "error":
            root.busyCut = false;
            console.warn("[PeelEye]", d.what);
            break;
        }
    }

    function takeThing(tid, forceLive) {
        if (tid < 0 || root.busyCut) return;
        root.busyCut = true;
        const ts = Date.now();
        const outPath = `${root._stateDir()}/peel_${ts}.png`;
        root._tellEye(["take", tid, outPath, Boolean(forceLive || root.forceLiveMode)]);
    }

    function toggleMultiSelect(tid) {
        if (tid < 0) return;
        let inc = root.multiSelectIds.slice();
        const incIdx = inc.indexOf(tid);
        if (incIdx >= 0) inc.splice(incIdx, 1);
        else inc.push(tid);
        root.multiSelectIds = inc;
    }

    function commitMultiSelect(forceLive) {
        const inc = root.multiSelectIds.slice();
        root.multiSelectIds = [];
        if (inc.length === 0 || root.busyCut) return;
        root.busyCut = true;
        const ts = Date.now();
        const outPath = `${root._stateDir()}/peel_${ts}.png`;
        root._tellEye(["take_multi", inc, [], outPath, Boolean(forceLive || root.forceLiveMode)]);
    }

    CompositorGlobalShortcut {
        name: "peelOpen"
        description: "Utilities: Toggle Peel Mode (click objects / live stickers / peel wallpaper)"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            if (root.open || root.capturing) root.closePeel();
            else root.openPeel();
        }
    }

    IpcHandler {
        target: "peel"
        function open(): void { root.openPeel(); }
        function close(): void { root.closePeel(); }
        function toggle(): void {
            if (root.open || root.capturing) root.closePeel();
            else root.openPeel();
        }
    }

    LazyLoader {
        active: root.open && root.targetScreen !== null

        PanelWindow {
            id: peelWin
            screen: root.targetScreen

            WlrLayershell.namespace: "quickshell:peel"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            // "browse" | "peel" | "committing"
            property string mode: "browse"
            property point dragOriginNorm: Qt.point(1.0, 1.0)
            property point dragPosNorm: Qt.point(1.0, 1.0)
            property real pendingHoverX: -1
            property real pendingHoverY: -1

            readonly property real peelProgress: {
                if (mode !== "peel" && mode !== "committing") return 0.0;
                const dx = dragPosNorm.x - dragOriginNorm.x;
                const dy = dragPosNorm.y - dragOriginNorm.y;
                return Math.min(1.0, Math.hypot(dx, dy) / 1.15);
            }
            readonly property bool peelThresholdMet: peelProgress >= 0.32

            function detectCorner(mx, my) {
                const zone = 96;
                const w = peelWin.width;
                const h = peelWin.height;
                if (mx <= zone && my <= zone) return Qt.point(0.0, 0.0);
                if (mx >= w - zone && my <= zone) return Qt.point(1.0, 0.0);
                if (mx <= zone && my >= h - zone) return Qt.point(0.0, 1.0);
                if (mx >= w - zone && my >= h - zone) return Qt.point(1.0, 1.0);
                return null;
            }

            function triggerQuickWallpaperPeel() {
                if (mode === "committing") return;
                mode = "committing";
                dragOriginNorm = Qt.point(1.0, 1.0);
                dragPosNorm = Qt.point(0.98, 0.98);
                finishPeelAnim.targetPoint = Qt.point(-0.45, -0.45);
                finishPeelAnim.restart();
            }

            Timer {
                id: hoverThrottle
                interval: 45
                onTriggered: {
                    if (peelWin.mode === "browse" && peelWin.pendingHoverX >= 0 && !root.busyCut) {
                        root._tellEye(["hover", peelWin.pendingHoverX, peelWin.pendingHoverY]);
                    }
                }
            }

            // Underneath wallpaper-peel reveal backdrop
            Rectangle {
                anchors.fill: parent
                visible: peelWin.mode === "peel" || peelWin.mode === "committing"
                gradient: Gradient {
                    GradientStop { position: 0.0; color: ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.14) }
                    GradientStop { position: 1.0; color: ColorUtils.transparentize(Appearance.colors.colLayer0Base, 0.08) }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10
                    opacity: Math.min(1.0, peelWin.peelProgress * 2.4)

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 68
                        height: 68
                        radius: 34
                        color: peelWin.peelThresholdMet
                            ? Appearance.colors.colPrimary
                            : Appearance.colors.colLayer2
                        border.width: 2
                        border.color: Appearance.colors.colPrimary

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: peelWin.peelThresholdMet ? "check" : "wallpaper"
                            iconSize: 30
                            color: peelWin.peelThresholdMet
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colOnLayer2
                        }
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: peelWin.peelThresholdMet
                            ? Translation.tr("Release to switch wallpaper")
                            : Translation.tr("Keep peeling (%1%)").arg(Math.round(peelWin.peelProgress * 100))
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer0
                    }
                }
            }

            // Clean unobstructed frozen screen capture from grim
            Image {
                id: frozenImage
                anchors.fill: parent
                source: root.shotPath ? ("file://" + root.shotPath) : ""
                cache: false
                smooth: true
                visible: false
            }

            ShaderEffectSource {
                id: screenTex
                sourceItem: frozenImage
                hideSource: true
                live: true
                smooth: true
            }

            // 3D vinyl page-curl shader over the frozen screen
            ShaderEffect {
                id: peelShader
                anchors.fill: parent
                property variant source: screenTex
                property real curlRadius: 0.11
                property point dragOrigin: peelWin.dragOriginNorm
                property point dragPos: peelWin.dragPosNorm
                property size resolution: Qt.size(width, height)
                fragmentShader: Qt.resolvedUrl("shaders/peelPage.frag.qsb")
            }

            // Auto-detected object vinyl outlines (RMBG characters + MobileSAM objects + Windows)
            Item {
                anchors.fill: parent
                visible: peelWin.mode === "browse"

                Repeater {
                    model: thingsModel
                    delegate: Image {
                        id: thingOutline
                        required property int tid
                        required property real bx
                        required property real by
                        required property real bw
                        required property real bh
                        required property string outline
                        required property string kind
                        required property bool gone

                        readonly property bool isSelected: root.multiSelectIds.indexOf(tid) >= 0 && !gone
                        readonly property bool isHot: root.hotId === tid && !gone

                        x: bx
                        y: by
                        width: bw
                        height: bh
                        source: outline
                        cache: false
                        smooth: true
                        z: isSelected ? 60 : (isHot ? 50 : (kind === "character" ? 20 : (kind === "object" || kind === "live_region" ? 10 : 1)))
                        opacity: gone ? 0.0 : ((isHot || isSelected) ? 1.0 : (kind === "character" ? 0.50 : ((kind === "object" || kind === "live_region") ? 0.28 : 0.10)))
                        scale: isSelected ? 1.014 : (isHot ? 1.01 : 1.0)

                        // Tint ONLY the exact silhouette contour when Ctrl-selected (zero square box!)
                        layer.enabled: thingOutline.isSelected
                        layer.effect: ColorOverlay {
                            color: Appearance.colors.colPrimary
                        }

                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                    }
                }
            }

            // Subtle corner peel cues
            Repeater {
                model: [
                    { ax: 0, ay: 0 },
                    { ax: 1, ay: 0 },
                    { ax: 1, ay: 1 },
                    { ax: 0, ay: 1 }
                ]
                delegate: Item {
                    required property var modelData
                    visible: peelWin.mode === "browse"
                    width: 38
                    height: 38
                    x: modelData.ax === 0 ? 14 : peelWin.width - width - 14
                    y: modelData.ay === 0 ? 14 : peelWin.height - height - 14

                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.25)
                        border.width: 1.5
                        border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "swipe"
                            iconSize: 17
                            color: Appearance.colors.colPrimary
                        }
                    }
                }
            }

            // Full-screen hover, wheel, click-to-peel, and corner-peel pointer handler
            MouseArea {
                id: interactionArea
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                hoverEnabled: true
                cursorShape: {
                    if (peelWin.mode === "peel") return Qt.ClosedHandCursor;
                    if (root.busyCut) return Qt.BusyCursor;
                    if (peelWin.detectCorner(mouseX, mouseY) !== null) return Qt.OpenHandCursor;
                    return root.hotId >= 0 ? Qt.PointingHandCursor : Qt.CrossCursor;
                }

                onPositionChanged: (mouse) => {
                    if (peelWin.mode === "peel" && pressed) {
                        peelWin.dragPosNorm = Qt.point(
                            Math.max(-0.2, Math.min(1.2, mouse.x / Math.max(1, peelWin.width))),
                            Math.max(-0.2, Math.min(1.2, mouse.y / Math.max(1, peelWin.height)))
                        );
                        return;
                    }
                    if (peelWin.mode === "browse") {
                        peelWin.pendingHoverX = mouse.x;
                        peelWin.pendingHoverY = mouse.y;
                        if (!hoverThrottle.running) hoverThrottle.restart();
                    }
                }

                onWheel: (wheel) => {
                    if (peelWin.mode !== "browse" || root.busyCut) return;
                    const delta = wheel.angleDelta.y > 0 ? 1 : -1;
                    root._tellEye(["wheel", wheel.x, wheel.y, delta, root.hotId]);
                }

                onPressed: (mouse) => {
                    if (peelWin.mode === "committing" || root.busyCut) return;
                    if (mouse.button === Qt.RightButton) {
                        if (root.hotId >= 0) {
                            root.takeThing(root.hotId, true);
                        }
                        return;
                    }
                    const corner = peelWin.detectCorner(mouse.x, mouse.y);
                    if (corner !== null) {
                        peelWin.mode = "peel";
                        peelWin.dragOriginNorm = corner;
                        peelWin.dragPosNorm = Qt.point(mouse.x / Math.max(1, peelWin.width), mouse.y / Math.max(1, peelWin.height));
                        return;
                    }
                    if (root.hotId >= 0) {
                        const isCtrl = root.ctrlHeld || Boolean(mouse.modifiers & Qt.ControlModifier);
                        if (isCtrl) {
                            root.ctrlHeld = true;
                            root.toggleMultiSelect(root.hotId);
                        } else {
                            root.takeThing(root.hotId, false);
                        }
                    }
                }

                onReleased: (mouse) => {
                    if (mouse.button !== Qt.LeftButton) return;
                    if (peelWin.mode === "peel") {
                        if (peelWin.peelThresholdMet) {
                            peelWin.mode = "committing";
                            const tx = peelWin.dragOriginNorm.x > 0.5 ? -0.45 : 1.45;
                            const ty = peelWin.dragOriginNorm.y > 0.5 ? -0.45 : 1.45;
                            finishPeelAnim.targetPoint = Qt.point(tx, ty);
                            finishPeelAnim.restart();
                        } else {
                            snapBackAnim.restart();
                        }
                    }
                }
            }

            // INSTANT LIVE-DRAGGABLE POPPED-UP STICKERS RIGHT ON THE PEEL SCREEN!
            // Lets you immediately inspect edges, move them anywhere, scroll-resize, or discard (×).
            Item {
                anchors.fill: parent
                z: 80
                visible: peelWin.mode === "browse"

                Repeater {
                    model: sessionStickers
                    delegate: Item {
                        id: poppedSticker
                        required property int index
                        required property int tid
                        required property string tidsJson
                        required property int stickerIdx
                        required property string rawPath
                        required property string imgUrl
                        required property real sx
                        required property real sy
                        required property real sw
                        required property real sh
                        required property bool isLive
                        required property string liveLabel

                        property real curW: sw
                        property real curH: sh
                        property bool poppedIn: false

                        x: sx
                        y: sy
                        width: curW
                        height: curH
                        scale: poppedDrag.pressed ? 1.04 : (poppedIn ? 1.0 : 1.12)
                        opacity: poppedIn ? 1.0 : 0.0

                        Component.onCompleted: {
                            poppedIn = true;
                        }

                        Behavior on scale {
                            NumberAnimation { duration: 170; easing.type: Easing.OutBack }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: 140 }
                        }

                        AnimatedImage {
                            anchors.fill: parent
                            source: poppedSticker.imgUrl
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                            cache: false
                            playing: true
                        }

                        MouseArea {
                            id: poppedDrag
                            anchors.fill: parent
                            hoverEnabled: true
                            drag.target: poppedSticker
                            drag.axis: Drag.XAndYAxis
                            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                            onPressed: root.hotId = -1

                            onReleased: {
                                const nx = Math.round(poppedSticker.x);
                                const ny = Math.round(poppedSticker.y);
                                sessionStickers.setProperty(poppedSticker.index, "sx", nx);
                                sessionStickers.setProperty(poppedSticker.index, "sy", ny);
                                if (poppedSticker.stickerIdx >= 0 && poppedSticker.stickerIdx < Config.stickers.length) {
                                    Config.updateSticker(poppedSticker.stickerIdx, { x: nx, y: ny });
                                }
                            }

                            onWheel: (wheel) => {
                                const factor = wheel.angleDelta.y > 0 ? 1.10 : 0.91;
                                const aspect = poppedSticker.curW / Math.max(1, poppedSticker.curH);
                                const newMax = Math.max(64, Math.min(920, Math.max(poppedSticker.curW, poppedSticker.curH) * factor));
                                const newW = aspect >= 1.0 ? newMax : newMax * aspect;
                                const newH = aspect >= 1.0 ? newMax / aspect : newMax;
                                poppedSticker.x -= (newW - poppedSticker.curW) * 0.5;
                                poppedSticker.y -= (newH - poppedSticker.curH) * 0.5;
                                poppedSticker.curW = newW;
                                poppedSticker.curH = newH;
                                const nx = Math.round(poppedSticker.x);
                                const ny = Math.round(poppedSticker.y);
                                sessionStickers.setProperty(poppedSticker.index, "sx", nx);
                                sessionStickers.setProperty(poppedSticker.index, "sy", ny);
                                sessionStickers.setProperty(poppedSticker.index, "sw", newW);
                                sessionStickers.setProperty(poppedSticker.index, "sh", newH);
                                if (poppedSticker.stickerIdx >= 0 && poppedSticker.stickerIdx < Config.stickers.length) {
                                    Config.updateSticker(poppedSticker.stickerIdx, {
                                        x: nx,
                                        y: ny,
                                        size: Math.round(newMax)
                                    });
                                }
                            }
                        }

                        // Live indicator badge for live animated stickers (Cava / window)
                        Rectangle {
                            visible: poppedSticker.isLive
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottomMargin: 6
                            implicitWidth: livePillText.implicitWidth + 14
                            implicitHeight: 20
                            radius: 10
                            color: Appearance.colors.colPrimary

                            StyledText {
                                id: livePillText
                                anchors.centerIn: parent
                                text: poppedSticker.liveLabel || Translation.tr("LIVE")
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnPrimary
                            }
                        }

                        // Copy & Discard hover action buttons right on popped-up sticker
                        Row {
                            visible: poppedDrag.containsMouse || copyBtn.hovered || discardBtn.hovered
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 6
                            spacing: 6
                            z: 5

                            RippleButton {
                                id: copyBtn
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: Appearance.colors.colPrimary
                                downAction: () => root.copyPathToClipboard(poppedSticker.rawPath)
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "content_copy"
                                    iconSize: 15
                                    color: Appearance.colors.colOnPrimary
                                }
                                StyledToolTip {
                                    extraVisibleCondition: copyBtn.hovered
                                    text: Translation.tr("Copy sticker to clipboard")
                                }
                            }

                            RippleButton {
                                id: discardBtn
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: Appearance.colors.colError ?? "#e53935"
                                downAction: () => root.discardSessionSticker(poppedSticker.index)
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 16
                                    color: Appearance.colors.colOnError ?? "#ffffff"
                                }
                                StyledToolTip {
                                    extraVisibleCondition: discardBtn.hovered
                                    text: Translation.tr("Discard sticker & restore")
                                }
                            }
                        }
                    }
                }
            }

            PropertyAnimation {
                id: snapBackAnim
                target: peelWin
                property: "dragPosNorm"
                to: peelWin.dragOriginNorm
                duration: 210
                easing.type: Easing.OutCubic
                onFinished: peelWin.mode = "browse"
            }

            PropertyAnimation {
                id: finishPeelAnim
                property point targetPoint: Qt.point(-0.45, -0.45)
                target: peelWin
                property: "dragPosNorm"
                to: targetPoint
                duration: 280
                easing.type: Easing.InOutCubic
                onFinished: root.requestWallpaperPeel()
            }

            // Compact floating HUD pill at top-center (bar is hidden so topMargin: 16 sits cleanly!)
            Rectangle {
                visible: peelWin.mode === "browse"
                anchors.top: parent.top
                anchors.topMargin: 16
                anchors.horizontalCenter: parent.horizontalCenter
                z: 120
                implicitWidth: hudRow.implicitWidth + 24
                implicitHeight: 40
                radius: 20
                color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.08)
                border.width: 1
                border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.40)

                RowLayout {
                    id: hudRow
                    anchors.centerIn: parent
                    spacing: 10

                    MaterialSymbol {
                        text: root.busyCut ? "hourglass_empty" : "content_cut"
                        iconSize: 17
                        color: Appearance.colors.colPrimary
                    }

                    StyledText {
                        text: {
                            if (root.busyCut) return Translation.tr("Cutting sticker...");
                            if (root.multiSelectIds.length > 0) {
                                return Translation.tr("Ctrl: %1 selected · Click again to deselect · Release Ctrl to combine!")
                                    .arg(root.multiSelectIds.length);
                            }
                            if (root.ctrlHeld) return Translation.tr("Ctrl held: click parts to select / deselect");
                            if (root.scanning && !root.samReady) return Translation.tr("Detecting subjects & objects...");
                            const hotObj = root.hotId >= 0 ? root._thingsMap[root.hotId] : null;
                            if (hotObj) {
                                if (hotObj.kind === "character") return Translation.tr("Click: peel full subject · Scroll: sub-parts");
                                const isLive = hotObj.kind === "live_window" || hotObj.kind === "live_region" || root.forceLiveMode;
                                const label = hotObj.title || hotObj.cls || Translation.tr("Object");
                                return isLive
                                    ? Translation.tr("Click: LIVE (%1) · Scroll: size").arg(label)
                                    : Translation.tr("Click: peel · Scroll: size");
                            }
                            return root.peeledCount > 0
                                ? Translation.tr("Peel (%1/%2) · Drag stickers · Super+Alt+P: done").arg(Config.stickers.length).arg(Config.maxStickerCount)
                                : Translation.tr("Peel Mode · Click to peel · Scroll: size · Corner: next wall");
                        }
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                    }

                    // Always-visible Ctrl multi-select hint chip on the option bar
                    Rectangle {
                        implicitWidth: comboHintText.implicitWidth + 14
                        implicitHeight: 24
                        radius: 12
                        color: (root.ctrlHeld || root.multiSelectIds.length > 0)
                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78)
                            : Appearance.colors.colLayer2
                        border.width: 1
                        border.color: (root.ctrlHeld || root.multiSelectIds.length > 0)
                            ? Appearance.colors.colPrimary
                            : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

                        StyledText {
                            id: comboHintText
                            anchors.centerIn: parent
                            text: Translation.tr("Hold Ctrl: select / deselect parts")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: (root.ctrlHeld || root.multiSelectIds.length > 0) ? Font.DemiBold : Font.Normal
                            color: (root.ctrlHeld || root.multiSelectIds.length > 0)
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colSubtext
                        }
                    }

                    RippleButton {
                        id: liveToggleBtn
                        implicitWidth: liveRow.implicitWidth + 14
                        implicitHeight: 26
                        buttonRadius: 13
                        colBackground: root.forceLiveMode
                            ? Appearance.colors.colPrimary
                            : Appearance.colors.colLayer2
                        downAction: () => root.forceLiveMode = !root.forceLiveMode
                        contentItem: RowLayout {
                            id: liveRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                text: "bolt"
                                iconSize: 13
                                color: root.forceLiveMode
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colOnLayer2
                            }
                            StyledText {
                                text: Translation.tr("Live")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: root.forceLiveMode
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colOnLayer2
                            }
                        }
                        StyledToolTip {
                            extraVisibleCondition: liveToggleBtn.hovered
                            text: Translation.tr("Keep peeled windows/regions animating live (e.g. Cava)")
                        }
                    }

                    RippleButton {
                        implicitWidth: quickPeelRow.implicitWidth + 16
                        implicitHeight: 26
                        buttonRadius: 13
                        colBackground: Appearance.colors.colPrimary
                        downAction: () => peelWin.triggerQuickWallpaperPeel()
                        contentItem: RowLayout {
                            id: quickPeelRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                text: "wallpaper"
                                iconSize: 13
                                color: Appearance.colors.colOnPrimary
                            }
                            StyledText {
                                text: Translation.tr("Next Wall")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                            }
                        }
                    }

                    RippleButton {
                        implicitWidth: doneRow.implicitWidth + 14
                        implicitHeight: 26
                        buttonRadius: 13
                        colBackground: Appearance.colors.colLayer2
                        downAction: () => root.closePeel()
                        contentItem: RowLayout {
                            id: doneRow
                            anchors.centerIn: parent
                            spacing: 3
                            MaterialSymbol {
                                text: "check"
                                iconSize: 13
                                color: Appearance.colors.colOnLayer2
                            }
                            StyledText {
                                text: Translation.tr("Done")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                    }
                }
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_Control) {
                        root.ctrlHeld = true;
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        if (root.multiSelectIds.length > 0) {
                            root.multiSelectIds = [];
                        } else {
                            root.closePeel();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Space) {
                        peelWin.triggerQuickWallpaperPeel();
                        event.accepted = true;
                    }
                }
                Keys.onReleased: (event) => {
                    if (event.key === Qt.Key_Control) {
                        root.ctrlHeld = false;
                        if (root.multiSelectIds.length > 0) {
                            root.commitMultiSelect(false);
                        }
                        event.accepted = true;
                    }
                }
            }
        }
    }
}
