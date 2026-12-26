pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

RowLayout {
    id: root
    spacing: 6
    property bool animateWidth: false
    property alias searchInput: searchInputField
    property string searchingText

    signal tabKey(bool shift, bool control)
    signal arrowKey(int key)

    function hasPrefix(text, prefix) {
        const value = String(prefix ?? "");
        return value.length > 0 && String(text ?? "").startsWith(value);
    }

    function forceFocus() {
        searchInput.forceActiveFocus();
    }

    Connections {
        target: LauncherSearch
        function onPrefixConsumed(text) {
            searchInput.text = text;
            searchInput.cursorPosition = text.length;
        }
    }

    enum SearchPrefixType { Action, App, Clipboard, Emojis, Symbols, Math, ShellCommand, WebSearch, Keybinds, SpotifyPlay, SpotifyQueue, AskAI, DefaultSearch }

    property var searchPrefixType: {
        if (Config.options.search.omni.enableAiShortcuts && /^(?:gpt|chatgpt|claude|ai)\b/i.test(root.searchingText.trim())) return SearchBar.SearchPrefixType.AskAI;
        if (Config.options.search.omni.enableSpotify && /^[pP]\s+/.test(root.searchingText)) return SearchBar.SearchPrefixType.SpotifyPlay;
        if (Config.options.search.omni.enableSpotify && /^[qQ]\s+/.test(root.searchingText)) return SearchBar.SearchPrefixType.SpotifyQueue;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.action)) return SearchBar.SearchPrefixType.Action;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.app)) return SearchBar.SearchPrefixType.App;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.clipboard)) return SearchBar.SearchPrefixType.Clipboard;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.emojis)) return SearchBar.SearchPrefixType.Emojis;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.symbols)) return SearchBar.SearchPrefixType.Symbols;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.math)) return SearchBar.SearchPrefixType.Math;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.shellCommand)) return SearchBar.SearchPrefixType.ShellCommand;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.webSearch)) return SearchBar.SearchPrefixType.WebSearch;
        if (root.hasPrefix(root.searchingText, Config.options.search.prefix.keybinds ?? "<")) return SearchBar.SearchPrefixType.Keybinds;
        return SearchBar.SearchPrefixType.DefaultSearch;
    }
    
    MaterialShapeWrappedMaterialSymbol {
        id: searchIcon
        Layout.alignment: Qt.AlignVCenter
        iconSize: Appearance.font.pixelSize.huge
        shape: switch(root.searchPrefixType) {
            case SearchBar.SearchPrefixType.AskAI: return MaterialShape.Shape.SoftBurst;
            case SearchBar.SearchPrefixType.SpotifyPlay: return MaterialShape.Shape.SoftBurst;
            case SearchBar.SearchPrefixType.SpotifyQueue: return MaterialShape.Shape.Clover4Leaf;
            case SearchBar.SearchPrefixType.Action: return MaterialShape.Shape.Pill;
            case SearchBar.SearchPrefixType.App: return MaterialShape.Shape.Clover4Leaf;
            case SearchBar.SearchPrefixType.Clipboard: return MaterialShape.Shape.Gem;
            case SearchBar.SearchPrefixType.Emojis: return MaterialShape.Shape.Sunny;
            case SearchBar.SearchPrefixType.Symbols: return MaterialShape.Shape.Clover4Leaf;
            case SearchBar.SearchPrefixType.Math: return MaterialShape.Shape.PuffyDiamond;
            case SearchBar.SearchPrefixType.ShellCommand: return MaterialShape.Shape.PixelCircle;
            case SearchBar.SearchPrefixType.WebSearch: return MaterialShape.Shape.SoftBurst;
            case SearchBar.SearchPrefixType.Keybinds: return MaterialShape.Shape.Cookie4Sided;
            default: return MaterialShape.Shape.Cookie7Sided;
        }
        text: switch (root.searchPrefixType) {
            case SearchBar.SearchPrefixType.AskAI: return "neurology";
            case SearchBar.SearchPrefixType.SpotifyPlay: return "play_circle";
            case SearchBar.SearchPrefixType.SpotifyQueue: return "queue_music";
            case SearchBar.SearchPrefixType.Action: return Config.options.search.omni.enableFileSearch ? "folder_open" : "settings_suggest";
            case SearchBar.SearchPrefixType.App: return "apps";
            case SearchBar.SearchPrefixType.Clipboard: return "content_paste_search";
            case SearchBar.SearchPrefixType.Emojis: return "add_reaction";
            case SearchBar.SearchPrefixType.Symbols: return "interests";
            case SearchBar.SearchPrefixType.Math: return "calculate";
            case SearchBar.SearchPrefixType.ShellCommand: return "terminal";
            case SearchBar.SearchPrefixType.WebSearch: return "travel_explore";
            case SearchBar.SearchPrefixType.DefaultSearch: return "search";
            case SearchBar.SearchPrefixType.Keybinds: return "keyboard_command_key";
            default: return "search";
        }
    }
    ToolbarTextField { // Search box
        id: searchInputField
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        implicitHeight: 40
        Layout.fillWidth: true
        focus: GlobalStates.overviewOpen
        font.pixelSize: Appearance.font.pixelSize.small
        placeholderText: Translation.tr("Search, calculate or run")
        implicitWidth: root.searchingText == "" ? Appearance.sizes.searchWidthCollapsed : Appearance.sizes.searchWidth

        Behavior on implicitWidth {
            id: searchWidthBehavior
            enabled: root.animateWidth
            NumberAnimation {
                duration: 300
                easing.type: Appearance.animation.elementMove.type
                easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
            }
        }

        onTextChanged: LauncherSearch.query = text
        // The TextField consumes Tab and arrows before they can bubble to the
        // widget's handler, so forward them explicitly: Tab applies the
        // highlighted option, Up/Down move results, Alt+Left/Right change tabs.
        // Plain Left/Right stay with the TextField to place the caret.
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                // Qt delivers Shift+Tab as Key_Backtab, not Key_Tab + modifier.
                root.tabKey(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier),
                            event.modifiers & Qt.ControlModifier);
                event.accepted = true;
            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                root.arrowKey(event.key);
                event.accepted = true;
            } else if ((event.key === Qt.Key_Left || event.key === Qt.Key_Right)
                       && (event.modifiers & Qt.AltModifier)) {
                root.arrowKey(event.key);
                event.accepted = true;
            }
        }
        // Enter is handled by SearchWidget, which owns the highlighted row.
    }

    IconToolbarButton {
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        onClicked: {
            GlobalStates.overviewOpen = false;
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "search"]);
        }
        text: "image_search"
        StyledToolTip {
            text: Translation.tr("Google Lens")
        }
    }

    IconToolbarButton {
        id: songRecButton
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        Layout.rightMargin: 4
        toggled: SongRec.running
        onClicked: SongRec.toggleRunning()
        text: "music_cast"

        StyledToolTip {
            text: Translation.tr("Recognize music")
        }

        colText: toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
        background: MaterialShape {
            RotationAnimation on rotation {
                running: songRecButton.toggled
                duration: 12000
                easing.type: Easing.Linear
                loops: Animation.Infinite
                from: 0
                to: 360
            }
            shape: {
                if (songRecButton.down) {
                    return songRecButton.toggled ? MaterialShape.Shape.Circle : MaterialShape.Shape.Square
                } else {
                    return songRecButton.toggled ? MaterialShape.Shape.SoftBurst : MaterialShape.Shape.Circle
                }
            }
            color: {
                if (songRecButton.toggled) {
                    return songRecButton.hovered ? Appearance.colors.colPrimaryHover : Appearance.colors.colPrimary
                } else {
                    return songRecButton.hovered ? Appearance.colors.colSurfaceContainerHigh : ColorUtils.transparentize(Appearance.colors.colSurfaceContainerHigh)
                }
            }
            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }
    }
}
