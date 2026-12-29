import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Bad Apple")
    toggled: Persistent.states.badApple.enable
    icon: "nutrition"
    mainAction: () => {
        Persistent.states.badApple.enable = !Persistent.states.badApple.enable;
        ToastService.show(
            Persistent.states.badApple.enable ? Translation.tr("Bad Apple ON") : Translation.tr("Bad Apple OFF"),
            Persistent.states.badApple.enable ? Translation.tr("Wallpaper cutout showcase playing") : "",
            "nutrition",
            "info"
        );
    }
    tooltipText: Translation.tr("Bad Apple wallpaper cutout showcase")
}
