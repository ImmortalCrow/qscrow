import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: MouseClickHighlight.enabled
    buttonIcon: "ads_click"
    onClicked: {
        MouseClickHighlight.toggle()
    }
    StyledToolTip {
        text: Translation.tr("Highlight mouse clicks & touchpad taps")
    }
}
