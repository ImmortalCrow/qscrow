import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    id: root
    name: Translation.tr("Game mode")
    toggled: WorkflowModes.isGaming
    icon: "gamepad"
    statusText: WorkflowModes.isGaming ? Translation.tr("Active") : Translation.tr("Off")
    mainAction: () => WorkflowModes.toggleGaming(false)
    tooltipText: Translation.tr("Game mode (performance CPU + zero gaps/blur/animations)")
}
