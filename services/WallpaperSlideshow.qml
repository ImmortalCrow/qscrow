pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Automated Wallpaper Slideshow / Rotation (inspired by ML4W wallpaper-automation).
 * Cycles through static wallpapers in the configured folder on a timer, with smart
 * pause on fullscreen apps, lockscreen, or battery power.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.ready && (Config.options?.background?.slideshow?.enable ?? false)
    readonly property int intervalMinutes: Math.max(1, Math.min(180, Config.options?.background?.slideshow?.intervalMinutes ?? 15))
    readonly property bool shuffle: Config.options?.background?.slideshow?.shuffle ?? true
    readonly property bool pauseOnFullscreen: Config.options?.background?.slideshow?.pauseOnFullscreen ?? true
    readonly property bool pauseOnBattery: Config.options?.background?.slideshow?.pauseOnBattery ?? false
    readonly property string configuredFolder: {
        let f = String(Config.options?.background?.slideshow?.folder ?? "").trim();
        if (f.startsWith("~")) f = `${FileUtils.trimFileProtocol(Directories.home)}${f.slice(1)}`;
        return FileUtils.trimFileProtocol(f).replace(/\/+$/, "")
            || FileUtils.trimFileProtocol(`${Directories.pictures}/Wallpapers`);
    }

    property bool _pendingManual: false
    property int _seqIndex: 0

    function _shouldPauseAuto() {
        if (GlobalStates.screenLocked) return true;
        if (root.pauseOnBattery && Battery.available && !Battery.isPluggedIn) return true;
        if (root.pauseOnFullscreen) {
            for (const s of Quickshell.screens) {
                const mon = WM.monitorFor(s);
                if (mon && WM.fullscreenOnMonitor(mon.name)) return true;
            }
        }
        return false;
    }

    function next(manual) {
        if (!manual && root._shouldPauseAuto()) return;
        if (scanProc.running) return;
        root._pendingManual = Boolean(manual);
        scanProc.command = ["python3", "-c",
            "import json, os, sys\n"
            + "d = sys.argv[1]\n"
            + "exts = {'.jpg', '.jpeg', '.png', '.webp', '.avif', '.bmp'}\n"
            + "if not os.path.isdir(d): print('[]'); raise SystemExit(0)\n"
            + "files = [os.path.join(d, f) for f in sorted(os.listdir(d)) if os.path.splitext(f)[1].lower() in exts and os.path.isfile(os.path.join(d, f))]\n"
            + "print(json.dumps(files))\n",
            root.configuredFolder];
        scanProc.running = true;
    }

    function toggle() {
        if (!Config.ready) return;
        const nextVal = !Config.options.background.slideshow.enable;
        Config.options.background.slideshow.enable = nextVal;
        ToastService.show(
            Translation.tr("Wallpaper Slideshow"),
            nextVal
                ? Translation.tr("Enabled (every %1m)").arg(root.intervalMinutes)
                : Translation.tr("Disabled"),
            "slideshow",
            "info",
            2000
        );
    }

    Timer {
        id: rotateTimer
        interval: root.intervalMinutes * 60 * 1000
        repeat: true
        running: root.enabled
        onTriggered: root.next(false)
    }

    Process {
        id: scanProc
        stdout: StdioCollector {
            onStreamFinished: {
                let files = [];
                try {
                    files = JSON.parse(text);
                } catch (e) {
                    files = [];
                }
                if (!Array.isArray(files) || files.length === 0) {
                    if (root._pendingManual) {
                        ToastService.show(
                            Translation.tr("Wallpaper Slideshow"),
                            Translation.tr("No images found in %1").arg(root.configuredFolder),
                            "wallpaper",
                            "warning"
                        );
                    }
                    return;
                }
                const current = FileUtils.trimFileProtocol(String(Config.options?.background?.wallpaperPath ?? ""));
                const orig = FileUtils.trimFileProtocol(String(Config.options?.background?.originalWallpaperPath ?? ""));
                const candidates = files.filter(f => f !== current && f !== orig);
                const pool = candidates.length > 0 ? candidates : files;

                let chosen = "";
                if (root.shuffle) {
                    chosen = pool[Math.floor(Math.random() * pool.length)];
                } else {
                    const curIdx = files.indexOf(orig || current);
                    root._seqIndex = curIdx >= 0 ? (curIdx + 1) % files.length : (root._seqIndex % files.length);
                    chosen = files[root._seqIndex];
                    root._seqIndex = (root._seqIndex + 1) % files.length;
                }

                if (chosen) {
                    Wallpapers.apply(chosen, Appearance.m3colors.darkmode);
                    if (root._pendingManual) {
                        ToastService.show(
                            Translation.tr("Next Wallpaper"),
                            chosen.split("/").pop(),
                            "wallpaper",
                            "info",
                            1800
                        );
                    }
                }
            }
        }
    }

    CompositorGlobalShortcut {
        name: "wallpaperNext"
        description: "Switch to next wallpaper"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.next(true);
        }
    }

    IpcHandler {
        target: "wallpaperSlideshow"
        function toggle(): void { root.toggle(); }
        function next(): void { root.next(true); }
    }
}
