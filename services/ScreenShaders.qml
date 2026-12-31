pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Live Hyprland GPU Screen Shaders (inspired by HyDE's `hyde-shell shaders`).
 * Applies bundled GLSL ES 3.00 fragment shaders directly via Hyprland-Lua's
 * `hl.config({ decoration = { screen_shader = ... } })` with zero external tools.
 */
Singleton {
    id: root

    readonly property var shaders: [
        { id: "off",        name: Translation.tr("Off (None)"),        icon: "block",         file: "" },
        { id: "vibrance",   name: Translation.tr("Vibrance"),          icon: "palette",       file: "vibrance.frag" },
        { id: "blue_light", name: Translation.tr("Blue Light Filter"), icon: "eyeglasses",    file: "blue_light.frag" },
        { id: "reading",    name: Translation.tr("Reading / Paper"),   icon: "menu_book",     file: "reading.frag" },
        { id: "grayscale",  name: Translation.tr("Grayscale"),         icon: "filter_b_and_w",file: "grayscale.frag" },
        { id: "crt",        name: Translation.tr("Retro CRT"),         icon: "tv",            file: "crt.frag" },
        { id: "oled_dim",   name: Translation.tr("Night Dimmer"),      icon: "brightness_4",  file: "oled_dim.frag" },
        { id: "invert",     name: Translation.tr("Invert Colors"),     icon: "invert_colors", file: "invert.frag" }
    ]

    property string activeId: "off"
    property string lastNonOffId: "vibrance"
    readonly property bool active: activeId !== "off" && activeId !== ""
    readonly property var activeSpec: shaders.find(s => s.id === activeId) ?? shaders[0]
    // Icon & spec of the active shader, or the last chosen shader when turned off
    readonly property var displaySpec: active ? activeSpec : (shaders.find(s => s.id === lastNonOffId) ?? shaders[1])

    function _shaderPath(fileName) {
        if (!fileName) return "";
        return FileUtils.trimFileProtocol(Quickshell.shellPath(`assets/shaders/screen/${fileName}`));
    }

    function apply(shaderId, silent) {
        if (WM.compositor !== "hyprland") return;
        const spec = root.shaders.find(s => s.id === shaderId) ?? root.shaders[0];
        root.activeId = spec.id;
        if (spec.id !== "off") root.lastNonOffId = spec.id;
        if (Config.ready && Config.options?.screenShader) {
            Config.options.screenShader.active = spec.id;
        }
        // Coordinate cleanly with HyprlandAntiFlashbangShader (both share decoration:screen_shader)
        if (HyprlandAntiFlashbangShader.enabled) {
            HyprlandAntiFlashbangShader.disable();
        }
        const path = root._shaderPath(spec.file).replace(/\\/g, "\\\\").replace(/"/g, '\\"');
        Quickshell.execDetached([
            "hyprctl", "eval",
            `hl.config({ decoration = { screen_shader = "${path}" } })`
        ]);
        if (!silent) {
            ToastService.show(
                Translation.tr("Screen Shader"),
                spec.name,
                spec.icon,
                "info",
                1800
            );
        }
    }

    function toggle() {
        if (root.active) {
            root.apply("off", false);
        } else {
            root.apply(root.lastNonOffId || "vibrance", false);
        }
    }

    function cycle() {
        const nonOff = root.shaders.filter(s => s.id !== "off");
        if (nonOff.length === 0) return;
        const idx = nonOff.findIndex(s => s.id === root.lastNonOffId);
        const next = root.active
            ? nonOff[(idx + 1) % nonOff.length]
            : (idx >= 0 ? nonOff[idx] : nonOff[0]);
        root.apply(next.id, false);
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (!Config.ready || WM.compositor !== "hyprland") return;
            const saved = String(Config.options?.screenShader?.active ?? "off");
            if (saved && saved !== "off") {
                root.apply(saved, true);
            }
        }
    }

    IpcHandler {
        target: "screenShaders"
        function apply(id: string): void { root.apply(id, false); }
        function toggle(): void { root.toggle(); }
        function cycle(): void { root.cycle(); }
        function list(): string { return root.shaders.map(s => s.id).join("\n"); }
    }
}
