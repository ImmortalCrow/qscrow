import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Rainbow")
    toggled: Persistent.states.rainbowBorders.enable
    icon: "gradient"
    statusText: Persistent.states.rainbowBorders.enable ? Translation.tr("Active") : Translation.tr("Off")
    mainAction: () => {
        Persistent.states.rainbowBorders.enable = !Persistent.states.rainbowBorders.enable;
        ToastService.show(
            Translation.tr("Rainbow Borders"),
            Persistent.states.rainbowBorders.enable ? Translation.tr("Enabled") : Translation.tr("Disabled"),
            "gradient",
            "info",
            1800
        );
    }
    tooltipText: Translation.tr("Animated RGB Hyprland window borders")
}
