import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root

    configEntryName: "visualizer"

    property Item wallpaperItem: null
    property string screenName: ""

    // "bars" is the original Rectangle visualizer, "blurred" masks blurred wallpaper through cava bars,
    // and the others are shaders/<style>.frag.qsb
    readonly property string style: configEntry.style ?? "bars"
    readonly property bool isBlurred: style === "blurred"
    readonly property bool isUneri: style === "uneri"
    readonly property bool shaderStyle: ["aurora", "ring", "dots", "mirror", "fluid", "ryoku"].includes(style)
    readonly property bool isRing: style === "ring" || style === "uneri"
    readonly property bool useCoverColors: (shaderStyle || isUneri) && (configEntry.colorSource ?? "theme") === "cover"
    readonly property bool autoHide: configEntry.autoHide ?? false
    readonly property bool hasTiledWindow: {
        const mon = Hyprland.monitors.values.find(m => m.name === root.screenName) ?? Hyprland.focusedMonitor;
        const wsId = mon?.activeWorkspace?.id;
        if (wsId === undefined) return false;
        const wins = HyprlandData.windowList ?? [];
        for (let i = 0; i < wins.length; i++) {
            const w = wins[i];
            if (!w || w.hidden || w.mapped === false) continue;
            if (w.workspace?.id === wsId && (!w.floating || w.maximized || w.fullscreen))
                return true;
        }
        return false;
    }
    readonly property bool hiddenByTiled: root.autoHide && root.hasTiledWindow
    readonly property bool desktopCovered: root.hasTiledWindow || GlobalStates.screenLocked

    // Live size while the ring is being resized, written to the config on release
    property real ringSizeOverride: -1
    readonly property real ringSize: ringSizeOverride > 0 ? ringSizeOverride : (configEntry.ringSize ?? 380)
    readonly property real bandHeight: configEntry.height ?? 260
    readonly property real barsHeight: 240

    implicitWidth: isRing ? ringSize : screenWidth
    implicitHeight: isRing ? ringSize : (shaderStyle || isBlurred) ? bandHeight : barsHeight
    x: isRing ? targetX : 0
    y: isRing ? targetY : screenHeight - implicitHeight
    opacity: hiddenByTiled ? 0.0 : 1.0
    Behavior on opacity {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    draggable: isRing && placementStrategy === "free" && !Config.options.background.widgetsLocked
    hoverEnabled: isRing

    function restoreXYBinding() {
        root.x = Qt.binding(() => root.isRing ? root.targetX : 0);
        root.y = Qt.binding(() => root.isRing ? root.targetY : root.screenHeight - root.implicitHeight);
        root.z = Qt.binding(() => root.targetZ);
    }

    // Palettes: color1 and color2 carry the shape, color3 the accent (peaks, fallback cover)
    readonly property var themePalette: {
        const c = Appearance.m3colors;
        switch (root.style) {
            case "aurora": return [c.m3primary, c.m3tertiary, c.m3secondary];
            case "fluid":  return [c.m3primary, c.m3secondary, c.m3tertiary];
            case "ryoku":  return [c.m3primary, c.m3tertiary, c.m3secondary];
            case "ring": return [c.m3primary, c.m3tertiary, c.m3primaryContainer];
            case "dots": return [c.m3onBackground, c.m3primary, c.m3error];
            default: return [c.m3primary, c.m3primaryContainer, c.m3tertiary];
        }
    }
    readonly property var coverPalette: {
        // The most saturated cover colors, lifted so they read on any wallpaper
        const colors = Array.from(coverQuantizer.colors).sort((a, b) => b.hslSaturation - a.hslSaturation);
        if (colors.length < 3) return null;
        const lifted = colors.map(c => Qt.hsla(Math.max(c.hslHue, 0), Math.max(c.hslSaturation, 0.45), Math.min(Math.max(c.hslLightness, 0.62), 0.85), 1));
        return root.style === "dots" ? [root.themePalette[0], lifted[0], lifted[1]] : lifted.slice(0, 3);
    }
    readonly property var visualizerColors: (root.useCoverColors && root.coverPalette) ? root.coverPalette : root.themePalette

    // Cover art of the current track, cached like the media widget does
    readonly property MprisPlayer activePlayer: MprisController.activePlayer
    readonly property string artUrl: activePlayer?.trackArtUrl ?? ""
    readonly property bool needsCover: isRing || useCoverColors
    readonly property string artFilePath: `${Directories.coverArt}/${Qt.md5(artUrl)}`
    property bool coverDownloaded: false
    readonly property string coverUrl: {
        if (!root.needsCover || root.artUrl.length === 0) return "";
        if (root.artUrl.startsWith("file://")) return root.artUrl;
        return root.coverDownloaded ? Qt.resolvedUrl(root.artFilePath) : "";
    }

    onArtFilePathChanged: fetchCover()
    onNeedsCoverChanged: fetchCover()
    function fetchCover() {
        root.coverDownloaded = false;
        if (!root.needsCover || root.artUrl.length === 0 || root.artUrl.startsWith("file://")) return;
        coverDownloader.command = ["bash", "-c", '[ -f "$1" ] || curl -sSL "$2" -o "$1"', "_", root.artFilePath, root.artUrl];
        coverDownloader.running = true;
    }
    Process {
        id: coverDownloader
        onExited: root.coverDownloaded = true
    }
    ColorQuantizer {
        id: coverQuantizer
        source: root.useCoverColors ? root.coverUrl : ""
        depth: 2
        rescaleSize: 64
    }

    VisualizerEngine {
        id: levelEngine
        active: root.shaderStyle && !root.desktopCovered
        sensitivity: root.configEntry.sensitivity ?? 1
    }

    Loader {
        anchors.fill: parent
        active: root.style === "bars" && !root.hiddenByTiled
        sourceComponent: BarsVisualizer {}
    }

    Loader {
        anchors.fill: parent
        active: root.isBlurred && root.opacity > 0.01 && !root.desktopCovered
        sourceComponent: BlurredBarsVisualizer {}
    }

    Loader {
        anchors.fill: parent
        active: root.isUneri && !root.hiddenByTiled
        sourceComponent: UneriFluidRingVisualizer {}
    }

    Loader {
        anchors.fill: parent
        active: root.shaderStyle && !root.hiddenByTiled
        sourceComponent: Item {
            // Ring: the cover is rendered into a texture so the shader gets it already cropped
            Item {
                id: coverItem
                width: 512
                height: 512
                visible: root.isRing
                Image {
                    id: coverImage
                    anchors.fill: parent
                    source: root.isRing ? root.coverUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(512, 512)
                    asynchronous: true
                    smooth: true
                }
            }
            ShaderEffectSource {
                id: coverTexture
                sourceItem: coverItem
                hideSource: true
                visible: false
            }

            VisualizerShader {
                anchors.fill: parent
                style: root.style
                engine: levelEngine
                color1: root.visualizerColors[0]
                color2: root.visualizerColors[1]
                color3: root.visualizerColors[2]
                cover: coverTexture
                hasCover: coverImage.status === Image.Ready ? 1 : 0
            }
        }
    }

    ResizeHandler {
        anchorItem: root
        hoverActive: root.containsMouse
        locked: Config.options.background.widgetsLocked || !root.isRing
        currentWidth: root.ringSize
        resizeMode: "diagonal"
        onResized: newValue => root.ringSizeOverride = Math.round(Math.min(Math.max(newValue, 200), 900))
        onResizeFinished: {
            if (root.ringSizeOverride > 0) root.configEntry.ringSize = root.ringSizeOverride;
            root.ringSizeOverride = -1;
        }
    }

    // Caelestia-style wallpaper-blurred edge visualizer (part of the single Visualizer widget)
    component UneriFluidRingVisualizer: Item {
        id: uVis
        anchors.fill: parent
        readonly property real sens: root.configEntry.sensitivity ?? 1.0

        Canvas {
            id: uneriCanvas
            anchors.fill: parent
            property real phase: 0
            property real bass: 0
            property real mid: 0
            property real treble: 0
            property real energy: 0
            property var bands: []
            property var droplets: []

            Connections {
                target: GlobalStates
                function onVisualizerPointsChanged() {
                    const pts = GlobalStates.visualizerPoints ?? [];
                    const n = pts.length;
                    let b = 0, m = 0, t = 0;
                    if (n > 0) {
                        const c1 = Math.max(1, Math.floor(n * 0.25));
                        const c2 = Math.max(c1 + 1, Math.floor(n * 0.65));
                        for (let i = 0; i < n; i++) {
                            const v = Math.min(1, Math.max(0, ((pts[i] ?? 0) * uVis.sens) / 85.0));
                            if (i < c1) b += v;
                            else if (i < c2) m += v;
                            else t += v;
                        }
                        b /= c1;
                        m /= Math.max(1, c2 - c1);
                        t /= Math.max(1, n - c2);
                    }

                    const prevBass = uneriCanvas.bass;
                    uneriCanvas.bass = uneriCanvas.bass * 0.55 + b * 0.45;
                    uneriCanvas.mid = uneriCanvas.mid * 0.60 + m * 0.40;
                    uneriCanvas.treble = uneriCanvas.treble * 0.55 + t * 0.45;
                    uneriCanvas.energy = Math.max(uneriCanvas.bass, uneriCanvas.mid, uneriCanvas.treble);
                    if (n === 0 && uneriCanvas.energy < 0.02) {
                        uneriCanvas.bass = 0;
                        uneriCanvas.mid = 0;
                        uneriCanvas.treble = 0;
                        uneriCanvas.energy = 0;
                        uneriCanvas.droplets = [];
                        uneriCanvas.requestPaint();
                        return;
                    }
                    uneriCanvas.phase += 0.055 + uneriCanvas.energy * 0.08;

                    // Spawn fluid droplets on punchy bass hits
                    if (n > 0 && b - prevBass > 0.16 && b > 0.35 && uneriCanvas.droplets.length < 18) {
                        const nextDrops = uneriCanvas.droplets.slice();
                        for (let k = 0; k < 2; k++) {
                            nextDrops.push({
                                ang: Math.random() * Math.PI * 2,
                                dist: 0,
                                vel: 1.6 + b * 4.2,
                                r: 3.5 + Math.random() * 5.5,
                                life: 1.0
                            });
                        }
                        uneriCanvas.droplets = nextDrops;
                    }

                    // Advance droplets (spring outward then pull back in)
                    if (uneriCanvas.droplets.length > 0) {
                        const alive = [];
                        for (const d of uneriCanvas.droplets) {
                            d.dist += d.vel;
                            d.vel -= 0.18;
                            d.life -= 0.032;
                            if (d.life > 0 && d.dist > -6) alive.push(d);
                        }
                        uneriCanvas.droplets = alive;
                    }

                    uneriCanvas.requestPaint();
                }
            }

            Timer {
                interval: 40
                repeat: true
                running: (GlobalStates.visualizerPoints ?? []).length === 0
                    && (uneriCanvas.energy > 0.015 || uneriCanvas.droplets.length > 0)
                onTriggered: {
                    uneriCanvas.bass *= 0.72;
                    uneriCanvas.mid *= 0.72;
                    uneriCanvas.treble *= 0.72;
                    uneriCanvas.energy = Math.max(uneriCanvas.bass, uneriCanvas.mid, uneriCanvas.treble);
                    if (uneriCanvas.energy < 0.015) {
                        uneriCanvas.bass = 0;
                        uneriCanvas.mid = 0;
                        uneriCanvas.treble = 0;
                        uneriCanvas.energy = 0;
                        uneriCanvas.droplets = [];
                    } else if (uneriCanvas.droplets.length > 0) {
                        const alive = [];
                        for (const d of uneriCanvas.droplets) {
                            d.life -= 0.12;
                            if (d.life > 0) alive.push(d);
                        }
                        uneriCanvas.droplets = alive;
                    }
                    uneriCanvas.requestPaint();
                }
            }

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const w = width;
                const h = height;
                if (w <= 0 || h <= 0) return;
                if (uneriCanvas.energy < 0.015 && uneriCanvas.droplets.length === 0) return;

                const cx = w / 2;
                const cy = h / 2;
                const baseR = Math.min(w, h) * 0.34;
                const col1 = root.visualizerColors[0] ?? Appearance.colors.colPrimary;
                const col2 = root.visualizerColors[1] ?? Appearance.colors.colTertiary;

                // Soft outer aura
                const aura = ctx.createRadialGradient(cx, cy, baseR * 0.65, cx, cy, baseR * 1.38);
                aura.addColorStop(0.0, "rgba(0,0,0,0)");
                aura.addColorStop(0.6, Qt.rgba(col1.r, col1.g, col1.b, 0.22 * uneriCanvas.energy));
                aura.addColorStop(1.0, "rgba(0,0,0,0)");
                ctx.fillStyle = aura;
                ctx.beginPath();
                ctx.arc(cx, cy, baseR * 1.38, 0, Math.PI * 2);
                ctx.fill();

                // Organic thick liquid oil ring: bass warps bottom, treble ripples top
                const steps = 72;
                ctx.beginPath();
                for (let i = 0; i <= steps; i++) {
                    const ang = (i / steps) * Math.PI * 2;
                    const bottomWeight = Math.max(0, Math.sin(ang));
                    const topWeight = Math.max(0, -Math.sin(ang));
                    const swell =
                        bottomWeight * uneriCanvas.bass * 34 * Math.cos(ang * 3 + uneriCanvas.phase)
                        + topWeight * uneriCanvas.treble * 24 * Math.sin(ang * 6 - uneriCanvas.phase * 1.6)
                        + uneriCanvas.mid * 14 * Math.sin(ang * 4 + uneriCanvas.phase * 1.1);
                    const r = baseR + swell;
                    const px = cx + Math.cos(ang) * r;
                    const py = cy + Math.sin(ang) * r;
                    if (i === 0) ctx.moveTo(px, py);
                    else ctx.lineTo(px, py);
                }
                ctx.closePath();

                const ringGrad = ctx.createLinearGradient(0, 0, w, h);
                ringGrad.addColorStop(0.0, Qt.rgba(col2.r, col2.g, col2.b, 0.94));
                ringGrad.addColorStop(0.5, Qt.rgba(col1.r, col1.g, col1.b, 0.96));
                ringGrad.addColorStop(1.0, Qt.rgba(col2.r, col2.g, col2.b, 0.94));
                ctx.strokeStyle = ringGrad;
                ctx.lineWidth = 10 + uneriCanvas.bass * 12;
                ctx.lineJoin = "round";
                ctx.stroke();

                // Glossy inner specular rim
                ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.28 + uneriCanvas.energy * 0.25);
                ctx.lineWidth = 2.5;
                ctx.stroke();

                // Orbiting flung droplets
                for (const d of uneriCanvas.droplets) {
                    const dr = baseR + Math.max(0, d.dist);
                    const dx = cx + Math.cos(d.ang) * dr;
                    const dy = cy + Math.sin(d.ang) * dr;
                    ctx.fillStyle = Qt.rgba(col2.r, col2.g, col2.b, Math.min(1, d.life * 0.92));
                    ctx.beginPath();
                    ctx.arc(dx, dy, d.r * d.life, 0, Math.PI * 2);
                    ctx.fill();
                }
            }
        }
    }

    component BlurredBarsVisualizer: Item {
        id: bVis
        anchors.fill: parent
        readonly property real sens: root.configEntry.sensitivity ?? 1.0

        Item {
            id: barsMask
            anchors.fill: parent
            visible: !root.wallpaperItem
            layer.enabled: !!root.wallpaperItem

            Canvas {
                id: blurredCanvas
                anchors.fill: parent
                renderStrategy: Canvas.Cooperative
                property var smoothLevels: []

                Connections {
                    target: GlobalStates
                    function onVisualizerPointsChanged() {
                        const pts = GlobalStates.visualizerPoints ?? [];
                        const count = 48;
                        let next = blurredCanvas.smoothLevels.length === count
                            ? blurredCanvas.smoothLevels.slice()
                            : new Array(count).fill(0);
                        for (let i = 0; i < count; i++) {
                            let target = 0;
                            if (pts.length > 0) {
                                const half = count / 2;
                                const distFromCenter = Math.abs(i - (half - 0.5)) / half;
                                const idx = Math.min(pts.length - 1, Math.floor(distFromCenter * pts.length));
                                target = Math.min(1, Math.max(0, ((pts[idx] ?? 0) * bVis.sens) / 90.0));
                            }
                            next[i] = next[i] * 0.62 + target * 0.38;
                        }
                        blurredCanvas.smoothLevels = next;
                        blurredCanvas.requestPaint();
                    }
                }

                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const w = width;
                    const h = height;
                    if (w <= 0 || h <= 0) return;
                    const count = 48;
                    const levels = smoothLevels.length === count ? smoothLevels : new Array(count).fill(0);
                    const gap = 5;
                    const barW = Math.max(4, (w - gap * (count + 1)) / count);
                    const radius = Math.min(barW / 2, 8);
                    ctx.fillStyle = root.wallpaperItem ? "#ffffff" : Appearance.colors.colPrimary;
                    ctx.globalAlpha = 1.0;

                    for (let i = 0; i < count; i++) {
                        const bh = Math.max(6, levels[i] * (h - 10));
                        const x = gap + i * (barW + gap);
                        const y = h - bh;
                        ctx.beginPath();
                        ctx.roundedRect(x, y, barW, bh + radius, radius, radius);
                        ctx.fill();
                    }
                }
            }
        }

        Loader {
            anchors.fill: parent
            active: !!root.wallpaperItem
            sourceComponent: Item {
                anchors.fill: parent

                ShaderEffectSource {
                    id: wallSlice
                    sourceItem: root.wallpaperItem
                    sourceRect: Qt.rect(0, Math.max(0, root.screenHeight - root.implicitHeight), root.screenWidth, root.implicitHeight)
                    visible: false
                }

                FastBlur {
                    id: blurredSlice
                    anchors.fill: parent
                    source: wallSlice
                    radius: 42
                    visible: false
                    layer.enabled: true
                }

                OpacityMask {
                    anchors.fill: parent
                    source: blurredSlice
                    maskSource: barsMask
                    opacity: 0.96
                }

                OpacityMask {
                    anchors.fill: parent
                    source: Rectangle {
                        width: bVis.width
                        height: bVis.height
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: ColorUtils.transparentize(Appearance.m3colors.m3tertiary, 0.55) }
                            GradientStop { position: 1.0; color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.45) }
                        }
                    }
                    maskSource: barsMask
                    opacity: 0.55
                }
            }
        }
    }

    // Original visualizer: one rounded bar per 12 px of screen width.
    // Rendered in a single Canvas with exponential smoothing instead of 160
    // individual QML Rectangle + NumberAnimation bindings (~10x lower CPU).
    component BarsVisualizer: Item {
        id: bars

        readonly property list<real> points: GlobalStates.visualizerPoints

        property real barWidth: 4
        property real barSpacing: 8
        property real maxBarHeight: 220
        property real maxVisualizerValue: 1000
        property real smoothingDuration: 150

        readonly property int barCount: Math.max(1, Math.floor(root.screenWidth / (barWidth + barSpacing)))

        property var targetHeights: []
        property var displayHeights: []
        property real activityOpacity: 0
        Behavior on activityOpacity {
            NumberAnimation { duration: 500; easing.type: Easing.OutCubic }
        }

        Timer {
            id: silenceTimer
            interval: 1000
            onTriggered: bars.activityOpacity = 0
        }

        onPointsChanged: {
            if (root.desktopCovered) {
                barsAnimTimer.running = false;
                return;
            }
            const raw = points;
            const count = bars.barCount;
            if (!raw || raw.length === 0) {
                bars.targetHeights = new Array(count).fill(bars.barWidth);
                return;
            }

            let hasSignal = false;
            const rawLenM1 = raw.length - 1;
            const mapped = new Array(count);
            for (let i = 0; i < count; i++) {
                const progress = i / (count - 1 || 1);
                const relPos = progress * rawLenM1;
                const low = Math.floor(relPos);
                const high = Math.ceil(relPos);
                const mix = relPos - low;
                const val = (raw[low] * (1 - mix)) + (raw[high] * (high < raw.length ? mix : 0));
                if (val > 0) hasSignal = true;
                mapped[i] = val;
            }

            const targets = new Array(count);
            const sW = 0.2;
            const invMax = bars.maxBarHeight / Math.max(1, bars.maxVisualizerValue);
            for (let j = 0; j < count; j++) {
                const p = mapped[j > 0 ? j - 1 : 0];
                const n = mapped[j + 1 < count ? j + 1 : count - 1];
                const sm = (p * sW) + (mapped[j] * (1.0 - 2 * sW)) + (n * sW);
                targets[j] = Math.max(bars.barWidth, sm * invMax);
            }
            bars.targetHeights = targets;

            if (hasSignal) {
                bars.activityOpacity = 1.0;
                silenceTimer.restart();
                barsAnimTimer.running = true;
            }
        }

        Timer {
            id: barsAnimTimer
            interval: 33 // ~30 fps smooth exponential easing
            repeat: true
            running: false
            onTriggered: {
                if (root.desktopCovered) {
                    barsAnimTimer.running = false;
                    return;
                }
                const count = bars.barCount;
                let cur = bars.displayHeights;
                if (!cur || cur.length !== count) {
                    cur = new Array(count).fill(bars.barWidth);
                }
                const tgt = bars.targetHeights;
                const alpha = 0.35;
                let moving = false;
                for (let i = 0; i < count; i++) {
                    const goal = (tgt && i < tgt.length) ? tgt[i] : bars.barWidth;
                    const diff = goal - cur[i];
                    if (Math.abs(diff) > 0.35) {
                        cur[i] += diff * alpha;
                        moving = true;
                    } else {
                        cur[i] = goal;
                    }
                }
                bars.displayHeights = cur;
                barsCanvas.requestPaint();
                if (!moving && bars.activityOpacity <= 0.01) {
                    barsAnimTimer.running = false;
                }
            }
        }

        Canvas {
            id: barsCanvas
            anchors.fill: parent
            opacity: bars.activityOpacity
            renderStrategy: Canvas.Cooperative

            onPaint: {
                const ctx = getContext("2d");
                if (!ctx || width <= 0 || height <= 0) return;
                ctx.reset();
                const cur = bars.displayHeights;
                const count = bars.barCount;
                if (!cur || cur.length === 0 || bars.activityOpacity <= 0.01) return;

                const bw = bars.barWidth;
                const step = bw + bars.barSpacing;
                const totalW = count * bw + (count - 1) * bars.barSpacing;
                const startX = (width - totalW) * 0.5;
                const r = bw * 0.5;
                const maxH = Math.max(1, bars.maxBarHeight);
                const c1 = Appearance.colors.colPrimary;
                const c0 = Appearance.colors.colPrimaryContainer;

                // Single shared gradient + single batched path fill (~15x faster than 160 separate fills)
                const grad = ctx.createLinearGradient(0, height, 0, Math.max(0, height - maxH));
                grad.addColorStop(0.0, c0);
                grad.addColorStop(1.0, c1);
                ctx.fillStyle = grad;

                ctx.beginPath();
                for (let i = 0; i < count; i++) {
                    const h = Math.min(height, Math.max(bw, cur[i] ?? bw));
                    const x = startX + i * step;
                    const y = height - h;
                    ctx.moveTo(x, height);
                    ctx.lineTo(x, y + r);
                    ctx.arc(x + r, y + r, r, Math.PI, 0, false);
                    ctx.lineTo(x + bw, height);
                    ctx.closePath();
                }
                ctx.fill();
            }
        }
    }
}
