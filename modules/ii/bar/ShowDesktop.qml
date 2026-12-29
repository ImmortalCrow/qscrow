pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * One-click Show Desktop bar button (inspired by caelestia-dots-kde ShowDesktop).
 * Uses native Hyprland-Lua `hl.dsp.window.move` to stash all visible windows on
 * the active workspace into special:qscrow_desktop and restore them on second click.
 */
RippleButton {
    id: root
    property bool vertical: false
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false

    implicitWidth: vertical ? Appearance.sizes.verticalBarWidth : 30
    implicitHeight: vertical ? 30 : Appearance.sizes.barHeight - 8
    buttonRadius: height / 2
    colBackground: "transparent"
    colBackgroundHover: Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active

    property bool showingDesktop: false

    downAction: () => {
        if (WM.compositor !== "hyprland" || toggleProc.running) return;
        toggleProc.running = true;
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
            + "stashed = {}\n"
            + "if os.path.exists(STATE):\n"
            + "    try:\n"
            + "        with open(STATE) as f: stashed = json.load(f)\n"
            + "    except Exception: stashed = {}\n"
            + "stashed_addrs = stashed.get('addrs', []) if stashed.get('ws_id') == ws_id else []\n"
            + "in_special = {c.get('address') for c in clients if c.get('address') and str(c.get('workspace', {}).get('name', '')) == 'special:qscrow_desktop'}\n"
            + "stashed_addrs = [a for a in stashed_addrs if a in in_special]\n"
            + "if stashed_addrs:\n"
            + "    try: os.remove(STATE)\n"
            + "    except OSError: pass\n"
            + "    print(json.dumps({'action': 'restore', 'ws_id': ws_id, 'addrs': stashed_addrs}))\n"
            + "else:\n"
            + "    wins = [c.get('address') for c in clients if c.get('workspace', {}).get('id') == ws_id and c.get('mapped') and not c.get('hidden') and c.get('address') and c.get('class') != 'qscrow-overlay-mpv']\n"
            + "    if not wins:\n"
            + "        print(json.dumps({'action': 'empty', 'ws_id': ws_id, 'addrs': []}))\n"
            + "    else:\n"
            + "        with open(STATE, 'w') as f: json.dump({'ws_id': ws_id, 'addrs': wins}, f)\n"
            + "        print(json.dumps({'action': 'stash', 'ws_id': ws_id, 'addrs': wins}))\n"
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
                        root.showingDesktop = true;
                        HyprlandData.updateWindowList();
                        ToastService.show(Translation.tr("Showing desktop"), Translation.tr("Click again to restore %1 window(s)").arg(addrs.length), "desktop_windows", "info", 1800);
                    } else if (obj.action === "restore" && addrs.length > 0) {
                        for (let i = 0; i < addrs.length; i++) {
                            Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${wsId}, follow = false, window = "address:${addrs[i]}" })`);
                        }
                        root.showingDesktop = false;
                        HyprlandData.updateWindowList();
                        ToastService.show(Translation.tr("Windows restored"), Translation.tr("%1 window(s)").arg(addrs.length), "web_asset", "info", 1600);
                    } else {
                        root.showingDesktop = false;
                        ToastService.show(Translation.tr("Desktop already clear"), "", "desktop_windows", "info", 1400);
                    }
                } catch (e) {}
            }
        }
    }

    contentItem: MaterialSymbol {
        anchors.centerIn: parent
        text: root.showingDesktop ? "select_window" : "desktop_windows"
        fill: root.showingDesktop ? 1 : 0
        iconSize: 18
        color: root.showingDesktop ? Appearance.colors.colPrimary : root.contentColor
    }

    StyledToolTip {
        text: root.showingDesktop ? Translation.tr("Restore windows") : Translation.tr("Show desktop")
    }
}
