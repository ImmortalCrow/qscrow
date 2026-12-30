pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import qs.services

/**
 * Exposes the active Hyprland Xkb keyboard layout name and code for indicators.
 */
Singleton {
    id: root
    // You can read these
    property list<string> layoutCodes: []
    property var cachedLayoutCodes: ({})
    property string currentLayoutName: ""
    property string currentLayoutCode: ""
    property string mainKeyboardName: ""
    // For the service
    property var baseLayoutFilePath: "/usr/share/X11/xkb/rules/base.lst"
    property bool needsLayoutRefresh: false

    // Update the layout code according to the layout name (Hyprland gives the name not the code)
    onCurrentLayoutNameChanged: root.updateLayoutCode()
    function updateLayoutCode() {
        if (WM.compositor !== "hyprland") return;
        if (cachedLayoutCodes.hasOwnProperty(currentLayoutName)) {
            root.currentLayoutCode = cachedLayoutCodes[currentLayoutName];
        } else {
            getLayoutProc.running = true;
        }
    }

    // Get the layout code from the base.lst file by grabbing the line with the current layout name
    Process {
        id: getLayoutProc
        command: ["cat", root.baseLayoutFilePath]

        stdout: StdioCollector {
            id: layoutCollector

            onStreamFinished: {
                const lines = layoutCollector.text.split("\n");
                const targetDescription = root.currentLayoutName;
                const foundLine = lines.find(line => {
                    // Skip comment lines and empty lines
                    if (!line.trim() || line.trim().startsWith('!'))
                        return false;

                    // Match layout: (whitespace + ) key + whitespace + description
                    const matchLayout = line.match(/^\s*(\S+)\s+(.+)$/);
                    if (matchLayout && matchLayout[2] === targetDescription) {
                        root.cachedLayoutCodes[matchLayout[2]] = matchLayout[1];
                        root.currentLayoutCode = matchLayout[1];
                        return true;
                    }

                    // Match variant: (whitespace + ) variant + whitespace + key + whitespace + description
                    const matchVariant = line.match(/^\s*(\S+)\s+(\S+)\s+(.+)$/);
                    if (matchVariant && matchVariant[3] === targetDescription) {
                        const complexLayout = matchVariant[2] + matchVariant[1];
                        root.cachedLayoutCodes[matchVariant[3]] = complexLayout;
                        root.currentLayoutCode = complexLayout;
                        return true;
                    }
                    
                    return false;
                });
            }
        }
    }

    // Find out available layouts and current active layout. Should only be necessary on init
    Process {
        id: fetchLayoutsProc
        running: WM.compositor === "hyprland"
        command: ["hyprctl", "-j", "devices"]

        stdout: StdioCollector {
            id: devicesCollector
            onStreamFinished: {
                try {
                    const parsedOutput = JSON.parse(devicesCollector.text);
                    const hyprlandKeyboard = parsedOutput?.keyboards?.find(kb => kb.main === true);
                    if (!hyprlandKeyboard) return;
                    root.mainKeyboardName = hyprlandKeyboard.name ?? "";
                    root.layoutCodes = (hyprlandKeyboard.layout ?? "").split(",");
                    root.currentLayoutName = hyprlandKeyboard.active_keymap ?? "";
                } catch (e) {
                    console.warn("[HyprlandXkb] Failed to parse hyprctl devices JSON:", e);
                }
            }
        }
    }

    // Update the layout name when it changes
    Connections {
        target: Hyprland
        enabled: WM.compositor === "hyprland"
        function onRawEvent(event) {
            if (event.name === "activelayout") {
                if (root.needsLayoutRefresh) {
                    root.needsLayoutRefresh = false;
                    fetchLayoutsProc.running = true;
                }

                if (root.layoutCodes.length <= 1) return;

                const dataString = event.data;
                const commaIdx = dataString.indexOf(",");
                if (commaIdx < 0) return;
                const deviceName = dataString.substring(0, commaIdx).trim();
                const devLower = deviceName.toLowerCase();
                // Ignore virtual/synthetic keyboards (e.g. ydotool/wtype), while accepting
                // layout changes from any real physical keyboard (built-in or external USB/BT).
                if (!devLower || devLower.includes("ydotool") || devLower.includes("wtype") || devLower.includes("dotool") || devLower.includes("virtual") || devLower.includes("fcitx"))
                    return;
                root.currentLayoutName = dataString.substring(commaIdx + 1);

                Config.options.osk.layout = root.currentLayoutName.split(" (")[0];
            } else if (event.name == "configreloaded") {
                root.needsLayoutRefresh = true;
            }
        }
    }
}