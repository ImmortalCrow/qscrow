import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: LaptopHardware.airplaneMode
    buttonIcon: LaptopHardware.airplaneMode ? "airplanemode_active" : "airplanemode_inactive"
    onClicked: LaptopHardware.toggleAirplaneMode()
    StyledToolTip {
        text: Translation.tr("Airplane Mode")
    }
}
