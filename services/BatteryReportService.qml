pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Rootless Battery Discharge & Per-Process CPU Power Report service
 * (inspired by pocket-dots `battery-report`).
 */
Singleton {
    id: root

    readonly property string scriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/battery/battery_report.py`)

    property bool running: reportProc.running
    property bool hasReport: false
    property string status: ""
    property int capacity: 0
    property real watts: 0
    property real energyWh: 0
    property real hoursLeft: -1
    property var topProcesses: []
    property string summaryText: ""

    function runReport(seconds) {
        if (reportProc.running) return;
        const sec = Math.max(1, Math.min(8, Number(seconds ?? 2)));
        reportProc.command = ["python3", root.scriptPath, String(sec)];
        reportProc.running = true;
    }

    Process {
        id: reportProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const obj = JSON.parse(text.trim() || "{}");
                    const b = obj.battery ?? {};
                    root.status = String(b.status ?? "");
                    root.capacity = Number(b.capacity ?? 0);
                    root.watts = Number(b.watts ?? 0);
                    root.energyWh = Number(b.energyWh ?? 0);
                    root.hoursLeft = (b.hoursLeft !== null && b.hoursLeft !== undefined) ? Number(b.hoursLeft) : -1;
                    root.topProcesses = Array.isArray(obj.topProcesses) ? obj.topProcesses : [];
                    root.hasReport = true;

                    const wattStr = root.watts > 0 ? `${root.watts.toFixed(1)} W` : Translation.tr("AC / Idle");
                    const etaStr = root.hoursLeft > 0
                        ? ` · ~${Math.floor(root.hoursLeft)}h ${Math.round((root.hoursLeft % 1) * 60)}m`
                        : "";
                    const topStr = root.topProcesses.length > 0
                        ? root.topProcesses.slice(0, 3).map(p => `${p.name} (${p.cpu}%)`).join(", ")
                        : Translation.tr("Idle");
                    root.summaryText = `${root.capacity}% (${root.status}) · ${wattStr}${etaStr}\n${Translation.tr("Top CPU:")} ${topStr}`;
                } catch (e) {
                    root.summaryText = Translation.tr("Failed to read battery report");
                }
            }
        }
    }

    IpcHandler {
        target: "batteryReport"
        function run(): void { root.runReport(2); }
        function summary(): string { return root.summaryText; }
    }
}
