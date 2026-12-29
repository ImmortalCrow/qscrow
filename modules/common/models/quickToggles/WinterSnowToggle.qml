import QtQuick
import qs.services
import qs.modules.common

/**
 * Unified Ambient Particles quick toggle (replaces single-mode Winter Snow).
 * Left-click cycles: Off -> Snow -> Sakura -> Soap Bubbles -> Fireflies -> Autumn Leaves -> Off.
 * Right-click turns off immediately.
 */
QuickToggleModel {
    readonly property var styles: [
        { id: "snow",      name: Translation.tr("Snow"),      icon: "ac_unit" },
        { id: "sakura",    name: Translation.tr("Sakura"),    icon: "filter_vintage" },
        { id: "bubbles",   name: Translation.tr("Bubbles"),   icon: "bubble_chart" },
        { id: "fireflies", name: Translation.tr("Fireflies"), icon: "flare" },
        { id: "leaves",    name: Translation.tr("Leaves"),    icon: "eco" }
    ]
    readonly property string curStyle: String(Config.options?.winter?.style ?? "snow")
    readonly property var curSpec: styles.find(s => s.id === curStyle) ?? styles[0]

    name: Translation.tr("Particles")
    toggled: Persistent.states.winter.enable
    icon: toggled ? curSpec.icon : "ac_unit"
    statusText: toggled ? curSpec.name : Translation.tr("Off")

    mainAction: () => {
        if (!Persistent.states.winter.enable) {
            Config.options.winter.style = styles[0].id;
            Persistent.states.winter.enable = true;
            ToastService.show(Translation.tr("Ambient Particles"), styles[0].name, styles[0].icon, "info", 1600);
            return;
        }
        const idx = styles.findIndex(s => s.id === curStyle);
        if (idx < 0 || idx >= styles.length - 1) {
            Persistent.states.winter.enable = false;
            ToastService.show(Translation.tr("Ambient Particles"), Translation.tr("Off"), "ac_unit", "info", 1400);
        } else {
            const next = styles[idx + 1];
            Config.options.winter.style = next.id;
            ToastService.show(Translation.tr("Ambient Particles"), next.name, next.icon, "info", 1600);
        }
    }

    altAction: () => {
        Persistent.states.winter.enable = false;
        ToastService.show(Translation.tr("Ambient Particles"), Translation.tr("Off"), "ac_unit", "info", 1400);
    }

    tooltipText: Translation.tr("Click to cycle: Snow → Sakura → Bubbles → Fireflies → Leaves → Off (right-click: Off)")
}
