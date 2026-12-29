import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: Persistent.states.badApple.enable
    buttonIcon: "nutrition"
    onClicked: {
        Persistent.states.badApple.enable = !Persistent.states.badApple.enable;
        ToastService.show(
            Persistent.states.badApple.enable ? Translation.tr("Bad Apple ON") : Translation.tr("Bad Apple OFF"),
            "",
            "nutrition",
            "info"
        );
    }
    StyledToolTip {
        text: Translation.tr("Bad Apple wallpaper cutout showcase")
    }
}
