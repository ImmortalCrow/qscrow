import qs.services
import qs.modules.common
import qs.modules.common.widgets

QuickToggleButton {
    id: root
    readonly property var scenes: [
        { id: "garyu",  name: Translation.tr("Garyu"),  icon: "local_fire_department" },
        { id: "nagisa", name: Translation.tr("Nagisa"), icon: "waves" },
        { id: "yoake",  name: Translation.tr("Yoake"),  icon: "water" },
        { id: "susuki", name: Translation.tr("Susuki"), icon: "grass" }
    ]
    readonly property string curId: String(Config.options?.background?.livingScene ?? "")
    readonly property var curSpec: scenes.find(s => s.id === curId) ?? null

    toggled: curSpec !== null
    buttonIcon: curSpec ? curSpec.icon : "landscape"
    onClicked: {
        const idx = scenes.findIndex(s => s.id === curId);
        if (idx < 0) Config.options.background.livingScene = scenes[0].id;
        else if (idx >= scenes.length - 1) Config.options.background.livingScene = "";
        else Config.options.background.livingScene = scenes[idx + 1].id;
    }
    altAction: () => { Config.options.background.livingScene = ""; }
    StyledToolTip {
        text: Translation.tr("Living Wallpaper (%1) · Click to cycle · Right-click Off").arg(curSpec ? curSpec.name : Translation.tr("Off"))
    }
}
