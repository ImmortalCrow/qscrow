pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

Column {
    id: root
    required property string categoryName
    readonly property bool isCategorized: categoryName?.length > 0
    property int maxBindWidth: 0
    property real columnSpacing: 40
    property real titleSpacing: 7

    // Excellent symbol explaination and source :
    // http://xahlee.info/comp/unicode_computing_symbols.html
    // https://www.nerdfonts.com/cheat-sheet
    property var macSymbolMap: ({
        "Ctrl": "󰘴",
        "Alt": "󰘵",
        "Shift": "󰘶",
        "Space": "󱁐",
        "Tab": "↹",
        "Equal": "󰇼",
        "Minus": "",
        "Print": "",
        "BackSpace": "󰭜",
        "Delete": "⌦",
        "Return": "󰌑",
        "Period": ".",
        "Escape": "⎋"
      })
    property var functionSymbolMap: ({
        "F1":  "󱊫",
        "F2":  "󱊬",
        "F3":  "󱊭",
        "F4":  "󱊮",
        "F5":  "󱊯",
        "F6":  "󱊰",
        "F7":  "󱊱",
        "F8":  "󱊲",
        "F9":  "󱊳",
        "F10": "󱊴",
        "F11": "󱊵",
        "F12": "󱊶",
    })

    property var mouseSymbolMap: ({
        "mouse_up": "󱕐",
        "mouse_down": "󱕑",
        "mouse:272": "L󰍽",
        "mouse:273": "R󰍽",
        "Scroll ↑/↓": "󱕒",
        "Page_↑/↓": "⇞/⇟",
    })

    property var keyBlacklist: ["SUPER_L", "SUPER_R"]
    readonly property string superIconSource: Config.options.custom.distroIcon || SystemInfo.distroIcon
    readonly property string superIconFolder: Config.options.custom.iconsPath ?? ""
    readonly property bool superIconColorize: Config.options.custom.colorizeIcon
    readonly property color superIconColor: {
        const name = Config.options.custom.iconColor || "onLayer0";
        return Appearance.colors[`col${name.charAt(0).toUpperCase()}${name.slice(1)}`] ?? Appearance.colors.colOnLayer0;
    }
    readonly property bool useLeftSidebarSuperIcon: !(Config.options.cheatsheet.superKey ?? "").trim()
        && root.superIconSource.length > 0

    property var keySubstitutions: Object.assign({
        "Super": "Super",
        "Mouse_up": "Scroll ↓",    // ikr, weird
        "Mouse_down": "Scroll ↑",  // trust me bro
        "Mouse:272": "LMB",
        "Mouse:273": "RMB",
        "Mouse:274": "MMB",
        "Mouse:275": "Mouse Back",
        "Mouse:276": "Mouse Fwd",
        "Mouseback": "Mouse Back",
        "MouseBack": "Mouse Back",
        "Slash": "/",
        "Hash": "#",
        "Return": "Enter",
        "Bracketleft": "[",
        "Bracketright": "]",
        "Grave": "`",
        "Xf86audioraisevolume": "Vol +",
        "Xf86audiolowervolume": "Vol -",
        "Xf86audiomute": "Mute",
        "Xf86audiomicmute": "Mic Mute",
        "Xf86audioplay": "Play",
        "Xf86audiopause": "Pause",
        "Xf86audioprev": "Prev",
        "Xf86audionext": "Next",
        "Xf86audiostop": "Stop",
        "Xf86audiomedia": "Media",
        "Xf86monbrightnessup": "Bright +",
        "Xf86monbrightnessdown": "Bright -",
        "Xf86kbdbrightnessup": "Kbd +",
        "Xf86kbdbrightnessdown": "Kbd -",
        "Xf86kbdlightonoff": "Kbd Light",
        "Xf86calculator": "Calc",
        "Xf86sleep": "Sleep",
        "Xf86poweroff": "Power",
        "Xf86screensaver": "Lock",
        "Xf86touchpadtoggle": "Touchpad",
        "Xf86wlan": "Wi-Fi",
        "Xf86bluetooth": "Bluetooth",
        "Xf86search": "Search",
        "Xf86mail": "Mail",
        "Xf86homepage": "Home",
        "Xf86explorer": "Files",
        "Xf86favorites": "Fav",
        "Xf86display": "Display",
        "Xf86tools": "Tools",
        "Xf86back": "Back",
        "Xf86forward": "Forward",
        "Xf86reload": "Reload",
        // "Shift": "",
      },
      !!Config.options.cheatsheet.superKey ? {
          "Super": Config.options.cheatsheet.superKey,
      }: {},
      Config.options.cheatsheet.useMacSymbol ? macSymbolMap : {},
      Config.options.cheatsheet.useFnSymbol ? functionSymbolMap : {},
      Config.options.cheatsheet.useMouseSymbol ? mouseSymbolMap : {},
    )

    function cleanFallbackKey(keyName) {
        const mapped = root.keySubstitutions[keyName];
        if (mapped) return mapped;
        if (/^Xf86/i.test(keyName)) {
            const stripped = keyName.replace(/^Xf86/i, "");
            return stripped.charAt(0).toUpperCase() + stripped.slice(1);
        }
        return keyName;
    }

    function makeKeyPart(keyName) {
        if (keyName === "Super" && root.useLeftSidebarSuperIcon) {
            return {
                type: "icon",
                source: root.superIconSource,
                customFolder: root.superIconFolder,
                colorize: root.superIconColorize,
                color: root.superIconColor
            };
        }
        return {
            type: "text",
            text: root.cleanFallbackKey(keyName)
        };
    }

    // The parser reports the modifiers in the spelling the config uses, the
    // symbol maps below are keyed by the name people recognise.
    property var modNames: ({
        "SUPER": "Super",
        "SHIFT": "Shift",
        "CTRL": "Ctrl",
        "ALT": "Alt",
        "META": "Meta",
    })

    function displayMod(mod) {
        return root.modNames[mod] ?? mod;
    }

    spacing: titleSpacing

    StyledText {
        text: root.isCategorized ? root.categoryName : "Uncategorized"
        font.pixelSize: Appearance.font.pixelSize.title
    }

    Column {
        spacing: 4
        Repeater {
            model: HyprlandKeybinds.bindsFor(root.categoryName)
            delegate: BindLine {
                required property var modelData
                keyData: modelData
                categoryName: root.categoryName
            }
        }
    }

    component BindLine: Row {
        id: bindLine
        required property var keyData
        property string categoryName: ""

        readonly property bool hasMainKey: (bindLine.keyData.key ?? "").length > 0 && !root.keyBlacklist.includes(bindLine.keyData.key)

        Row {
            spacing: 16
            Row {
                id: modRow
                Component.onCompleted: root.maxBindWidth = Math.max(root.maxBindWidth, implicitWidth)
                onImplicitWidthChanged: root.maxBindWidth = Math.max(root.maxBindWidth, implicitWidth)
                width: root.maxBindWidth
                spacing: 4
                Repeater {
                    model: {
                        const rawMods = bindLine.keyData.mods ?? [];
                        const hasSuper = rawMods.includes("SUPER");
                        const filteredMods = rawMods.filter(mod => !(hasSuper && (mod === "SUPER_L" || mod === "SUPER_R")));
                        const modParts = filteredMods.map(mod => {
                            const name = root.displayMod(mod);
                            return root.makeKeyPart(name);
                        });
                        if (modParts.length === 0) return [];
                        if (Config.options.cheatsheet.splitButtons)
                            return modParts.map(part => ({ parts: [part] }));
                        return [{ parts: modParts }];
                    }
                    delegate: KeyboardKey {
                        required property var modelData
                        parts: modelData.parts
                        pixelSize: Config.options.cheatsheet.fontSize.key || Appearance.font.pixelSize.smaller
                    }
                }
                StyledText {
                    id: keybindPlus
                    anchors.verticalCenter: parent.verticalCenter
                    visible: bindLine.hasMainKey && (bindLine.keyData.mods ?? []).length > 0
                    text: "+"
                }
                KeyboardKey {
                    id: keybindKey
                    anchors.verticalCenter: parent.verticalCenter
                    visible: bindLine.hasMainKey
                    parts: [root.makeKeyPart(StringUtils.toTitleCase(bindLine.keyData.key ?? ""))]
                    pixelSize: Config.options.cheatsheet.fontSize.key || Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer0
                }
            }
            Item {
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: commentText.implicitWidth + root.columnSpacing
                implicitHeight: commentText.implicitHeight
                StyledText {
                    id: commentText
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    font.pixelSize: Config.options.cheatsheet.fontSize.comment || Appearance.font.pixelSize.smaller
                    text: {
                        const comment = bindLine.keyData.comment ?? "";
                        if (!bindLine.categoryName) return comment;
                        const escaped = bindLine.categoryName.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
                        const regex = new RegExp("^\\s*" + escaped + "\\s*:\\s*", "i");
                        return comment.replace(regex, "");
                    }
                }
            }
        }
    }
}