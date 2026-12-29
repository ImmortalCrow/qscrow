pragma Singleton
pragma ComponentBehavior: Bound
import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

/**
 * Audio state for the shell.
 *
 * pactl (AudioDevices) is the single generic source of truth for *device*
 * volume, mute and defaults: it works for ALSA, USB, HDMI and Bluetooth alike
 * and does not depend on a particular node being bound or on device-name
 * patterns. PipeWire nodes are used only for per-app streams and meters.
 */
Singleton {
    id: root

    // Shared value-scroll step for volume, in percent (0-1 for setOutputVolume).
    readonly property real valueScrollStepFraction: Config.options.interactions.valueScrollStep / 100
    // One ceiling for every sink and application: 150%. PipeWire itself
    // accepts much more, which is how a wheel or a hand-edited slider used to
    // reach absurd values (and sound like clipping).
    readonly property real maxVolume: 1.5
    readonly property int maxVolumePercent: 150

    // pactl refreshes asynchronously: two fast wheel notches would both read
    // the same stale level and write the same absolute value. Keep the last
    // commanded value per device until that device catches up. Brightness uses
    // the same idea for its own value.
    property var pendingStepVolumes: ({})

    Timer {
        id: pendingStepClear
        interval: 2000
        onTriggered: root.pendingStepVolumes = ({})
    }

    // Misc props
    property bool ready: (AudioDevices.sinks.length > 0 || AudioDevices.sources.length > 0)
        || (root.sink?.ready ?? false)
    // Pipewire.defaultAudioSink/defaultAudioSource can stay null after a
    // Bluetooth node is recreated under the same name (Quickshell #1301), and
    // may be briefly null during any default change. AudioDevices already
    // knows the configured defaults by pactl name, so fall back to that node.
    function nodeByName(name, isSink) {
        if (!name) return null;
        for (const node of Pipewire.nodes.values) {
            if (node && node.name === name && node.isSink === isSink && !node.isStream) return node;
        }
        return null;
    }
    property PwNode sink: Pipewire.defaultAudioSink ?? root.nodeByName(AudioDevices.defaultSinkName, true)
    property PwNode source: Pipewire.defaultAudioSource ?? root.nodeByName(AudioDevices.defaultSourceName, false)
    readonly property real hardMaxValue: root.maxVolume
    property string audioTheme: Config.options.sounds.theme
    // Prefer live native PipeWire PwNode volume when the matching default sink
    // is bound and ready (0ms latency for smooth held-key OSD updates), with
    // throttled pactl AudioDevices as rock-solid fallback for idle/BT devices.
    property real value: {
        const pwReady = sink && sink.ready && sink.audio && !isNaN(sink.audio.volume)
            && (!AudioDevices.defaultSinkName || sink.name === AudioDevices.defaultSinkName);
        if (pwReady) return Math.min(root.maxVolume, Math.max(0, sink.audio.volume));
        const dev = AudioDevices.sink(AudioDevices.defaultSinkName);
        const level = dev ? dev.volume / 100 : (sink?.audio?.volume ?? 0);
        return Math.min(root.maxVolume, Math.max(0, level));
    }
    property real inputValue: {
        const pwReady = source && source.ready && source.audio && !isNaN(source.audio.volume)
            && (!AudioDevices.defaultSourceName || source.name === AudioDevices.defaultSourceName);
        if (pwReady) return Math.min(root.maxVolume, Math.max(0, source.audio.volume));
        const dev = AudioDevices.source(AudioDevices.defaultSourceName);
        const level = dev ? dev.volume / 100 : (source?.audio?.volume ?? 0);
        return Math.min(root.maxVolume, Math.max(0, level));
    }
    property bool outputMuted: {
        const pwReady = sink && sink.ready && sink.audio
            && (!AudioDevices.defaultSinkName || sink.name === AudioDevices.defaultSinkName);
        if (pwReady) return Boolean(sink.audio.muted);
        return (AudioDevices.sink(AudioDevices.defaultSinkName)?.mute)
            ?? (sink?.audio?.muted ?? false);
    }
    property bool inputMuted: {
        const pwReady = source && source.ready && source.audio
            && (!AudioDevices.defaultSourceName || source.name === AudioDevices.defaultSourceName);
        if (pwReady) return Boolean(source.audio.muted);
        return (AudioDevices.source(AudioDevices.defaultSourceName)?.mute)
            ?? (source?.audio?.muted ?? false);
    }

    function friendlyDeviceName(node) {
        // node.name as last resort: quickshell's property dict is partial
        // for nodes it has not negotiated, so description may be absent.
        return (node?.nickname || node?.description || (node ? String(node.name) : "") || Translation.tr("Unknown"));
    }
    function appNodeDisplayName(node) {
        if (!node) return Translation.tr("Unknown");
        const props = node.properties || ({});
        return (props["application.name"] || node.description || node.name || Translation.tr("Unknown"))
    }

    // Lists
    function correctType(node, isSink) {
        return (node.isSink === isSink) && node.audio
    }

    /*
     * PwNodePeakMonitor opens its own capture stream to measure a node:
     *
     *   application.name = "Quickshell Peak Detect"
     *   media.class      = "Stream/Input/Audio"
     *   node.name        = "quickshell"     <- the only field Quickshell's
     *   stream.monitor   = true                partial property dict exposes
     *
     * It is isSink=false, isStream=true and has audio, so without this
     * filter it passes appNodes(false) and shows up as a fake "quickshell"
     * source in the Input tab. Worse, that row enables another peak monitor,
     * which creates another capture node, which creates another row — an
     * endless recreate loop that also resets every meter before it can
     * accumulate a peak.
     */
    function isPeakMonitorNode(node) {
        return node != null && node.isStream === true && String(node.name ?? "") === "quickshell";
    }

    function appNodes(isSink) {
        return Pipewire.nodes.values.filter((node) => { // Should be list<PwNode> but it breaks ScriptModel
            return root.correctType(node, isSink) && node.isStream && !root.isPeakMonitorNode(node)
        })
    }
    // Devices are whatever pactl lists as sinks/sources — no hardcoded name
    // shapes for ALSA, USB, HDMI or Bluetooth. pactl is the generic device
    // registry; a PwNode with a matching name is its peer for meters/streams.
    // Before the first pactl refresh, media.class is the only usable signal.
    function devices(isSink) {
        const seen = {};
        const out = [];
        const pactlNames = new Set((isSink ? AudioDevices.sinks : AudioDevices.sources).map(d => d.name));
        const pactlReady = AudioDevices.sinks.length > 0 || AudioDevices.sources.length > 0;
        const want = (node) => {
            if (!node || node.isStream || node.isSink !== isSink) return false;
            const name = String(node.name ?? "");
            if (name.startsWith("ee_")) return false; // EasyEffects internal stages
            if (pactlReady) return pactlNames.has(name);
            const mediaClass = node.properties?.["media.class"] ?? "";
            return mediaClass.startsWith("Audio/");
        };
        const add = (node) => {
            if (!want(node) || seen[node.id]) return;
            seen[node.id] = true;
            out.push(node);
        };
        for (const node of Pipewire.nodes.values) add(node);
        for (const group of Pipewire.linkGroups.values) {
            add(group.source);
            add(group.target);
        }
        return out;
    }
    readonly property list<var> outputAppNodes: root.appNodes(true)
    readonly property list<var> inputAppNodes: root.appNodes(false)
    readonly property list<var> outputDevices: root.devices(true)
    readonly property list<var> inputDevices: root.devices(false)

    // PwNode for a pactl device *name*, so a row that only knows the pactl
    // name (DeviceRow) can still attach a PwNodePeakMonitor. Matched by
    // node.name first (the pulse name and the pipewire name are the same
    // string), then by friendly name as a fallback. Returns null when the
    // device has no node yet — callers hide their meter then.
    function deviceNodeByName(name, isSink) {
        if (!name) return null;
        const list = isSink ? root.outputDevices : root.inputDevices;
        for (const node of list) {
            if (String(node.name) === name) return node;
        }
        for (const node of list) {
            if (root.friendlyDeviceName(node) === name) return node;
        }
        return null;
    }

    // Signals
    signal sinkProtectionTriggered(string reason);
    // A mouse-wheel zone changed a specific device (not necessarily the
    // system default), with the screen whose zone produced it.
    signal wheelVolumeChanged(string screenName, string deviceName, real value, bool muted);

    // Device writes must go through pactl, not PwNodeAudio.volume: for a
    // device-routed node (every Bluetooth sink) Quickshell drops the write
    // server-side when the route has no volumeStep (quickshell #1178). The UI
    // moves, but the device keeps sending full volume. The pactl path in
    // AudioDevices is the same one the Devices panel uses and really applies.
    function deviceName(isSink): string {
        const fromPactl = isSink ? AudioDevices.defaultSinkName : AudioDevices.defaultSourceName;
        // Never write to a pactl default that is no longer in the device
        // list: the pactl mirror can briefly lag behind a device removal and
        // the write would go to a dead name. The live PipeWire default is
        // the safer target in that window.
        const pactlKnown = fromPactl !== ""
            && (isSink ? AudioDevices.sink(fromPactl) : AudioDevices.source(fromPactl));
        if (pactlKnown) return fromPactl;
        const node = isSink ? root.sink : root.source;
        return node ? String(node.name ?? "") : fromPactl;
    }
    function outputVolume(): real {
        const dev = AudioDevices.sink(AudioDevices.defaultSinkName);
        return dev ? Math.min(root.maxVolume, dev.volume / 100) : root.value;
    }
    function setOutputVolume(value): void {
        const name = root.deviceName(true);
        if (name) AudioDevices.setSinkVolume(name, Math.round(Math.min(root.maxVolume, Math.max(0, value)) * 100));
    }
    function setInputVolume(value): void {
        const name = root.deviceName(false);
        if (name) AudioDevices.setSourceVolume(name, Math.round(Math.min(root.maxVolume, Math.max(0, value)) * 100));
    }
    function setOutputMuted(muted): void {
        const name = root.deviceName(true);
        if (name) AudioDevices.setSinkMute(name, muted);
    }
    function setInputMuted(muted): void {
        const name = root.deviceName(false);
        if (name) AudioDevices.setSourceMute(name, muted);
    }

    // Controls
    function toggleMute() {
        if (!Audio.sink?.audio) return;
        root.setOutputMuted(!(AudioDevices.sink(AudioDevices.defaultSinkName)?.mute ?? Audio.sink.audio.muted));
    }

    function toggleMicMute() {
        if (!Audio.source?.audio) return;
        root.setInputMuted(!(AudioDevices.source(AudioDevices.defaultSourceName)?.mute ?? Audio.source.audio.muted));
    }

    // A monitor's wheel zone is bound to one output device. The assignment
    // is stored by connector name; if the device disappeared the default is
    // used again. With zero/one output there is nothing to assign, so every
    // monitor falls back to that single output.
    function wheelDeviceAssignment(screenName): string {
        const entries = Persistent.states?.audio?.wheelDeviceByScreen ?? [];
        const entry = entries.find(e => e.screen === screenName);
        return entry?.device ?? "";
    }

    function setWheelDevice(screenName, deviceName): void {
        const entries = (Persistent.states?.audio?.wheelDeviceByScreen ?? [])
            .filter(e => e.screen !== screenName);
        if (deviceName) entries.push({ screen: screenName, device: deviceName });
        Persistent.states.audio.wheelDeviceByScreen = entries;
    }

    function defaultSinkOrFirst(): string {
        if (AudioDevices.sink(AudioDevices.defaultSinkName)) return AudioDevices.defaultSinkName;
        return AudioDevices.sinks.length > 0 ? AudioDevices.sinks[0].name : "";
    }

    function wheelDeviceNameForScreen(screenName): string {
        if (AudioDevices.sinks.length <= 1)
            return root.defaultSinkOrFirst();
        const assigned = root.wheelDeviceAssignment(screenName);
        if (assigned && AudioDevices.sink(assigned)) return assigned;
        return root.defaultSinkOrFirst();
    }

    // ------------------------------------------------ main output handover
    // The output used last without Bluetooth. A Bluetooth output comes and
    // goes with the headset, and WirePlumber keeps the vanished headset as
    // the *configured* default: it falls back to another sink at runtime but
    // silently reclaims the output the moment the headset reconnects (see
    // find-selected-default-node.lua, which gives the configured node
    // priority 30000). The shell treats the last non-Bluetooth output as the
    // main channel: when the Bluetooth output that was default disappears,
    // the main output is written back as default - pactl updates the
    // configured default as well. Explicitly selecting the headset later
    // sets it as default again.
    readonly property string mainSinkName: Persistent.states?.audio?.mainSinkName ?? ""
    property string bluetoothDefaultSinkName: ""

    function isBluetoothOutput(name): bool {
        if (!name) return false;
        // pactl names a Bluetooth sink bluez_output.<mac>.<n>; a bound
        // PipeWire node of the same device carries device.api = bluez5.
        if (String(name).startsWith("bluez_output.")) return true;
        return root.nodeByName(name, true)?.properties?.["device.api"] === "bluez5";
    }

    // Pure decision: which output to fall back to. remembered is the last
    // non-Bluetooth default, sinks the pactl sink list. Never picks a
    // Bluetooth output while a wired one exists.
    function mainOutputFor(sinks, remembered): string {
        const list = sinks ?? [];
        const bluetooth = (name) => String(name ?? "").startsWith("bluez_");
        if (remembered && !bluetooth(remembered) && list.some(s => s.name === remembered))
            return remembered;
        for (const sink of list) if (!bluetooth(sink.name)) return sink.name;
        return list.length > 0 ? list[0].name : "";
    }

    function rememberMainSink(): void {
        const name = AudioDevices.defaultSinkName;
        if (!name || root.isBluetoothOutput(name) || !AudioDevices.sink(name)) return;
        if (root.mainSinkName !== name) Persistent.states.audio.mainSinkName = name;
    }

    function trackDefaultSink(): void {
        const name = AudioDevices.defaultSinkName;
        if (!name) return;
        // Never cleared here: a defaults refresh can arrive before the sink
        // list refresh that proves the device is gone, and clearing early
        // would skip repairing the configured default.
        if (root.isBluetoothOutput(name)) root.bluetoothDefaultSinkName = name;
        else root.rememberMainSink();
    }

    function restoreMainSink(): void {
        const target = root.handoverSinkFor(root.bluetoothDefaultSinkName,
            AudioDevices.sinks, root.mainSinkName, AudioDevices.defaultSinkName);
        if (root.bluetoothDefaultSinkName !== ""
                && !AudioDevices.sink(root.bluetoothDefaultSinkName)) {
            root.bluetoothDefaultSinkName = "";
        }
        // Write even when the runtime default already equals target:
        // WirePlumber's *configured* default still points at the gone
        // headset and would reclaim it on reconnect. pactl updates both.
        if (target) AudioDevices.setDefaultSink(target);
    }

    // Pure: the sink to write as default after a Bluetooth handover, or ""
    // when nothing should change. bluetoothDefault is the Bluetooth output
    // that was default, sinks the pactl list, remembered the last
    // non-Bluetooth default, currentDefault the pactl default right now.
    function handoverSinkFor(bluetoothDefault, sinks, remembered, currentDefault): string {
        if (!bluetoothDefault) return "";
        const list = sinks ?? [];
        if (list.some(sink => sink.name === bluetoothDefault)) return "";
        // WirePlumber usually fell back to a real output by itself: keep it
        // (it is what the system is already playing on) and only repair the
        // configured default. If the runtime default is still the vanished
        // headset or empty, use the remembered main output.
        const currentKnown = currentDefault
            && list.some(sink => sink.name === currentDefault)
            && !String(currentDefault).startsWith("bluez_");
        if (currentKnown) return currentDefault;
        return root.mainOutputFor(list, remembered);
    }

    function stepSinkVolume(name, delta, screenName): void {
        const dev = AudioDevices.sink(name);
        if (!name || !dev) return;
        const pending = root.pendingStepVolumes[name];
        const base = (pending === undefined) ? dev.volume / 100 : pending;
        const next = Math.max(0, Math.min(root.maxVolume, Math.round((base + delta) * 100) / 100));
        const pendingVolumes = Object.assign({}, root.pendingStepVolumes);
        pendingVolumes[name] = next;
        root.pendingStepVolumes = pendingVolumes;
        pendingStepClear.restart();
        // AudioDevices serializes pactl writes, so the absolute level is
        // safe even when several notches arrive in the same event-loop turn.
        AudioDevices.setSinkVolume(name, Math.round(next * 100));
        root.wheelVolumeChanged(screenName ?? "", name, next, dev.mute);
    }

    function prunePendingStepVolumes(): void {
        const pendingVolumes = Object.assign({}, root.pendingStepVolumes);
        let changed = false;
        for (const name in pendingVolumes) {
            const dev = AudioDevices.sink(name);
            if (!dev || Math.abs(dev.volume / 100 - pendingVolumes[name]) < 0.005) {
                delete pendingVolumes[name];
                changed = true;
            }
        }
        if (changed) root.pendingStepVolumes = pendingVolumes;
    }

    function incrementVolume() {
        root.stepSinkVolume(AudioDevices.defaultSinkName, root.valueScrollStepFraction, "");
    }

    function decrementVolume() {
        root.stepSinkVolume(AudioDevices.defaultSinkName, -root.valueScrollStepFraction, "");
    }

    function incrementVolumeForScreen(screenName) {
        root.stepSinkVolume(root.wheelDeviceNameForScreen(screenName),
            root.valueScrollStepFraction, screenName);
    }

    function decrementVolumeForScreen(screenName) {
        root.stepSinkVolume(root.wheelDeviceNameForScreen(screenName),
            -root.valueScrollStepFraction, screenName);
    }

    function setDefaultSink(node) {
        const name = String(node?.name ?? "");
        if (name) AudioDevices.setDefaultSink(name);
    }

    function setDefaultSource(node) {
        const name = String(node?.name ?? "");
        if (name) AudioDevices.setDefaultSource(name);
    }

    // Per-stream device routing (via pipewire-pulse's pactl move-sink-input /
    // move-source-output). The pulse index of a stream is its PipeWire
    // object.serial, and the pulse name of a device is its node.name.
    // "Reset" is just a move back to the current default device: no pinning
    // property is written, so the stream keeps following default changes.
    property bool routeAvailable: false

    function streamSerial(node) {
        const serial = node?.properties?.["object.serial"];
        return (serial === undefined || serial === null) ? null : String(serial);
    }

    function defaultDevice(isSink) {
        const pipewireDefault = isSink ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource;
        return pipewireDefault ?? (isSink ? root.sink : root.source);
    }

    // Device a stream links into directly, read live from the link groups
    // (playback: stream -> device, capture: device -> stream). This is often
    // a filter node (e.g. easyeffects_sink), not the device you hear.
    function directStreamDevice(node) {
        if (!node) return null;
        for (const group of Pipewire.linkGroups.values) {
            if (node.isSink) {
                if (group.source === node && group.target && !group.target.isStream) return group.target;
            } else if (group.target === node && group.source && !group.source.isStream) {
                return group.source;
            }
        }
        return null;
    }

    // Hardware devices carry a device.api (alsa, bluez5, ...); filter and
    // virtual nodes (easyeffects_sink and its internal chain) do not.
    // device.api can be missing from quickshell's partial property dict on
    // idle devices, so fall back to the well-known device name shapes.
    function isHardwareDevice(node) {
        if (!node) return false;
        if (node.properties?.["device.api"]) return true;
        return /^(alsa|bluez)_(input|output)\./.test(String(node.name ?? ""));
    }

    // Next link along the audio path after a filter node: playback follows
    // the node's outgoing link, capture the incoming one.
    function chainNextDevice(node, playback) {
        for (const group of Pipewire.linkGroups.values) {
            if (playback) {
                if (group.source === node && group.target && !group.target.isStream) return group.target;
            } else if (group.target === node && group.source && !group.source.isStream) {
                return group.source;
            }
        }
        return null;
    }

    // Device a stream's audio really ends on: follows filter chains
    // (stream -> easyeffects_sink -> ... -> SN6140 Analog) until a hardware
    // device is reached, so the UI shows what you hear instead of the
    // filter an effects processor puts in front of it.
    // A chain that stalls inside a filter (EasyEffects tears its internal
    // links down while idle) returns null: the caller then reports the
    // stream as following the default instead of flapping between the
    // filter's name and the real device as audio starts and stops.
    function streamDevice(node) {
        let dev = root.directStreamDevice(node);
        if (!dev) return null;
        const playback = node?.isSink ?? true;
        let depth = 0;
        while (depth++ < 6 && !root.isHardwareDevice(dev)) {
            const next = root.chainNextDevice(dev, playback);
            if (!next || next === dev) return null;
            dev = next;
        }
        return dev;
    }

    function deviceIcon(node) {
        if (!node) return "speaker";
        if (!node.isSink) return "mic";
        const about = `${node.nickname ?? ""} ${node.description ?? ""} ${node.name ?? ""}`.toLowerCase();
        if (/headset|headphone|bluez|wireless/.test(about)) return "headphones";
        if (/hdmi|display|tv|monitor/.test(about)) return "tv";
        return "speaker";
    }

    // device = null resets the stream to the system default device.
    //
    // Two steps, because WirePlumber re-resolves targets from the
    // `default` metadata on every rescan (new stream, device change):
    //   1. pactl moves the live link right now;
    //   2. the metadata pin records the choice, so later rescans keep it
    //      instead of falling back to a stale stored target. A reset drops
    //      the pin and writes the "-1" follow-default marker (the same
    //      value linking-utils writes when a stream sits on the default).
    // EasyEffects re-pins its own streams within ~400ms; the caller detects
    // that bounce and tells the user instead of silently pretending.
    function moveStreamToDevice(node, device) {
        const serial = root.streamSerial(node);
        if (!serial) {
            console.warn("Audio: cannot route stream without object.serial:", node?.name ?? "?");
            return false;
        }
        const target = device ?? root.defaultDevice(node.isSink);
        if (!target || !target.name) {
            console.warn("Audio: no target device to route stream to");
            return false;
        }
        const verb = node.isSink ? "move-sink-input" : "move-source-output";
        Quickshell.execDetached(["pactl", verb, serial, String(target.name)]);

        const subject = String(node.id ?? "");
        if (subject) {
            if (device) {
                const targetSerial = String(target.properties?.["object.serial"] ?? "");
                if (targetSerial) {
                    Quickshell.execDetached(["pw-metadata", "-n", "default", subject,
                        "target.object", targetSerial, "Spa:Id"]);
                }
            } else {
                Quickshell.execDetached(["pw-metadata", "-d", "-n", "default", subject, "target.object"]);
                Quickshell.execDetached(["pw-metadata", "-n", "default", subject,
                    "target.node", "-1", "Spa:Id"]);
            }
        }
        return true;
    }

    // Hide the per-stream device UI when pipewire-pulse/pactl is unavailable
    Process {
        id: routeProbe
        command: ["pactl", "--version"]
        running: true
        stdout: StdioCollector {
            id: routeProbeOutput
            onStreamFinished: root.routeAvailable = routeProbeOutput.text.includes("pactl")
        }
        onExited: (exitCode) => {
            if (exitCode === 0) root.routeAvailable = true;
        }
    }

    // Internals
    // A JS array assigned to `objects` is evaluated once. When the default
    // nodes arrive after startup (or change later) they stay unbound, so
    // PwNodeAudio reports volume 0 and every write is a no-op. Re-assign the
    // tracker list whenever a default changes and on a slow tick, which also
    // catches a node recreated with the same name while the default is stuck.
    PwObjectTracker { id: defaultNodeTracker }

    property var trackedNodes: []
    function bindDefaultNodes(): void {
        const next = [root.sink, root.source];
        const prev = root.trackedNodes;
        if (prev.length === next.length && prev[0] === next[0] && prev[1] === next[1]) return;
        root.trackedNodes = next;
        defaultNodeTracker.objects = next;
    }

    Connections {
        target: Pipewire
        function onDefaultAudioSinkChanged(): void { root.bindDefaultNodes() }
        function onDefaultAudioSourceChanged(): void { root.bindDefaultNodes() }
    }
    Connections {
        target: AudioDevices
        function onDefaultSinkNameChanged(): void {
            root.bindDefaultNodes()
            root.trackDefaultSink()
        }
        function onDefaultSourceNameChanged(): void { root.bindDefaultNodes() }
        function onSinksChanged(): void {
            root.prunePendingStepVolumes()
            root.restoreMainSink()
        }
    }
    Timer {
        interval: 15000
        repeat: true
        running: true
        onTriggered: root.bindDefaultNodes()
    }

    Connections { // Protection against sudden volume changes
        target: sink?.audio ?? null
        property bool lastReady: false
        property real lastVolume: 0
        function onVolumeChanged() {
            if (!Config.options.audio.protection.enable) return;
            const newVolume = sink.audio.volume;
            // when resuming from suspend, we should not write volume to avoid pipewire volume reset issues
            if (isNaN(newVolume) || newVolume === undefined || newVolume === null) {
                lastReady = false;
                lastVolume = 0;
                return;
            }
            if (!lastReady) {
                lastVolume = newVolume;
                lastReady = true;
                return;
            }
            const maxAllowedIncrease = Config.options.audio.protection.maxAllowedIncrease / 100; 
            const maxAllowed = Config.options.audio.protection.maxAllowed / 100;

            if (newVolume - lastVolume > maxAllowedIncrease) {
                root.setOutputVolume(lastVolume);
                root.sinkProtectionTriggered(Translation.tr("Illegal increment"));
            } else if (newVolume > maxAllowed || newVolume > root.hardMaxValue) {
                root.sinkProtectionTriggered(Translation.tr("Exceeded max allowed"));
                root.setOutputVolume(Math.min(lastVolume, maxAllowed));
            }
            lastVolume = sink.audio.volume;
        }
    }

    function playSystemSound(soundName) {
        const ogaPath = `/usr/share/sounds/${root.audioTheme}/stereo/${soundName}.oga`;
        const oggPath = `/usr/share/sounds/${root.audioTheme}/stereo/${soundName}.ogg`;

        // Try playing .oga first
        let command = [
            "ffplay",
            "-nodisp",
            "-autoexit",
            ogaPath
        ];
        Quickshell.execDetached(command);

        // Also try playing .ogg (ffplay will just fail silently if file doesn't exist)
        command = [
            "ffplay",
            "-nodisp",
            "-autoexit",
            oggPath
        ];
        Quickshell.execDetached(command);
    }

    // Touch the pactl device layer during shell startup (this singleton is
    // loaded by the bar/mixer early) so the first time the Devices panel
    // opens its data is already parsed — no open-time pactl stall.
    Component.onCompleted: {
        AudioDevices.ready
        root.bindDefaultNodes()
        root.trackDefaultSink()
    }
}
