pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common

/**
 * Shared singleton for Connected Devices battery polling so multi-monitor
 * setups only run one monitor_trigger.py and one get_devices.py instance.
 */
Singleton {
    id: root

    property int consumers: 0
    readonly property bool active: CoreBinary.ready && consumers > 0 && !GlobalStates.screenLocked

    property var devicesList: []
    property bool loading: true
    property bool pendingRefresh: false

    function refreshDevices() {
        if (devicesProc.running) {
            root.pendingRefresh = true;
            return;
        }
        root.pendingRefresh = false;
        devicesProc.running = true;
    }

    onActiveChanged: {
        if (active) {
            refreshDevices();
        } else {
            refreshDelayTimer.stop();
        }
    }

    Process {
        id: devicesProc
        command: CoreBinary.command(
            ["devices-list"],
            ["python3", Quickshell.shellPath("scripts/devices/get_devices.py")]
        )
        running: false
        onExited: {
            if (root.pendingRefresh && root.active) {
                root.pendingRefresh = false;
                devicesProc.running = true;
            }
        }
        stdout: StdioCollector {
            id: devicesOutputCollector
            onStreamFinished: {
                const output = devicesOutputCollector.text.trim();
                if (output) {
                    try {
                        root.devicesList = JSON.parse(output);
                    } catch (e) {
                        console.log("[ConnectedDevicesService] Error parsing JSON:", e);
                    }
                }
                root.loading = false;
            }
        }
    }

    Process {
        id: triggerProc
        command: CoreBinary.command(
            ["devices-monitor"],
            ["python3", Quickshell.shellPath("scripts/devices/monitor_trigger.py")]
        )
        running: root.active
        stdout: StdioCollector {
            onStreamFinished: {
                triggerProc.running = false;
                if (root.active)
                    refreshDelayTimer.start();
            }
        }
    }

    Timer {
        id: refreshDelayTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (!root.active) return;
            root.refreshDevices();
            triggerProc.running = true;
        }
    }

    Timer {
        id: refreshTimer
        interval: 30000
        running: root.active
        repeat: true
        onTriggered: root.refreshDevices()
    }
}
