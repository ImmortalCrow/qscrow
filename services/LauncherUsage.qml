pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Frecency-ranked application launch history (inspired by pocket-dots / Impasto).
 * Stores only desktop entry IDs with an exponential 30-day half-life decay so
 * frequently & recently opened apps naturally rise to the top of Overview search.
 */
Singleton {
    id: root

    readonly property real halfLifeMs: 30 * 24 * 3600 * 1000
    readonly property string filePath: FileUtils.trimFileProtocol(`${Directories.state}/user/launcher-usage.json`)

    property var launches: ({})
    property bool ready: false
    property int revision: 0

    function _decayed(entry, nowMs) {
        if (!entry) return 0;
        const c = Number(entry.c ?? 0);
        const t = Number(entry.t ?? nowMs);
        if (!(c > 0)) return 0;
        const age = Math.max(0, nowMs - t);
        return c * Math.pow(0.5, age / root.halfLifeMs);
    }

    function score(appId) {
        const key = String(appId ?? "").trim();
        if (key.length === 0) return 0;
        return root._decayed(root.launches[key], Date.now());
    }

    function record(appId) {
        const key = String(appId ?? "").trim();
        if (key.length === 0) return;
        const now = Date.now();
        const prev = root._decayed(root.launches[key], now);
        const next = Object.assign({}, root.launches);
        next[key] = { c: Math.round((prev + 1.0) * 1000) / 1000, t: now };

        // Prune very stale tiny entries (keep map lean)
        const keys = Object.keys(next);
        if (keys.length > 250) {
            for (let i = 0; i < keys.length; i++) {
                if (root._decayed(next[keys[i]], now) < 0.02) {
                    delete next[keys[i]];
                }
            }
        }

        root.launches = next;
        root.revision += 1;
        saveTimer.restart();
    }

    Timer {
        id: saveTimer
        interval: 400
        repeat: false
        onTriggered: {
            usageFile.setText(JSON.stringify(root.launches));
        }
    }

    FileView {
        id: usageFile
        path: root.filePath
        watchChanges: false
        onLoaded: {
            try {
                const parsed = JSON.parse(usageFile.text() || "{}");
                if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
                    root.launches = parsed;
                    root.revision += 1;
                }
            } catch (e) {
                root.launches = ({});
            }
            root.ready = true;
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                usageFile.setText("{}");
            }
            root.ready = true;
        }
    }
}
