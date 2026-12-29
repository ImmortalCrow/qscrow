pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions

/**
 * Liftable, pizza-thinking free-roaming Shimeji Cat pet overlay
 * (ported from LuYishan-4/caelestia-kde-plugins/plugins/shimeji-cat).
 * Input mask covers ONLY the cat sprite rectangles so the desktop & windows remain clickable.
 */
Scope {
    id: root

    readonly property bool enabled: Persistent.states.shimejiCat?.enable ?? false
    readonly property int petCount: Math.max(1, Math.min(5, Config.options?.shimejiCat?.petCount ?? 1))
    readonly property bool aboveWindows: Config.options?.shimejiCat?.aboveWindows ?? true

    IpcHandler {
        target: "shimejiCat"
        function toggle(): void {
            Persistent.states.shimejiCat.enable = !Persistent.states.shimejiCat.enable;
        }
    }

    Variants {
        model: Quickshell.screens

        delegate: Loader {
            id: catLoader
            required property var modelData
            active: root.enabled && !GlobalStates.screenLocked

            sourceComponent: PanelWindow {
                id: win
                screen: catLoader.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:shimejiCat"
                WlrLayershell.layer: root.aboveWindows ? WlrLayer.Overlay : WlrLayer.Bottom
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }

                readonly property real barTop: (!Config.options.bar.vertical && !Config.options.bar.bottom) ? Appearance.sizes.barHeight : 0
                readonly property real barBottom: (!Config.options.bar.vertical && Config.options.bar.bottom) ? Appearance.sizes.barHeight : 0
                readonly property rect playArea: Qt.rect(
                    0,
                    barTop,
                    win.screen.width,
                    Math.max(160, win.screen.height - barTop - barBottom)
                )
                readonly property string spriteDir: {
                    const p = FileUtils.trimFileProtocol(Quickshell.shellPath("assets/mascots/shimeji-cat"));
                    return `file://${p.endsWith("/") ? p : (p + "/")}`;
                }

                Item {
                    id: spriteContainer
                    anchors.fill: parent

                    Repeater {
                        id: spriteRepeater
                        model: root.petCount

                        ShimejiSprite {
                            playArea: win.playArea
                            spriteDir: win.spriteDir
                        }
                    }
                }

                Instantiator {
                    id: spriteRegions
                    model: spriteRepeater.count

                    delegate: Region {
                        required property int index
                        item: spriteRepeater.itemAt(index)
                    }
                }

                mask: Region {
                    regions: {
                        let arr = [];
                        for (let i = 0; i < spriteRegions.count; i++) {
                            let obj = spriteRegions.objectAt(i);
                            if (obj) arr.push(obj);
                        }
                        return arr;
                    }
                }
            }
        }
    }
}
