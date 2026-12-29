import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: HyprlandAntiFlashbangShader.enabled
    buttonIcon: HyprlandAntiFlashbangShader.weak ? "brightness_medium" : "flash_off"
    onClicked: {
        HyprlandAntiFlashbangShader.cycle();
    }
    altAction: () => {
        HyprlandAntiFlashbangShader.disable();
    }
    StyledToolTip {
        text: Translation.tr("Anti-Flashbang shader · Click to cycle (Weak / Strong / Off) · Right-click to disable")
    }
}
