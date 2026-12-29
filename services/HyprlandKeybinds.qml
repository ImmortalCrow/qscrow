pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

/**
 * Lightweight Hyprland keybinds loader powered by scripts/hyprland/get_keybinds.py.
 */
Singleton {
    id: root
    property string keybindParserPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprland/get_keybinds.py`)
    property string defaultKeybindConfigPath: FileUtils.trimFileProtocol(`${Directories.config}/hypr/hyprland/keybinds.lua`)
    property string userKeybindConfigPath: FileUtils.trimFileProtocol(`${Directories.config}/hypr/custom`)
    property string shellOverrideKeybindConfigPath: FileUtils.trimFileProtocol(`${Directories.config}/hypr/hyprland/shellOverrides/main.lua`)

    property var defaultKeybinds: ({ "name": "", "children": [], "keybinds": [] })
    property var userKeybinds: ({ "name": "", "children": [], "keybinds": [] })
    property var shellOverrideKeybinds: ({ "name": "", "children": [], "keybinds": [] })

    property var keybinds: ({
        "name": "",
        "children": [
            ...(root.defaultKeybinds.children ?? []),
            ...(root.userKeybinds.children ?? []),
            ...(root.shellOverrideKeybinds.children ?? [])
        ],
        "keybinds": [
            ...(root.defaultKeybinds.keybinds ?? []),
            ...(root.userKeybinds.keybinds ?? []),
            ...(root.shellOverrideKeybinds.keybinds ?? [])
        ]
    })

    // Flatten and deduplicate binds across default -> user -> shellOverride (later overrides win).
    readonly property var _categorizedMap: {
        const order = [];
        const byCat = ({});
        const seenCombo = ({}); // comboKey -> { cat, idx }

        function comboKey(bind) {
            const mods = (bind.mods ?? []).map(m => String(m).toUpperCase()).sort().join("+");
            const key = String(bind.key ?? "").trim().toLowerCase();
            return `${mods}|${key}`;
        }

        function addBind(catName, bind) {
            if (!bind) return;
            const comment = String(bind.comment ?? "").trim();
            if (!comment) return;
            const ck = comboKey(bind);
            if (ck === "|") return;
            if (!byCat[catName]) {
                byCat[catName] = [];
                order.push(catName);
            }
            if (seenCombo[ck]) {
                // Later override replaces earlier bind for the exact same key combo.
                const prev = seenCombo[ck];
                if (byCat[prev.cat]) byCat[prev.cat][prev.idx] = null;
            }
            const idx = byCat[catName].length;
            byCat[catName].push(bind);
            seenCombo[ck] = { cat: catName, idx: idx };
        }

        function walk(section, parentName) {
            if (!section) return;
            const ownName = String(section.name ?? "").trim();
            const cat = ownName.length > 0 ? ownName : parentName;
            for (const bind of (section.keybinds ?? []))
                addBind(cat, bind);
            for (const child of (section.children ?? []))
                walk(child, cat);
        }

        walk(root.defaultKeybinds, "");
        walk(root.userKeybinds, "");
        walk(root.shellOverrideKeybinds, "");

        const cleanedByCat = ({});
        const finalOrder = [];
        for (const cat of order) {
            const list = (byCat[cat] ?? []).filter(b => b !== null);
            if (list.length > 0) {
                cleanedByCat[cat] = list;
                finalOrder.push(cat);
            }
        }
        return { order: finalOrder, byCat: cleanedByCat };
    }

    readonly property var categories: root._categorizedMap.order

    function bindsFor(categoryName) {
        return root._categorizedMap.byCat[categoryName ?? ""] ?? [];
    }

    Timer {
        id: reloadDebounce
        interval: 300
        repeat: false
        onTriggered: {
            if (!getDefaultKeybinds.running) getDefaultKeybinds.running = true;
            if (!getUserKeybinds.running) getUserKeybinds.running = true;
            if (!getShellOverrideKeybinds.running) getShellOverrideKeybinds.running = true;
        }
    }

    function reload() {
        reloadDebounce.restart();
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") {
                root.reload();
            }
        }
    }

    Process {
        id: getDefaultKeybinds
        running: true
        command: [root.keybindParserPath, "--path", root.defaultKeybindConfigPath]

        stdout: SplitParser {
            onRead: data => {
                try {
                    root.defaultKeybinds = JSON.parse(data);
                } catch (e) {
                    console.error("[CheatsheetKeybinds] Error parsing default keybinds:", e);
                }
            }
        }
    }

    Process {
        id: getUserKeybinds
        running: true
        command: [root.keybindParserPath, "--path", root.userKeybindConfigPath]

        stdout: SplitParser {
            onRead: data => {
                try {
                    root.userKeybinds = JSON.parse(data);
                } catch (e) {
                    console.error("[CheatsheetKeybinds] Error parsing user keybinds:", e);
                }
            }
        }
    }

    Process {
        id: getShellOverrideKeybinds
        running: true
        command: [root.keybindParserPath, "--path", root.shellOverrideKeybindConfigPath]

        stdout: SplitParser {
            onRead: data => {
                try {
                    root.shellOverrideKeybinds = JSON.parse(data);
                } catch (e) {
                    console.error("[CheatsheetKeybinds] Error parsing shell override keybinds:", e);
                }
            }
        }
    }
}
