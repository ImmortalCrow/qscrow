import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: DropdownTerminal.isOpen
    buttonIcon: "terminal"
    onClicked: DropdownTerminal.toggle()
    StyledToolTip {
        text: Translation.tr("Dropdown Terminal (Super + `)")
    }
}
