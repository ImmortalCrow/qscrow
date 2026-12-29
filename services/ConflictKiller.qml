pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string killDialogQmlPath: FileUtils.trimFileProtocol(Quickshell.shellPath("killDialog.qml"))

    function load() {
        // dummy to force init
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready) checkConflictsProc.running = true
        }
    }

    // Only check for conflicting notification daemons (mako/dunst).
    // Do NOT kill `kded6`: Qt6/Dolphin/Kate immediately respawn it via D-Bus,
    // and killing kded6 wipes RegisteredStatusNotifierItems (dropping Vesktop /
    // Electron tray icons and leaving dead ghost icons behind).
    Process {
        id: checkConflictsProc
        command: ["bash", "-c", `pidof mako dunst 2>/dev/null || true`]
        stdout: StdioCollector {
            onStreamFinished: {
                const conflictingNotifications = this.text.trim().length > 0;
                if (!conflictingNotifications) return;
                if (!Config.options.conflictKiller.autoKillNotificationDaemons) {
                    Quickshell.execDetached(["qs", "-p", root.killDialogQmlPath]);
                } else {
                    Quickshell.execDetached(["killall", "mako", "dunst"]);
                }
            }
        }
    }
}
