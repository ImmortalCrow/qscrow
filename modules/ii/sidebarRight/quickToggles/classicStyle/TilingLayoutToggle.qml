import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: TilingLayout.isCustom
    buttonIcon: TilingLayout.activeSpec?.icon ?? "dashboard"
    onClicked: TilingLayout.cycle()
    altAction: () => TilingLayout.setLayout("dwindle")
    StyledToolTip {
        text: Translation.tr("Tiling Layout: %1 (click to cycle · right-click for Dwindle)").arg(TilingLayout.activeSpec?.name ?? "Dwindle")
    }
}
