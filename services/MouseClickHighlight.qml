pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common

/** Receives non-consuming mouse binds and publishes each click for the ripple. */
Singleton {
    id: root

    readonly property bool enabled: Config.options.overlay.mouseClickRipple ?? false
    // Published after the cursor query returns, so position and button always
    // describe the same click.
    property int sequence: 0
    property string button: ""
    property var position: ({ x: 0, y: 0 })
    property int lastClickAt: 0

    Process {
        id: cursorProc

        command: ["hyprctl", "-j", "cursorpos"]
        property string pendingButton: ""

        stdout: StdioCollector {
            onStreamFinished: {
                let point = { x: 0, y: 0 };
                try {
                    const parsed = JSON.parse(text);
                    point = { x: Number(parsed.x) || 0, y: Number(parsed.y) || 0 };
                } catch (e) {
                    // A missing or malformed cursor reply must not break the
                    // counter: the ripple simply appears at the last point.
                }
                root.position = point;
                root.button = cursorProc.pendingButton;
                root.lastClickAt = Date.now();
                root.sequence += 1;
            }
        }
    }

    function activate(button: string): void {
        if (!root.enabled) return;
        cursorProc.pendingButton = button;
        cursorProc.running = false;
        cursorProc.running = true;
    }

    function toggle(): void {
        const next = !root.enabled;
        Config.options.overlay.mouseClickRipple = next;
        if (next) {
            Qt.callLater(() => root.activate("left"));
        }
    }

    CompositorGlobalShortcut {
        name: "mouseClickRipple:left"
        description: "Mouse click ripple: primary button"
        onPressed: root.activate("left")
    }

    CompositorGlobalShortcut {
        name: "mouseClickRipple:right"
        description: "Mouse click ripple: secondary button"
        onPressed: root.activate("right")
    }

    CompositorGlobalShortcut {
        name: "mouseClickRipple:toggle"
        description: "Mouse click ripple: toggle"
        onPressed: root.toggle()
    }

    // Alt + 3/4/5-finger touchpad gestures (and plain 5-finger) call these.
    CompositorGlobalShortcut {
        name: "mouseClickRipple:finger3"
        description: "Mouse click ripple: three-finger gesture"
        onPressed: root.activate("finger3")
    }

    CompositorGlobalShortcut {
        name: "mouseClickRipple:finger4"
        description: "Mouse click ripple: four-finger gesture"
        onPressed: root.activate("finger4")
    }

    CompositorGlobalShortcut {
        name: "mouseClickRipple:finger5"
        description: "Mouse click ripple: five-finger gesture"
        onPressed: root.activate("finger5")
    }
}
