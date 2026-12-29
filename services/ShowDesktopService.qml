pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common

/**
 * Show Desktop controller (inspired by caelestia-dots-kde ShowDesktop).
 * - Super + Alt + H (or left-click bar button): hides windows on the active workspace
 *   into `special:qscrow_desktop` and restores them on second trigger (even if
 *   you switched workspaces).
 * - Super + H (or right-click bar button): peeks/toggles `special:qscrow_desktop`
 *   directly, just like Super + S toggles `special:special`.
 */
Singleton {
    id: root

    property bool hasStashed: false
    property int stashedCount: 0

    function toggle() {
        if (WM.compositor !== "hyprland" || toggleProc.running) return;
        toggleProc.running = true;
    }

    function peek() {
        if (WM.compositor !== "hyprland") return;
        Hyprland.dispatch('hl.dsp.workspace.toggle_special("qscrow_desktop")');
    }

    Process {
        id: toggleProc
        command: [
            "python3", "-c",
            "import json, os, subprocess\n"
            + "STATE = '/tmp/qscrow-showdesktop.json'\n"
            + "def hypr(args):\n"
            + "    return subprocess.check_output(['hyprctl'] + args, text=True)\n"
            + "ws = json.loads(hypr(['activeworkspace', '-j']))\n"
            + "ws_id = ws.get('id')\n"
            + "clients = json.loads(hypr(['clients', '-j']))\n"
            + "in_special = [c.get('address') for c in clients if c.get('address') and str(c.get('workspace', {}).get('name', '')) == 'special:qscrow_desktop']\n"
            + "in_special_set = set(in_special)\n"
            + "stashed = {}\n"
            + "if os.path.exists(STATE):\n"
            + "    try:\n"
            + "        with open(STATE) as f: stashed = json.load(f)\n"
            + "    except Exception: stashed = {}\n"
            + "saved_addrs = [a for a in stashed.get('addrs', []) if a in in_special_set]\n"
            + "same_ws_addrs = saved_addrs if stashed.get('ws_id') == ws_id else []\n"
            + "wins = [c.get('address') for c in clients if c.get('workspace', {}).get('id') == ws_id and c.get('mapped') and not c.get('hidden') and c.get('address') and c.get('class') != 'qscrow-overlay-mpv']\n"
            + "if same_ws_addrs:\n"
            + "    try: os.remove(STATE)\n"
            + "    except OSError: pass\n"
            + "    print(json.dumps({'action': 'restore', 'ws_id': ws_id, 'addrs': same_ws_addrs}))\n"
            + "elif not wins and in_special:\n"
            + "    try: os.remove(STATE)\n"
            + "    except OSError: pass\n"
            + "    print(json.dumps({'action': 'restore', 'ws_id': ws_id, 'addrs': in_special}))\n"
            + "elif wins:\n"
            + "    merged = list(dict.fromkeys(in_special + wins))\n"
            + "    with open(STATE, 'w') as f: json.dump({'ws_id': ws_id, 'addrs': wins}, f)\n"
            + "    print(json.dumps({'action': 'stash', 'ws_id': ws_id, 'addrs': wins, 'total': len(merged)}))\n"
            + "else:\n"
            + "    print(json.dumps({'action': 'empty', 'ws_id': ws_id, 'addrs': []}))\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const obj = JSON.parse(text.trim() || "{}");
                    const addrs = Array.isArray(obj.addrs) ? obj.addrs : [];
                    const wsId = obj.ws_id;
                    if (obj.action === "stash" && addrs.length > 0) {
                        for (let i = 0; i < addrs.length; i++) {
                            Hyprland.dispatch(`hl.dsp.window.move({ workspace = "special:qscrow_desktop", follow = false, window = "address:${addrs[i]}" })`);
                        }
                        root.hasStashed = true;
                        root.stashedCount = obj.total ?? addrs.length;
                        HyprlandData.updateWindowList();
                        ToastService.show(
                            Translation.tr("Showing desktop"),
                            Translation.tr("Press Super+Alt+H to restore %1 window(s) (Super+H to peek)").arg(addrs.length),
                            "desktop_windows",
                            "info",
                            2000
                        );
                    } else if (obj.action === "restore" && addrs.length > 0) {
                        for (let i = 0; i < addrs.length; i++) {
                            Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${wsId}, follow = false, window = "address:${addrs[i]}" })`);
                        }
                        root.hasStashed = false;
                        root.stashedCount = 0;
                        HyprlandData.updateWindowList();
                        ToastService.show(
                            Translation.tr("Windows restored"),
                            Translation.tr("%1 window(s)").arg(addrs.length),
                            "web_asset",
                            "info",
                            1600
                        );
                    } else {
                        root.hasStashed = false;
                        root.stashedCount = 0;
                        ToastService.show(Translation.tr("Desktop already clear"), "", "desktop_windows", "info", 1400);
                    }
                } catch (e) {}
            }
        }
    }

    CompositorGlobalShortcut {
        name: "showDesktopToggle"
        description: "Show / restore desktop windows"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.toggle();
        }
    }

    CompositorGlobalShortcut {
        name: "showDesktopPeek"
        description: "Peek hidden desktop windows (special:qscrow_desktop)"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.peek();
        }
    }

    IpcHandler {
        target: "showDesktop"
        function toggle(): void { root.toggle(); }
        function peek(): void { root.peek(); }
    }
}
