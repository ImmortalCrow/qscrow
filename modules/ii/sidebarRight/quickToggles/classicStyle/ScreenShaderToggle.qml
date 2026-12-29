import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: ScreenShaders.active
    buttonIcon: ScreenShaders.activeSpec?.icon ?? "palette"
    onClicked: ScreenShaders.toggle()
    altAction: () => ScreenShaders.cycle()
    StyledToolTip {
        text: Translation.tr("Hyprland Screen Shader (%1 · right-click to cycle)").arg(ScreenShaders.activeSpec?.name ?? "Off")
    }
}
