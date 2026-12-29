pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * System Maintenance & Shell Health Check (inspired by ML4W Maintenance / Diagnosis).
 * Strictly on-demand (0 background polling): inspects Quickshell cache sizes,
 * optional tool availability, Hyprland config errors, and Arch orphan count,
 * with safe one-click cache cleanup and interactive terminal Arch maintenance.
 */
Singleton {
    id: root

    property bool busy: probeProc.running || cleanProc.running
    property bool probed: false
    property string cacheSummary: ""
    property real totalCacheMb: 0
    property int orphanCount: 0
    property int hyprErrors: 0
    property var toolChecks: []

    function refresh() {
        if (probeProc.running) return;
        probeProc.running = true;
    }

    function cleanShellCaches() {
        if (cleanProc.running) return;
        cleanProc.running = true;
    }

    function runArchCleanup() {
        const term = String(Config.options?.apps?.terminal ?? "kitty").trim();
        const bin = term.split(/\s+/)[0] || "kitty";
        const cmd = [
            "echo '=== Arch Package Maintenance ==='",
            "echo ''",
            "orphans=$(pacman -Qdtq 2>/dev/null || true)",
            "if [ -n \"$orphans\" ]; then",
            "  echo 'Orphaned packages found:'",
            "  echo \"$orphans\"",
            "  echo ''",
            "  read -rp 'Remove orphaned packages? [y/N] ' ans",
            "  if [[ \"$ans\" =~ ^[Yy]$ ]]; then sudo pacman -Rns $orphans; fi",
            "else",
            "  echo 'No orphaned packages found.'",
            "fi",
            "echo ''",
            "if command -v paccache >/dev/null 2>&1; then",
            "  read -rp 'Trim pacman cache (keep 2 recent versions via paccache -rk2)? [y/N] ' ans2",
            "  if [[ \"$ans2\" =~ ^[Yy]$ ]]; then sudo paccache -rk2; fi",
            "fi",
            "echo ''",
            "read -rp 'Done! Press Enter to close...'"
        ].join("\n");
        Quickshell.execDetached([bin, "-e", "bash", "-c", cmd]);
    }

    Process {
        id: probeProc
        command: ["python3", "-c",
            "import json, os, shutil, subprocess\n"
            + "home = os.path.expanduser('~')\n"
            + "def dir_bytes(p):\n"
            + "    if not os.path.exists(p): return 0\n"
            + "    if os.path.isfile(p): return os.path.getsize(p)\n"
            + "    total = 0\n"
            + "    for r, _, fs in os.walk(p):\n"
            + "        for f in fs:\n"
            + "            try: total += os.path.getsize(os.path.join(r, f))\n"
            + "            except Exception: pass\n"
            + "    return total\n"
            + "caches = [\n"
            + "    ('Thumbnails', os.path.join(home, '.cache/thumbnails')),\n"
            + "    ('Wall Effects', os.path.join(home, '.cache/quickshell/wallpaper_effects')),\n"
            + "    ('News Cache', os.path.join(home, '.cache/quickshell/news')),\n"
            + "    ('Video Proxies', os.path.join(home, '.cache/quickshell/video_wallpapers')),\n"
            + "]\n"
            + "parts = []\n"
            + "total_b = 0\n"
            + "for label, path in caches:\n"
            + "    b = dir_bytes(path)\n"
            + "    total_b += b\n"
            + "    if b >= 1024 * 100:\n"
            + "        parts.append(f'{label}: {b / (1024*1024):.1f} MB')\n"
            + "orphans = 0\n"
            + "if shutil.which('pacman'):\n"
            + "    try:\n"
            + "        out = subprocess.check_output(['pacman', '-Qdtq'], text=True, stderr=subprocess.DEVNULL)\n"
            + "        orphans = len([l for l in out.splitlines() if l.strip()])\n"
            + "    except Exception:\n"
            + "        orphans = 0\n"
            + "hypr_errs = 0\n"
            + "if shutil.which('hyprctl'):\n"
            + "    try:\n"
            + "        out = subprocess.check_output(['hyprctl', 'configerrors'], text=True, stderr=subprocess.DEVNULL).strip()\n"
            + "        hypr_errs = len([l for l in out.splitlines() if l.strip()]) if out else 0\n"
            + "    except Exception:\n"
            + "        hypr_errs = 0\n"
            + "tools = ['magick', 'mpv', 'rfkill', 'brightnessctl', 'grim', 'ydotool', 'wl-copy', 'cliphist']\n"
            + "checks = [{'name': t, 'ok': bool(shutil.which(t))} for t in tools]\n"
            + "print(json.dumps({\n"
            + "    'totalMb': round(total_b / (1024 * 1024), 1),\n"
            + "    'summary': ' · '.join(parts) if parts else 'Caches clean (<0.1 MB)',\n"
            + "    'orphans': orphans,\n"
            + "    'hyprErrors': hypr_errs,\n"
            + "    'tools': checks\n"
            + "}))\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    root.totalCacheMb = d.totalMb ?? 0;
                    root.cacheSummary = d.summary ?? "";
                    root.orphanCount = d.orphans ?? 0;
                    root.hyprErrors = d.hyprErrors ?? 0;
                    root.toolChecks = Array.isArray(d.tools) ? d.tools : [];
                    root.probed = true;
                } catch (e) {}
            }
        }
    }

    Process {
        id: cleanProc
        command: ["bash", "-c",
            'rm -rf "$HOME/.cache/quickshell/wallpaper_effects"/* '
            + '"$HOME/.cache/quickshell/news"/* '
            + '"$HOME/.cache/thumbnails/normal"/* '
            + '"$HOME/.cache/thumbnails/large"/* 2>/dev/null || true']
        onExited: {
            ToastService.show(
                Translation.tr("Shell Caches Cleaned"),
                Translation.tr("Cleared thumbnails, wallpaper effects, and news caches"),
                "cleaning_services",
                "success",
                2400
            );
            root.refresh();
        }
    }

    IpcHandler {
        target: "maintenance"
        function refresh(): void { root.refresh(); }
        function cleanCaches(): void { root.cleanShellCaches(); }
    }
}
