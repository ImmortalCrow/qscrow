import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Layout")
    toggled: TilingLayout.isCustom
    icon: TilingLayout.activeSpec?.icon ?? "dashboard"
    statusText: TilingLayout.activeSpec?.name ?? Translation.tr("Dwindle")
    mainAction: () => TilingLayout.cycle()
    altAction: () => TilingLayout.setLayout("dwindle")
    tooltipText: Translation.tr("Cycle Hyprland layout (Dwindle / Master / Scrolling / Monocle · right-click resets to Dwindle)")
}
