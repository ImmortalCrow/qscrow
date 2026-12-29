import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Layout")
    toggled: TilingLayout.isMaster
    icon: TilingLayout.isMaster ? "view_sidebar" : "dashboard"
    statusText: TilingLayout.isMaster ? Translation.tr("Master") : Translation.tr("Dwindle")
    mainAction: () => TilingLayout.toggle()
    tooltipText: Translation.tr("Switch Hyprland tiling layout (Dwindle / Master)")
}
