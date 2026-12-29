import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: TilingLayout.isMaster
    buttonIcon: TilingLayout.isMaster ? "view_sidebar" : "dashboard"
    onClicked: TilingLayout.toggle()
    StyledToolTip {
        text: Translation.tr("Tiling Layout (Dwindle / Master)")
    }
}
