pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common

Singleton {
    id: root

    property list<var> profiles: []
    property list<string> activeUuids: []
    property string selectedUuid: ""
    property string pendingUuid: ""
    property string pendingActionUuid: ""
    property string pendingOperation: ""
    property string lastError: ""

    signal dialogRequested()

    readonly property bool refreshing: listProc.running
    readonly property bool busy: connectProc.running || disconnectProc.running || actionProc.running
    readonly property bool importing: importProc.running || importedProfileSetup.running
    readonly property var activeProfiles: profiles.filter(p => p.active)
    readonly property var activeProfile: activeProfiles[0] ?? null
    readonly property var selectedProfile: activeProfile
        ?? profiles.find(p => p.uuid === selectedUuid)
        ?? profiles[0]
        ?? null
    readonly property bool available: profiles.length > 0
    readonly property bool connected: activeProfile !== null
    readonly property string activeName: activeProfile?.name ?? ""
    readonly property string statusText: {
        if (busy && pendingOperation === "connect") return Translation.tr("Connecting...")
        if (busy && pendingOperation === "disconnect") return Translation.tr("Disconnecting...")
        if (connected) return activeName
        return Translation.tr("Disconnected")
    }

    readonly property var importTypes: [
        { id: "wireguard", name: "WireGuard", extensions: ["*.conf"] },
        { id: "openvpn", name: "OpenVPN", extensions: ["*.ovpn", "*.conf"] },
        { id: "openconnect", name: "OpenConnect", extensions: ["*.xml", "*.conf"] },
        { id: "vpnc", name: "Cisco VPN (vpnc)", extensions: ["*.pcf", "*.conf"] },
        { id: "fortisslvpn", name: "Fortinet SSLVPN", extensions: ["*.conf"] },
        { id: "libreswan", name: "IPsec (Libreswan)", extensions: ["*.conf"] },
        { id: "strongswan", name: "IPsec (strongSwan)", extensions: ["*.conf"] },
        { id: "l2tp", name: "L2TP", extensions: ["*.conf"] },
        { id: "pptp", name: "PPTP", extensions: ["*.conf"] },
        { id: "sstp", name: "SSTP", extensions: ["*.conf"] },
        { id: "iodine", name: "Iodine", extensions: ["*.conf"] },
        { id: "ssh", name: "SSH tunnel", extensions: ["*.conf"] }
    ]

    function splitFields(line) {
        const fields = [];
        let current = "";
        let escaped = false;
        for (let i = 0; i < line.length; i++) {
            const ch = line[i];
            if (escaped) {
                current += ch;
                escaped = false;
            } else if (ch === "\\") {
                escaped = true;
            } else if (ch === ":") {
                fields.push(current);
                current = "";
            } else {
                current += ch;
            }
        }
        if (escaped) current += "\\";
        fields.push(current);
        return fields;
    }

    function profileForUuid(uuid) {
        return profiles.find(p => p.uuid === uuid) ?? null;
    }

    function refresh() {
        if (!listProc.running) listProc.running = true;
    }

    function clearError() {
        lastError = "";
    }

    function toggle() {
        const profile = root.selectedProfile;
        if (!profile) {
            root.dialogRequested();
            return;
        }
        if (busy || importing) return;
        lastError = "";
        if (root.connected) {
            disconnectAll();
        } else {
            pendingOperation = "connect";
            pendingActionUuid = profile.uuid;
            selectedUuid = profile.uuid;
            connectProc.exec(["nmcli", "--wait", "15", "connection", "up", "uuid", profile.uuid]);
        }
    }

    function connectTo(uuid) {
        if (busy || importing || !profileForUuid(uuid)) return;
        lastError = "";
        if (activeUuids.includes(uuid)) {
            pendingOperation = "disconnect";
            pendingActionUuid = uuid;
            disconnectProc.exec(["nmcli", "--wait", "10", "connection", "down", "uuid", uuid]);
            return;
        }
        root.selectedUuid = uuid;
        if (root.connected) {
            root.pendingUuid = uuid;
            pendingOperation = "connect";
            pendingActionUuid = uuid;
            const cmd = ["nmcli", "--wait", "10", "connection", "down"];
            for (const active of activeProfiles) cmd.push("uuid", active.uuid);
            disconnectProc.exec(cmd);
        } else {
            pendingOperation = "connect";
            pendingActionUuid = uuid;
            connectProc.exec(["nmcli", "--wait", "15", "connection", "up", "uuid", uuid]);
        }
    }

    function disconnectAll() {
        if (activeProfiles.length === 0 || busy || importing) return;
        lastError = "";
        root.pendingUuid = "";
        pendingOperation = "disconnect";
        pendingActionUuid = "";
        const cmd = ["nmcli", "--wait", "10", "connection", "down"];
        for (const active of activeProfiles) cmd.push("uuid", active.uuid);
        disconnectProc.exec(cmd);
    }

    function remove(uuid) {
        if (busy || importing || !profileForUuid(uuid)) return;
        lastError = "";
        pendingOperation = "delete";
        pendingActionUuid = uuid;
        actionProc.exec(["nmcli", "connection", "delete", "uuid", uuid]);
    }

    function fileFilter(type) {
        const importType = importTypes.find(candidate => candidate.id === type);
        if (!importType) return "*.conf *.ovpn|" + Translation.tr("VPN configs");
        return `${importType.extensions.join(" ")}|${importType.name}`;
    }

    function zenityFilter(type) {
        const importType = importTypes.find(candidate => candidate.id === type);
        if (!importType) return `${Translation.tr("VPN configs")} | *.conf *.ovpn`;
        return `${importType.name} | ${importType.extensions.join(" ")}`;
    }

    function importFile(path, type = "") {
        if (busy || importing) return;
        let file = String(path ?? "").trim();
        if (file.startsWith("file://")) file = file.slice(7);
        if (file === "") return;

        let resolvedType = String(type ?? "").trim();
        if (resolvedType === "") {
            resolvedType = file.toLowerCase().endsWith(".ovpn") ? "openvpn" : "wireguard";
        }
        if (!importTypes.some(candidate => candidate.id === resolvedType)) {
            lastError = Translation.tr("Unsupported VPN type");
            return;
        }

        lastError = "";
        importProc.exec(["nmcli", "connection", "import", "type", resolvedType, "file", file]);
    }

    function pickAndImport(type = "") {
        if (busy || importing || pickerProc.running) return;
        const resolvedType = String(type ?? "").trim();
        pickerProc.selectedType = resolvedType;
        pickerProc.exec([
            "bash", "-c",
            'kdialog --getopenfilename "$1" "$2" 2>/dev/null || zenity --file-selection --file-filter="$3" 2>/dev/null',
            "_", Quickshell.env("HOME") || "/", root.fileFilter(resolvedType), root.zenityFilter(resolvedType)
        ]);
    }

    function operationError(stderrText, fallback) {
        const message = String(stderrText ?? "").trim().replace(/^Error:\s*/, "");
        return message || fallback;
    }

    function importedUuid(output) {
        const match = String(output ?? "").match(/\(([0-9a-fA-F-]{36})\)/);
        return match?.[1] ?? "";
    }

    function notifyFailure(message) {
        if (!GlobalStates.sidebarRightOpen) {
            Quickshell.execDetached(["notify-send", "VPN", message, "-a", "Shell"]);
        }
    }

    Connections {
        target: Network
        function onNetworkNameChanged() { root.refresh(); }
        function onIpAddressChanged() { root.refresh(); }
    }

    Timer {
        running: GlobalStates.sidebarRightOpen
        interval: 3000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: listProc
        running: true
        command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,DEVICE", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = [];
                const activeList = [];
                for (const line of text.trim().split("\n")) {
                    if (!line) continue;
                    const fields = root.splitFields(line);
                    if (fields.length < 4) continue;
                    const type = fields[2];
                    if (type !== "vpn" && type !== "wireguard") continue;
                    const device = fields.slice(3).join(":");
                    const isActive = device !== "" && device !== "--";
                    found.push({
                        name: fields[0],
                        uuid: fields[1],
                        type: type,
                        typeName: type === "wireguard" ? "WireGuard" : "VPN",
                        device: isActive ? device : "",
                        active: isActive
                    });
                    if (isActive) activeList.push(fields[1]);
                }
                found.sort((left, right) => {
                    if (left.active !== right.active) return left.active ? -1 : 1;
                    return left.name.localeCompare(right.name);
                });
                root.profiles = found;
                root.activeUuids = activeList;
                const firstActive = found.find(p => p.active);
                if (firstActive) {
                    root.selectedUuid = firstActive.uuid;
                } else if (!found.some(p => p.uuid === root.selectedUuid)) {
                    root.selectedUuid = found[0]?.uuid ?? "";
                }
            }
        }
    }

    Process {
        id: connectProc
        stderr: StdioCollector {
            id: connectErr
        }
        onExited: (code, status) => {
            if (code !== 0) {
                const msg = root.operationError(connectErr.text, Translation.tr("Connection failed"));
                root.lastError = msg;
                root.notifyFailure(msg);
            }
            root.pendingOperation = "";
            root.pendingActionUuid = "";
            root.refresh();
        }
    }

    Process {
        id: disconnectProc
        stderr: StdioCollector {
            id: disconnectErr
        }
        onExited: (code, status) => {
            if (code !== 0) {
                const msg = root.operationError(disconnectErr.text, Translation.tr("Disconnect failed"));
                root.lastError = msg;
                root.notifyFailure(msg);
                root.pendingUuid = "";
                root.pendingOperation = "";
                root.pendingActionUuid = "";
                root.refresh();
                return;
            }
            if (root.pendingUuid !== "") {
                const uuid = root.pendingUuid;
                root.pendingUuid = "";
                root.pendingOperation = "connect";
                root.pendingActionUuid = uuid;
                connectProc.exec(["nmcli", "--wait", "15", "connection", "up", "uuid", uuid]);
                return;
            }
            root.pendingOperation = "";
            root.pendingActionUuid = "";
            root.refresh();
        }
    }

    Process {
        id: actionProc
        stderr: StdioCollector {
            id: actionErr
        }
        onExited: (code, status) => {
            if (code !== 0) {
                const msg = root.operationError(actionErr.text, Translation.tr("Action failed"));
                root.lastError = msg;
                root.notifyFailure(msg);
            }
            root.pendingOperation = "";
            root.pendingActionUuid = "";
            root.refresh();
        }
    }

    Process {
        id: importProc
        stdout: StdioCollector {
            id: importOut
        }
        stderr: StdioCollector {
            id: importErr
        }
        onExited: (code, status) => {
            if (code !== 0) {
                const msg = root.operationError(importErr.text, Translation.tr("Failed to import VPN configuration"));
                root.lastError = msg;
                root.notifyFailure(msg);
                root.refresh();
                return;
            }
            const uuid = root.importedUuid(importOut.text);
            if (uuid === "") {
                root.refresh();
                return;
            }
            importedProfileSetup.exec([
                "nmcli", "connection", "modify", "uuid", uuid,
                "connection.autoconnect", "no"
            ]);
        }
    }

    Process {
        id: importedProfileSetup
        stderr: StdioCollector {
            id: importedProfileSetupErr
        }
        onExited: (code, status) => {
            if (code !== 0) {
                const msg = root.operationError(
                    importedProfileSetupErr.text,
                    Translation.tr("Failed to disable VPN autoconnect")
                );
                root.lastError = msg;
                root.notifyFailure(msg);
            }
            root.refresh();
        }
    }

    Process {
        id: pickerProc
        property string selectedType: ""
        stdout: StdioCollector {
            id: pickerOut
            onStreamFinished: root.importFile(pickerOut.text, pickerProc.selectedType)
        }
    }
}
