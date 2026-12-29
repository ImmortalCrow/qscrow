import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Kbd Light")
    toggled: LaptopHardware.kbdBacklightLevel > 0
    icon: "keyboard_alt"
    statusText: LaptopHardware.kbdBacklightLevel > 0
        ? `${LaptopHardware.kbdBacklightPercent}%`
        : Translation.tr("Off")
    mainAction: () => LaptopHardware.cycleKbdBacklight()
    tooltipText: Translation.tr("Cycle keyboard backlight brightness")
}
