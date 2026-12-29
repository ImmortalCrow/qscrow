pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var layers: ({})
    property real barZone: 0
    property string barEdge: "top"
    property real dockZone: 0
    property string dockEdge: "bottom"
    readonly property real topZone: (barEdge === "top" ? barZone : 0) + (dockEdge === "top" ? dockZone : 0)
    readonly property real bottomZone: (barEdge === "bottom" ? barZone : 0) + (dockEdge === "bottom" ? dockZone : 0)
    readonly property real leftZone: (barEdge === "left" ? barZone : 0) + (dockEdge === "left" ? dockZone : 0)
    readonly property real rightZone: (barEdge === "right" ? barZone : 0) + (dockEdge === "right" ? dockZone : 0)

    property bool pendingRefresh: false

    function refresh() {
        debounce.restart()
    }

    Timer {
        id: debounce
        interval: 120
        onTriggered: {
            if (collector.running) {
                root.pendingRefresh = true
                return
            }
            root.pendingRefresh = false
            collector.running = true
        }
    }

    Process {
        id: collector
        command: ["timeout", "3", "hyprctl", "layers", "-j"]
        onExited: {
            if (root.pendingRefresh) {
                root.pendingRefresh = false
                debounce.restart()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.layers = JSON.parse(text)
                } catch (e) {}
            }
        }
    }
}
