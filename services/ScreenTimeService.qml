pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common

/**
 * Shared singleton for Screen Time tracking so multi-monitor setups only run
 * one tracker process and one FileView regardless of screen count.
 */
Singleton {
    id: root

    property int consumers: 0
    readonly property bool active: CoreBinary.ready && consumers > 0 && !GlobalStates.screenLocked

    property var parsedData: null
    readonly property int totalScreentime: parsedData?.total_screentime ?? 0
    readonly property int totalUptime: parsedData?.total_uptime ?? 0
    readonly property var appsData: parsedData?.apps ?? ({})
    readonly property var hourlyUsage: parsedData?.hourly_usage ?? ({})

    Process {
        id: trackerProc
        command: CoreBinary.command(
            ["screentime"],
            ["python3", Quickshell.shellPath("scripts/screentime/screentime_tracker.py")]
        )
        running: root.active
    }

    FileView {
        id: screentimeFileView
        path: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/screentime.json"
        watchChanges: root.consumers > 0
        onFileChanged: reload()
        onLoaded: {
            try {
                const textData = screentimeFileView.text().trim();
                if (textData) {
                    root.parsedData = JSON.parse(textData);
                }
            } catch (e) {
                console.log("[ScreenTimeService] Error parsing JSON:", e);
            }
        }
    }

    onConsumersChanged: {
        if (consumers > 0) screentimeFileView.reload();
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (!GlobalStates.screenLocked && root.consumers > 0) {
                screentimeFileView.reload();
            }
        }
    }
}
