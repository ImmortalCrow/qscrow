pragma Singleton
import qs
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Wayland

/**
 * Idle inhibition & smart auto-inhibit service (inspired by Caelestia IdleMonitors).
 * Combines manual idle-inhibit with automatic inhibition while audio is playing
 * or while plugged into AC power, plus optional native Wayland IdleMonitor timeouts.
 */
Singleton {
    id: root

    property bool manualInhibit: false
    readonly property bool audioPlaying: MprisController.activePlayer?.isPlaying ?? false
    readonly property bool inhibitWhenAudio: Config.options?.idle?.inhibitWhenAudio ?? true
    readonly property bool inhibitWhenCharging: Config.options?.idle?.inhibitWhenCharging ?? false
    readonly property int lockTimeoutSeconds: Math.max(0, Config.options?.idle?.lockTimeoutSeconds ?? 0)
    readonly property int dpmsTimeoutSeconds: Math.max(0, Config.options?.idle?.dpmsTimeoutSeconds ?? 0)

    readonly property bool autoInhibitAudio: root.inhibitWhenAudio && root.audioPlaying
    readonly property bool autoInhibitCharging: root.inhibitWhenCharging && Battery.available && Battery.isCharging
    readonly property bool autoInhibit: root.autoInhibitAudio || root.autoInhibitCharging
    readonly property string autoInhibitReason: root.autoInhibitAudio
        ? Translation.tr("Audio playing")
        : (root.autoInhibitCharging ? Translation.tr("Charging") : "")

    // Backwards-compatible `Idle.inhibit` reflects manual toggle (so quick toggle shows manual state),
    // while `effectiveInhibit` drives the Wayland IdleInhibitor surface.
    property alias inhibit: root.manualInhibit
    readonly property bool effectiveInhibit: root.manualInhibit || root.autoInhibit

    Connections {
        target: Persistent
        function onReadyChanged() {
            root.manualInhibit = Persistent.states.idle.inhibit;
        }
    }

    function toggleInhibit(active = null) {
        if (active !== null) {
            root.manualInhibit = active;
        } else {
            root.manualInhibit = !root.manualInhibit;
        }
        Persistent.states.idle.inhibit = root.manualInhibit;
        ToastService.show(
            root.manualInhibit ? Translation.tr("Idle inhibitor enabled") : Translation.tr("Idle inhibitor disabled"),
            root.manualInhibit ? Translation.tr("Screen will stay awake") : (root.autoInhibit ? `${Translation.tr("Auto-inhibit active")}: ${root.autoInhibitReason}` : ""),
            root.manualInhibit ? "coffee" : "bedtime",
            "info"
        );
    }

    IdleInhibitor {
        id: idleInhibitor
        enabled: root.effectiveInhibit
        window: PanelWindow {
            implicitWidth: 0
            implicitHeight: 0
            color: "transparent"
            anchors {
                right: true
                bottom: true
            }
            mask: Region {
                item: null
            }
        }
    }

    // Optional native Wayland lock timeout (disabled when 0 so hypridle stays authoritative)
    IdleMonitor {
        enabled: root.lockTimeoutSeconds > 0 && !root.effectiveInhibit && !GlobalStates.screenLocked
        timeout: Math.max(30, root.lockTimeoutSeconds)
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle && !GlobalStates.screenLocked)
                Session.lock();
        }
    }

    // Optional native Wayland DPMS off/on timeout (disabled when 0 so hypridle stays authoritative)
    IdleMonitor {
        enabled: root.dpmsTimeoutSeconds > 0 && !root.effectiveInhibit
        timeout: Math.max(60, root.dpmsTimeoutSeconds)
        respectInhibitors: true
        onIsIdleChanged: {
            if (WM.compositor === "hyprland") {
                const action = isIdle ? "disable" : "enable";
                Quickshell.execDetached(["hyprctl", "dispatch", `hl.dsp.dpms({ action = "${action}" })`]);
            }
        }
    }
}
