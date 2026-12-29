import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: Persistent.states.rainbowBorders.enable
    buttonIcon: "gradient"
    onClicked: Persistent.states.rainbowBorders.enable = !Persistent.states.rainbowBorders.enable
    StyledToolTip {
        text: Translation.tr("Animated Rainbow Borders")
    }
}
