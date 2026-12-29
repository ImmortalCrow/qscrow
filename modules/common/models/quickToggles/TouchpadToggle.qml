import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Touchpad")
    toggled: LaptopHardware.touchpadEnabled
    icon: LaptopHardware.touchpadEnabled ? "touchpad_mouse" : "touchpad_mouse_off"
    statusText: LaptopHardware.touchpadEnabled ? Translation.tr("Enabled") : Translation.tr("Disabled")
    mainAction: () => LaptopHardware.toggleTouchpad()
    tooltipText: Translation.tr("Toggle laptop touchpad")
}
