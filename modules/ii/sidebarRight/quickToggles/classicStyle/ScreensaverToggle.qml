import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: GlobalStates.screensaverOpen
    buttonIcon: "auto_awesome_motion"
    onClicked: {
        GlobalStates.sidebarRightOpen = false;
        GlobalStates.screensaverOpen = !GlobalStates.screensaverOpen;
    }
    StyledToolTip {
        text: Translation.tr("Retro / Matrix Screensaver")
    }
}
