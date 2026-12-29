import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    toggled: Persistent.states.shimejiCat.enable
    buttonIcon: "pets"
    onClicked: {
        Persistent.states.shimejiCat.enable = !Persistent.states.shimejiCat.enable;
    }
    StyledToolTip {
        text: Translation.tr("Liftable pizza-thinking desktop cat pet")
    }
}
