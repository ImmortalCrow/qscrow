import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Airplane")
    toggled: LaptopHardware.airplaneMode
    icon: LaptopHardware.airplaneMode ? "airplanemode_active" : "airplanemode_inactive"
    statusText: LaptopHardware.airplaneMode ? Translation.tr("On") : Translation.tr("Off")
    mainAction: () => LaptopHardware.toggleAirplaneMode()
    tooltipText: Translation.tr("Toggle Airplane Mode (rfkill)")
}
