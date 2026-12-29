pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Built-in Lo-Fi / Online Radio & Local Beats Player (inspired by JaKooLit's RofiBeats.sh).
 * Plays audio-only streams or shuffled ~/Music via a dedicated background mpv process
 * with an isolated IPC socket so it never interferes with mpvpaper or OverlayMpvService.
 */
Singleton {
    id: root

    readonly property string ipcSocketPath: "/tmp/qscrow-radio-mpv.sock"

    readonly property var builtInStations: [
        {
            id: "lofi_girl",
            name: "Lofi Girl — Beats to Relax",
            genre: "Lo-Fi Hip Hop",
            icon: "headphones",
            url: "https://play.streamafrica.net/lofiradio"
        },
        {
            id: "chillhop",
            name: "Chillhop Radio",
            genre: "Chill / Study",
            icon: "local_cafe",
            url: "http://stream.zeno.fm/fyn8eh3h5f8uv"
        },
        {
            id: "synthwave",
            name: "Nightride FM — Synthwave",
            genre: "Synthwave / Retrowave",
            icon: "electric_bolt",
            url: "https://stream.nightride.fm/nightride.m4a"
        },
        {
            id: "chillsynth",
            name: "Nightride FM — Chillsynth",
            genre: "Chillsynth / Ambient",
            icon: "nights_stay",
            url: "https://stream.nightride.fm/chillsynth.m4a"
        },
        {
            id: "somafm_groove",
            name: "SomaFM — Groove Salad",
            genre: "Downtempo / Ambient",
            icon: "graphic_eq",
            url: "https://ice1.somafm.com/groovesalad-128-mp3"
        },
        {
            id: "somafm_drone",
            name: "SomaFM — Drone Zone",
            genre: "Deep Focus / Space",
            icon: "public",
            url: "https://ice1.somafm.com/dronezone-128-mp3"
        },
        {
            id: "jazz_coffee",
            name: "Smooth Coffee Jazz",
            genre: "Jazz / Lounge",
            icon: "piano",
            url: "https://ice1.somafm.com/sonicuniverse-128-mp3"
        },
        {
            id: "quran_mishary",
            name: "Quran Radio — Mishary Alafasy",
            genre: "Recitation",
            icon: "mosque",
            url: "https://backup.qurango.net/radio/mishary_alafasi"
        }
    ]

    readonly property var allStations: {
        const custom = (Config.ready && Array.isArray(Config.options?.radio?.customStations))
            ? Config.options.radio.customStations
            : [];
        const customMapped = custom
            .filter(s => s && s.url)
            .map((s, idx) => ({
                id: `custom_${idx}`,
                name: String(s.name || s.url),
                genre: Translation.tr("Custom Stream"),
                icon: "radio",
                url: String(s.url),
                custom: true,
                customIndex: idx
            }));
        return root.builtInStations.concat(customMapped);
    }

    property bool playing: mpvProc.running
    property bool paused: false
    property string currentId: ""
    property string currentName: ""
    property string currentUrl: ""
    property bool isLocalMode: false
    property int volume: Config.ready ? Math.max(0, Math.min(100, Config.options?.radio?.volume ?? 65)) : 65

    // Pending launch after stopping previous mpv instance cleanly
    property var _queuedCommand: null
    property string _queuedId: ""
    property string _queuedName: ""
    property string _queuedUrl: ""
    property bool _queuedLocal: false

    function _launchMpv(cmd, id, name, url, isLocal) {
        if (mpvProc.running) {
            root._queuedCommand = cmd;
            root._queuedId = id;
            root._queuedName = name;
            root._queuedUrl = url;
            root._queuedLocal = isLocal;
            mpvProc.running = false;
            return;
        }
        root.currentId = id;
        root.currentName = name;
        root.currentUrl = url;
        root.isLocalMode = isLocal;
        root.paused = false;
        mpvProc.command = cmd;
        mpvProc.running = true;
    }

    function playStation(stationId) {
        const st = root.allStations.find(s => s.id === stationId);
        if (!st) return;
        const cmd = [
            "mpv",
            "--no-video",
            "--force-window=no",
            "--idle=no",
            "--really-quiet",
            `--volume=${root.volume}`,
            `--input-ipc-server=${root.ipcSocketPath}`,
            st.url
        ];
        root._launchMpv(cmd, st.id, st.name, st.url, false);
        ToastService.show(Translation.tr("Radio Playing"), st.name, st.icon || "radio", "info", 2200);
    }

    function playLocalBeats() {
        const musicDir = FileUtils.trimFileProtocol(`${Directories.home}/Music`);
        const cmd = [
            "mpv",
            "--no-video",
            "--force-window=no",
            "--idle=no",
            "--really-quiet",
            "--shuffle",
            "--loop-playlist=inf",
            `--volume=${root.volume}`,
            `--input-ipc-server=${root.ipcSocketPath}`,
            musicDir
        ];
        root._launchMpv(cmd, "local_music", Translation.tr("Local Beats (~/Music)"), musicDir, true);
        ToastService.show(Translation.tr("Local Beats"), Translation.tr("Shuffling ~/Music"), "library_music", "info", 2200);
    }

    function stop() {
        root._queuedCommand = null;
        if (mpvProc.running) {
            mpvProc.running = false;
        }
        root.paused = false;
        root.currentId = "";
        root.currentName = "";
        root.currentUrl = "";
        root.isLocalMode = false;
    }

    function togglePause() {
        if (!mpvProc.running) {
            if (root.currentId === "local_music") {
                root.playLocalBeats();
            } else if (root.currentId.length > 0) {
                root.playStation(root.currentId);
            } else if (root.allStations.length > 0) {
                root.playStation(root.allStations[0].id);
            }
            return;
        }
        root.paused = !root.paused;
        root._sendMpvCommand(JSON.stringify({ command: ["set_property", "pause", root.paused] }));
    }

    function setVolume(vol) {
        const clamped = Math.max(0, Math.min(100, Math.round(vol)));
        root.volume = clamped;
        if (Config.ready && Config.options?.radio) {
            Config.options.radio.volume = clamped;
        }
        if (mpvProc.running) {
            root._sendMpvCommand(JSON.stringify({ command: ["set_property", "volume", clamped] }));
        }
    }

    function _sendMpvCommand(jsonPayload) {
        Quickshell.execDetached([
            "python3", "-c",
            "import socket, sys\ns = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)\ntry:\n s.settimeout(0.5)\n s.connect(sys.argv[1])\n s.sendall((sys.argv[2] + '\\n').encode())\nexcept Exception:\n pass\nfinally:\n s.close()",
            root.ipcSocketPath,
            jsonPayload
        ]);
    }

    function addCustomStation(name, url) {
        const cleanUrl = String(url ?? "").trim();
        if (cleanUrl.length === 0) return;
        const cleanName = String(name ?? "").trim() || cleanUrl.replace(/^https?:\/\//, "").slice(0, 32);
        const list = Array.isArray(Config.options?.radio?.customStations)
            ? Config.options.radio.customStations.slice()
            : [];
        list.push({ name: cleanName, url: cleanUrl });
        Config.options.radio.customStations = list;
    }

    function removeCustomStation(customIndex) {
        const list = Array.isArray(Config.options?.radio?.customStations)
            ? Config.options.radio.customStations.slice()
            : [];
        if (customIndex < 0 || customIndex >= list.length) return;
        if (root.currentId === `custom_${customIndex}`) root.stop();
        list.splice(customIndex, 1);
        Config.options.radio.customStations = list;
    }

    Process {
        id: mpvProc
        running: false
        onExited: (exitCode, exitStatus) => {
            if (root._queuedCommand !== null) {
                const nextCmd = root._queuedCommand;
                const nextId = root._queuedId;
                const nextName = root._queuedName;
                const nextUrl = root._queuedUrl;
                const nextLocal = root._queuedLocal;
                root._queuedCommand = null;
                root.currentId = nextId;
                root.currentName = nextName;
                root.currentUrl = nextUrl;
                root.isLocalMode = nextLocal;
                root.paused = false;
                mpvProc.command = nextCmd;
                mpvProc.running = true;
            } else {
                root.paused = false;
            }
        }
    }

    IpcHandler {
        target: "radio"
        function toggle(): void { root.togglePause(); }
        function stop(): void { root.stop(); }
        function playStation(stationId: string): void { root.playStation(stationId); }
        function playLocal(): void { root.playLocalBeats(); }
    }
}
