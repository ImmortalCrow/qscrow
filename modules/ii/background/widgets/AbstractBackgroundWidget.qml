import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets.widgetCanvas
import qs.services

AbstractWidget {
    id: root

    required property string configEntryName
    required property int screenWidth
    required property int screenHeight
    required property int scaledScreenWidth
    required property int scaledScreenHeight
    required property real wallpaperScale

    property Item wallpaperItem: null

    readonly property string lockWidgetKey: {
        if (configEntryName === "customImages") return "customImage";
        if (configEntryName === "stickers") return "sticker";
        return configEntryName;
    }
    property bool visibleWhenLocked: Config.options.lock.showWidgets
        && !(Config.options.lock.hiddenWidgets ?? []).includes(lockWidgetKey)
    property var configEntry: Config.options.background.widgets[configEntryName]
    property string placementStrategy: configEntry?.placementStrategy ?? "free"
    property real targetX: Math.max(0, Math.min(configEntry?.x ?? 0, scaledScreenWidth - width))
    property real targetY : Math.max(0, Math.min(configEntry?.y ?? 0, scaledScreenHeight - height))
    property real targetZ: configEntry?.z ?? 0
    x: targetX
    y: targetY
    z: targetZ
    visible: opacity > 0
    opacity: (GlobalStates.screenLocked && !visibleWhenLocked) ? 0 : 1
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
    scale: (draggable && containsPress) ? 1.05 : 1
    Behavior on scale {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    draggable: placementStrategy === "free" && !Config.options.background.widgetsLocked

    function requestDelete() {
        Config.options.background.widgets[root.configEntryName].enable = false
    }
    function restoreXYBinding() {
        root.x = Qt.binding(() => root.targetX);
        root.y = Qt.binding(() => root.targetY);
        root.z = Qt.binding(() => root.targetZ);
    }

    function commitPosition() {
        if (!configEntry) return;
        configEntry.x = root.x;
        configEntry.y = root.y;
        configEntry.z = root.z;
        root.targetX = Qt.binding(() => Math.max(0, Math.min(configEntry?.x ?? 0, scaledScreenWidth - width)));
        root.targetY = Qt.binding(() => Math.max(0, Math.min(configEntry?.y ?? 0, scaledScreenHeight - height)));
        root.targetZ = Qt.binding(() => configEntry?.z ?? 0);
        root.restoreXYBinding();
    }

    onReleased: root.commitPosition()

    property bool needsColText: false
    property color dominantColor: Appearance.colors.colPrimary
    property bool dominantColorIsDark: dominantColor.hslLightness < 0.5
    property color colText: {
        const onNormalBackground = (GlobalStates.screenLocked && Config.options.lock.blur.enable)
        const adaptiveColor = ColorUtils.colorWithLightness(Appearance.colors.colPrimary, (dominantColorIsDark ? 0.8 : 0.12))
        return onNormalBackground ? Appearance.colors.colOnLayer0 : adaptiveColor;
    }

    property bool wallpaperIsVideo: Config.options.background.wallpaperPath.endsWith(".mp4") || Config.options.background.wallpaperPath.endsWith(".webm") || Config.options.background.wallpaperPath.endsWith(".mkv") || Config.options.background.wallpaperPath.endsWith(".avi") || Config.options.background.wallpaperPath.endsWith(".mov")
    property string wallpaperPath: wallpaperIsVideo ? Config.options.background.thumbnailPath : Config.options.background.wallpaperPath
    
    onWallpaperPathChanged: refreshPlacementIfNeeded()
    onPlacementStrategyChanged: refreshPlacementIfNeeded()
    Connections {
        target: Config
        function onReadyChanged() { refreshPlacementIfNeeded() }
    }
    Connections {
        target: CoreBinary
        function onReadyChanged() { refreshPlacementIfNeeded() }
    }
    function refreshPlacementIfNeeded() {
        if (!Config.ready || !CoreBinary.ready) return;
        if (root.placementStrategy === "free" && !root.needsColText) return;
        leastBusyRegionProc.wallpaperPath = root.wallpaperPath;
        leastBusyRegionProc.running = false;
        leastBusyRegionProc.running = true;
    }
    Process {
        id: leastBusyRegionProc
        property string wallpaperPath: root.wallpaperPath
        // TODO: make these less arbitrary
        property int contentWidth: 300
        property int contentHeight: 300
        property int horizontalPadding: 200
        property int verticalPadding: 200
        command: {
            const commonArgs = [
                "--screen-width", String(Math.round(root.scaledScreenWidth)),
                "--screen-height", String(Math.round(root.scaledScreenHeight)),
                "--width", String(contentWidth),
                "--height", String(contentHeight),
                "--horizontal-padding", String(horizontalPadding),
                "--vertical-padding", String(verticalPadding),
                wallpaperPath,
                ...(root.placementStrategy === "mostBusy" ? ["--busiest"] : [])
            ];
            return CoreBinary.command(
                ["least-busy-region"].concat(commonArgs),
                [Quickshell.shellPath("scripts/images/least-busy-region-venv.sh")].concat(commonArgs)
            );
        }
        stdout: StdioCollector {
            id: leastBusyRegionOutputCollector
            onStreamFinished: {
                const output = leastBusyRegionOutputCollector.text;
                if (output.length === 0) return;
                try {
                    const parsedContent = JSON.parse(output);
                    root.dominantColor = parsedContent.dominant_color || Appearance.colors.colPrimary;
                    if (root.placementStrategy === "free") return;
                    root.targetX = parsedContent.center_x * root.wallpaperScale - root.width / 2;
                    root.targetY  = parsedContent.center_y * root.wallpaperScale - root.height / 2;
                } catch (e) {
                    console.warn("[AbstractBackgroundWidget] Failed to parse region JSON:", e);
                }
            }
        }
    }
}