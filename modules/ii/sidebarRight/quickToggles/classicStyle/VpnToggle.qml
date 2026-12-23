import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

QuickToggleButton {
    toggled: Vpn.connected
    buttonIcon: Vpn.connected ? "vpn_lock" : "vpn_key"
    onClicked: Vpn.toggle()

    StyledToolTip {
        text: Vpn.available
            ? Translation.tr("%1 | Right-click to manage").arg(Vpn.statusText)
            : Translation.tr("No VPN profiles yet | Click to import one")
    }
}
