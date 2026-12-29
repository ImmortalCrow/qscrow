pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Live System Font Switcher (inspired by Omarchy's omarchy-font-set).
 * Probes installed fonts via fc-list and switches qscrow's UI and monospace
 * fonts live (with optional Kitty terminal font sync).
 */
Singleton {
    id: root

    readonly property string kittyConfPath: `${FileUtils.trimFileProtocol(Directories.config)}/kitty/kitty.conf`

    property var uiFonts: []
    property var monoFonts: []
    property bool loaded: false

    function refresh() {
        if (!probeProc.running) probeProc.running = true;
    }

    function setUiFont(family) {
        const clean = String(family ?? "").trim();
        if (!clean || !Config.ready) return;
        Config.options.appearance.fonts.main = clean;
        Config.options.appearance.fonts.title = clean;
        Config.options.appearance.fonts.reading = clean;
        Config.options.appearance.fonts.numbers = clean;
        ToastService.show(Translation.tr("UI Font"), clean, "font_download", "success", 1800);
    }

    function setMonoFont(family, syncKitty) {
        const clean = String(family ?? "").trim();
        if (!clean || !Config.ready) return;
        Config.options.appearance.fonts.monospace = clean;
        if (syncKitty) {
            root._syncKittyFont(clean);
        }
        ToastService.show(Translation.tr("Monospace Font"), clean, "code", "success", 1800);
    }

    function resetDefaults() {
        if (!Config.ready) return;
        Config.options.appearance.fonts.main = "Google Sans Flex";
        Config.options.appearance.fonts.title = "Google Sans Flex";
        Config.options.appearance.fonts.reading = "Readex Pro";
        Config.options.appearance.fonts.numbers = "Google Sans Flex";
        Config.options.appearance.fonts.monospace = "JetBrains Mono NF";
        ToastService.show(Translation.tr("Fonts Reset"), Translation.tr("Restored default qscrow fonts"), "restart_alt", "info", 1800);
    }

    function _syncKittyFont(family) {
        const script = [
            "import os, re, subprocess, sys",
            "conf, fam = sys.argv[1], sys.argv[2]",
            "if not os.path.isfile(conf): raise SystemExit(0)",
            "lines = open(conf, errors='ignore').readlines()",
            "replaced = False",
            "out = []",
            "for line in lines:",
            "    if re.match(r'^\\s*font_family\\b', line):",
            "        out.append(f'font_family      {fam}\\n')",
            "        replaced = True",
            "    else:",
            "        out.append(line)",
            "if not replaced:",
            "    out.append(f'\\nfont_family      {fam}\\n')",
            "with open(conf, 'w') as f:",
            "    f.writelines(out)",
            "try: subprocess.run(['pkill', '-SIGUSR1', '-x', 'kitty'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)",
            "except Exception: pass"
        ].join("\n");
        Quickshell.execDetached(["python3", "-c", script, root.kittyConfPath, family]);
    }

    Process {
        id: probeProc
        command: ["python3", "-c",
            "import json, subprocess\n"
            + "try:\n"
            + "    raw = subprocess.check_output(['fc-list', ':', 'family', 'spacing'], text=True, errors='ignore')\n"
            + "except Exception:\n"
            + "    print(json.dumps({'ui': [], 'mono': []})); raise SystemExit(0)\n"
            + "ui_set, mono_set = set(), set()\n"
            + "skip_tokens = ('emoji', 'symbol', 'dingbat', 'weather', 'material', 'math', 'wingding', 'webding')\n"
            + "for line in raw.splitlines():\n"
            + "    parts = line.split(':')\n"
            + "    if not parts: continue\n"
            + "    fams = [f.strip() for f in parts[0].split(',') if f.strip()]\n"
            + "    is_mono = 'spacing=100' in line or 'spacing=90' in line\n"
            + "    for f in fams:\n"
            + "        fl = f.lower()\n"
            + "        if any(s in fl for s in skip_tokens): continue\n"
            + "        if is_mono or 'mono' in fl or 'code' in fl or 'nerd font' in fl:\n"
            + "            mono_set.add(f)\n"
            + "        else:\n"
            + "            ui_set.add(f)\n"
            + "preferred_ui = ['Google Sans Flex', 'Rubik', 'Inter', 'Noto Sans', 'Roboto', 'Cantarell', 'IBM Plex Sans', 'Geist', 'Adwaita Sans']\n"
            + "preferred_mono = ['JetBrains Mono NF', 'JetBrainsMono Nerd Font', 'FiraCode Nerd Font', 'CaskaydiaCove Nerd Font', 'Maple Mono NF', 'Iosevka Nerd Font', 'IBM Plex Mono', 'Hack Nerd Font']\n"
            + "def order(items, pref):\n"
            + "    p = [x for x in pref if x in items]\n"
            + "    rest = sorted(x for x in items if x not in p)\n"
            + "    return (p + rest)[:80]\n"
            + "print(json.dumps({'ui': order(ui_set, preferred_ui), 'mono': order(mono_set, preferred_mono)}))\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (Array.isArray(parsed?.ui)) root.uiFonts = parsed.ui;
                    if (Array.isArray(parsed?.mono)) root.monoFonts = parsed.mono;
                    root.loaded = true;
                } catch (e) {}
            }
        }
    }

    // Lazy-loaded on first Settings open or manual refresh to avoid spawning Python + fc-list at startup.
    Connections {
        target: GlobalStates
        function onSettingsOpenChanged() {
            if (GlobalStates.settingsOpen && !root.loaded) root.refresh();
        }
    }
}
