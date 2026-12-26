import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Winter snow")
    toggled: Persistent.states.winter.enable
    icon: "ac_unit"
    mainAction: () => {
        Persistent.states.winter.enable = !Persistent.states.winter.enable
    }
    tooltipText: Translation.tr("Falling snow overlay")
}
