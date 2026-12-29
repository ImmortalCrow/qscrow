pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions

/**
 * Suikin — Procedural Water-Drop Micro UI Audio (inspired by Kazahana's Suikin).
 * Strictly opt-in: synthesizes 3 tiny pure-math water-drop / garden-jar chime WAVs
 * once into ~/.cache/quickshell/suikin/ (zero external packs, 0% CPU when disabled).
 */
Singleton {
    id: root

    readonly property bool enabled: Config.ready && (Config.options?.sounds?.uiMicroSounds ?? false)
    readonly property real volume: Math.max(0.1, Math.min(1.0, Config.options?.sounds?.uiMicroVolume ?? 0.45))
    readonly property string cacheDir: `${FileUtils.trimFileProtocol(Directories.genericCache)}/quickshell/suikin`
    property bool generated: false

    function ensureGenerated() {
        if (root.generated || genProc.running) return;
        genProc.running = true;
    }

    function play(kind) {
        if (!root.enabled) return;
        if (!root.generated) {
            root.ensureGenerated();
            return;
        }
        const file = `${root.cacheDir}/${kind || "drop"}.wav`;
        const paVol = Math.round(root.volume * 65536);
        Quickshell.execDetached(["paplay", `--volume=${paVol}`, file]);
    }

    onEnabledChanged: {
        if (root.enabled) root.ensureGenerated();
    }

    Connections {
        target: GlobalStates
        enabled: root.enabled
        function onSidebarRightOpenChanged() { root.play(GlobalStates.sidebarRightOpen ? "open" : "close"); }
        function onSidebarLeftOpenChanged() { root.play(GlobalStates.sidebarLeftOpen ? "open" : "close"); }
        function onOverviewOpenChanged() { root.play(GlobalStates.overviewOpen ? "open" : "close"); }
    }

    Process {
        id: genProc
        command: ["python3", "-c",
            "import math, os, struct, sys, wave\n"
            + "d = sys.argv[1]; os.makedirs(d, exist_ok=True)\n"
            + "sr = 44100\n"
            + "def synth(path, f0, f1, dur, decay):\n"
            + "    if os.path.isfile(path) and os.path.getsize(path) > 200: return\n"
            + "    n = int(sr * dur)\n"
            + "    frames = bytearray()\n"
            + "    phase = 0.0\n"
            + "    for i in range(n):\n"
            + "        t = i / sr\n"
            + "        frac = i / max(1, n)\n"
            + "        freq = f0 + (f1 - f0) * (frac ** 0.7)\n"
            + "        phase += 2.0 * math.pi * freq / sr\n"
            + "        env = math.sin(min(1.0, t / 0.004) * math.pi * 0.5) * math.exp(-t * decay)\n"
            + "        val = (math.sin(phase) * 0.8 + math.sin(phase * 2.02) * 0.2) * env * 0.55\n"
            + "        frames += struct.pack('<h', max(-32767, min(32767, int(val * 32767))))\n"
            + "    with wave.open(path, 'wb') as wf:\n"
            + "        wf.setnchannels(1); wf.setsampwidth(2); wf.setframerate(sr); wf.writeframes(frames)\n"
            + "synth(os.path.join(d, 'open.wav'),  520.0, 880.0, 0.11, 28.0)\n"
            + "synth(os.path.join(d, 'close.wav'), 740.0, 460.0, 0.10, 32.0)\n"
            + "synth(os.path.join(d, 'drop.wav'),  640.0, 1040.0, 0.12, 26.0)\n",
            root.cacheDir]
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) root.generated = true;
        }
    }

    IpcHandler {
        target: "suikin"
        function play(kind: string): void {
            if (!root.generated) root.ensureGenerated();
            else {
                const file = `${root.cacheDir}/${kind || "drop"}.wav`;
                const paVol = Math.round(root.volume * 65536);
                Quickshell.execDetached(["paplay", `--volume=${paVol}`, file]);
            }
        }
    }
}
