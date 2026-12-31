pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root

    required property int stickerIndex
    required property string imagePath
    required property real stickerSize
    property real stickerAspect: 0
    required property real stickerRotation
    required property string outlineColor
    required property real outlineWidth
    property string liveWindowAddr: ""
    property string liveWindowClass: ""
    property var liveCrop: null
    property string liveKind: ""
    property string liveAccent: ""

    configEntryName: "stickers"
    configEntry: Config.stickers[root.stickerIndex]
    hoverEnabled: true

    property bool dropHover: false
    property real liveSize: -1
    property real currentWidgetRotation: root.stickerRotation
    property bool coveredByWindow: false

    readonly property bool isCavaSticker: root.liveKind === "cava"

    // Resolve live Hyprland toplevel for live window mirror stickers
    readonly property var liveToplevel: {
        if (root.isCavaSticker) return null;
        if (!root.liveWindowAddr && !root.liveWindowClass) return null;
        const all = [...Hyprland.toplevels.values];
        const norm = a => String(a ?? "").replace(/^0x/i, "").toLowerCase();
        const targetAddr = norm(root.liveWindowAddr);
        if (targetAddr) {
            const exact = all.find(t => norm(t.address) === targetAddr);
            if (exact?.wayland) return exact.wayland;
        }
        if (root.liveWindowClass) {
            const sameCls = all.filter(t => t.wayland && (t.wayland.appId || "").toLowerCase() === root.liveWindowClass.toLowerCase());
            if (sameCls.length === 1) return sameCls[0].wayland;
        }
        return null;
    }
    readonly property bool isLiveSticker: root.liveToplevel !== null

    readonly property real effectiveAspect: {
        if (stickerImage.status === Image.Ready && stickerImage.implicitWidth > 0 && stickerImage.implicitHeight > 0) {
            return stickerImage.implicitWidth / stickerImage.implicitHeight;
        }
        if (root.stickerAspect > 0.05) return root.stickerAspect;
        return 1.0;
    }
    readonly property real activeSize: root.liveSize > 0 ? root.liveSize : root.stickerSize
    readonly property real boxWidth: effectiveAspect >= 1.0 ? activeSize : Math.max(48, activeSize * effectiveAspect)
    readonly property real boxHeight: effectiveAspect >= 1.0 ? Math.max(48, activeSize / effectiveAspect) : activeSize

    Connections {
        target: HyprlandData
        function onWindowListChanged() { root.updateCovered() }
        function onActiveWorkspaceChanged() { root.updateCovered() }
    }
    Component.onCompleted: {
        updateCovered();
        if (root.imagePath !== "") _gifDelay.start();
    }
    onImagePathChanged: {
        if (root.imagePath !== "" && !root._gifStarted) _gifDelay.restart();
    }

    property bool _gifStarted: false

    Timer {
        id: _gifDelay
        interval: 100
        onTriggered: root._gifStarted = true
    }

    function updateCovered() {
        const wl = HyprlandData.windowList;
        if (!wl || wl.length === 0) { coveredByWindow = false; return; }
        const aw = HyprlandData.activeWorkspace;
        if (!aw) { coveredByWindow = false; return; }
        for (let i = 0; i < wl.length; i++) {
            const win = wl[i];
            if (win.workspace?.id !== aw.id) continue;
            const isMax = (win.maximized || win.wayland?.maximized);
            const isFS = (win.fullscreen || win.wayland?.fullscreen);
            if (win.floating === false || isMax || isFS) { coveredByWindow = true; return; }
        }
        coveredByWindow = false;
    }

    onDoubleClicked: (mouse) => {
        if (mouse.button !== Qt.LeftButton) return
        root.currentWidgetRotation = 0
        Config.updateSticker(root.stickerIndex, { rotation: 0 })
    }

    implicitWidth: contentItem.implicitWidth
    implicitHeight: contentItem.implicitHeight

    readonly property string resolvedImageSource: {
        const p = String(root.imagePath ?? "").trim()
        if (p.length === 0) return ""
        return p.startsWith("/") ? ("file://" + p) : p
    }

    Connections {
        target: root
        function onReleased() {
            Config.saveStickerProps(root.stickerIndex, { x: root.x, y: root.y })
        }
        function onClicked(mouse) {
            if (mouse.button === Qt.LeftButton && !Config.options.background.widgetsLocked && !root.isLiveSticker && !root.isCavaSticker && root.imagePath === "")
                FilePicker.pickImage(path => Config.updateSticker(root.stickerIndex, { path }))
        }
    }

    function copyStickerToClipboard() {
        const p = String(root.imagePath ?? "").trim();
        if (!p) return;
        copyProc.command = [
            "bash", "-c",
            'if [ -f "$1" ] && command -v wl-copy >/dev/null 2>&1; then '
            + 'case "${1,,}" in *.png) wl-copy --type image/png < "$1" ;; '
            + '*) (command -v magick >/dev/null 2>&1 && magick "$1" png:- | wl-copy --type image/png) || wl-copy --type image/png < "$1" ;; esac; '
            + 'fi',
            "--", p
        ];
        copyProc.running = true;
        ToastService.show(
            Translation.tr("Sticker Copied"),
            Translation.tr("Ready to paste from clipboard"),
            "content_copy",
            "info",
            1600
        );
    }

    Process {
        id: copyProc
    }

    Item {
        id: contentItem
        implicitWidth: root.boxWidth
        implicitHeight: root.boxHeight
        rotation: root.currentWidgetRotation

        Behavior on implicitWidth {
            enabled: root.liveSize < 0
            animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
        }
        Behavior on implicitHeight {
            enabled: root.liveSize < 0
            animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
        }

        FastBlurred {
            anchors.fill: parent
            visible: root.imagePath === "" && !root.isLiveSticker && !root.isCavaSticker && Config.options.background.widgets.sticker.blur
            blurSource: (root.imagePath === "" && !root.isLiveSticker && !root.isCavaSticker && Config.options.background.widgets.sticker.blur) ? root.wallpaperItem : null
            cardRadius: Appearance.rounding.normal
            tint: Appearance.colors.colPrimaryContainer
            tintOpacity: 0.55
            tintEnabled: Config.options.background.widgets.sticker.tintBlur
            trackX: root.x
            trackY: root.y
        }

        // Static or animated GIF/WebP sticker (exact natural aspect ratio — NEVER squished!)
        AnimatedImage {
            id: stickerImage
            anchors.fill: parent
            source: root.resolvedImageSource
            fillMode: Image.PreserveAspectFit
            cache: false
            smooth: true
            mipmap: true
            antialiasing: true
            playing: root._gifStarted && root.imagePath !== "" && root.visible && !root.coveredByWindow && !root.isLiveSticker && !root.isCavaSticker
            visible: !root.isLiveSticker && !root.isCavaSticker && root.imagePath !== "" && status === Image.Ready

            layer.enabled: root.outlineWidth > 0
            layer.effect: DropShadow {
                horizontalOffset: 0
                verticalOffset: 0
                radius: 4
                spread: root.outlineWidth / 24
                samples: 24
                color: root.outlineColor !== "" ? root.outlineColor : "#ffffff"
                transparentBorder: true
            }
        }

        // Persistent native animated Cava equalizer sticker (survives closing terminal AND reboot!)
        Item {
            id: cavaStickerFrame
            anchors.fill: parent
            visible: root.isCavaSticker

            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: 12
                color: root.outlineColor !== "" ? root.outlineColor : "#ffffff"

                layer.enabled: true
                layer.effect: DropShadow {
                    horizontalOffset: 0
                    verticalOffset: 2
                    radius: 8
                    samples: 16
                    color: Qt.rgba(0, 0, 0, 0.34)
                    transparentBorder: true
                }
            }

            Rectangle {
                id: cavaCardInner
                anchors.fill: parent
                anchors.margins: 8
                radius: 8
                color: ColorUtils.transparentize(Appearance.colors.colLayer0Base, 0.16)
                clip: true

                Canvas {
                    id: cavaCanvas
                    anchors.fill: parent
                    anchors.margins: 10
                    property var smoothBars: []
                    property var peakBars: []
                    readonly property color barColor: root.liveAccent !== "" ? root.liveAccent : Appearance.colors.colPrimary
                    readonly property color peakColor: Appearance.colors.colTertiary

                    Connections {
                        target: GlobalStates
                        enabled: root.isCavaSticker && root.visible && !root.coveredByWindow
                        function onVisualizerPointsChanged() {
                            const pts = GlobalStates.visualizerPoints ?? [];
                            const n = Math.max(12, Math.min(28, Math.floor(cavaCanvas.width / 10)));
                            if (cavaCanvas.smoothBars.length !== n) {
                                cavaCanvas.smoothBars = new Array(n).fill(0);
                                cavaCanvas.peakBars = new Array(n).fill(0);
                            }
                            const sm = cavaCanvas.smoothBars;
                            const pk = cavaCanvas.peakBars;
                            for (let i = 0; i < n; i++) {
                                const srcIdx = pts.length > 0 ? Math.min(pts.length - 1, Math.floor(i * pts.length / n)) : -1;
                                const raw = srcIdx >= 0 ? Math.min(1.0, Math.max(0.0, Number(pts[srcIdx]) / 900.0)) : 0.0;
                                sm[i] = sm[i] + (raw - sm[i]) * (raw > sm[i] ? 0.55 : 0.22);
                                pk[i] = Math.max(sm[i], pk[i] - 0.025);
                            }
                            cavaCanvas.requestPaint();
                        }
                    }

                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    Component.onCompleted: requestPaint()

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        const n = Math.max(12, Math.min(28, Math.floor(width / 10)));
                        const gap = 3;
                        const bw = Math.max(3, (width - gap * (n - 1)) / n);
                        const r = Math.min(bw * 0.5, 4);
                        const sm = cavaCanvas.smoothBars;
                        const pk = cavaCanvas.peakBars;

                        for (let i = 0; i < n; i++) {
                            const v = i < sm.length ? sm[i] : 0.0;
                            const bh = Math.max(4, v * (height - 4));
                            const bx = i * (bw + gap);
                            const by = height - bh;

                            const grad = ctx.createLinearGradient(0, height, 0, 0);
                            grad.addColorStop(0.0, Qt.rgba(cavaCanvas.barColor.r, cavaCanvas.barColor.g, cavaCanvas.barColor.b, 0.72));
                            grad.addColorStop(1.0, cavaCanvas.barColor);
                            ctx.fillStyle = grad;
                            ctx.beginPath();
                            ctx.roundedRect(bx, by, bw, bh, r, r);
                            ctx.fill();

                            // Falling peak cap
                            const pv = i < pk.length ? pk[i] : 0.0;
                            if (pv > 0.06) {
                                const py = Math.max(0, height - pv * (height - 4) - 3);
                                ctx.fillStyle = cavaCanvas.peakColor;
                                ctx.beginPath();
                                ctx.roundedRect(bx, py, bw, 2.5, 1.2, 1.2);
                                ctx.fill();
                            }
                        }
                    }
                }
            }
        }

        // Live animated sticker mirror (e.g. Cava visualizer, terminal, video window!)
        Item {
            id: liveFrame
            anchors.fill: parent
            visible: root.isLiveSticker

            // Soft vinyl drop shadow + crisp pure-white die-cut border
            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: 12
                color: root.outlineColor !== "" ? root.outlineColor : "#ffffff"

                layer.enabled: true
                layer.effect: DropShadow {
                    horizontalOffset: 0
                    verticalOffset: 2
                    radius: 8
                    samples: 16
                    color: Qt.rgba(0, 0, 0, 0.32)
                    transparentBorder: true
                }
            }

            // Rounded live ScreencopyView (supports optional normalized sub-region crop [rx, ry, rw, rh])
            Item {
                id: liveClipContainer
                anchors.fill: parent
                anchors.margins: 8
                clip: true

                readonly property real cropX: (Array.isArray(root.liveCrop) && root.liveCrop.length === 4) ? Number(root.liveCrop[0]) : 0.0
                readonly property real cropY: (Array.isArray(root.liveCrop) && root.liveCrop.length === 4) ? Number(root.liveCrop[1]) : 0.0
                readonly property real cropW: (Array.isArray(root.liveCrop) && root.liveCrop.length === 4) ? Math.max(0.05, Number(root.liveCrop[2])) : 1.0
                readonly property real cropH: (Array.isArray(root.liveCrop) && root.liveCrop.length === 4) ? Math.max(0.05, Number(root.liveCrop[3])) : 1.0

                Loader {
                    active: root.isLiveSticker
                    x: -(liveClipContainer.cropX / liveClipContainer.cropW) * liveClipContainer.width
                    y: -(liveClipContainer.cropY / liveClipContainer.cropH) * liveClipContainer.height
                    width: liveClipContainer.width / liveClipContainer.cropW
                    height: liveClipContainer.height / liveClipContainer.cropH

                    sourceComponent: ScreencopyView {
                        anchors.fill: parent
                        captureSource: root.liveToplevel
                        live: root.visible && !root.coveredByWindow
                    }
                }

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: liveClipContainer.width
                        height: liveClipContainer.height
                        radius: 8
                    }
                }
            }
        }

        MaterialSymbol {
            anchors.centerIn: parent
            iconSize: contentItem.implicitWidth / 3
            text: root.dropHover ? "download" : "sticker"
            fill: root.dropHover ? 1 : 0
            color: root.dropHover
                ? Appearance.colors.colPrimary
                : Appearance.colors.colOnPrimaryContainer
            visible: !root.isLiveSticker && !root.isCavaSticker && (root.imagePath === "" || stickerImage.status !== Image.Ready)
            Behavior on color { animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this) }
        }

        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            onEntered: (drag) => {
                drag.accept(Qt.CopyAction)
                root.dropHover = true
            }
            onExited: {
                root.dropHover = false
            }
            onDropped: (drop) => {
                if (drop.hasUrls && drop.urls.length > 0) {
                    var rawPath = drop.urls[0].toString().replace(/^file:\/\//, "")
                    var cleanPath = rawPath
                    try { cleanPath = decodeURIComponent(rawPath) } catch (e) {}
                    var ext = cleanPath.split(".").pop().toLowerCase()
                    var accepted = ["png", "svg", "webp", "gif"]
                    if (accepted.indexOf(ext) !== -1) {
                        Config.updateSticker(root.stickerIndex, { path: cleanPath })
                    }
                }
                root.dropHover = false
            }
        }

        Row {
            anchors {
                top: parent.top
                left: parent.left
                topMargin: Math.min(24, parent.height * 0.12)
                leftMargin: Math.min(24, parent.width * 0.12)
            }
            spacing: 6
            z: 2

            MaterialShapeWrappedMaterialSymbol {
                visible: root.containsMouse && !Config.options.background.widgetsLocked
                wrappedShape: MaterialShape.Shape.Circle
                color: Appearance.colors.colError ?? Appearance.colors.colPrimary
                colSymbol: Appearance.colors.colOnError ?? Appearance.colors.colOnPrimary
                text: "close"
                iconSize: 16
                fill: 1
                padding: 6
                implicitWidth: 30
                implicitHeight: 30

                ButtonMouseArea {
                    anchors.fill: parent
                    onClicked: Config.removeSticker(root.stickerIndex)
                }
            }

            MaterialShapeWrappedMaterialSymbol {
                id: copyStickerBtn
                visible: root.containsMouse && root.imagePath !== ""
                wrappedShape: MaterialShape.Shape.Circle
                color: Appearance.colors.colPrimary
                colSymbol: Appearance.colors.colOnPrimary
                text: "content_copy"
                iconSize: 15
                fill: 1
                padding: 6
                implicitWidth: 30
                implicitHeight: 30

                ButtonMouseArea {
                    id: copyStickerArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.copyStickerToClipboard()
                }

                StyledToolTip {
                    extraVisibleCondition: copyStickerArea.containsMouse
                    text: Translation.tr("Copy sticker to clipboard")
                }
            }
        }

        ResizeHandler {
            anchorItem: contentItem
            hoverActive: root.containsMouse
            locked: Config.options.background.widgetsLocked
            currentWidth: root.stickerSize
            resizeMode: "diagonal"
            rotatable: true
            currentRotation: root.stickerRotation
            z: 1
            onResized: (newValue) => {
                root.liveSize = Math.max(60, newValue)
            }
            onResizeFinished: {
                if (root.liveSize > 0)
                    Config.updateSticker(root.stickerIndex, { size: root.liveSize })
                root.liveSize = -1
            }
            onRotated: (newAngle) => {
                root.currentWidgetRotation = newAngle
            }
            onRotateFinished: {
                Config.updateSticker(root.stickerIndex, { rotation: root.currentWidgetRotation })
            }
        }
    }
}
