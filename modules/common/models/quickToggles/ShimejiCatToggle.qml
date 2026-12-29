import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Shimeji Cat")
    toggled: Persistent.states.shimejiCat.enable
    icon: "pets"
    mainAction: () => {
        Persistent.states.shimejiCat.enable = !Persistent.states.shimejiCat.enable;
        ToastService.show(
            Persistent.states.shimejiCat.enable ? Translation.tr("Shimeji Cat summoned") : Translation.tr("Shimeji Cat dismissed"),
            Persistent.states.shimejiCat.enable ? Translation.tr("Drag to lift/toss · Right-click for pizza thoughts") : "",
            "pets",
            "info"
        );
    }
    tooltipText: Translation.tr("Liftable pizza-thinking desktop cat pet")
}
