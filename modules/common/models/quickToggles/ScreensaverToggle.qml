import QtQuick
import qs
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Screensaver")
    toggled: GlobalStates.screensaverOpen
    icon: "auto_awesome_motion"
    statusText: {
        const s = Config.options?.screensaver?.style ?? "matrix";
        if (s === "asciiClock") return Translation.tr("ASCII");
        if (s === "starfield") return Translation.tr("Stars");
        if (s === "bouncing") return Translation.tr("Bounce");
        return Translation.tr("Matrix");
    }
    mainAction: () => {
        GlobalStates.sidebarRightOpen = false;
        GlobalStates.screensaverOpen = !GlobalStates.screensaverOpen;
    }
    tooltipText: Translation.tr("Launch Retro / Matrix Screensaver (Tab cycles styles)")
}
