pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common

/**
 * Live audio BPM & beat-pulse tracker (inspired by Caelestia's BeatTracker).
 * Uses the zero-dependency Rust `qscrow-core beat-tracker` daemon when built,
 * and falls back automatically to low-band `cava` peak analysis when unavailable.
 * Only runs while at least one consumer is visible AND audio is playing (0% idle CPU).
 */
Singleton {
    id: root

    property real bpm: 120.0
    property real energy: 0.0
    property bool beatPulse: false
    property int activeConsumers: 0

    readonly property bool playing: MprisController.activePlayer?.isPlaying ?? false
    readonly property bool shouldRun: root.activeConsumers > 0 && root.playing

    property real _cavaMean: 0.0
    property real _lastPeakMs: 0
    property var _intervals: []

    function registerConsumer() {
        root.activeConsumers = root.activeConsumers + 1;
    }

    function unregisterConsumer() {
        root.activeConsumers = Math.max(0, root.activeConsumers - 1);
    }

    function triggerPulse() {
        root.beatPulse = true;
        pulseResetTimer.restart();
    }

    Timer {
        id: pulseResetTimer
        interval: 90
        repeat: false
        onTriggered: root.beatPulse = false
    }

    onShouldRunChanged: {
        if (!root.shouldRun) {
            root.beatPulse = false;
            root.energy = 0.0;
        }
    }

    // Native Rust backend (parec/pw-cat PCM low-pass onset detector)
    Process {
        id: rustBeatProc
        running: root.shouldRun && CoreBinary.ready && CoreBinary.available
        command: [CoreBinary.binaryPath, "beat-tracker"]
        stdout: SplitParser {
            onRead: data => {
                const line = data.trim();
                if (!line.startsWith("{")) return;
                try {
                    const obj = JSON.parse(line);
                    if (typeof obj.bpm === "number" && isFinite(obj.bpm))
                        root.bpm = Math.max(60, Math.min(200, obj.bpm));
                    if (typeof obj.energy === "number" && isFinite(obj.energy))
                        root.energy = Math.max(0, Math.min(1, obj.energy));
                    if (obj.beat)
                        root.triggerPulse();
                } catch (e) {}
            }
        }
    }

    // Pure-QML fallback when qscrow-core binary is not built: estimates BPM from cava bass bars
    Connections {
        target: GlobalStates
        enabled: root.shouldRun && CoreBinary.ready && !CoreBinary.available
        function onVisualizerPointsChanged() {
            const pts = GlobalStates.visualizerPoints;
            if (!pts || pts.length < 4) return;
            const bassBins = Math.min(6, pts.length);
            let sum = 0;
            for (let i = 0; i < bassBins; i++) sum += (pts[i] ?? 0);
            const bass = sum / bassBins;
            const norm = Math.min(1, bass / 80.0);
            root.energy = root.energy * 0.7 + norm * 0.3;
            const mean = root._cavaMean;
            root._cavaMean = mean * 0.92 + bass * 0.08;
            const now = Date.now();
            if (bass > 18 && bass > mean * 1.45 && (now - root._lastPeakMs) >= 260) {
                if (root._lastPeakMs > 0) {
                    const dt = (now - root._lastPeakMs) / 1000.0;
                    if (dt >= 0.25 && dt <= 1.8) {
                        let inst = 60.0 / dt;
                        while (inst < 65) inst *= 2;
                        while (inst > 185) inst *= 0.5;
                        const next = root._intervals.slice(-9);
                        next.push(inst);
                        root._intervals = next;
                        const sorted = next.slice().sort((a, b) => a - b);
                        const med = sorted[Math.floor(sorted.length / 2)];
                        root.bpm = root.bpm * 0.75 + med * 0.25;
                    }
                }
                root._lastPeakMs = now;
                root.triggerPulse();
            }
        }
    }
}
