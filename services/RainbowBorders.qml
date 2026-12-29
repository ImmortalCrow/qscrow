pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import qs.services

/**
 * Animated Rainbow Hyprland Borders (inspired by JaKooLit's RainbowBorders.sh).
 * Strictly opt-in (0% CPU when disabled). Cycles active window border gradient
 * smoothly across HSV hues and restores the original border when toggled off.
 */
Singleton {
    id: root

    readonly property bool enabled: Persistent.ready && (Persistent.states?.rainbowBorders?.enable ?? false)
    readonly property int speedMs: Math.max(50, Math.min(500, Config.options?.rainbowBorders?.speed ?? 120))

    property real hue: 0
    property string savedOriginalGradient: ""
    property int savedOriginalBorderSize: -1
    property bool _wasActive: false

    function _hsvToRgbaHex(hDeg, s, v, alphaHex) {
        const h = ((hDeg % 360) + 360) % 360;
        const c = v * s;
        const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
        const m = v - c;
        let r = 0, g = 0, b = 0;
        if (h < 60) { r = c; g = x; b = 0; }
        else if (h < 120) { r = x; g = c; b = 0; }
        else if (h < 180) { r = 0; g = c; b = x; }
        else if (h < 240) { r = 0; g = x; b = c; }
        else if (h < 300) { r = x; g = 0; b = c; }
        else { r = c; g = 0; b = x; }
        const toHex = n => Math.round(Math.max(0, Math.min(1, n + m)) * 255).toString(16).padStart(2, "0");
        return `rgba(${toHex(r)}${toHex(g)}${toHex(b)}${alphaHex})`;
    }

    function _aarrggbbToRgba(hex8) {
        const clean = String(hex8 ?? "").replace(/^0x/i, "");
        if (!/^[0-9a-fA-F]{8}$/.test(clean)) return "";
        const aa = clean.slice(0, 2);
        const rrggbb = clean.slice(2, 8);
        return `rgba(${rrggbb}${aa})`;
    }

    function _restoreBorder() {
        if (WM.compositor !== "hyprland") return;
        if (root.savedOriginalBorderSize === 0) {
            Quickshell.execDetached(["hyprctl", "eval", "hl.config({ general = { border_size = 0 } })"]);
        }
        const customBorder = Config.options?.hyprland?.general?.borderColor;
        if (customBorder?.enable) {
            HyprlandConfig.applyBorderColors();
            return;
        }
        if (root.savedOriginalGradient.length > 0) {
            // hyprctl getoption returns e.g. "77464745 0deg" or "eeff0000 ee00ff00 45deg"
            const tokens = root.savedOriginalGradient.trim().split(/\s+/);
            const colors = [];
            let angle = 0;
            for (const tok of tokens) {
                if (/deg$/i.test(tok)) {
                    angle = parseInt(tok, 10) || 0;
                } else {
                    const rgba = root._aarrggbbToRgba(tok);
                    if (rgba) colors.push(`"${rgba}"`);
                }
            }
            if (colors.length === 1) {
                Quickshell.execDetached([
                    "hyprctl", "eval",
                    `hl.config({ general = { col = { active_border = ${colors[0]} } } })`
                ]);
                return;
            } else if (colors.length > 1) {
                Quickshell.execDetached([
                    "hyprctl", "eval",
                    `hl.config({ general = { col = { active_border = { colors = { ${colors.join(", ")} }, angle = ${angle} } } } })`
                ]);
                return;
            }
        }
        Quickshell.execDetached(["hyprctl", "reload"]);
    }

    onEnabledChanged: {
        if (WM.compositor !== "hyprland") return;
        if (root.enabled) {
            root._wasActive = true;
            if (!saveOriginalProc.running) saveOriginalProc.running = true;
        } else if (root._wasActive) {
            root._wasActive = false;
            root._restoreBorder();
        }
    }

    Process {
        id: saveOriginalProc
        command: ["bash", "-c", "printf '{\"border\":'; hyprctl getoption general:col.active_border -j 2>/dev/null || printf '{}'; printf ',\"size\":'; hyprctl getoption general:border_size -j 2>/dev/null || printf '{}'; printf '}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (parsed?.border?.gradient) {
                        root.savedOriginalGradient = String(parsed.border.gradient).trim();
                    }
                    if (typeof parsed?.size?.int === "number") {
                        root.savedOriginalBorderSize = parsed.size.int;
                        if (parsed.size.int === 0 && root.enabled) {
                            Quickshell.execDetached(["hyprctl", "eval", "hl.config({ general = { border_size = 2 } })"]);
                        }
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: nativeRainbowProc
        command: [CoreBinary.binaryPath, "rainbow-borders", String(root.speedMs)]
        running: root.enabled && WM.compositor === "hyprland" && CoreBinary.available
    }

    onSpeedMsChanged: {
        if (nativeRainbowProc.running) {
            nativeRainbowProc.running = false;
            nativeRainbowProc.running = Qt.binding(() => root.enabled && WM.compositor === "hyprland" && CoreBinary.available);
        }
    }

    Process {
        id: applyBorderProc
        running: false
    }

    Timer {
        id: rainbowTimer
        interval: root.speedMs
        repeat: true
        running: root.enabled && WM.compositor === "hyprland" && !CoreBinary.available
        onTriggered: {
            if (applyBorderProc.running) return;
            root.hue = (root.hue + 9) % 360;
            const c1 = root._hsvToRgbaHex(root.hue, 0.92, 1.0, "ff");
            const c2 = root._hsvToRgbaHex(root.hue + 110, 0.92, 1.0, "ff");
            const angle = Math.round(root.hue) % 360;
            applyBorderProc.command = [
                "hyprctl", "eval",
                `hl.config({ general = { col = { active_border = { colors = { "${c1}", "${c2}" }, angle = ${angle} } } } })`
            ];
            applyBorderProc.running = true;
        }
    }

    IpcHandler {
        target: "rainbowBorders"
        function toggle(): void {
            Persistent.states.rainbowBorders.enable = !Persistent.states.rainbowBorders.enable;
        }
        function enable(): void { Persistent.states.rainbowBorders.enable = true; }
        function disable(): void { Persistent.states.rainbowBorders.enable = false; }
    }
}
