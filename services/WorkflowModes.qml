pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.modules.common
import qs.services

/**
 * Unified Power & Desktop Workflow engine (merges Power Profile, Game Mode,
 * and HyDE-inspired Focus / Presentation / Power Saver workflows into one
 * coordinated state machine with zero conflicting toggles).
 */
Singleton {
    id: root

    readonly property var modes: [
        { id: "default",      name: Translation.tr("Balanced"),     icon: "airwave",             desc: Translation.tr("Normal visuals & balanced power") },
        { id: "power_saver",  name: Translation.tr("Power Saver"),  icon: "energy_savings_leaf", desc: Translation.tr("No blur/animations + power-saver CPU") },
        { id: "focus",        name: Translation.tr("Focus"),        icon: "center_focus_strong", desc: Translation.tr("DND + minimal gaps, no distractions") },
        { id: "gaming",       name: Translation.tr("Game Mode"),    icon: "sports_esports",      desc: Translation.tr("Zero effects/gaps + performance CPU") },
        { id: "presentation", name: Translation.tr("Presentation"), icon: "present_to_all",      desc: Translation.tr("DND + Stay Awake + clean desktop") }
    ]

    property string currentMode: "default"
    readonly property bool isCustomMode: currentMode !== "default"
    readonly property bool isGaming: currentMode === "gaming"
    readonly property var activeSpec: modes.find(m => m.id === currentMode) ?? modes[0]

    property var _savedState: null

    function _captureSnapshot() {
        if (root._savedState !== null) return;
        root._savedState = {
            silent: Boolean(Notifications.silent),
            inhibit: Boolean(Idle.inhibit),
            snow: Boolean(Persistent.states?.winter?.enable),
            shimeji: Boolean(Persistent.states?.shimejiCat?.enable),
            badApple: Boolean(Persistent.states?.badApple?.enable),
            rainbow: Boolean(Persistent.states?.rainbowBorders?.enable)
        };
    }

    function _restoreSnapshot() {
        const snap = root._savedState;
        root._savedState = null;
        if (!snap) return;
        Notifications.silent = snap.silent;
        if (Idle.inhibit !== snap.inhibit) Idle.toggleInhibit(snap.inhibit);
        if (Persistent.states?.winter) Persistent.states.winter.enable = snap.snow;
        if (Persistent.states?.shimejiCat) Persistent.states.shimejiCat.enable = snap.shimeji;
        if (Persistent.states?.badApple) Persistent.states.badApple.enable = snap.badApple;
        if (Persistent.states?.rainbowBorders) Persistent.states.rainbowBorders.enable = snap.rainbow;
    }

    function _setPowerProfile(profileEnum) {
        try {
            if (profileEnum === PowerProfile.Performance && !PowerProfiles.hasPerformanceProfile) {
                PowerProfiles.profile = PowerProfile.Balanced;
            } else {
                PowerProfiles.profile = profileEnum;
            }
        } catch (e) {}
    }

    function _pauseDistractions() {
        if (Persistent.states?.winter) Persistent.states.winter.enable = false;
        if (Persistent.states?.shimejiCat) Persistent.states.shimejiCat.enable = false;
        if (Persistent.states?.badApple) Persistent.states.badApple.enable = false;
        if (Persistent.states?.rainbowBorders) Persistent.states.rainbowBorders.enable = false;
    }

    Timer {
        id: reapplyLiveStateTimer
        interval: 280
        repeat: false
        onTriggered: {
            if (WM.compositor !== "hyprland") return;
            if (ScreenShaders.active) ScreenShaders.apply(ScreenShaders.activeId, true);
            if (TilingLayout.layout && TilingLayout.layout !== "dwindle") {
                TilingLayout.setLayout(TilingLayout.layout, true);
            }
        }
    }

    function _applyModeHyprland(modeId) {
        if (WM.compositor !== "hyprland") return;
        const resetLua = "hl.config({ animations = { enabled = true }, general = { gaps_in = 4, gaps_out = 8, border_size = 2, allow_tearing = false }, decoration = { rounding = 12, blur = { enabled = true }, shadow = { enabled = true } } })";
        if (modeId === "power_saver") {
            Quickshell.execDetached([
                "hyprctl", "eval",
                `${resetLua}; hl.config({ animations = { enabled = false }, decoration = { blur = { enabled = false }, shadow = { enabled = false }, dim_inactive = false } })`
            ]);
        } else if (modeId === "focus") {
            Quickshell.execDetached([
                "hyprctl", "eval",
                `${resetLua}; hl.config({ general = { gaps_in = 2, gaps_out = 4 }, decoration = { dim_inactive = false } })`
            ]);
        } else if (modeId === "gaming") {
            Quickshell.execDetached([
                "hyprctl", "eval",
                "hl.config({ animations = { enabled = false }, general = { gaps_in = 0, gaps_out = 0, border_size = 1, allow_tearing = true }, decoration = { rounding = 0, blur = { enabled = false }, shadow = { enabled = false } } })"
            ]);
        } else if (modeId === "presentation") {
            Quickshell.execDetached(["hyprctl", "eval", resetLua]);
        }
    }

    function setMode(modeId, silent) {
        const spec = root.modes.find(m => m.id === modeId) ?? root.modes[0];
        if (spec.id === root.currentMode && !silent) return;

        if (spec.id === "default") {
            root.currentMode = "default";
            if (WM.compositor === "hyprland") {
                Quickshell.execDetached(["hyprctl", "reload"]);
                reapplyLiveStateTimer.restart();
            }
            root._setPowerProfile(PowerProfile.Balanced);
            root._restoreSnapshot();
        } else {
            root._captureSnapshot();
            root.currentMode = spec.id;
            root._pauseDistractions();

            if (spec.id === "power_saver") {
                root._applyModeHyprland("power_saver");
                root._setPowerProfile(PowerProfile.PowerSaver);
            } else if (spec.id === "focus") {
                Notifications.silent = true;
                root._applyModeHyprland("focus");
                root._setPowerProfile(PowerProfile.Balanced);
            } else if (spec.id === "gaming") {
                root._applyModeHyprland("gaming");
                root._setPowerProfile(PowerProfile.Performance);
            } else if (spec.id === "presentation") {
                Notifications.silent = true;
                if (!Idle.inhibit) Idle.toggleInhibit(true);
                root._applyModeHyprland("presentation");
                root._setPowerProfile(PowerProfile.Balanced);
            }
        }

        if (!silent) {
            ToastService.show(
                spec.name,
                spec.desc,
                spec.icon,
                "info",
                2200
            );
        }
    }

    function toggleGaming(silent) {
        root.setMode(root.isGaming ? "default" : "gaming", Boolean(silent));
    }

    function cycle() {
        const idx = root.modes.findIndex(m => m.id === root.currentMode);
        const next = root.modes[(idx + 1) % root.modes.length];
        root.setMode(next.id, false);
    }

    IpcHandler {
        target: "workflow"
        function set(mode: string): void { root.setMode(mode, false); }
        function cycle(): void { root.cycle(); }
        function get(): string { return root.currentMode; }
    }
}
