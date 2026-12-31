pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Remote-Access Mode (inspired by pocket-dots `remote-mode`).
 * Keeps screen lock active for security while disabling DPMS screen-off and
 * auto-suspend in a temporary hypridle config so RustDesk / Sunshine / VNC / SSH
 * sessions never go black or sleep while away. Never modifies ~/.config/hypr/hypridle.conf.
 */
Singleton {
    id: root

    property bool active: false
    property bool busy: false
    readonly property string srcConf: FileUtils.trimFileProtocol(`${Directories.config}/hypr/hypridle.conf`)
    readonly property string remoteConf: FileUtils.trimFileProtocol(`${Directories.cache}/hypridle-remote.conf`)

    function setEnabled(enable, silent) {
        if (root.busy) return;
        root.busy = true;
        const target = Boolean(enable);
        toggleProc.targetActive = target;
        toggleProc.silent = Boolean(silent);

        if (target) {
            toggleProc.command = [
                "python3", "-c",
                "import os, re, subprocess, sys\n"
                + "src, dst = sys.argv[1], sys.argv[2]\n"
                + "os.makedirs(os.path.dirname(dst), exist_ok=True)\n"
                + "text = open(src, encoding='utf-8', errors='ignore').read() if os.path.isfile(src) else ''\n"
                + "out = []\n"
                + "lines = text.splitlines(True)\n"
                + "i = 0\n"
                + "while i < len(lines):\n"
                + "    if re.match(r'^\\s*listener\\s*\\{', lines[i]):\n"
                + "        block = [lines[i]]\n"
                + "        depth = lines[i].count('{') - lines[i].count('}')\n"
                + "        i += 1\n"
                + "        while i < len(lines) and depth > 0:\n"
                + "            block.append(lines[i])\n"
                + "            depth += lines[i].count('{') - lines[i].count('}')\n"
                + "            i += 1\n"
                + "        joined = ''.join(block).lower()\n"
                + "        if 'dpms' in joined or 'suspend' in joined or 'hibernate' in joined:\n"
                + "            continue\n"
                + "        out.extend(block)\n"
                + "    else:\n"
                + "        out.append(lines[i])\n"
                + "        i += 1\n"
                + "if not ''.join(out).strip():\n"
                + "    out = ['general {\\n    lock_cmd = loginctl lock-session\\n}\\nlistener {\\n    timeout = 300\\n    on-timeout = loginctl lock-session\\n}\\n']\n"
                + "with open(dst, 'w', encoding='utf-8') as f:\n"
                + "    f.writelines(out)\n"
                + "subprocess.run(['pkill', '-x', 'hypridle'], check=False)\n"
                + "subprocess.Popen(['hypridle', '-c', dst], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)\n",
                root.srcConf,
                root.remoteConf
            ];
        } else {
            toggleProc.command = [
                "bash", "-c",
                'pkill -x hypridle 2>/dev/null || true; rm -f "$1"; if command -v hypridle >/dev/null 2>&1; then nohup hypridle >/dev/null 2>&1 < /dev/null & fi',
                "_",
                root.remoteConf
            ];
        }
        toggleProc.running = true;
    }

    function toggle() {
        root.setEnabled(!root.active, false);
    }

    Process {
        id: probeProc
        command: ["bash", "-c", 'pgrep -af "hypridle.*hypridle-remote\\.conf" >/dev/null 2>&1 && echo 1 || echo 0']
        stdout: StdioCollector {
            onStreamFinished: {
                root.active = text.trim() === "1";
            }
        }
    }

    Process {
        id: toggleProc
        property bool targetActive: false
        property bool silent: false
        onExited: (code) => {
            root.busy = false;
            if (code === 0) {
                root.active = toggleProc.targetActive;
                if (!toggleProc.silent) {
                    ToastService.show(
                        Translation.tr("Remote Mode"),
                        root.active
                            ? Translation.tr("On — lock active, screen-off & sleep paused")
                            : Translation.tr("Off — normal idle & sleep restored"),
                        "cast_connected",
                        "info",
                        2200
                    );
                }
            }
        }
    }

    Component.onCompleted: probeProc.running = true

    IpcHandler {
        target: "remoteMode"
        function toggle(): void { root.toggle(); }
        function on(): void { root.setEnabled(true, false); }
        function off(): void { root.setEnabled(false, false); }
        function status(): string { return root.active ? "on" : "off"; }
    }
}
