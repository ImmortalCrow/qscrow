import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: Persistent.states.winter.enable
    buttonIcon: "ac_unit"
    onClicked: {
        Persistent.states.winter.enable = !Persistent.states.winter.enable
    }
    StyledToolTip {
        text: Translation.tr("Falling snow overlay")
    }
}
