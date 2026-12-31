import QtQuick
import qs.services
import qs.modules.common

/**
 * macOS-style Stage Manager quick toggle:
 * - Left-click: Toggle Stage Manager On / Off.
 * - Right-click: Flip trigger edge (Left <-> Right) and enable.
 */
QuickToggleModel {
    readonly property bool active: Boolean(Config.options?.stageManager?.enable)
    readonly property string curEdge: (Config.options?.stageManager?.edge === "right") ? "right" : "left"

    name: Translation.tr("Stage Manager")
    toggled: active
    icon: "view_carousel"
    statusText: toggled
        ? (curEdge === "right" ? Translation.tr("Right") : Translation.tr("Left"))
        : Translation.tr("Off")

    mainAction: () => {
        if (!Config.options?.stageManager) return;
        const next = !Config.options.stageManager.enable;
        Config.options.stageManager.enable = next;
        ToastService.show(
            Translation.tr("Stage Manager"),
            next ? Translation.tr("Enabled (%1 edge)").arg(curEdge) : Translation.tr("Disabled"),
            "view_carousel",
            "info",
            1600
        );
    }

    altAction: () => {
        if (!Config.options?.stageManager) return;
        const nextEdge = curEdge === "left" ? "right" : "left";
        Config.options.stageManager.edge = nextEdge;
        Config.options.stageManager.enable = true;
        ToastService.show(
            Translation.tr("Stage Manager"),
            Translation.tr("Edge: %1").arg(nextEdge === "right" ? Translation.tr("Right") : Translation.tr("Left")),
            "view_carousel",
            "info",
            1600
        );
    }

    tooltipText: Translation.tr("Toggle Stage Manager (%1 · right-click to flip edge)").arg(toggled ? curEdge : Translation.tr("Off"))
}
