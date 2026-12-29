pragma Singleton

import qs.services
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.functions
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../modules/common/functions/LauncherCompletion.js" as LauncherCompletion
import "../modules/common/functions/LauncherTabs.js" as LauncherTabs
import "../modules/common/functions/DefaultAppsStore.js" as DefaultAppsStore
import ".."

Singleton {
    id: root

    property string query: ""
    // The expensive result computation follows the query after a short
    // debounce so typing does not recompute every keystroke.
    property string resultQuery: ""
    property int resultsLimit: 15
    // Diagnostics kept in a plain JS object: writing QML properties from the
    // results binding creates a binding loop.
    property var resultStats: ({ objectsCreated: 0, computations: 0, lastQuery: null })

    // Tab completions are a small, independent stream: at most five commands
    // or paths, computed from the token being typed rather than the whole
    // search. Both launcher surfaces read the same list and call the same API.
    property int completionLimit: 5
    property var completions: []
    property bool completionActive: false
    property string completionBaseQuery: ""
    property int completionIndex: 0
    property bool internalCompletionUpdate: false
    property bool internalPrefixUpdate: false

    // Global-search tabs. Waffle never sets tabbedSearchActive, so its results
    // and its input stay exactly as they are.
    property string activeCategory: "all"
    property bool tabbedSearchActive: false
    property var mediaSearchResults: []
    property string lastMediaQuery: ""
    property var categoryCaps: ({
        // Emojis and clipboard have no cap: their results are tagged
        // explicitPrefix, and LauncherTabs.selectTabResults lets those bypass
        // the cap anyway.
        // Leave room for Settings/command hits; apps alone used to consume
        // the whole All-tab slice, which hid every Settings result.
        apps: 8, commands: 4, settings: 3,
        folders: 3, media: 3, math: 1,
        links: Config.options.search.tabs.linksInAll ? 2 : 0
    })

    signal prefixConsumed(string text)

    readonly property var effectiveCategories: LauncherTabs.effectiveCategories(
        Config.options.search.tabs.enabledCategories,
        Config.options.settings.style !== "dashboard"
    )

    function setActiveCategory(category) {
        const id = String(category ?? "all");
        if (!LauncherTabs.isValidCategory(id))
            return false;
        if (id !== "all" && !LauncherTabs.isCategoryEnabled(root.effectiveCategories, id))
            return false;
        root.activeCategory = id;
        return true;
    }

    readonly property bool emojiTabActive: root.tabbedSearchActive && root.activeCategory === "emojis"
    readonly property bool clipboardTabActive: root.tabbedSearchActive && root.activeCategory === "clipboard"
    property string emojiSubMode: "emojis" // "emojis" | "glyphs"
    readonly property bool linksTabActive: root.tabbedSearchActive && root.activeCategory === "links"
    readonly property bool settingsTabActive: root.tabbedSearchActive && root.activeCategory === "settings"

    // A prefix tab writes its prefix into the field, so the strip and the
    // search bar agree about what is searched. prefixConsumed is what pushes
    // the text into the TextField (the Synchronizer only reads the other
    // way). Keyboard tab cycling (moveSelection) never rewrites text.
    function activateCategory(category) {
        const id = String(category ?? "all");
        if (!root.setActiveCategory(id))
            return false;
        if (id === "emojis" || id === "clipboard") {
            root.ensurePrefix(id === "emojis"
                ? Config.options.search.prefix.emojis
                : Config.options.search.prefix.clipboard);
            root.prefixConsumed(root.query);
        } else if (root.hasPrefix(root.query, Config.options.search.prefix.emojis)
                || root.hasPrefix(root.query, Config.options.search.prefix.clipboard)) {
            root.internalPrefixUpdate = true;
            root.query = root.query.slice(1);
            root.internalPrefixUpdate = false;
            root.prefixConsumed(root.query);
        }
        resultQueryTimer.stop();
        root.resultQuery = root.query;
        if (id === "media")
            mediaSearchProc.search(root.query);
        else if (id === "links" && root.query.trim().length > 0 && !root.query.trim().startsWith("/"))
            suggestionProc.search(root.query.trim());
        return true;
    }

    function setTabbedSearchActive(active) {
        root.tabbedSearchActive = !!active;
        if (!root.tabbedSearchActive)
            root.resetCategory();
    }

    function resetCategory() {
        const def = String(Config.options.search.tabs.defaultCategory ?? "all");
        root.activeCategory = (def === "all" || LauncherTabs.isCategoryEnabled(root.effectiveCategories, def)) ? def : "all";
    }

    function tagCategory(items, category, explicitPrefix = false) {
        for (const entry of (Array.isArray(items) ? items : [])) {
            if (entry) {
                entry.category = category;
                // An explicit operator (;, >, ? ...) must survive the All-tab
                // caps, unlike an ordinary command result of the same category.
                entry.explicitPrefix = explicitPrefix;
            }
        }
        return items;
    }

    // Clipboard path/command detection needs a real filesystem and PATH check.
    // It runs once per clipboard query in the helper and is cached by text.
    property var clipboardClassification: ({})
    // Mutated in place, never reassigned: computeAllResults can request a
    // classification without creating a binding loop on itself.
    property var clipboardClassifyState: ({ requested: {}, seq: 0 })

    Timer {
        id: resultQueryTimer
        interval: 200
        repeat: false
        onTriggered: root.resultQuery = root.query
    }

    Timer {
        id: completionTimer
        interval: 40
        repeat: false
        onTriggered: completionProc.search(root.query)
    }

    Process {
        id: completionProc
        function search(q) {
            completionProc.running = false;
            completionProc.command = CoreBinary.command(
                ["menu", "complete", q],
                ["python3", root.helperScriptPath, "complete", q]
            );
            completionProc.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                try {
                    if (!root.completionActive)
                        root.setCompletions(JSON.parse(data));
                } catch (e) {
                    if (!root.completionActive)
                        root.setCompletions([]);
                }
            }
        }
    }

    Process {
        id: clipboardClassifyProc
        property int seq: 0
        function classify(texts) {
            if (texts.length === 0)
                return;
            clipboardClassifyProc.running = false;
            clipboardClassifyProc.seq = ++root.clipboardClassifyState.seq;
            const payload = JSON.stringify(texts);
            clipboardClassifyProc.command = CoreBinary.command(
                ["menu", "clipboard-classify", payload],
                ["python3", root.helperScriptPath, "clipboard-classify", payload]
            );
            clipboardClassifyProc.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                if (clipboardClassifyProc.seq !== root.clipboardClassifyState.seq)
                    return;
                try {
                    root.clipboardClassification = JSON.parse(data);
                } catch (e) {
                    root.clipboardClassification = ({});
                }
            }
        }
    }

    function ensureClipboardClassification(texts) {
        const state = root.clipboardClassifyState;
        const missing = texts.filter(t => t && !(t in root.clipboardClassification) && !(t in state.requested));
        if (missing.length === 0)
            return;
        for (const t of missing)
            state.requested[t] = true;
        clipboardClassifyProc.classify(missing);
    }

    onQueryChanged: {
        resultQueryTimer.restart();
        const parsed = (root.tabbedSearchActive && !root.internalCompletionUpdate && !root.internalPrefixUpdate)
            ? LauncherTabs.parsePrefix(root.query) : null;
        if (parsed?.matched && LauncherTabs.isCategoryEnabled(root.effectiveCategories, parsed.category)) {
            root.activeCategory = parsed.category;
            root.internalPrefixUpdate = true;
            root.query = parsed.query;
            root.internalPrefixUpdate = false;
            root.prefixConsumed(parsed.query);
            return;
        }
        // The character prefixes (; : ) select their tab the same way word
        // prefixes do, but without consuming the text: the engine still needs
        // the prefix to pick the source. Clipboard is checked first, the same
        // order computeAllResults uses to pick its source.
        if (root.tabbedSearchActive && !root.internalPrefixUpdate) {
            const charTab = root.hasPrefix(root.query, Config.options.search.prefix.clipboard) ? "clipboard"
                : root.hasPrefix(root.query, Config.options.search.prefix.emojis) ? "emojis" : "";
            if (charTab !== "" && root.activeCategory !== charTab
                    && LauncherTabs.isCategoryEnabled(root.effectiveCategories, charTab))
                root.activeCategory = charTab;
        }
        if (!root.internalCompletionUpdate) {
            root.resetCompletion();
            completionTimer.stop();
            if (Config.options.search.enableCompletions && root.query.length > 0)
                completionTimer.restart();
            else
                root.setCompletions([]);
        }
        const wantsMedia = root.tabbedSearchActive
            && (root.activeCategory === "media"
                || (root.query.length > 0 && root.activeCategory === "all" && LauncherTabs.isCategoryEnabled(root.effectiveCategories, "media")));
        if (wantsMedia)
            mediaSearchTimer.restart();
        else {
            mediaSearchTimer.stop();
            root.mediaSearchResults = [];
            root.lastMediaQuery = "";
        }
    }

    function setCompletions(data) {
        const items = Array.isArray(data) ? data : (data?.suggestions ?? []);
        root.completions = items.slice(0, root.completionLimit);
    }

    function resetCompletion() {
        root.completionActive = false;
        root.completionBaseQuery = "";
        root.completionIndex = 0;
    }

    function acceptCompletion(index = -1) {
        if (root.completions.length === 0)
            return root.query;

        if (!root.completionActive)
            root.completionBaseQuery = root.query;

        if (index < 0) {
            if (!root.completionActive)
                root.completionIndex = 0;
            else
                root.completionIndex = (root.completionIndex + 1) % root.completions.length;
        } else {
            root.completionIndex = Math.max(0, Math.min(index, root.completions.length - 1));
        }
        root.completionActive = true;

        const next = LauncherCompletion.replaceToken(root.completionBaseQuery, root.completions[root.completionIndex]);
        root.internalCompletionUpdate = true;
        root.query = next;
        root.internalCompletionUpdate = false;
        // After approving a directory (or a token ending in a separator), fetch
        // the next level of completions so Tab can keep drilling into the path.
        if (Config.options.search.enableCompletions && (next.endsWith("/") || next.endsWith(" ")) && next.length > 0)
            completionTimer.restart();
        return next;
    }

    // Tab applies the option highlighted in the results list. This is a fresh
    // replacement, not a cycle through the completion strip: a second Tab on
    // the same row keeps the same text. Folders end with "/" so the normal
    // query-change handler fetches completions for the next path segment.
    function acceptResultOption(text, isDir = false) {
        const name = String(text ?? "");
        if (name.length === 0)
            return root.query;
        const next = isDir && !name.endsWith("/") ? name + "/" : name;
        root.query = next;
        return next;
    }

    // Default apps chosen in Settings -> Default apps. An override wins; with
    // no override, fall back to the first installed app of the role's hints.
    function defaultAppCommand(roleId, bindId) {
        const override = String(DefaultApps.commandFor(bindId) ?? "").trim();
        if (override !== "")
            return override;
        const role = DefaultApps.roleFor(roleId);
        for (const hint of (role?.hints ?? [])) {
            const entry = DesktopEntries.heuristicLookup(hint);
            const command = DefaultAppsStore.commandFromExec(entry?.execString ?? "");
            if (command !== "")
                return command;
        }
        // Keep the existing terminal setting as the last resort so a valid
        // command is still runnable before the user picks a default app.
        return roleId === "terminal" ? String(Config.options.apps.terminal ?? "").trim() : "";
    }

    // Global search uses these project-level defaults instead of always
    // falling back to the system MIME handler.
    function openWithCommand(kind) {
        let key = "files";
        if (kind === "image") key = "images";
        else if (kind === "video") key = "video";
        else if (kind === "audio") key = "audio";
        else if (kind === "folder" || kind === "folders") key = "folders";
        let command = String(Config.options.search.openWith?.[key] ?? "").trim();
        if (command === "" && key === "folders")
            command = String(DefaultApps.commandFor("apps-4") ?? "").trim();
        return command;
    }

    function buildOpenArgs(path, kind) {
        const command = root.openWithCommand(kind);
        if (command === "")
            return ["xdg-open", path];
        return ["bash", "-c", `${command} '${StringUtils.shellSingleQuoteEscape(path)}'`];
    }

    function openSearchPath(path, kind) {
        Quickshell.execDetached(root.buildOpenArgs(path, kind));
    }

    function runClipboardCommand(text) {
        const terminal = defaultAppCommand("terminal", "apps");
        if (terminal === "")
            return;
        const shellBin = Quickshell.env("SHELL") || "/bin/bash";
        const base = terminal.split(/\s+/)[0].split("/").pop();
        const needsDashE = ["alacritty", "konsole", "foot", "xfce4-terminal", "urxvt", "xterm", "st"].includes(base);
        const needsDashDash = ["gnome-terminal", "kgx"].includes(base);
        const execFlag = needsDashE ? " -e" : (needsDashDash ? " --" : "");
        const runner = `${StringUtils.shellSingleQuoteEscape(text)}; printf '\\n[Press Enter to close]'; read -r _`;
        Quickshell.execDetached([
            "bash", "-c",
            `${terminal}${execFlag} '${StringUtils.shellSingleQuoteEscape(shellBin)}' -lc '${StringUtils.shellSingleQuoteEscape(runner)}'`
        ]);
    }

    function openClipboardPath(text, isDir, isImage) {
        // Same project defaults as file and media results in global search.
        const kind = isImage ? "images" : (isDir ? "folders" : "files");
        root.openSearchPath(text, kind);
    }

    // The helper has already verified the text is an existing path or a real
    // executable on PATH, so plain copied text gets no contextual button.
    function clipboardContextAction(entryRaw) {
        const text = StringUtils.cleanCliphistEntry(entryRaw).trim();
        const info = root.clipboardClassification[text];
        if (!info || !info.kind)
            return null;

        if (info.kind === "path") {
            const lower = text.toLowerCase();
            const isImage = [".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".tif", ".tiff", ".svg", ".ico"]
                .some(ext => lower.endsWith(ext));
            return {
                name: Translation.tr("Open"),
                iconName: isImage ? "image" : "folder_open",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => root.openClipboardPath(text, info.isDir, isImage)
            };
        }

        if (defaultAppCommand("terminal", "apps") === "")
            return null;
        return {
            name: Translation.tr("Run"),
            iconName: "terminal",
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => root.runClipboardCommand(text)
        };
    }

    // An empty prefix (a user can clear it in Settings) must never match
    // every query: startsWith("") is always true.
    function hasPrefix(text, prefix) {
        const p = String(prefix ?? "");
        return p.length > 0 && String(text ?? "").startsWith(p);
    }

    function ensurePrefix(prefix) {
        if ([Config.options.search.prefix.action, Config.options.search.prefix.app, Config.options.search.prefix.clipboard, Config.options.search.prefix.emojis, Config.options.search.prefix.symbols, Config.options.search.prefix.math, Config.options.search.prefix.shellCommand, Config.options.search.prefix.webSearch,].some(i => root.hasPrefix(root.query, i))) {
            root.query = prefix + root.query.slice(1);
        } else {
            root.query = prefix + root.query;
        }
    }
    
    // https://specifications.freedesktop.org/menu/latest/category-registry.html
    property list<string> mainRegisteredCategories: ["AudioVideo", "Development", "Education", "Game", "Graphics", "Network", "Office", "Science", "Settings", "System", "Utility"]
    property list<string> appCategories: DesktopEntries.applications.values.reduce((acc, entry) => {
        for (const category of entry.categories) {
            if (!acc.includes(category) && mainRegisteredCategories.includes(category)) {
                acc.push(category);
            }
        }
        return acc;
    }, []).sort()

    // Load user action scripts from ~/.config/illogical-impulse/actions/
    // Uses FolderListModel to auto-reload when scripts are added/removed
    property var userActionScripts: {
        const actions = [];
        for (let i = 0; i < userActionsFolder.count; i++) {
            const fileName = userActionsFolder.get(i, "fileName");
            const filePath = userActionsFolder.get(i, "filePath");
            if (fileName && filePath) {
                const actionName = fileName.replace(/\.[^/.]+$/, ""); // strip extension
                actions.push({
                    action: actionName,
                    execute: ((path) => (args) => {
                        Quickshell.execDetached([path, ...(args ? args.split(" ") : [])]);
                    })(FileUtils.trimFileProtocol(filePath.toString()))
                });
            }
        }
        return actions;
    }

    FolderListModel {
        id: userActionsFolder
        folder: Qt.resolvedUrl(Directories.userActions)
        showDirs: false
        showHidden: false
        sortField: FolderListModel.Name
    }

    property var searchActions: [
        {
            action: "accentcolor",
            execute: args => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--color", ...(args != '' ? [`${args}`] : [])]);
            }
        },
        {
            action: "dark",
            execute: () => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "dark", "--noswitch"]);
            }
        },
        {
            action: "konachanwallpaper",
            execute: () => {
                Quickshell.execDetached([Quickshell.shellPath("scripts/colors/random/random_konachan_wall.sh")]);
            }
        },
        {
            action: "light",
            execute: () => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "light", "--noswitch"]);
            }
        },
        {
            action: "superpaste",
            execute: args => {
                if (!/^(\d+)/.test(args.trim())) {
                    // Invalid if doesn't start with numbers
                    Quickshell.execDetached(["notify-send", Translation.tr("Superpaste"), Translation.tr("Usage: <tt>%1superpaste NUM_OF_ENTRIES[i]</tt>\nSupply <tt>i</tt> when you want images\nExamples:\n<tt>%1superpaste 4i</tt> for the last 4 images\n<tt>%1superpaste 7</tt> for the last 7 entries").arg(Config.options.search.prefix.action), "-a", "Shell"]);
                    return;
                }
                const syntaxMatch = /^(?:(\d+)(i)?)/.exec(args.trim());
                const count = syntaxMatch[1] ? parseInt(syntaxMatch[1]) : 1;
                const isImage = !!syntaxMatch[2];
                Cliphist.superpaste(count, isImage);
            }
        },
        {
            action: "todo",
            execute: args => {
                Todo.addTask(args);
            }
        },
        {
            action: "wallpaper",
            execute: () => {
                Hyprland.dispatch(`hl.dsp.global("quickshell:wallpaperSelectorToggle")`)
            }
        },
        {
            action: "wipeclipboard",
            execute: () => {
                Quickshell.execDetached(["bash", "-c", "rm -f ~/.cache/cliphist/db"]);
            }
        },
        {
            action: "unsplash",
            execute: args => {
                if (!args || args.trim().length === 0) {
                    Quickshell.execDetached(["notify-send", "Unsplash", Translation.tr("Usage: /unsplash YOUR_API_KEY"), "-a", "Shell"]);
                    return;
                }
                KeyringStorage.setNestedField(["apiKeys", "unsplash"], args.trim());
                Quickshell.execDetached(["notify-send", "Unsplash", Translation.tr("API key saved!"), "-a", "Shell"]);
            }
        },
        {
            action: "wallhaven",
            execute: args => {
                if (!args || args.trim().length === 0) {
                    Quickshell.execDetached(["notify-send", "Wallhaven", Translation.tr("Usage: /wallhaven YOUR_API_KEY"), "-a", "Shell"]);
                    return;
                }
                KeyringStorage.setNestedField(["apiKeys", "wallhaven"], args.trim());
                Quickshell.execDetached(["notify-send", "Wallhaven", Translation.tr("API key saved!"), "-a", "Shell"]);
            }
        },
        {
            action: "pexels",
            execute: args => {
                if (!args || args.trim().length === 0) {
                    Quickshell.execDetached(["notify-send", "Pexels", Translation.tr("Usage: /pexels YOUR_API_KEY"), "-a", "Shell"]);
                    return;
                }
                KeyringStorage.setNestedField(["apiKeys", "pexels"], args.trim());
                Quickshell.execDetached(["notify-send", "Pexels", Translation.tr("API key saved!"), "-a", "Shell"]);
            }
        },
        {
            action: "openweather",
            execute: args => {
                if (!args || args.trim().length === 0) {
                    Quickshell.execDetached(["notify-send", "OpenWeather", Translation.tr("Usage: /openweather YOUR_API_KEY"), "-a", "Shell"]);
                    return;
                }
                KeyringStorage.setNestedField(["apiKeys", "openweather"], args.trim());
                Quickshell.execDetached(["notify-send", "OpenWeather", Translation.tr("API key saved!"), "-a", "Shell"]);
                Weather.getData();
            }
        },
    ]

    // Combined built-in and user actions
    property var allActions: searchActions.concat(userActionScripts)

    property string mathResult: ""
    property string helperScriptPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/super_menu_helper.py"))
    // Apps launched from search must not inherit Quickshell's possibly stale
    // DISPLAY/XAUTHORITY. The wrapper sources scripts/gui-env.sh first, which
    // matters for X11/Electron apps (YouTube Music, Antigravity, Outlook, ...).
    property string guiLaunchScriptPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/launch-gui-app.sh"))

    function guiLaunchArgs(command): var {
        const args = ["bash", root.guiLaunchScriptPath];
        for (let i = 0; i < (command?.length ?? 0); i++)
            args.push(String(command[i]));
        return args;
    }
    readonly property var helperCommand: ["env", "QS_OMNI_HISTORY=" + (Config.options.search.omni.enableBrowserHistory ? "1" : "0"), "python3", helperScriptPath]
    property var fileSearchResults: []
    property string lastFileQuery: ""
    property var spotifySearchResults: []
    property string lastSpotifyQuery: ""
    property var spotifyHistoryResults: []
    property string lastSpotifyHistoryQuery: ""
    property var smartSuggestions: []
    property string lastSuggestionQuery: ""

    onResultQueryChanged: {
        // Count once per debounced query. Both buildResults() and
        // buildTabResults() call computeAllResults(), so counting there would
        // double-count; a mathResult update never changes resultQuery.
        if (root.resultStats.lastQuery !== root.resultQuery) {
            root.resultStats.computations++;
            root.resultStats.lastQuery = root.resultQuery;
        }
        nonAppResultsTimer.restart();
        if (Config.options.search.omni.enableFileSearch && root.resultQuery.startsWith("/")) {
            fileSearchTimer.restart();
        } else if (Config.options.search.omni.enableSpotify && /^[pqPQ](\s+.*)?$/.test(root.resultQuery)) {
            spotifyHistoryTimer.restart();
            const songQ = root.resultQuery.replace(/^[pqPQ]\s*/, "").trim();
            if (songQ.length > 0) {
                spotifySearchTimer.restart();
            }
        } else if ((Config.options.search.omni.enableBrowserHistory || root.linksTabActive) && root.resultQuery.trim().length > 0) {
            suggestionTimer.restart();
        }
    }

    Timer {
        id: spotifyHistoryTimer
        interval: 20
        onTriggered: {
            if (Config.options.search.omni.enableSpotify && /^[pqPQ](\s+.*)?$/.test(root.resultQuery)) {
                const isPlay = root.resultQuery[0].toLowerCase() === "p";
                const songQ = root.resultQuery.replace(/^[pqPQ]\s*/, "").trim();
                spotifyHistoryProc.search(isPlay, songQ);
            }
        }
    }

    Process {
        id: spotifyHistoryProc
        property string targetQuery: ""
        function search(isPlay, q) {
            spotifyHistoryProc.running = false;
            spotifyHistoryProc.targetQuery = q.toLowerCase();
            spotifyHistoryProc.command = [...root.helperCommand, "spotify-history", isPlay ? "play" : "queue", q];
            spotifyHistoryProc.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                try {
                    root.spotifyHistoryResults = JSON.parse(data);
                    root.lastSpotifyHistoryQuery = spotifyHistoryProc.targetQuery;
                } catch (e) {
                    root.spotifyHistoryResults = [];
                }
            }
        }
    }

    Timer {
        id: suggestionTimer
        interval: 35
        onTriggered: {
            const q = root.resultQuery.trim();
            if ((Config.options.search.omni.enableBrowserHistory || root.linksTabActive) && q.length > 0 && !q.startsWith("/")) {
                suggestionProc.search(q);
            }
        }
    }

    Process {
        id: suggestionProc
        property string targetQuery: ""
        function search(q) {
            suggestionProc.running = false;
            suggestionProc.targetQuery = q.toLowerCase();
            suggestionProc.command = [
                ...root.helperCommand,
                "suggestions",
                q,
                (Config.options.search.omni.enableBrowserHistory || root.linksTabActive) ? "1" : "0",
                Config.options.search.omni.enableSpotify ? "1" : "0",
            ];
            suggestionProc.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                try {
                    root.smartSuggestions = JSON.parse(data);
                    root.lastSuggestionQuery = suggestionProc.targetQuery;
                } catch (e) {
                    root.smartSuggestions = [];
                }
            }
        }
    }

    Timer {
        id: fileSearchTimer
        interval: 40
        onTriggered: {
            if (Config.options.search.omni.enableFileSearch && root.resultQuery.startsWith("/")) {
                fileSearchProc.search(root.resultQuery);
            }
        }
    }

    Process {
        id: fileSearchProc
        property string targetQuery: ""
        function search(q) {
            fileSearchProc.running = false;
            fileSearchProc.targetQuery = q;
            fileSearchProc.command = CoreBinary.command(
                ["menu", "file-search", q],
                [...root.helperCommand, "file-search", q]
            );
            fileSearchProc.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                try {
                    root.fileSearchResults = JSON.parse(data);
                    root.lastFileQuery = fileSearchProc.targetQuery;
                } catch (e) {
                    root.fileSearchResults = [];
                }
            }
        }
    }

    Timer {
        id: mediaSearchTimer
        interval: 40
        repeat: false
        onTriggered: {
            const wantsMedia = root.tabbedSearchActive
                && (root.activeCategory === "media"
                    || (root.query.length > 0 && root.activeCategory === "all" && LauncherTabs.isCategoryEnabled(root.effectiveCategories, "media")));
            if (wantsMedia)
                mediaSearchProc.search(root.query);
        }
    }

    Process {
        id: mediaSearchProc
        property string targetQuery: ""
        function search(q) {
            mediaSearchProc.running = false;
            mediaSearchProc.targetQuery = q;
            const foldersJson = JSON.stringify(Config.options.search.tabs.media.folders);
            mediaSearchProc.command = CoreBinary.command(
                ["menu", "media-search", q, foldersJson, "12"],
                ["python3", root.helperScriptPath, "media-search", q, foldersJson, "12"]
            );
            mediaSearchProc.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                if (mediaSearchProc.targetQuery !== root.query)
                    return;
                try {
                    root.mediaSearchResults = JSON.parse(data);
                    root.lastMediaQuery = mediaSearchProc.targetQuery;
                } catch (e) {
                    root.mediaSearchResults = [];
                }
            }
        }
    }

    Timer {
        id: spotifySearchTimer
        interval: 180
        onTriggered: {
            if (Config.options.search.omni.enableSpotify && /^[pqPQ]\s+.+/.test(root.resultQuery)) {
                const songQ = root.resultQuery.replace(/^[pqPQ]\s+/, "").trim();
                if (songQ.length > 0) {
                    spotifySearchProc.search(songQ);
                }
            }
        }
    }

    Process {
        id: spotifySearchProc
        property string targetSongQuery: ""
        function search(sq) {
            spotifySearchProc.running = false;
            spotifySearchProc.targetSongQuery = sq.toLowerCase();
            spotifySearchProc.command = [...root.helperCommand, "spotify-search", sq];
            spotifySearchProc.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                try {
                    root.spotifySearchResults = JSON.parse(data);
                    root.lastSpotifyQuery = spotifySearchProc.targetSongQuery;
                } catch (e) {
                    root.spotifySearchResults = [];
                }
            }
        }
    }

    property bool clipboardWorkSafetyActive: {
        const enabled = Config.options.workSafety.enable.clipboard;
        const sensitiveNetwork = (StringUtils.stringListContainsSubstring(Network.networkName.toLowerCase(), Config.options.workSafety.triggerCondition.networkNameKeywords));
        return enabled && sensitiveNetwork;
    }

    function containsUnsafeLink(entry) {
        if (entry == undefined)
            return false;
        const unsafeKeywords = Config.options.workSafety.triggerCondition.linkKeywords;
        return StringUtils.stringListContainsSubstring(entry.toLowerCase(), unsafeKeywords);
    }

    Timer {
        id: nonAppResultsTimer
        interval: Config.options.search.nonAppResultDelay
        onTriggered: {
            let expr = root.resultQuery;
            if (root.hasPrefix(expr, Config.options.search.prefix.math)) {
                expr = expr.slice(Config.options.search.prefix.math.length);
            }
            mathProc.calculateExpression(expr);
        }
    }

    // Recomputing results must not restart the math calculation: qalc writes
    // mathResult, which the results binding reads, so restarting from inside
    // computeAllResults creates an endless recompute/calculate loop.

    Process {
        id: mathProc
        property list<string> baseCommand: ["qalc", "-t"]
        function calculateExpression(expression) {
            mathProc.running = false;
            mathProc.command = baseCommand.concat(expression);
            mathProc.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                root.mathResult = data;
            }
        }
    }

    function computeAllResults(options = null): list<var> {
        // Recompute counting lives in onResultQueryChanged: this function is
        // called by both result builders and must not double-count.
        // Search results are handled here
        ////////////////// Skip? //////////////////
        if (root.resultQuery == "" && !(root.tabbedSearchActive && (root.activeCategory === "media" || root.activeCategory === "settings")))
            return [];

        ///////////// Special cases ///////////////
        if (root.hasPrefix(root.resultQuery, Config.options.search.prefix.clipboard) || root.clipboardTabActive) {
            // Clipboard
            const searchString = root.hasPrefix(root.resultQuery, Config.options.search.prefix.clipboard)
                ? StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.clipboard)
                : root.resultQuery;
            const clipboardEntries = Cliphist.fuzzyQuery(searchString);
            root.ensureClipboardClassification(clipboardEntries.map(entry => StringUtils.cleanCliphistEntry(entry).trim()));
            const clipboardResults = clipboardEntries.map((entry, index, array) => {
                const mightBlurImage = (Cliphist.entryIsImage(entry) || Cliphist.entryIsVideo(entry) || Cliphist.entryIsImageFile(entry)) && root.clipboardWorkSafetyActive;
                const mediaPath = Cliphist.entryVideoPath(entry) || Cliphist.entryImagePath(entry);
                let shouldBlurImage = mightBlurImage;
                if (mightBlurImage) {
                    shouldBlurImage = shouldBlurImage && (root.containsUnsafeLink(array[index - 1]) || root.containsUnsafeLink(array[index + 1]));
                }
                const type = `#${entry.match(/^\s*(\S+)/)?.[1] || ""}`;
                const pinned = Cliphist.isPinned(entry);
                const factory = () => {
                    const pinAction = resultComp.createObject(null, {
                        name: pinned ? Translation.tr("Unpin") : Translation.tr("Pin"),
                        iconName: pinned ? "keep_off" : "keep",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            Cliphist.togglePin(entry);
                        }
                    });
                    const deleteAction = resultComp.createObject(null, {
                        name: Translation.tr("Delete"),
                        iconName: "delete",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            Cliphist.deleteEntry(entry);
                        }
                    });
                    const ctxDesc = root.clipboardContextAction(entry);
                    const actions = [pinAction];
                    if (ctxDesc) actions.push(resultComp.createObject(null, ctxDesc));
                    if (Cliphist.entryIsImage(entry)) {
                        actions.push(resultComp.createObject(null, {
                            name: Translation.tr("Shrink to WebP"),
                            iconName: "compress",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                Cliphist.shrinkImageToWebp(entry);
                            }
                        }));
                    }
                    if (mediaPath && Cliphist.entryIsVideo(entry)) {
                        const playPath = StringUtils.shellSingleQuoteEscape(mediaPath);
                        actions.push(resultComp.createObject(null, {
                            name: Translation.tr("Play"),
                            iconName: "play_arrow",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                Quickshell.execDetached(["bash", "-c", `mpv '${playPath}' >/dev/null 2>&1 || xdg-open '${playPath}'`]);
                            }
                        }));
                    }
                    actions.push(deleteAction);
                    return resultComp.createObject(null, {
                        rawValue: entry,
                        name: mediaPath ? mediaPath.split("/").pop() : StringUtils.cleanCliphistEntry(entry),
                        verb: "",
                        type: type,
                        clipboard: true,
                        pinned: pinned,
                        execute: () => {
                            Cliphist.copy(entry);
                        },
                        actions: actions,
                        blurImage: shouldBlurImage
                    });
                };
                factory.pinned = pinned;
                return factory;
            }).filter(Boolean);
            const lostPins = Cliphist.missingPins(searchString).map(pin => () => resultComp.createObject(null, {
                rawValue: `${pin.id}\t${pin.text}`,
                name: pin.text,
                verb: "",
                type: `#${pin.id}`,
                clipboard: true,
                pinned: true,
                execute: () => {
                    Quickshell.clipboardText = pin.content && pin.content !== "" ? pin.content : pin.text;
                },
                actions: [resultComp.createObject(null, {
                    name: Translation.tr("Unpin"),
                    iconName: "keep_off",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        Cliphist.removePin(pin);
                    }
                })]
            }));
            return tagCategory([...lostPins, ...clipboardResults.filter(result => result.pinned), ...clipboardResults.filter(result => !result.pinned)], "clipboard", true);
        } else if (root.hasPrefix(root.resultQuery, Config.options.search.prefix.emojis) || root.emojiTabActive) {
            // Emojis & Unicode / Nerd Font Glyphs
            const searchString = root.hasPrefix(root.resultQuery, Config.options.search.prefix.emojis)
                ? StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.emojis)
                : root.resultQuery;
            const useGlyphs = root.emojiSubMode === "glyphs";
            const sourceList = useGlyphs
                ? Glyphs.fuzzyQuery(searchString)
                : Emojis.fuzzyQuery(searchString);
            return tagCategory(sourceList.map(entry => {
                const glyph = entry.match(/^\s*(\S+)/)?.[1] || "";
                return () => resultComp.createObject(null, {
                    rawValue: entry,
                    name: entry.replace(/^\s*\S+\s+/, ""),
                    iconName: glyph,
                    iconType: LauncherSearchResult.IconType.Text,
                    fontType: useGlyphs ? LauncherSearchResult.FontType.Monospace : LauncherSearchResult.FontType.Normal,
                    verb: Translation.tr("Copy"),
                    type: useGlyphs ? Translation.tr("Glyph") : Translation.tr("Emoji"),
                    execute: () => {
                        Quickshell.clipboardText = glyph;
                    }
                });
            }).filter(Boolean), "emojis", true);
        } else if (root.hasPrefix(root.resultQuery, Config.options.search.prefix.keybinds ?? "<")) {
            // Keybinds
            const searchString = StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.keybinds ?? "<");
            const flatBinds = (function flatten(node) {
                let result = [...(node.keybinds ?? [])];
                for (const child of (node.children ?? [])) {
                    result = result.concat(flatten(child));
                }
                return result;
            })(HyprlandKeybinds.keybinds);

            return tagCategory(flatBinds.filter(bind => {
                if (!bind.comment) return false;
                if (searchString.length === 0) return true;
                return bind.comment.toLowerCase().includes(searchString.toLowerCase())
                    || bind.key.toLowerCase().includes(searchString.toLowerCase());
            }).map(bind => {
                const modsStr = bind.mods.join(" + ");
                const keyStr  = modsStr.length > 0 ? `${modsStr} + ${bind.key}` : bind.key;
                return () => resultComp.createObject(null, {
                    name: bind.comment,
                    iconName: "keyboard",
                    iconType: LauncherSearchResult.IconType.Material,
                    verb: keyStr,
                    type: Translation.tr("Keybind"),
                    comment: keyStr,
                    execute: () => {
                        Quickshell.clipboardText = keyStr;
                    }
                });
            }).filter(Boolean), "commands", true);
        } else if (root.hasPrefix(root.resultQuery, Config.options.search.prefix.symbols)) {
            // Material Symbols
            const searchString = StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.symbols);
            return tagCategory(MaterialSymbolsSearch.fuzzyQuery(searchString).map(entry => {
                const tabIdx = entry.indexOf("\t");
                const symName = tabIdx >= 0 ? entry.slice(0, tabIdx) : entry;
                const symTags = tabIdx >= 0 ? entry.slice(tabIdx + 1) : "";
                return () => resultComp.createObject(null, {
                    rawValue: entry,
                    name: symName,
                    iconName: symName,
                    iconType: LauncherSearchResult.IconType.Material,
                    verb: Translation.tr("Copy"),
                    type: Translation.tr("Symbol"),
                    comment: symTags,
                    execute: () => {
                        Quickshell.clipboardText = symName;
                    }
                });
            }).filter(Boolean), "commands", true);
        } else if (Config.options.search.omni.enableAiShortcuts && /^(?:gpt|chatgpt|claude|ai)\b/i.test(root.query.trim())) {
            // Optional AI quick-launch prefixes: gpt, chatgpt, claude, ai
            const fullTrimmed = root.query.trim();
            const firstSpace = fullTrimmed.indexOf(" ");
            const prefix = (firstSpace !== -1 ? fullTrimmed.slice(0, firstSpace) : fullTrimmed).toLowerCase();
            const prompt = firstSpace !== -1 ? fullTrimmed.slice(firstSpace + 1).trim() : "";

            if (prefix === "claude") {
                return tagCategory([resultComp.createObject(null, {
                    name: prompt || "Claude",
                    comment: prompt ? Translation.tr("Ask in Claude") : Translation.tr("Open Claude"),
                    verb: Translation.tr("Open"),
                    type: Translation.tr("AI Assistant"),
                    iconName: "claude-desktop",
                    iconType: LauncherSearchResult.IconType.System,
                    execute: () => {
                        GlobalStates.overviewOpen = false;
                        if (prompt) Quickshell.clipboardText = prompt;
                        Quickshell.execDetached([...root.helperCommand, "open-claude", prompt]);
                    }
                })], "commands", true);
            } else if (prefix === "gpt" || prefix === "chatgpt") {
                return tagCategory([resultComp.createObject(null, {
                    name: prompt || "ChatGPT",
                    comment: prompt ? Translation.tr("Ask in ChatGPT (prompt copied)") : Translation.tr("Open ChatGPT"),
                    verb: Translation.tr("Open"),
                    type: Translation.tr("AI Assistant"),
                    iconName: "chat",
                    iconType: LauncherSearchResult.IconType.System,
                    execute: () => {
                        GlobalStates.overviewOpen = false;
                        if (prompt) Quickshell.clipboardText = prompt;
                        Quickshell.execDetached([...root.helperCommand, "open-chatgpt", prompt]);
                    }
                })], "commands", true);
            }

            return tagCategory([resultComp.createObject(null, {
                name: prompt || Translation.tr("ai [your question]"),
                comment: prompt ? Translation.tr("Send to sidebar AI chat") : Translation.tr("Open sidebar AI chat"),
                verb: Translation.tr("Ask"),
                type: Translation.tr("AI Assistant"),
                iconName: "neurology",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => {
                    GlobalStates.sidebarLeftOpen = true;
                    if (prompt) {
                        Qt.callLater(() => {
                            Ai.sendUserMessage(prompt);
                        });
                    }
                }
            })], "commands", true);
        } else if (Config.options.search.omni.enableSpotify && /^[pqPQ](\s+.*)?$/.test(root.query)) {
            // Optional Spotify Play (p <song>) or Queue (q <song>)
            const isPlay = root.query[0].toLowerCase() === "p";
            const songQuery = root.query.replace(/^[pqPQ]\s*/, "").trim();

            let historyItems = [];
            if (root.lastSpotifyHistoryQuery === songQuery.toLowerCase() && root.spotifyHistoryResults.length > 0) {
                historyItems = root.spotifyHistoryResults.map(h => {
                    return resultComp.createObject(null, {
                        name: `${isPlay ? "p" : "q"} ${h.text}`,
                        comment: (isPlay ? Translation.tr("Previously played") : Translation.tr("Previously queued")) + ` (${h.count || 1})`,
                        verb: isPlay ? Translation.tr("Play") : Translation.tr("Queue"),
                        type: Translation.tr("Spotify History"),
                        iconName: "history",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            if (h.uri) {
                                Quickshell.execDetached([...root.helperCommand, isPlay ? "spotify-play" : "spotify-queue", h.uri, h.text]);
                            } else {
                                Quickshell.execDetached([...root.helperCommand, isPlay ? "spotify-play-query" : "spotify-queue-query", h.text]);
                            }
                        }
                    });
                });
            }

            if (songQuery.length === 0) {
                const promptItem = resultComp.createObject(null, {
                    name: isPlay ? Translation.tr("Type a track to play on Spotify...") : Translation.tr("Type a track to queue on Spotify..."),
                    comment: isPlay ? Translation.tr("Example: p bohemian rhapsody") : Translation.tr("Example: q stairway to heaven"),
                    verb: isPlay ? Translation.tr("Play") : Translation.tr("Queue"),
                    type: "Spotify",
                    iconName: isPlay ? "play_circle" : "queue_music",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {}
                });
                return tagCategory(historyItems.length > 0 ? historyItems.concat([promptItem]) : [promptItem], "media", true);
            }

            const directItem = resultComp.createObject(null, {
                name: songQuery,
                comment: isPlay ? Translation.tr("Search and play immediately on Spotify") : Translation.tr("Search and add to Spotify queue"),
                verb: isPlay ? Translation.tr("Play") : Translation.tr("Queue"),
                type: "Spotify",
                iconName: isPlay ? "play_circle" : "queue_music",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => {
                    Quickshell.execDetached([...root.helperCommand, isPlay ? "spotify-play-query" : "spotify-queue-query", songQuery]);
                }
            });

            if (root.lastSpotifyQuery === songQuery.toLowerCase() && root.spotifySearchResults.length > 0) {
                const trackItems = root.spotifySearchResults.map(track => {
                    return resultComp.createObject(null, {
                        name: track.display,
                        comment: (isPlay ? Translation.tr("Play on Spotify") : Translation.tr("Add to Spotify queue")) + (track.album ? ` • ${track.album}` : ""),
                        verb: isPlay ? Translation.tr("Play") : Translation.tr("Queue"),
                        type: "Spotify",
                        iconName: isPlay ? "play_circle" : "queue_music",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            Quickshell.execDetached([...root.helperCommand, isPlay ? "spotify-play" : "spotify-queue", track.uri, track.display]);
                        },
                        actions: [
                            resultComp.createObject(null, {
                                name: isPlay ? Translation.tr("Add to Queue") : Translation.tr("Play Now"),
                                iconName: isPlay ? "queue_music" : "play_arrow",
                                iconType: LauncherSearchResult.IconType.Material,
                                execute: () => {
                                    Quickshell.execDetached([...root.helperCommand, isPlay ? "spotify-queue" : "spotify-play", track.uri, track.display]);
                                }
                            })
                        ]
                    });
                });
                return tagCategory(historyItems.concat(trackItems).concat([directItem]), "media", true);
            }

            return tagCategory(historyItems.concat([directItem]), "media", true);
        }

        ////////////////// Init ///////////////////
        const mathFactory = () => resultComp.createObject(null, {
            name: root.mathResult,
            verb: Translation.tr("Copy"),
            type: Translation.tr("Math result"),
            fontType: LauncherSearchResult.FontType.Monospace,
            iconName: 'calculate',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => {
                Quickshell.clipboardText = root.mathResult;
            }
        });
        mathFactory.category = "math";

        // Local media only exists on the tabbed path. buildResults() (Waffle)
        // calls computeAllResults() without options and never sees these.
        const mediaFactories = (options?.includeMedia && root.mediaSearchResults.length > 0)
            ? root.mediaSearchResults.map(item => {
                const type = item.kind === "image" ? Translation.tr("Image")
                    : item.kind === "video" ? Translation.tr("Video")
                    : Translation.tr("Audio");
                const factory = () => resultComp.createObject(null, {
                    name: item.name,
                    rawValue: item.path,
                    comment: item.comment,
                    verb: Translation.tr("Open"),
                    type: type,
                    iconName: item.kind === "image" ? "image" : item.kind === "video" ? "movie" : "audio_file",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => root.openSearchPath(item.path, item.kind)
                });
                factory.category = "media";
                return factory;
            })
            : [];

        const appResultFactories = AppSearch.fuzzyQuery(StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.app)).map(entry => {
            return () => resultComp.createObject(null, {
                type: Translation.tr("App"),
                id: entry.id,
                name: entry.name,
                iconName: entry.icon,
                iconType: LauncherSearchResult.IconType.System,
                verb: Translation.tr("Open"),
                execute: () => {
                    if (!entry.runInTerminal)
                        entry.execute();
                    else {
                        const terminalCommand = `${Config.options.apps.terminal} -e '${StringUtils.shellSingleQuoteEscape(entry.command.join(' '))}'`;
                        Quickshell.execDetached(["bash", "-c", terminalCommand]);
                    }
                },
                comment: entry.comment,
                runInTerminal: entry.runInTerminal,
                genericName: entry.genericName,
                keywords: entry.keywords,
                actions: entry.actions.map(action => {
                    return resultComp.createObject(null, {
                        name: action.name,
                        iconName: action.icon,
                        iconType: LauncherSearchResult.IconType.System,
                        execute: () => {
                            if (!action.runInTerminal)
                                action.execute();
                            else {
                                const terminalCommand = `${Config.options.apps.terminal} -e '${StringUtils.shellSingleQuoteEscape(action.command.join(' '))}'`;
                                Quickshell.execDetached(["bash", "-c", terminalCommand]);
                            }
                        }
                    });
                })
            });
        });
        tagCategory(appResultFactories, "apps");
        ////////////////// Settings search //////////////////
        const settingsLimit = root.settingsTabActive ? root.resultsLimit : 8;
        const settingsEntries = Config.options.settings.style === "dashboard"
            ? []
            : (root.settingsTabActive && root.resultQuery.trim() === ""
                ? SettingsPages.pages.map(page => ({
                    kind: "page",
                    pageId: page.id,
                    pageName: page.name,
                    section: "",
                    subsection: "",
                    label: page.name,
                    rawLabel: page.name,
                    rawSection: "",
                    rawSubsection: "",
                    icon: page.icon
                }))
                : SettingsSearchIndex.search(root.resultQuery, settingsLimit));
        const settingsFactories = settingsEntries.map(entry => {
            const breadcrumb = entry.kind === "page" ? Translation.tr("Settings") : [entry.pageName, (entry.kind === "option" || entry.kind === "section") ? entry.section : "", (entry.kind === "option" || entry.kind === "section") ? entry.subsection : ""].filter(part => part).join(" › ");
            return () => resultComp.createObject(null, {
                control: entry.kind === "option" ? (entry.control ?? null) : null,
                name: entry.label,
                comment: breadcrumb,
                verb: Translation.tr("Go"),
                type: [Translation.tr("Settings"), entry.pageName, (entry.kind === "option" || entry.kind === "section") ? entry.section : "", (entry.kind === "option" || entry.kind === "section") ? entry.subsection : ""].filter(part => part).join(" • "),
                iconName: entry.icon,
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => {
                    root.query = "";
                    root.resultQuery = "";
                    GlobalStates.openSettingsAt(entry.pageId,
                        entry.kind === "page" ? "" : (entry.rawLabel ?? entry.label),
                        entry.rawSection ?? entry.section,
                        entry.rawSubsection ?? entry.subsection);
                }
            });
        });
        tagCategory(settingsFactories, "settings");
        const commandFactory = () => resultComp.createObject(null, {
            name: StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.shellCommand).replace("file://", ""),
            verb: Translation.tr("Run"),
            type: Translation.tr("Command"),
            fontType: LauncherSearchResult.FontType.Monospace,
            iconName: 'terminal',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => {
                let cleanedCommand = root.resultQuery.replace("file://", "");
                cleanedCommand = StringUtils.cleanPrefix(cleanedCommand, Config.options.search.prefix.shellCommand);
                if (root.hasPrefix(cleanedCommand, Config.options.search.prefix.shellCommand)) {
                    cleanedCommand = cleanedCommand.slice(Config.options.search.prefix.shellCommand.length);
                }
                root.runClipboardCommand(cleanedCommand);
            }
        });
        commandFactory.category = "commands";
        const webSearchFactory = () => resultComp.createObject(null, {
            name: StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.webSearch),
            verb: Translation.tr("Search"),
            type: Translation.tr("Web search"),
            iconName: 'travel_explore',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => {
                let query = StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.webSearch).trim();
                for (let site of Config.options.search.excludedSites) {
                    query += ` -site:${site}`;
                }
                let url = Config.options.search.engineBaseUrl + encodeURIComponent(query);
                Qt.openUrlExternally(url);
            }
        });
        webSearchFactory.category = "links";
        const launcherActionObjects = root.allActions.map(action => {
            const actionString = `${Config.options.search.prefix.action}${action.action}`;
            if (actionString.startsWith(root.resultQuery) || root.resultQuery.startsWith(actionString)) {
                return () => resultComp.createObject(null, {
                    name: root.resultQuery.startsWith(actionString) ? root.resultQuery : actionString,
                    verb: Translation.tr("Run"),
                    type: Translation.tr("Action"),
                    iconName: 'settings_suggest',
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        action.execute(root.resultQuery.split(" ").slice(1).join(" "));
                    }
                });
            }
            return null;
        }).filter(Boolean);
        tagCategory(launcherActionObjects, "commands");

        //////// File & Folder Search with "/" /////////
        if (Config.options.search.omni.enableFileSearch && root.resultQuery.startsWith("/")) {
            let fileItems = [];
            if (root.lastFileQuery === root.resultQuery && root.fileSearchResults.length > 0) {
                fileItems = root.fileSearchResults.map(item => {
                    return () => resultComp.createObject(null, {
                        name: item.path,
                        comment: item.comment,
                        verb: Translation.tr(item.verb),
                        type: item.is_dir ? Translation.tr("Folder") : Translation.tr("File"),
                        isDir: item.is_dir,
                        iconName: item.is_dir ? "folder" : "description",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => root.openSearchPath(item.path, item.is_dir ? "folders" : "files")
                    });
                });
            } else {
                fileItems = [() => resultComp.createObject(null, {
                    name: root.resultQuery,
                    comment: `${root.resultQuery} — ${Translation.tr("Open in file manager")}`,
                    verb: Translation.tr("Open"),
                    type: Translation.tr("File"),
                    iconName: "folder_open",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => root.openSearchPath(root.resultQuery, "files")
                })];
            }

            tagCategory(fileItems, "folders");
            const exactActionMatch = root.allActions.some(a => {
                const actStr = `${Config.options.search.prefix.action}${a.action}`;
                return root.resultQuery === actStr || root.resultQuery.startsWith(actStr + " ");
            });

            return exactActionMatch ? launcherActionObjects.concat(fileItems) : fileItems.concat(launcherActionObjects);
        }

        //////// Direct domain / URL -> open in Default Browser /////////
        const trimmedQuery = root.resultQuery.trim();
        let domainResultObject = null;
        if ((Config.options.search.omni.enableDirectUrl || root.linksTabActive) && trimmedQuery !== "") {
            const hasScheme = /^https?:\/\/\S+$/i.test(trimmedQuery);
            const domainMatch = /^(?:https?:\/\/)?(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+([a-z]{2,24})(?::\d+)?(?:[\/?#]\S*)?$/i.exec(trimmedQuery);
            const localhostMatch = /^(?:https?:\/\/)?localhost(?::\d+)?(?:[\/?#]\S*)?$/i.test(trimmedQuery);
            const ipv4Match = /^(?:https?:\/\/)?(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?(?:[\/?#]\S*)?$/i.test(trimmedQuery);
            const fileExtLike = ["txt", "md", "py", "js", "sh", "json", "pdf", "png", "jpg", "jpeg", "qml", "lua", "conf", "ini", "zip", "log", "csv", "yml", "yaml", "html", "css", "cpp", "java", "mp3", "mp4"];
            const isDomain = hasScheme || localhostMatch || ipv4Match || (domainMatch !== null && !fileExtLike.includes(domainMatch[1].toLowerCase()));
            if (isDomain) {
                const defaultScheme = (localhostMatch || ipv4Match) ? "http://" : "https://";
                const targetUrl = hasScheme ? trimmedQuery : defaultScheme + trimmedQuery;
                domainResultObject = () => resultComp.createObject(null, {
                    name: trimmedQuery,
                    comment: Translation.tr("Open directly in browser"),
                    verb: Translation.tr("Open"),
                    type: Translation.tr("Website"),
                    iconName: 'language',
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        Quickshell.execDetached([...root.helperCommand, "open-url", targetUrl]);
                    }
                });
            }
        }

        if (domainResultObject)
            domainResultObject.category = "links";

        //////// Prioritized by prefix /////////
        let result = [];
        if (domainResultObject)
            result.push(domainResultObject);

        //////// Smart Suggestions (Browser History + Launcher History) /////////
        if ((Config.options.search.omni.enableBrowserHistory || root.linksTabActive) && root.lastSuggestionQuery === trimmedQuery.toLowerCase() && root.smartSuggestions.length > 0) {
            for (let i = 0; i < root.smartSuggestions.length; i++) {
                const s = root.smartSuggestions[i];
                if (s.type === "browser_url" || s.type === "url") {
                    result.push(() => resultComp.createObject(null, {
                        name: s.text,
                        comment: (s.data ? `${s.data} • ` : "") + `${Translation.tr("Browser history")} (${s.count || 1})`,
                        verb: Translation.tr("Open"),
                        type: Translation.tr("Website"),
                        iconName: "history",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            Quickshell.execDetached([...root.helperCommand, "open-url", s.text]);
                        }
                    }));
                    result[result.length - 1].category = "links";
                } else if (Config.options.search.omni.enableSpotify && s.type === "spotify_play") {
                    result.push(() => resultComp.createObject(null, {
                        name: `p ${s.text}`,
                        comment: `${Translation.tr("Recent track")}: ${s.text} (${s.count || 1})`,
                        verb: Translation.tr("Play"),
                        type: "Spotify",
                        iconName: "play_circle",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            if (s.data) {
                                Quickshell.execDetached([...root.helperCommand, "spotify-play", s.data, s.text]);
                            } else {
                                Quickshell.execDetached([...root.helperCommand, "spotify-play-query", s.text]);
                            }
                        }
                    }));
                    result[result.length - 1].category = "media";
                } else if (Config.options.search.omni.enableSpotify && s.type === "spotify_queue") {
                    result.push(() => resultComp.createObject(null, {
                        name: `q ${s.text}`,
                        comment: `${Translation.tr("Recent queued track")}: ${s.text} (${s.count || 1})`,
                        verb: Translation.tr("Queue"),
                        type: "Spotify",
                        iconName: "queue_music",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            if (s.data) {
                                Quickshell.execDetached([...root.helperCommand, "spotify-queue", s.data, s.text]);
                            } else {
                                Quickshell.execDetached([...root.helperCommand, "spotify-queue-query", s.text]);
                            }
                        }
                    }));
                    result[result.length - 1].category = "media";
                } else if (s.type === "search") {
                    result.push(() => resultComp.createObject(null, {
                        name: s.text,
                        comment: `${Translation.tr("Recent search")}: "${s.text}" (${s.count || 1})`,
                        verb: Translation.tr("Search"),
                        type: Translation.tr("Web search"),
                        iconName: "search",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            Quickshell.execDetached([...root.helperCommand, "open-search", s.text, Config.options.search.engineBaseUrl]);
                        }
                    }));
                    result[result.length - 1].category = "links";
                } else if (s.type === "command") {
                    result.push(() => resultComp.createObject(null, {
                        name: s.text,
                        comment: `${Translation.tr("Recent command")}: ${s.text} (${s.count || 1})`,
                        verb: Translation.tr("Run"),
                        type: Translation.tr("Command"),
                        fontType: LauncherSearchResult.FontType.Monospace,
                        iconName: "terminal",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            Quickshell.execDetached([...root.helperCommand, "run-shell", s.text]);
                        }
                    }));
                    result[result.length - 1].category = "commands";
                }
            }
        }
        const startsWithNumber = /^\d/.test(root.resultQuery);
        const startsWithMathPrefix = root.hasPrefix(root.resultQuery, Config.options.search.prefix.math);
        const startsWithShellCommandPrefix = root.hasPrefix(root.resultQuery, Config.options.search.prefix.shellCommand);
        const startsWithWebSearchPrefix = root.hasPrefix(root.resultQuery, Config.options.search.prefix.webSearch);
        const commandsTabWantsRun = root.tabbedSearchActive
            && root.activeCategory === "commands" && root.resultQuery.trim() !== "";
        const linksTabWantsSearch = root.linksTabActive && trimmedQuery !== "";
        // The Commands and Links tabs first: numeric or math-looking queries
        // still have to offer Run / Web search there, and math is filtered out
        // of those tabs anyway. All-tab behaviour is unchanged.
        if (commandsTabWantsRun) {
            result.push(commandFactory);
        } else if (linksTabWantsSearch) {
            result.push(webSearchFactory);
        } else if (startsWithNumber || startsWithMathPrefix) {
            result.push(mathFactory);
        } else if (startsWithShellCommandPrefix || root.completionActive) {
            result.push(commandFactory);
        } else if (startsWithWebSearchPrefix) {
            result.push(webSearchFactory);
        }

        //////////////// Local media (tabbed path only) //////////////////
        result = result.concat(mediaFactories);
        //////////////// Apps //////////////////
        result = result.concat(appResultFactories);
        ////////////// Settings ////////////////
        result = result.concat(settingsFactories);
        ////////// Launcher actions ////////////
        result = result.concat(launcherActionObjects);

        // Math, shell and web results are added above only when the query
        // actually looks like one (number, =, $ or ?). Adding them for every
        // plain word put a bogus "Math result" into the visible list.

        return result;
    }

    // Only instantiate result objects for the visible slice. computeAllResults
    // returns factories so a large result set does not create hundreds of QML
    // objects that are immediately discarded.
    function buildResults(): list<var> {
        const factories = computeAllResults().slice(0, root.resultsLimit);
        root.resultStats.objectsCreated = factories.length;
        return factories.map(factory => factory());
    }

    property list<var> results: buildResults()

    // The ii global search reads this filtered, capped list. Waffle keeps
    // using `results` above, exactly as before.
    function buildTabResults(): list<var> {
        const factories = computeAllResults({ includeMedia: true });
        const isEmoji = root.emojiTabActive || root.hasPrefix(root.resultQuery, Config.options.search.prefix.emojis);
        const limit = isEmoji ? 240 : root.resultsLimit;
        const selected = LauncherTabs.selectTabResults(
            factories,
            root.activeCategory,
            root.categoryCaps,
            root.effectiveCategories,
            limit
        );
        return selected.map((entry, idx) => {
            if (typeof entry !== "function")
                return entry;
            const object = entry();
            // LauncherSearchResult defaults category to its translated `type`.
            // The factory's stable id does not survive createObject(), so copy
            // it onto the instance the tab strip and results view read.
            if (entry.category)
                object.category = entry.category;
            if (entry.explicitPrefix)
                object.explicitPrefix = true;
            object.key = `${object.category}:${idx}:${object.rawValue || object.id || object.name}`;
            return object;
        });
    }

    property list<var> tabResults: buildTabResults()

    Component {
        id: resultComp
        LauncherSearchResult {}
    }
}
