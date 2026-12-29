pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.modules.common
import qs.services

/**
 * Smart Terminal-in-CWD Spawner (inspired by Omarchy's omarchy-cmd-terminal-cwd).
 * Resolves the active terminal window's working directory (including kitty -1
 * single-instance multi-window setups via title matching + /proc/<pid>/cwd)
 * and launches a new terminal directly in that directory.
 */
Singleton {
    id: root

    function _launchInDir(dirPath) {
        const cleanDir = String(dirPath ?? "").trim() || Quickshell.env("HOME") || "/";
        const term = String(Config.options?.apps?.terminal ?? "kitty").trim();
        const tokens = term.split(/\s+/).filter(s => s.length > 0);
        const bin = tokens[0] || "kitty";
        const useSingleInstance = tokens.includes("-1") || tokens.includes("--single-instance");

        if (bin.endsWith("kitty")) {
            const args = useSingleInstance
                ? [bin, "-1", "--directory", cleanDir]
                : [bin, "--directory", cleanDir];
            Quickshell.execDetached(args);
        } else if (bin.endsWith("foot")) {
            Quickshell.execDetached([bin, "--working-directory", cleanDir]);
        } else if (bin.endsWith("alacritty")) {
            Quickshell.execDetached([bin, "--working-directory", cleanDir]);
        } else if (bin.endsWith("ghostty")) {
            Quickshell.execDetached([bin, `--working-directory=${cleanDir}`]);
        } else if (bin.endsWith("wezterm")) {
            Quickshell.execDetached([bin, "start", "--cwd", cleanDir]);
        } else {
            Quickshell.execDetached(["bash", "-c", 'cd "$1" && exec "$2"', "_", cleanDir, bin]);
        }

        const home = Quickshell.env("HOME") || "";
        const pretty = home && cleanDir.startsWith(home)
            ? ("~" + cleanDir.slice(home.length)) || "~"
            : cleanDir;
        ToastService.show(Translation.tr("Terminal (CWD)"), pretty, "terminal", "info", 1800);
    }

    function spawn() {
        if (WM.compositor !== "hyprland") {
            root._launchInDir(Quickshell.env("HOME"));
            return;
        }
        if (cwdProc.running) return;
        cwdProc.running = true;
    }

    Process {
        id: cwdProc
        command: ["python3", "-c",
            "import json, os, re, subprocess\n"
            + "home = os.path.expanduser('~')\n"
            + "try:\n"
            + "    win = json.loads(subprocess.check_output(['hyprctl', 'activewindow', '-j'], text=True))\n"
            + "except Exception:\n"
            + "    win = {}\n"
            + "root_pid = int(win.get('pid') or 0)\n"
            + "title = str(win.get('title') or '').strip()\n"
            + "wclass = str(win.get('class') or '').lower()\n"
            + "\n"
            + "# 1) Try kitty remote control if enabled\n"
            + "if 'kitty' in wclass:\n"
            + "    try:\n"
            + "        raw = subprocess.check_output(['kitty', '@', 'ls'], text=True, stderr=subprocess.DEVNULL, timeout=0.4)\n"
            + "        for osw in json.loads(raw):\n"
            + "            if not osw.get('is_focused'): continue\n"
            + "            for tab in osw.get('tabs', []):\n"
            + "                if not tab.get('is_focused'): continue\n"
            + "                for kw in tab.get('windows', []):\n"
            + "                    if kw.get('is_focused') and kw.get('cwd') and os.path.isdir(kw['cwd']):\n"
            + "                        print(kw['cwd']); raise SystemExit(0)\n"
            + "    except Exception:\n"
            + "        pass\n"
            + "\n"
            + "# 2) Collect all child shell CWDs from /proc/<root_pid>\n"
            + "shells = {'bash', 'zsh', 'fish', 'nu', 'sh', 'ash', 'dash', 'elvish', 'xonsh'}\n"
            + "shell_cwds = []\n"
            + "deepest_cwd = ''\n"
            + "if root_pid > 1:\n"
            + "    queue = [root_pid]\n"
            + "    seen = {root_pid}\n"
            + "    while queue:\n"
            + "        pid = queue.pop(0)\n"
            + "        try:\n"
            + "            cwd = os.readlink(f'/proc/{pid}/cwd')\n"
            + "            if os.path.isdir(cwd):\n"
            + "                deepest_cwd = cwd\n"
            + "                comm = open(f'/proc/{pid}/comm').read().strip()\n"
            + "                if comm in shells:\n"
            + "                    shell_cwds.append((pid, cwd))\n"
            + "        except Exception:\n"
            + "            pass\n"
            + "        task_dir = f'/proc/{pid}/task'\n"
            + "        if not os.path.isdir(task_dir): continue\n"
            + "        for tid in os.listdir(task_dir):\n"
            + "            try:\n"
            + "                for k in open(f'{task_dir}/{tid}/children').read().split():\n"
            + "                    kp = int(k)\n"
            + "                    if kp not in seen:\n"
            + "                        seen.add(kp)\n"
            + "                        queue.append(kp)\n"
            + "            except Exception:\n"
            + "                pass\n"
            + "\n"
            + "# 3) Match focused window title directly (handles kitty -1 multi-window sharing 1 PID!)\n"
            + "if title:\n"
            + "    # 3a) Direct path token inside title (e.g. 'fish /tmp', '~/end4-pC-custom', 'user@host:~/foo')\n"
            + "    for tok in re.split(r'[\\s:|]+', title):\n"
            + "        if not tok or (not tok.startswith('/') and not tok.startswith('~')):\n"
            + "            continue\n"
            + "        cand = os.path.expanduser(tok)\n"
            + "        if os.path.isdir(cand):\n"
            + "            print(cand); raise SystemExit(0)\n"
            + "    # 3b) Match against collected child shell CWDs (full, ~-prefixed, or basename)\n"
            + "    best_match = ''\n"
            + "    best_score = -1\n"
            + "    for pid, cwd in shell_cwds:\n"
            + "        tilde = ('~' + cwd[len(home):]) if cwd.startswith(home) else cwd\n"
            + "        base = os.path.basename(cwd.rstrip('/'))\n"
            + "        score = 0\n"
            + "        if cwd in title or tilde in title:\n"
            + "            score = 100 + len(cwd)\n"
            + "        elif base and base in title:\n"
            + "            score = 50 + len(base)\n"
            + "        if score > best_score and score > 0:\n"
            + "            best_score = score\n"
            + "            best_match = cwd\n"
            + "    if best_match:\n"
            + "        print(best_match); raise SystemExit(0)\n"
            + "\n"
            + "# 4) Fallback: prefer newest non-home child shell, else newest child shell, else home\n"
            + "non_home = [c for _, c in sorted(shell_cwds) if c != home]\n"
            + "if non_home:\n"
            + "    print(non_home[-1])\n"
            + "elif shell_cwds:\n"
            + "    print(sorted(shell_cwds)[-1][1])\n"
            + "else:\n"
            + "    print(deepest_cwd or home)\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const dir = text.trim() || Quickshell.env("HOME");
                root._launchInDir(dir);
            }
        }
    }

    CompositorGlobalShortcut {
        name: "terminalCwd"
        description: "Open terminal in active window's working directory"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            root.spawn();
        }
    }

    IpcHandler {
        target: "terminalCwd"
        function spawn(): void { root.spawn(); }
    }
}
