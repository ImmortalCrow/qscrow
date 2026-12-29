import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: LaptopHardware.kbdBacklightLevel > 0
    buttonIcon: "keyboard_alt"
    onClicked: LaptopHardware.cycleKbdBacklight()
    StyledToolTip {
        text: Translation.tr("Cycle Keyboard Backlight")
    }
}
