import QtQuick
import qs.services
import qs.modules.common

/**
 * Living Reactive Wallpaper Atmosphere quick toggle.
 * Left-click cycles: Off -> Garyu (Embers) -> Nagisa (Waves) -> Yoake (Mist) -> Susuki (Grass) -> Off.
 * Right-click turns off immediately.
 */
QuickToggleModel {
    readonly property var scenes: [
        { id: "garyu",  name: Translation.tr("Garyu"),  icon: "local_fire_department" },
        { id: "nagisa", name: Translation.tr("Nagisa"), icon: "waves" },
        { id: "yoake",  name: Translation.tr("Yoake"),  icon: "water" },
        { id: "susuki", name: Translation.tr("Susuki"), icon: "grass" }
    ]
    readonly property string curId: String(Config.options?.background?.livingScene ?? "")
    readonly property var curSpec: scenes.find(s => s.id === curId) ?? null

    name: Translation.tr("Living Wall")
    toggled: curSpec !== null
    icon: curSpec ? curSpec.icon : "landscape"
    statusText: curSpec ? curSpec.name : Translation.tr("Off")

    mainAction: () => {
        const idx = scenes.findIndex(s => s.id === curId);
        if (idx < 0) {
            Config.options.background.livingScene = scenes[0].id;
            ToastService.show(Translation.tr("Living Wallpaper"), scenes[0].name, scenes[0].icon, "info", 1600);
        } else if (idx >= scenes.length - 1) {
            Config.options.background.livingScene = "";
            ToastService.show(Translation.tr("Living Wallpaper"), Translation.tr("Off"), "landscape", "info", 1400);
        } else {
            const next = scenes[idx + 1];
            Config.options.background.livingScene = next.id;
            ToastService.show(Translation.tr("Living Wallpaper"), next.name, next.icon, "info", 1600);
        }
    }

    altAction: () => {
        Config.options.background.livingScene = "";
        ToastService.show(Translation.tr("Living Wallpaper"), Translation.tr("Off"), "landscape", "info", 1400);
    }

    tooltipText: Translation.tr("Cycle translucent living atmosphere over wallpaper: Garyu → Nagisa → Yoake → Susuki → Off")
}
