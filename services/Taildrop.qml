pragma Singleton
pragma ComponentBehavior: Bound
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Taildrop inbox watcher. Lists files waiting in tailscaled's inbox
 * (read-only via the local API) and moves them into ~/Tailnet on demand.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options.sidebar.tailnet.enable
    property var waitingFiles: []
    readonly property int count: waitingFiles.length
    property bool receiving: false
    readonly property alias refreshing: listProc.running
    property int notifiedCount: 0
    readonly property string targetDir: (Quickshell.env("HOME") || "") + "/Tailnet"

    onEnabledChanged: {
        if (!enabled) {
            waitingFiles = []
            notifiedCount = 0
        }
    }

    function formatSize(bytes): string {
        if (!bytes || bytes < 0) return "-"
        const units = ["B", "KB", "MB", "GB"]
        let i = 0
        let v = bytes
        while (v >= 1024 && i < units.length - 1) {
            v /= 1024
            i++
        }
        return v.toFixed(i === 0 ? 0 : 1) + " " + units[i]
    }

    function sanitizeFilename(name: string): string {
        const clean = String(name ?? "").trim()
        if (clean.length === 0 || clean === "." || clean === "..") return ""
        if (clean.includes("/") || clean.includes("\\") || clean.includes("\0")) return ""
        return clean
    }

    function refresh(): void {
        if (!root.enabled) return
        if (!listProc.running) listProc.running = true
    }

    function openTargetDir(): void {
        if (!root.targetDir) return
        Quickshell.execDetached([
            "bash", "-c",
            'mkdir -p -- "$1" && xdg-open "$1"',
            "_", root.targetDir
        ])
    }

    function receiveAll(): void {
        if (root.receiving || !root.targetDir) return
        root.receiving = true
        receiveProc.exec([
            "bash", "-c",
            'mkdir -p -- "$1" && tailscale file get --conflict=rename --verbose "$1"',
            "_", root.targetDir
        ])
    }

    function receiveFile(name: string): void {
        if (root.receiving || !root.targetDir) return
        const cleanName = sanitizeFilename(name)
        if (cleanName.length === 0) return
        root.receiving = true
        singleRecvProc.fileName = cleanName
        const url = "http://local-tailscaled.sock/localapi/v0/files/" + encodeURIComponent(cleanName)
        singleRecvProc.exec([
            "bash", "-c",
            'd=$1; raw_name=$2; url=$3; ' +
            'safe_name=$(basename -- "$raw_name"); ' +
            'if [ -z "$safe_name" ] || [ "$safe_name" = "." ] || [ "$safe_name" = ".." ]; then exit 1; fi; ' +
            'mkdir -p -- "$d"; ' +
            'out="$d/$safe_name"; ' +
            '[ -e "$out" ] && out="$d/$(date +%s)-$safe_name"; ' +
            'curl -fsS --unix-socket /var/run/tailscale/tailscaled.sock -o "$out" -- "$url" && ' +
            'curl -fsS -X DELETE --unix-socket /var/run/tailscale/tailscaled.sock -- "$url"',
            "_", root.targetDir, cleanName, url
        ])
    }

    Process {
        id: listProc
        command: [
            "curl", "-s", "--unix-socket", "/var/run/tailscale/tailscaled.sock",
            "http://local-tailscaled.sock/localapi/v0/files/"
        ]
        stdout: StdioCollector {
            id: listCollector
            onStreamFinished: {
                if (root === null) return
                let files = []
                try {
                    const data = JSON.parse(listCollector.text || "null")
                    if (Array.isArray(data)) files = data
                } catch (e) {} // tailscaled down or no access; treat as empty
                root.waitingFiles = files
                if (files.length > root.notifiedCount) {
                    Quickshell.execDetached([
                        "notify-send", Translation.tr("Taildrop"),
                        Translation.tr("%1 file(s) waiting to be received").arg(files.length),
                        "-a", "Shell"
                    ])
                }
                root.notifiedCount = files.length
            }
        }
    }

    Process {
        id: receiveProc
        stdout: StdioCollector {
            id: recvCollector
        }
        onExited: (exitCode, exitStatus) => {
            if (root === null) return
            root.receiving = false
            const out = recvCollector.text.trim()
            const m = out.match(/moved (\d+)\/(\d+) files/)
            if (exitCode === 0 && m && parseInt(m[1]) > 0) {
                Quickshell.execDetached([
                    "notify-send", Translation.tr("Taildrop"),
                    Translation.tr("Received %1 file(s) into %2").arg(m[1]).arg("~/Tailnet"),
                    "-a", "Shell"
                ])
            } else if (exitCode !== 0) {
                Quickshell.execDetached([
                    "notify-send", Translation.tr("Taildrop"),
                    Translation.tr("Receive failed: %1").arg(out || Translation.tr("unknown error")),
                    "-a", "Shell"
                ])
            }
            root.refresh()
        }
    }

    Process {
        id: singleRecvProc
        property string fileName: ""
        onExited: (exitCode, exitStatus) => {
            if (root === null) return
            root.receiving = false
            Quickshell.execDetached([
                "notify-send", Translation.tr("Taildrop"),
                exitCode === 0
                    ? Translation.tr("Received %1 into %2").arg(singleRecvProc.fileName).arg("~/Tailnet")
                    : Translation.tr("Failed to receive %1").arg(singleRecvProc.fileName),
                "-a", "Shell"
            ])
            root.refresh()
        }
    }

    Timer {
        interval: 30000
        repeat: true
        running: root.enabled
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
