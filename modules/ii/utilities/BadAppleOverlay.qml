pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common

/**
 * Authentic Bad Apple wallpaper-cutout showcase (ported from LuYishan-4/caelestia-dots-kde).
 * Uses `badapple.mp4` as a dynamic alpha cutout mask (`badapple.frag.qsb`) over a
 * Material You surface layer so the white silhouettes reveal your live wallpaper underneath.
 * Auto-fetches `badapple.mp4` into ~/.cache/quickshell/badapple.mp4 if not yet cached.
 */
Scope {
    id: root

    readonly property bool enabled: Persistent.states.badApple?.enable ?? false
    readonly property string defaultCachePath: `${Quickshell.env("HOME")}/.cache/quickshell/badapple.mp4`
    readonly property string configuredPath: String(Config.options?.badApple?.videoPath ?? "").trim()
    readonly property string candidatePath: configuredPath.length > 0 ? configuredPath : defaultCachePath
    property bool hasVideoFile: false
    property bool downloading: false

    function probeOrFetch() {
        if (probeProc.running) return;
        probeProc.command = ["test", "-s", root.candidatePath];
        probeProc.running = true;
    }

    function downloadBadApple() {
        if (root.downloading || downloadProc.running) return;
        root.downloading = true;
        ToastService.show(Translation.tr("Downloading Bad Apple"), Translation.tr("Fetching badapple.mp4 (~7 MB)..."), "nutrition", "info", 3500);
        downloadProc.command = [
            "bash", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && curl -fsSL 'https://raw.githubusercontent.com/LuYishan-4/caelestia-dots-kde/main/shell/assets/badapple.mp4' -o \"$1.tmp\" && mv -f \"$1.tmp\" \"$1\"",
            "_", root.defaultCachePath
        ];
        downloadProc.running = true;
    }

    onEnabledChanged: if (enabled) root.probeOrFetch()
    onCandidatePathChanged: if (enabled) root.probeOrFetch()
    Component.onCompleted: if (enabled) root.probeOrFetch()

    Process {
        id: probeProc
        onExited: (code) => {
            root.hasVideoFile = (code === 0);
            if (code !== 0 && root.enabled && root.configuredPath.length === 0) {
                root.downloadBadApple();
            }
        }
    }

    Process {
        id: downloadProc
        onExited: (code) => {
            root.downloading = false;
            if (code === 0) {
                root.hasVideoFile = true;
                ToastService.show(Translation.tr("Bad Apple ready!"), Translation.tr("Playing showcase"), "nutrition", "success", 2500);
            } else {
                ToastService.show(Translation.tr("Bad Apple download failed"), Translation.tr("Check internet or set a local MP4 in Settings"), "error", "error", 4000);
            }
        }
    }

    IpcHandler {
        target: "badApple"
        function toggle(): void {
            Persistent.states.badApple.enable = !Persistent.states.badApple.enable;
        }
        function download(): void {
            root.downloadBadApple();
        }
    }

    Variants {
        model: Quickshell.screens

        delegate: Loader {
            id: screenLoader
            required property var modelData
            active: root.enabled && root.hasVideoFile && !GlobalStates.screenLocked

            sourceComponent: PanelWindow {
                id: win
                screen: screenLoader.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:badApple"
                WlrLayershell.layer: (Config.options?.badApple?.desktopLayerOnly ?? true)
                    ? WlrLayer.Bottom
                    : WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                // Click-through so desktop & windows remain usable while Bad Apple plays
                mask: Region { item: null }

                readonly property bool isPrimaryAudio: Quickshell.screens.length > 0 && screenLoader.modelData === Quickshell.screens[0]
                readonly property color surfaceFill: (Config.options?.badApple?.tintWithTheme ?? true)
                    ? Appearance.m3colors.m3surface
                    : "#000000"

                MediaPlayer {
                    id: mediaPlayer
                    source: root.candidatePath.startsWith("file://")
                        ? root.candidatePath
                        : `file://${root.candidatePath}`
                    loops: MediaPlayer.Infinite
                    videoOutput: vidOut
                    audioOutput: AudioOutput {
                        muted: !win.isPrimaryAudio || !(Config.options?.badApple?.audio ?? true)
                        volume: 0.65
                    }
                    Component.onCompleted: play()
                }

                VideoOutput {
                    id: vidOut
                    anchors.fill: parent
                    fillMode: VideoOutput.Stretch
                    opacity: 0.0
                    layer.enabled: true
                }

                Item {
                    id: maskContainer
                    anchors.fill: parent
                    opacity: Math.max(0.2, Math.min(1.0, Config.options?.badApple?.opacity ?? 0.96))
                    layer.enabled: true
                    layer.effect: ShaderEffect {
                        property variant mask: ShaderEffectSource {
                            sourceItem: vidOut
                            hideSource: true
                        }
                        property real videoRatio: (vidOut.sourceRect.height > 0)
                            ? (vidOut.sourceRect.width / vidOut.sourceRect.height)
                            : (4.0 / 3.0)
                        property real screenRatio: win.width / Math.max(1, win.height)

                        fragmentShader: Qt.resolvedUrl("shaders/badapple.frag.qsb")
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: win.surfaceFill
                    }
                }
            }
        }
    }
}
