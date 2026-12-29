pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.modules.common

/**
 * Automatic Solar / Scheduled Light & Dark theme switcher
 * (inspired by caelestia-dots-kde Solar/KMYC auto-scheme).
 * Uses live Sunrise & Sunset from PrayerTimes when mode === "solar",
 * or user-specified HH:MM times when mode === "fixed".
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.appearance?.solarTheme?.enable ?? false
    readonly property string mode: Config.options?.appearance?.solarTheme?.mode ?? "solar"
    readonly property string fixedLightTime: Config.options?.appearance?.solarTheme?.lightTime ?? "07:00"
    readonly property string fixedDarkTime: Config.options?.appearance?.solarTheme?.darkTime ?? "19:00"

    property string lastAppliedMode: ""
    property real lastSwitchMs: 0

    function parseMinutes(hhmm, fallbackMin) {
        const m = String(hhmm ?? "").match(/(\d{1,2}):(\d{2})/);
        if (!m) return fallbackMin;
        return parseInt(m[1], 10) * 60 + parseInt(m[2], 10);
    }

    function resolvedBoundaries() {
        if (root.mode === "fixed") {
            return {
                lightMin: root.parseMinutes(root.fixedLightTime, 7 * 60),
                darkMin: root.parseMinutes(root.fixedDarkTime, 19 * 60)
            };
        }
        // Pull real Sunrise & Maghrib/Sunset minutes from PrayerTimes
        const pt = PrayerTimes.prayerTimes;
        const sr = (pt && typeof pt.sunriseMin === "number" && pt.sunriseMin > 0) ? pt.sunriseMin : (6 * 60 + 30);
        const ss = (pt && typeof pt.maghribMin === "number" && pt.maghribMin > 0) ? pt.maghribMin : (18 * 60 + 30);
        return { lightMin: sr, darkMin: ss };
    }

    function evaluate() {
        if (!root.enabled || !Config.ready) return;
        const now = new Date();
        const nowMin = now.getHours() * 60 + now.getMinutes();
        const b = root.resolvedBoundaries();
        const shouldBeLight = (nowMin >= b.lightMin && nowMin < b.darkMin);
        const desired = shouldBeLight ? "light" : "dark";
        const currentlyDark = Appearance.m3colors.darkmode;
        const current = currentlyDark ? "dark" : "light";

        if (desired === current) {
            root.lastAppliedMode = desired;
            return;
        }
        const t = Date.now();
        if (t - root.lastSwitchMs < 45000) return;
        root.lastSwitchMs = t;
        root.lastAppliedMode = desired;
        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", desired, "--noswitch"]);
        ToastService.show(
            desired === "light" ? Translation.tr("Switched to Light Mode") : Translation.tr("Switched to Dark Mode"),
            root.mode === "solar" ? Translation.tr("Solar schedule") : Translation.tr("Fixed schedule"),
            desired === "light" ? "light_mode" : "dark_mode",
            "info",
            2400
        );
    }

    onEnabledChanged: if (enabled) evaluateTimer.restart()
    onModeChanged: if (enabled) evaluateTimer.restart()
    onFixedLightTimeChanged: if (enabled) evaluateTimer.restart()
    onFixedDarkTimeChanged: if (enabled) evaluateTimer.restart()

    Timer {
        id: evaluateTimer
        interval: 60000
        repeat: true
        running: root.enabled
        triggeredOnStart: true
        onTriggered: root.evaluate()
    }
}
