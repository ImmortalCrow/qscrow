import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: LaptopHardware.touchpadEnabled
    buttonIcon: LaptopHardware.touchpadEnabled ? "touchpad_mouse" : "touchpad_mouse_off"
    onClicked: LaptopHardware.toggleTouchpad()
    StyledToolTip {
        text: Translation.tr("Toggle Touchpad")
    }
}
