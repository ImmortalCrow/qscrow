import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import Quickshell.Io
import Quickshell.Widgets

IconImage {
    id: root
    property string url
    property string displayText

    property real size: 32
    property string downloadUserAgent: Config.options?.networking.userAgent ?? ""
    property string faviconDownloadPath: Directories.favicons
    property string domainName: url.includes("vertexaisearch") ? displayText : StringUtils.getDomain(url)
    property string faviconUrl: `https://www.google.com/s2/favicons?domain=${encodeURIComponent(domainName)}&sz=32`
    property string fileName: `${domainName.replace(/[^a-zA-Z0-9._-]/g, "_") || "favicon"}.ico`
    property string faviconFilePath: `${faviconDownloadPath}/${fileName}`
    property string urlToLoad

    Process {
        id: faviconDownloadProcess
        running: false
        command: [
            "bash", "-c",
            '[ -f "$1" ] || { mkdir -p -- "$(dirname -- "$1")" && curl -sSL -H "User-Agent: $3" -o "$1" -- "$2"; }',
            "_",
            root.faviconFilePath,
            root.faviconUrl,
            root.downloadUserAgent
        ]
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) root.urlToLoad = root.faviconFilePath
        }
    }

    Component.onCompleted: {
        if (root.domainName.length > 0) {
            faviconDownloadProcess.running = true
        }
    }

    source: Qt.resolvedUrl(root.urlToLoad)
    implicitSize: root.size

    layer.enabled: true
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.implicitSize
            height: root.implicitSize
            radius: Appearance.rounding.full
        }
    }
}