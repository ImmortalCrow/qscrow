pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import qs.services

/**
 * Laptop hardware quick controls (inspired by JaKooLit's AirplaneMode.sh,
 * TouchPad.sh, and BrightnessKbd.sh):
 *   - Airplane Mode (rfkill)
 *   - Touchpad toggle (Hyprland per-device keyword, auto-detected)
 *   - Keyboard Backlight cycle (brightnessctl / sysfs LED)
 */
Singleton {
    id: root

    // Airplane mode
    property bool airplaneAvailable: false
    property bool airplaneMode: false

    // Touchpad
    property string touchpadDevice: ""
    property bool touchpadAvailable: touchpadDevice.length > 0
    property bool touchpadEnabled: true

    // Keyboard backlight
    property string kbdBacklightDevice: ""
    property bool kbdBacklightAvailable: kbdBacklightDevice.length > 0
    property int kbdBacklightLevel: 0
    property int kbdBacklightMax: 0
    readonly property int kbdBacklightPercent: kbdBacklightMax > 0
        ? Math.round((kbdBacklightLevel / kbdBacklightMax) * 100)
        : 0

    function refreshAll() {
        if (!rfkillProbe.running) rfkillProbe.running = true;
        if (WM.compositor === "hyprland" && !touchpadProbe.running) touchpadProbe.running = true;
        if (!kbdProbe.running) kbdProbe.running = true;
    }

    function toggleAirplaneMode() {
        const next = !root.airplaneMode;
        root.airplaneMode = next;
        Quickshell.execDetached(["rfkill", next ? "block" : "unblock", "all"]);
        ToastService.show(
            Translation.tr("Airplane Mode"),
            next ? Translation.tr("Wireless radios disabled") : Translation.tr("Wireless radios enabled"),
            next ? "airplanemode_active" : "airplanemode_inactive",
            "info"
        );
        postToggleRefresh.restart();
    }

    function toggleTouchpad() {
        if (WM.compositor !== "hyprland") {
            ToastService.show(Translation.tr("Touchpad"), Translation.tr("Supported on Hyprland only"), "touchpad_mouse", "warning");
            return;
        }
        if (!root.touchpadAvailable) {
            ToastService.show(Translation.tr("Touchpad"), Translation.tr("No touchpad device detected"), "touchpad_mouse", "warning");
            return;
        }
        const next = !root.touchpadEnabled;
        root.touchpadEnabled = next;
        const safeName = String(root.touchpadDevice).replace(/\\/g, "\\\\").replace(/"/g, '\\"');
        Quickshell.execDetached([
            "hyprctl", "eval",
            `hl.device({ name = "${safeName}", enabled = ${next ? "true" : "false"} })`
        ]);
        ToastService.show(
            Translation.tr("Touchpad"),
            next ? Translation.tr("Enabled") : Translation.tr("Disabled"),
            next ? "touchpad_mouse" : "touchpad_mouse_off",
            "info"
        );
    }

    function cycleKbdBacklight() {
        if (!root.kbdBacklightAvailable || root.kbdBacklightMax <= 0) {
            ToastService.show(
                Translation.tr("Keyboard Backlight"),
                Translation.tr("No keyboard backlight LED detected"),
                "keyboard_alt",
                "warning"
            );
            return;
        }
        let nextLevel = 0;
        if (root.kbdBacklightMax <= 4) {
            nextLevel = (root.kbdBacklightLevel + 1) % (root.kbdBacklightMax + 1);
        } else {
            const pct = root.kbdBacklightPercent;
            const nextPct = pct < 20 ? 33 : (pct < 55 ? 66 : (pct < 90 ? 100 : 0));
            nextLevel = Math.round((nextPct / 100) * root.kbdBacklightMax);
        }
        root.kbdBacklightLevel = nextLevel;
        Quickshell.execDetached(["brightnessctl", "-d", root.kbdBacklightDevice, "set", String(nextLevel)]);
        const label = nextLevel === 0
            ? Translation.tr("Off")
            : `${Math.round((nextLevel / root.kbdBacklightMax) * 100)}%`;
        ToastService.show(Translation.tr("Keyboard Backlight"), label, "keyboard_alt", "info", 1800);
        postToggleRefresh.restart();
    }

    Timer {
        id: postToggleRefresh
        interval: 350
        repeat: false
        onTriggered: root.refreshAll()
    }

    Process {
        id: rfkillProbe
        command: ["rfkill", "-J"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    const list = parsed?.rfkilldevices ?? parsed?.[""] ?? [];
                    const wireless = list.filter(d => d && (d.type === "wlan" || d.type === "bluetooth"));
                    root.airplaneAvailable = wireless.length > 0;
                    root.airplaneMode = wireless.length > 0 && wireless.every(d => d.soft === "blocked");
                } catch (e) {
                    // rfkill not installed or unexpected output
                }
            }
        }
    }

    Process {
        id: touchpadProbe
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    const mice = parsed?.mice ?? [];
                    const tp = mice.find(m => m && m.name && /touchpad|trackpad|synaptics|elan.*touch/i.test(m.name));
                    if (tp && tp.name) {
                        root.touchpadDevice = String(tp.name);
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: kbdProbe
        command: ["bash", "-c",
            'for d in /sys/class/leds/*kbd_backlight*; do '
            + '[ -d "$d" ] || continue; '
            + 'name="$(basename "$d")"; '
            + 'cur="$(cat "$d/brightness" 2>/dev/null || echo 0)"; '
            + 'max="$(cat "$d/max_brightness" 2>/dev/null || echo 0)"; '
            + 'printf "%s\t%s\t%s" "$name" "$cur" "$max"; exit 0; '
            + 'done']
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.trim();
                if (!line) {
                    root.kbdBacklightDevice = "";
                    root.kbdBacklightLevel = 0;
                    root.kbdBacklightMax = 0;
                    return;
                }
                const parts = line.split("\t");
                if (parts.length >= 3) {
                    root.kbdBacklightDevice = parts[0];
                    root.kbdBacklightLevel = parseInt(parts[1], 10) || 0;
                    root.kbdBacklightMax = parseInt(parts[2], 10) || 0;
                }
            }
        }
    }

    Component.onCompleted: root.refreshAll()

    IpcHandler {
        target: "laptopHardware"
        function toggleAirplane(): void { root.toggleAirplaneMode(); }
        function toggleTouchpad(): void { root.toggleTouchpad(); }
        function cycleKbdBacklight(): void { root.cycleKbdBacklight(); }
        function refresh(): void { root.refreshAll(); }
    }
}
