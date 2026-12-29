import qs.modules.common
import qs.modules.common.widgets
import qs.services

QuickToggleButton {
    id: root
    buttonIcon: "gamepad"
    toggled: WorkflowModes.isGaming
    onClicked: WorkflowModes.toggleGaming(false)
    StyledToolTip {
        text: Translation.tr("Game mode (performance CPU + zero effects)")
    }
}
