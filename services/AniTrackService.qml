pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * AniTrack weekly anime airing schedule service (AniList GraphQL API, keyless).
 * Only fetches when the AniTrack desktop widget is enabled.
 */
Singleton {
    id: root

    property var items: []
    property bool loading: fetchProc.running
    property string errorText: ""
    property int nowSec: Math.floor(Date.now() / 1000)

    readonly property bool enabled: Boolean(Config.options?.background?.widgets?.anitrack?.enable)

    onEnabledChanged: {
        if (enabled && items.length === 0) refresh(false);
    }

    function refresh(force = false) {
        const script = `${FileUtils.trimFileProtocol(Directories.scriptPath)}/anitrack/fetch_schedule.py`;
        fetchProc.command = force ? ["python3", script, "--force"] : ["python3", script];
        fetchProc.running = false;
        fetchProc.running = true;
    }

    function formatCountdown(airingAt) {
        const diff = Number(airingAt) - root.nowSec;
        if (diff <= 0) {
            const ago = Math.abs(diff);
            if (ago < 3600) return Translation.tr("Aired %1m ago").arg(Math.max(1, Math.floor(ago / 60)));
            return Translation.tr("Aired %1h ago").arg(Math.floor(ago / 3600));
        }
        const days = Math.floor(diff / 86400);
        const hrs = Math.floor((diff % 86400) / 3600);
        const mins = Math.floor((diff % 3600) / 60);
        if (days > 0) return `${days}d ${hrs}h`;
        if (hrs > 0) return `${hrs}h ${mins}m`;
        return `${Math.max(1, mins)}m`;
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.enabled
        onTriggered: root.nowSec = Math.floor(Date.now() / 1000)
    }

    Timer {
        interval: 1800000
        repeat: true
        running: root.enabled
        onTriggered: root.refresh(false)
    }

    Process {
        id: fetchProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse((text ?? "").trim() || "{}");
                    root.items = Array.isArray(data.items) ? data.items : [];
                    root.errorText = data.error ?? "";
                    root.nowSec = Math.floor(Date.now() / 1000);
                } catch (e) {
                    root.errorText = String(e);
                }
            }
        }
    }
}
