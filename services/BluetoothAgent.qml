pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import qs.modules.common
import qs.modules.common.functions

/**
 * BlueZ org.bluez.Agent1 service (inspired by pocket-dots bt-agent.py).
 * Keeps a lightweight GDBus helper alive while Bluetooth is powered on so
 * keyboards, mice, gamepads, and phones can show interactive PIN/passkey
 * pairing prompts directly inside Quickshell.
 */
Singleton {
    id: root

    readonly property bool btPowered: Boolean(Bluetooth.defaultAdapter?.enabled)
    readonly property string scriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/bluetooth/bt-agent.py`)

    property bool ready: false
    property bool active: false
    property string mode: ""        // "confirm" | "authorize" | "pin" | "display"
    property int requestId: 0
    property string deviceName: ""
    property string passkey: ""
    property bool numericPin: true
    property bool isPreview: false

    function _clearDialog() {
        root.active = false;
        root.mode = "";
        root.requestId = 0;
        root.deviceName = "";
        root.passkey = "";
        root.isPreview = false;
        displayDismissTimer.stop();
    }

    function accept(pinValue) {
        if (!root.active) return;
        if (root.isPreview || root.mode === "display") {
            root._clearDialog();
            return;
        }
        const payload = {
            id: root.requestId,
            accept: true,
            value: String(pinValue ?? "")
        };
        if (agentProc.running) {
            agentProc.write(JSON.stringify(payload) + "\n");
        }
        root._clearDialog();
    }

    function reject() {
        if (!root.active) return;
        if (!root.isPreview && root.mode !== "display" && agentProc.running) {
            agentProc.write(JSON.stringify({ id: root.requestId, accept: false }) + "\n");
        }
        root._clearDialog();
    }

    function showPreview(previewMode) {
        root.isPreview = true;
        root.mode = previewMode || "confirm";
        root.requestId = 0;
        root.deviceName = "Bluetooth Keyboard";
        root.passkey = "418293";
        root.numericPin = true;
        root.active = true;
    }

    Timer {
        id: displayDismissTimer
        interval: 25000
        repeat: false
        onTriggered: {
            if (root.mode === "display") root._clearDialog();
        }
    }

    Timer {
        id: restartBackoff
        interval: 10000
        repeat: false
        onTriggered: {
            if (root.btPowered && !agentProc.running) {
                agentProc.running = true;
            }
        }
    }

    Process {
        id: agentProc
        running: root.btPowered
        stdinEnabled: true
        command: ["python3", "-u", root.scriptPath]
        stdout: SplitParser {
            onRead: line => {
                const trimmed = line.trim();
                if (!trimmed) return;
                try {
                    const msg = JSON.parse(trimmed);
                    const ev = String(msg.event ?? "");
                    if (ev === "ready") {
                        root.ready = true;
                    } else if (ev === "confirm" || ev === "authorize" || ev === "pin") {
                        root.isPreview = false;
                        root.mode = ev;
                        root.requestId = Number(msg.id ?? 0);
                        root.deviceName = String(msg.device ?? "Bluetooth Device");
                        root.passkey = String(msg.passkey ?? "");
                        root.numericPin = msg.numeric !== false;
                        root.active = true;
                        displayDismissTimer.stop();
                    } else if (ev === "display") {
                        root.isPreview = false;
                        root.mode = "display";
                        root.requestId = 0;
                        root.deviceName = String(msg.device ?? "Bluetooth Device");
                        root.passkey = String(msg.passkey ?? "");
                        root.active = true;
                        displayDismissTimer.restart();
                    } else if (ev === "cancel") {
                        if (!root.isPreview) root._clearDialog();
                    }
                } catch (e) {}
            }
        }
        onExited: (code) => {
            root.ready = false;
            if (!root.isPreview) root._clearDialog();
            if (root.btPowered && code !== 0) {
                restartBackoff.restart();
            }
        }
    }

    IpcHandler {
        target: "btAgent"
        function testConfirm(): void { root.showPreview("confirm"); }
        function testPin(): void { root.showPreview("pin"); }
        function testDisplay(): void { root.showPreview("display"); }
        function dismiss(): void { root.reject(); }
    }
}
