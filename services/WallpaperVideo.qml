pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

/**
 * Shared playback clock for in-shell wallpaper video previews.
 *
 * Qt's VideoOutput does not let QML elements share a VideoSink, so preview
 * surfaces follow the elapsed time of this singleton instead of starting from
 * zero when created.
 */
Singleton {
    id: root

    readonly property string desktopRawSource: {
        if (Wallpapers.previewPath.length > 0 && Images.isVideoPath(Wallpapers.previewPath))
            return Wallpapers.previewPath;
        return Config.options.background.wallpaperPath;
    }
    readonly property string lockRawSource: Config.options.background.lockWall !== ""
        ? Config.options.background.lockWall
        : Config.options.background.wallpaperPath
    readonly property bool lockSharesDesktop: root.lockRawSource === root.desktopRawSource

    property double desktopEpoch: Date.now()
    property double lockEpoch: Date.now()
    property double desktopElapsed: 0
    property double lockElapsed: 0
    property double pausedAt: 0
    readonly property bool paused: LiveWallpaper.paused

    onDesktopRawSourceChanged: {
        root.desktopEpoch = Date.now();
        root.desktopElapsed = 0;
    }
    onLockRawSourceChanged: {
        root.lockEpoch = Date.now();
        root.lockElapsed = 0;
    }
    onPausedChanged: {
        const now = Date.now();
        if (root.paused) {
            root.pausedAt = now;
        } else if (root.pausedAt > 0) {
            const delta = now - root.pausedAt;
            root.desktopEpoch += delta;
            root.lockEpoch += delta;
            root.pausedAt = 0;
        }
    }

    function restart(): void {
        const now = Date.now();
        root.desktopEpoch = now;
        root.lockEpoch = now;
        root.desktopElapsed = 0;
        root.lockElapsed = 0;
        root.pausedAt = 0;
    }

    IpcHandler {
        target: "wallpaperVideo"
        function restart(): void { root.restart() }
        function status(): string {
            return JSON.stringify({
                desktopSource: root.desktopRawSource,
                lockSource: root.lockRawSource,
                desktopElapsed: root.desktopElapsed,
                lockElapsed: root.lockElapsed,
                paused: root.paused
            });
        }
    }

    Timer {
        interval: 100
        repeat: true
        running: !root.paused && (Images.isVideoPath(root.desktopRawSource) || Images.isVideoPath(root.lockRawSource))
        onTriggered: {
            const now = Date.now();
            root.desktopElapsed = now - root.desktopEpoch;
            root.lockElapsed = now - root.lockEpoch;
        }
    }
}
