pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.modules.common
import qs.modules.common.functions

/**
 * Hardware state OSD toasts (inspired by unexistedname/end4-pC & eoNaho/end4-pC).
 * Displays clean non-intrusive status toasts when:
 * - Caps Lock or Num Lock toggles (works across both laptop & USB keyboards)
 * - AC Charger is plugged in / unplugged
 * - Power Profile changes (Power Saver / Balanced / Performance)
 * - Microphone is muted / unmuted
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.osd?.hardwareToasts ?? true
    property bool ready: false
    property bool _primed: false

    // Startup grace timer so initial property hydration never fires spurious toasts
    Timer {
        id: primeTimer
        interval: 2500
        repeat: false
        running: true
        onTriggered: {
            root._lastPlugged = Battery.isPluggedIn;
            root._lastProfile = PowerProfiles.profile;
            root._lastMicMuted = Audio.inputMuted;
            root._primed = true;
            root.ready = true;
        }
    }

    property bool _lastPlugged: false
    property int _lastProfile: -1
    property bool _lastMicMuted: false

    // Charger plug / unplug
    Connections {
        target: Battery
        function onIsPluggedInChanged() {
            if (!root._primed || !root.enabled || !Battery.available) return;
            const nowPlugged = Battery.isPluggedIn;
            if (nowPlugged === root._lastPlugged) return;
            root._lastPlugged = nowPlugged;
            const pct = Math.round((Battery.percentage ?? 0) * 100);
            if (nowPlugged) {
                ToastService.show(
                    Translation.tr("Charger Connected"),
                    Translation.tr("Battery at %1%").arg(pct),
                    "battery_charging_full",
                    "success",
                    2200
                );
            } else {
                ToastService.show(
                    Translation.tr("On Battery Power"),
                    Translation.tr("Battery at %1%").arg(pct),
                    "battery_5_bar",
                    "info",
                    2200
                );
            }
        }
    }

    // Power profile changes
    Connections {
        target: PowerProfiles
        function onProfileChanged() {
            if (!root._primed || !root.enabled) return;
            const p = PowerProfiles.profile;
            if (p === root._lastProfile) return;
            root._lastProfile = p;
            let label = Translation.tr("Balanced");
            let icon = "balance";
            let kind = "info";
            if (p === PowerProfile.PowerSaver) {
                label = Translation.tr("Power Saver");
                icon = "eco";
                kind = "success";
            } else if (p === PowerProfile.Performance) {
                label = Translation.tr("Performance");
                icon = "speed";
                kind = "warning";
            }
            ToastService.show(Translation.tr("Power Profile"), label, icon, kind, 2000);
        }
    }

    // Mic mute / unmute
    Connections {
        target: Audio
        function onInputMutedChanged() {
            if (!root._primed || !root.enabled || !Audio.ready) return;
            const muted = Audio.inputMuted;
            if (muted === root._lastMicMuted) return;
            root._lastMicMuted = muted;
            ToastService.show(
                muted ? Translation.tr("Microphone Muted") : Translation.tr("Microphone Live"),
                "",
                muted ? "mic_off" : "mic",
                muted ? "warning" : "success",
                1800
            );
        }
    }

    // Caps Lock / Num Lock sysfs LED watcher (only runs when enabled)
    Process {
        id: ledWatcher
        running: root.enabled && root._primed
        command: ["python3", `${FileUtils.trimFileProtocol(Directories.scriptPath)}/hw-led-watcher.py`]
        stdout: SplitParser {
            onRead: line => {
                if (!root.enabled) return;
                try {
                    const ev = JSON.parse(line);
                    if (ev.kind === "capslock") {
                        ToastService.show(
                            ev.on ? Translation.tr("Caps Lock ON") : Translation.tr("Caps Lock OFF"),
                            "",
                            "keyboard_capslock",
                            ev.on ? "warning" : "info",
                            1400
                        );
                    }
                } catch (_) {}
            }
        }
    }
}
