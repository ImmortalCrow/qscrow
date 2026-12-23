import QtQuick
import qs.services
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("VPN")
    icon: Vpn.connected ? "vpn_lock" : "vpn_key"
    statusText: !Vpn.available
        ? Translation.tr("Set up")
        : Vpn.statusText
    tooltipText: Vpn.available
        ? Translation.tr("%1 | Right-click to manage profiles").arg(Vpn.statusText)
        : Translation.tr("No VPN profiles yet | Click to import one")

    toggled: Vpn.connected
    mainAction: () => Vpn.toggle()
    hasMenu: true
}
