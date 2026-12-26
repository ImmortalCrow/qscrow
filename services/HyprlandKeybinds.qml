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

    readonly property var categories: {
        const names = [];
        const addIfNonEmpty = name => {
            if (!names.includes(name) && root.bindsFor(name).length > 0)
                names.push(name);
        };
        addIfNonEmpty("");
        const collect = section => {
            const name = section?.name ?? "";
            if (name !== "")
                addIfNonEmpty(name);
            for (const child of (section?.children ?? []))
                collect(child);
        };
        for (const section of (root.keybinds.children ?? []))
            collect(section);
        return names;
    }

    function bindsFor(categoryName) {
        const out = [];
        const collectBinds = section => {
            for (const bind of (section?.keybinds ?? []))
                out.push(bind);
            for (const child of (section?.children ?? []))
                collectBinds(child);
        };
        if (!categoryName) {
            for (const bind of (root.keybinds.keybinds ?? []))
                out.push(bind);
            return out;
        }
        const findAndCollect = section => {
            if ((section?.name ?? "") === categoryName) {
                collectBinds(section);
                return;
            }
            for (const child of (section?.children ?? []))
                findAndCollect(child);
        };
        for (const section of (root.keybinds.children ?? []))
            findAndCollect(section);
        return out;
    }

    function reload() {
        if (!getDefaultKeybinds.running) getDefaultKeybinds.running = true;
        if (!getUserKeybinds.running) getUserKeybinds.running = true;
        if (!getShellOverrideKeybinds.running) getShellOverrideKeybinds.running = true;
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
