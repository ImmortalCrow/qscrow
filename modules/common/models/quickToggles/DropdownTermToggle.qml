import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Dropdown")
    toggled: DropdownTerminal.isOpen
    icon: "terminal"
    statusText: DropdownTerminal.isOpen ? Translation.tr("Shown") : Translation.tr("Super+`")
    mainAction: () => DropdownTerminal.toggle()
    tooltipText: Translation.tr("Toggle Quake-style dropdown terminal (Super + `)")
}
