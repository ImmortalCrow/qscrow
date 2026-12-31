import QtQuick
import qs.services
import qs.modules.common

/**
 * Unified Ambient Particles quick toggle (matches ScreenShaderToggle ergonomics):
 * - Left-click: Toggle On / Off (remembers the last selected particle style).
 * - Right-click: Cycle through particle styles (Snow → Sakura → Bubbles → Fireflies → Leaves).
 */
QuickToggleModel {
    readonly property var styles: [
        { id: "snow",      name: Translation.tr("Snow"),      icon: "ac_unit" },
        { id: "sakura",    name: Translation.tr("Sakura"),    icon: "local_florist" },
        { id: "bubbles",   name: Translation.tr("Bubbles"),   icon: "bubble_chart" },
        { id: "fireflies", name: Translation.tr("Fireflies"), icon: "flare" },
        { id: "leaves",    name: Translation.tr("Leaves"),    icon: "eco" }
    ]
    readonly property string curStyle: String(Config.options?.winter?.style ?? "snow")
    readonly property var curSpec: styles.find(s => s.id === curStyle) ?? styles[0]

    name: Translation.tr("Particles")
    toggled: Persistent.states.winter.enable
    icon: curSpec.icon
    statusText: toggled ? curSpec.name : Translation.tr("Off")

    mainAction: () => {
        if (Persistent.states.winter.enable) {
            Persistent.states.winter.enable = false;
            ToastService.show(Translation.tr("Ambient Particles"), Translation.tr("Off"), "ac_unit", "info", 1400);
        } else {
            Persistent.states.winter.enable = true;
            ToastService.show(Translation.tr("Ambient Particles"), curSpec.name, curSpec.icon, "info", 1600);
        }
    }

    altAction: () => {
        const idx = styles.findIndex(s => s.id === curStyle);
        const next = Persistent.states.winter.enable
            ? styles[(idx + 1) % styles.length]
            : (idx >= 0 ? styles[idx] : styles[0]);
        Config.options.winter.style = next.id;
        Persistent.states.winter.enable = true;
        ToastService.show(Translation.tr("Ambient Particles"), next.name, next.icon, "info", 1600);
    }

    tooltipText: Translation.tr("Toggle Ambient Particles (%1 · right-click to cycle)").arg(toggled ? curSpec.name : Translation.tr("Off"))
}
