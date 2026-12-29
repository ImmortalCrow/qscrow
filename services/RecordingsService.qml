pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Scans the configured screen-recordings directory for recent video captures
 * and provides non-blocking play, copy-path, reveal-in-folder, and delete actions.
 */
Singleton {
    id: root

    property var recordings: []
    property bool loading: false

    readonly property string recordingsDir: {
        const raw = Config.options?.screenRecord?.savePath || "~/Videos";
        const home = Quickshell.env("HOME") || "";
        return raw.startsWith("~") ? (home + raw.slice(1)) : raw;
    }

    function formatSize(bytes) {
        const b = Number(bytes) || 0;
        if (b < 1024) return `${b} B`;
        if (b < 1024 * 1024) return `${(b / 1024).toFixed(1)} KB`;
        if (b < 1024 * 1024 * 1024) return `${(b / (1024 * 1024)).toFixed(1)} MB`;
        return `${(b / (1024 * 1024 * 1024)).toFixed(2)} GB`;
    }

    function refresh() {
        if (scanProc.running) return;
        root.loading = true;
        scanProc.command = [
            "python3", "-c",
            "import os,sys,json,datetime; d=os.path.expanduser(sys.argv[1]); exts=('.mp4','.mkv','.webm','.mov'); items=[]\n"
            + "if os.path.isdir(d):\n"
            + "  for f in os.listdir(d):\n"
            + "    if f.lower().endswith(exts):\n"
            + "      p=os.path.join(d,f)\n"
            + "      try:\n"
            + "        st=os.stat(p)\n"
            + "        if os.path.isfile(p):\n"
            + "          items.append({'path':p,'name':f,'size':st.st_size,'mtime':st.st_mtime,'date':datetime.datetime.fromtimestamp(st.st_mtime).strftime('%b %d · %H:%M')})\n"
            + "      except OSError: pass\n"
            + "items.sort(key=lambda x:x['mtime'], reverse=True)\n"
            + "print(json.dumps(items[:30]))",
            root.recordingsDir
        ];
        scanProc.running = true;
    }

    function play(path) {
        if (!path) return;
        Qt.openUrlExternally(`file://${path}`);
    }

    function openFolder() {
        Qt.openUrlExternally(`file://${root.recordingsDir}`);
    }

    function copyPath(path) {
        if (!path) return;
        Quickshell.execDetached(["bash", "-c", "printf '%s' \"$1\" | wl-copy", "_", path]);
        ToastService.show(Translation.tr("Path copied"), path.split("/").pop(), "content_copy", "success");
    }

    function remove(path) {
        if (!path || deleteProc.running) return;
        deleteProc.command = ["rm", "-f", "--", path];
        deleteProc.running = true;
    }

    Process {
        id: scanProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                try {
                    const parsed = JSON.parse(text.trim() || "[]");
                    root.recordings = Array.isArray(parsed) ? parsed.map(item => Object.assign({}, item, {
                        sizeText: root.formatSize(item.size)
                    })) : [];
                } catch (e) {
                    root.recordings = [];
                }
            }
        }
        onExited: root.loading = false
    }

    Process {
        id: deleteProc
        onExited: (code) => {
            if (code === 0)
                ToastService.show(Translation.tr("Recording deleted"), "", "delete", "info");
            root.refresh();
        }
    }

    Component.onCompleted: Qt.callLater(root.refresh)
}
