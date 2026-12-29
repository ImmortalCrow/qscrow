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
    readonly property bool shaderStyle: ["aurora", "ring", "dots", "mirror"].includes(style)
    readonly property bool isRing: style === "ring"
    readonly property bool useCoverColors: shaderStyle && (configEntry.colorSource ?? "theme") === "cover"
    readonly property bool autoHide: configEntry.autoHide ?? false
    readonly property bool hasTiledWindow: {
        if (!root.autoHide) return false;
        const mon = Hyprland.monitors.values.find(m => m.name === root.screenName) ?? Hyprland.focusedMonitor;
        const wsId = mon?.activeWorkspace?.id;
        if (wsId === undefined) return false;
        const wins = HyprlandData.windowList ?? [];
        for (let i = 0; i < wins.length; i++) {
            const w = wins[i];
            if (!w || w.hidden || w.mapped === false) continue;
            if (w.workspace?.id === wsId && !w.floating)
                return true;
        }
        return false;
    }
    readonly property bool hiddenByTiled: root.autoHide && root.hasTiledWindow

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
        active: root.shaderStyle
        sensitivity: root.configEntry.sensitivity ?? 1
    }

    Loader {
        anchors.fill: parent
        active: root.style === "bars" && !root.hiddenByTiled
        sourceComponent: BarsVisualizer {}
    }

    Loader {
        anchors.fill: parent
        active: root.isBlurred && root.opacity > 0.01
        sourceComponent: BlurredBarsVisualizer {}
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

    // Original visualizer: one rounded Rectangle per 12 px of screen width
    component BarsVisualizer: Item {
        id: bars

        readonly property list<real> points: GlobalStates.visualizerPoints

        property real barWidth: 4
        property real barSpacing: 8
        property real maxBarHeight: 220
        property real maxVisualizerValue: 1000
        property real smoothingDuration: 150

        readonly property int barCount: Math.max(1, Math.floor(root.screenWidth / (barWidth + barSpacing)))

        readonly property var smoothedPoints: {
            let raw = points
            if (!raw || raw.length === 0) return Array(barCount).fill(0)
            let count = barCount
            let mapped = new Array(count)
            let rawLenM1 = raw.length - 1

            for (let i = 0; i < count; i++) {
                let progress = i / (count - 1 || 1)
                let relPos = progress * rawLenM1
                let low = Math.floor(relPos)
                let high = Math.ceil(relPos)
                let mix = relPos - low
                mapped[i] = (raw[low] * (1 - mix)) + (raw[high] * (high < raw.length ? mix : 0))
            }

            let smoothed = new Array(count)
            let sW = 0.2
            for (let j = 0; j < count; j++) {
                let p = mapped[Math.max(0, j - 1)]
                let n = mapped[Math.min(count - 1, j + 1)]
                smoothed[j] = (p * sW) + (mapped[j] * (1.0 - 2 * sW)) + (n * sW)
            }
            return smoothed
        }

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
            if (points.some(p => p > 0)) {
                bars.activityOpacity = 1.0
                silenceTimer.restart()
            }
        }

        Row {
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: bars.barSpacing
            opacity: bars.activityOpacity

            Behavior on opacity {
                NumberAnimation { duration: 400; easing.type: Easing.OutCubic }
            }

            Repeater {
                model: bars.barCount
                Rectangle {
                    required property int index
                    width: bars.barWidth
                    property real pointValue: {
                        const v = bars.smoothedPoints[index] ?? 0
                        return Math.max(bars.barWidth, (v / bars.maxVisualizerValue) * bars.maxBarHeight)
                    }
                    height: pointValue
                    topLeftRadius: bars.barWidth / 2
                    topRightRadius: bars.barWidth / 2
                    anchors.bottom: parent.bottom

                    property real intensity: pointValue / bars.maxBarHeight
                    color: Qt.rgba(
                        Appearance.colors.colPrimary.r * intensity + Appearance.colors.colPrimaryContainer.r * (1 - intensity),
                        Appearance.colors.colPrimary.g * intensity + Appearance.colors.colPrimaryContainer.g * (1 - intensity),
                        Appearance.colors.colPrimary.b * intensity + Appearance.colors.colPrimaryContainer.b * (1 - intensity),
                        1
                    )

                    Behavior on height {
                        NumberAnimation { duration: bars.smoothingDuration; easing.type: Easing.OutQuad }
                    }
                }
            }
        }
    }
}
