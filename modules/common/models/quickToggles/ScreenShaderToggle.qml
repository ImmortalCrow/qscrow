import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Shader")
    toggled: ScreenShaders.active
    icon: ScreenShaders.displaySpec?.icon ?? "palette"
    statusText: ScreenShaders.active ? (ScreenShaders.activeSpec?.name ?? "") : Translation.tr("Off")
    mainAction: () => ScreenShaders.toggle()
    altAction: () => ScreenShaders.cycle()
    tooltipText: Translation.tr("Toggle Hyprland Screen Shader (%1 · right-click to cycle)").arg(ScreenShaders.active ? (ScreenShaders.activeSpec?.name ?? "") : Translation.tr("Off"))
}
