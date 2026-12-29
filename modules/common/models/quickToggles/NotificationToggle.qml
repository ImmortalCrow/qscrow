import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

QuickToggleModel {
    name: Translation.tr("Notifications")
    statusText: toggled
        ? Translation.tr("Show")
        : (TimedDnd.timedActive ? `${Translation.tr("Silent")} · ${TimedDnd.remainingText}` : Translation.tr("Silent"))
    toggled: !Notifications.silent
    icon: toggled ? "notifications_active" : "notifications_paused"

    mainAction: () => {
        Notifications.silent = !Notifications.silent;
    }

    altAction: () => {
        TimedDnd.cycle();
    }

    tooltipText: Translation.tr("Toggle notifications · Right-click for timed DND (30m / 1h / 2h / 07:00)")
}
