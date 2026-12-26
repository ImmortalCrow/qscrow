import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Click ripple")
    toggled: MouseClickHighlight.enabled
    icon: "ads_click"
    mainAction: () => {
        MouseClickHighlight.toggle()
    }
    tooltipText: Translation.tr("Highlight mouse clicks & touchpad taps")
}
