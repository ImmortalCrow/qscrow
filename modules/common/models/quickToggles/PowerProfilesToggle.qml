import QtQuick
import qs.services
import qs.modules.common

/**
 * Unified Power Profile & Desktop Workflow quick toggle.
 * Cycles: Balanced -> Power Saver -> Focus -> Game Mode -> Presentation.
 * Right-click resets immediately to Balanced.
 */
QuickToggleModel {
    name: Translation.tr("Power & Mode")
    toggled: WorkflowModes.isCustomMode
    icon: WorkflowModes.activeSpec?.icon ?? "airwave"
    statusText: WorkflowModes.activeSpec?.name ?? Translation.tr("Balanced")
    mainAction: () => WorkflowModes.cycle()
    altAction: () => WorkflowModes.setMode("default", false)
    tooltipText: Translation.tr("Cycle Power & Workflow Mode (Balanced / Power Saver / Focus / Game Mode / Presentation · right-click resets)")
}
