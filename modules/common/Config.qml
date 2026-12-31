pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions

Singleton {
    id: root
    property string filePath: Directories.shellConfigPath
    property alias options: configOptionsJsonAdapter
    property bool ready: false
    property int readWriteDelay: 250 // milliseconds
    property bool blockWrites: false
    property bool _writingConfig: false
    property bool _reloadingConfig: false

    // customImages — persisted in its own file to avoid JsonObject re-read crashes
    readonly property int maxMultiWidgetCount: 5
    readonly property int maxStickerCount: 10
    property var customImages: []
    property var imageCards: []
    property var stickers: []
    property bool _customImagesLoaded: false
    property bool _imageCardsLoaded: false
    property bool _stickersLoaded: false

    function _migrateLegacyMultiWidgets() {
        if (!root.ready) return;
        const w = root.options?.background?.widgets;
        if (!w) return;
        // Only migrate legacy entries when explicitly enabled (never resurrect disabled widgets just because path is non-empty!).
        if (root._customImagesLoaded && (!Array.isArray(root.customImages) || root.customImages.length === 0)) {
            const ci = w.customImage;
            if (ci && Boolean(ci.enable)) {
                root.customImages = [{
                    enable: true,
                    placementStrategy: ci.placementStrategy ?? "free",
                    x: ci.x ?? 400,
                    y: ci.y ?? 100,
                    z: ci.z ?? 0,
                    path: ci.path ?? "",
                    shape: ci.shape ?? "Cookie4Sided",
                    size: ci.size ?? 200,
                    rotation: 0
                }];
                ci.enable = false;
                ci.path = "";
                _saveCustomImages();
            }
        }
        if (root._imageCardsLoaded && (!Array.isArray(root.imageCards) || root.imageCards.length === 0)) {
            const ic = w.imageCard;
            if (ic && Boolean(ic.enable)) {
                root.imageCards = [{
                    enable: true,
                    placementStrategy: ic.placementStrategy ?? "free",
                    x: ic.x ?? 400,
                    y: ic.y ?? 100,
                    z: ic.z ?? 0,
                    path: ic.path ?? "",
                    sizeMode: ic.sizeMode ?? "1x2"
                }];
                ic.enable = false;
                ic.path = "";
                _saveImageCards();
            }
        }
        if (root._stickersLoaded && (!Array.isArray(root.stickers) || root.stickers.length === 0)) {
            const st = w.sticker;
            if (st && Boolean(st.enable)) {
                root.stickers = [{
                    enable: true,
                    placementStrategy: st.placementStrategy ?? "free",
                    x: st.x ?? 400,
                    y: st.y ?? 100,
                    z: st.z ?? 0,
                    path: st.path ?? "",
                    size: st.size ?? 200,
                    rotation: st.rotation ?? 0,
                    outlineColor: st.outlineColor ?? "#ffffff",
                    outlineWidth: st.outlineWidth ?? 8
                }];
                st.enable = false;
                st.path = "";
                _saveStickers();
            }
        }
    }

    // Force an authoritative reload of config.json + multi-widget sidecars from disk
    // (cancelling any stale pending writeAdapter timer so external preset writes are never clobbered).
    function reloadFromDisk() {
        fileWriteTimer.stop()
        fileReloadTimer.stop()
        _clearConfigWriteFlag.stop()
        _reloadCustomImagesTimer.stop()
        _reloadImageCardsTimer.stop()
        _reloadStickersTimer.stop()
        root._writingConfig = false
        root._reloadingConfig = true
        root._writingCustomImages = false
        root._writingImageCards = false
        root._writingStickers = false
        _customImagesFileView.reload()
        _imageCardsFileView.reload()
        _stickersFileView.reload()
        configFileView.reload()
    }

    property bool _writingCustomImages: false
    property bool _writingImageCards: false
    property bool _writingStickers: false

    function _customImagesPath() {
        return Directories.shellConfig + "/custom-images.json"
    }
    function _saveCustomImages() {
        root._writingCustomImages = true
        _customImagesFileView.setText(JSON.stringify(root.customImages))
        _clearCustomImagesWriteFlag.restart()
    }
    function updateCustomImage(index, props) {
        const current = Array.isArray(root.customImages) ? root.customImages : [];
        root.customImages = current.map((e, i) => i === index ? Object.assign({}, e, props) : e);
        _saveCustomImages();
    }
    function addCustomImage() {
        const current = Array.isArray(root.customImages) ? root.customImages : [];
        if (current.length >= root.maxMultiWidgetCount) return false;
        const offset = current.length * 36;
        root.customImages = [...current, { enable: true, placementStrategy: "free", x: 360 + offset, y: 100 + offset, path: "", shape: "Cookie4Sided", size: 200, rotation: 0 }];
        _saveCustomImages();
        return true;
    }
    function removeLastCustomImage() {
        const current = Array.isArray(root.customImages) ? root.customImages : [];
        if (current.length === 0) return;
        root.removeCustomImage(current.length - 1);
    }
    function removeCustomImage(index) {
        const current = Array.isArray(root.customImages) ? root.customImages : [];
        root.customImages = current.filter((_, i) => i !== index);
        _saveCustomImages();
    }
    function clearCustomImages() {
        root.customImages = [];
        if (root.options?.background?.widgets?.customImage) {
            root.options.background.widgets.customImage.enable = false;
            root.options.background.widgets.customImage.path = "";
        }
        _saveCustomImages();
    }
    function saveCustomImageProps(index, props) {
        const arr = root.customImages;
        if (!Array.isArray(arr) || !arr[index]) return;
        Object.assign(arr[index], props);
        _saveCustomImages();
    }

    function _imageCardsPath() {
        return Directories.shellConfig + "/image-cards.json"
    }
    function _saveImageCards() {
        root._writingImageCards = true
        _imageCardsFileView.setText(JSON.stringify(root.imageCards))
        _clearImageCardsWriteFlag.restart()
    }
    function updateImageCard(index, props) {
        const current = Array.isArray(root.imageCards) ? root.imageCards : [];
        root.imageCards = current.map((e, i) => i === index ? Object.assign({}, e, props) : e);
        _saveImageCards();
    }
    function addImageCard() {
        const current = Array.isArray(root.imageCards) ? root.imageCards : [];
        if (current.length >= root.maxMultiWidgetCount) return false;
        const offset = current.length * 36;
        root.imageCards = [...current, { enable: true, placementStrategy: "free", x: 420 + offset, y: 120 + offset, path: "", sizeMode: "1x2" }];
        _saveImageCards();
        return true;
    }
    function removeLastImageCard() {
        const current = Array.isArray(root.imageCards) ? root.imageCards : [];
        if (current.length === 0) return;
        root.removeImageCard(current.length - 1);
    }
    function removeImageCard(index) {
        const current = Array.isArray(root.imageCards) ? root.imageCards : [];
        root.imageCards = current.filter((_, i) => i !== index);
        _saveImageCards();
    }
    function clearImageCards() {
        root.imageCards = [];
        if (root.options?.background?.widgets?.imageCard) {
            root.options.background.widgets.imageCard.enable = false;
            root.options.background.widgets.imageCard.path = "";
        }
        _saveImageCards();
    }
    function saveImageCardProps(index, props) {
        const arr = root.imageCards;
        if (!Array.isArray(arr) || !arr[index]) return;
        Object.assign(arr[index], props);
        _saveImageCards();
    }

    function _stickersPath() {
        return Directories.shellConfig + "/stickers.json"
    }
    function _saveStickers() {
        root._writingStickers = true
        _stickersFileView.setText(JSON.stringify(root.stickers))
        _clearStickersWriteFlag.restart()
    }
    function updateSticker(index, props) {
        const current = Array.isArray(root.stickers) ? root.stickers : [];
        root.stickers = current.map((e, i) => i === index ? Object.assign({}, e, props) : e);
        _saveStickers();
    }
    function addSticker() {
        const current = Array.isArray(root.stickers) ? root.stickers : [];
        if (current.length >= root.maxStickerCount) return false;
        const offset = current.length * 36;
        root.stickers = [...current, { enable: true, placementStrategy: "free", x: 380 + offset, y: 140 + offset, path: "", size: 200, rotation: 0, outlineColor: "#ffffff", outlineWidth: 8 }];
        _saveStickers();
        return true;
    }
    function addStickerWithPath(imagePath, xPos, yPos, widthPx, heightPx, outlineWidthPx, liveAddr, liveClass, liveCrop, liveKind, liveAccent) {
        const current = Array.isArray(root.stickers) ? root.stickers : [];
        if (current.length >= root.maxStickerCount) return false;
        const w = Math.max(48, Math.min(960, Number(widthPx) || 200));
        const h = Math.max(48, Math.min(960, Number(heightPx) || w));
        const sz = Math.max(w, h);
        const aspect = w / h;
        const ow = outlineWidthPx === undefined ? 0 : Math.max(0, Number(outlineWidthPx) || 0);
        root.stickers = [...current, {
            enable: true,
            placementStrategy: "free",
            x: Number.isFinite(Number(xPos)) ? Number(xPos) : 320,
            y: Number.isFinite(Number(yPos)) ? Number(yPos) : 160,
            path: String(imagePath ?? ""),
            size: sz,
            aspectRatio: aspect,
            rotation: 0,
            outlineColor: "#ffffff",
            outlineWidth: ow,
            liveWindowAddr: String(liveAddr ?? ""),
            liveWindowClass: String(liveClass ?? ""),
            liveCrop: Array.isArray(liveCrop) ? liveCrop : null,
            liveKind: String(liveKind ?? ""),
            liveAccent: String(liveAccent ?? "")
        }];
        _saveStickers();
        return true;
    }
    function removeLastSticker() {
        const current = Array.isArray(root.stickers) ? root.stickers : [];
        if (current.length === 0) return;
        root.removeSticker(current.length - 1);
    }
    function removeSticker(index) {
        const current = Array.isArray(root.stickers) ? root.stickers : [];
        root.stickers = current.filter((_, i) => i !== index);
        _saveStickers();
    }
    function clearStickers() {
        root.stickers = [];
        if (root.options?.background?.widgets?.sticker) {
            root.options.background.widgets.sticker.enable = false;
            root.options.background.widgets.sticker.path = "";
        }
        _saveStickers();
    }
    function saveStickerProps(index, props) {
        const arr = root.stickers;
        if (!Array.isArray(arr) || !arr[index]) return;
        Object.assign(arr[index], props);
        _saveStickers();
    }

    function setNestedValue(nestedKey, value) {
        let keys = nestedKey.split(".");
        let obj = root.options;
        let parents = [obj];

        // Traverse and collect parent objects
        for (let i = 0; i < keys.length - 1; ++i) {
            if (!obj[keys[i]] || typeof obj[keys[i]] !== "object") {
                obj[keys[i]] = {};
            }
            obj = obj[keys[i]];
            parents.push(obj);
        }

        // Convert value to correct type using JSON.parse when safe
        let convertedValue = value;
        if (typeof value === "string") {
            let trimmed = value.trim();
            if (trimmed === "true" || trimmed === "false" || !isNaN(Number(trimmed))) {
                try {
                    convertedValue = JSON.parse(trimmed);
                } catch (e) {
                    convertedValue = value;
                }
            }
        }

        obj[keys[keys.length - 1]] = convertedValue;
    }

    Timer {
        id: _clearConfigWriteFlag
        interval: 600
        repeat: false
        onTriggered: root._writingConfig = false
    }

    Timer {
        id: fileReloadTimer
        interval: 150
        repeat: false
        onTriggered: {
            if (fileWriteTimer.running || root._writingConfig) return
            root._reloadingConfig = true
            configFileView.reload()
        }
    }

    Timer {
        id: fileWriteTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: {
            root._writingConfig = true
            _clearConfigWriteFlag.restart()
            configFileView.writeAdapter()
        }
    }

    FileView {
        id: configFileView
        path: root.filePath
        watchChanges: true
        blockWrites: root.blockWrites
        onFileChanged: {
            if (!fileWriteTimer.running && !root._writingConfig) fileReloadTimer.restart()
        }
        onSaved: {
            // Keep suppressing self-write inotify bounce briefly after disk flush completes
            _clearConfigWriteFlag.restart()
        }
        onAdapterUpdated: {
            if (root._reloadingConfig) return
            fileReloadTimer.stop()
            fileWriteTimer.restart()
        }
        onLoaded: {
            root._reloadingConfig = false
            root.ready = true
            root._migrateLegacyMultiWidgets()
            // Strip removed/ghost toggle types (e.g. findMouse, dropShelf) that have no delegate and eat empty slots.
            const validToggles = new Set(["network", "bluetooth", "idleInhibitor", "remoteMode", "stageManager", "easyEffects", "nightLight", "darkMode", "cloudflareWarp", "gameMode", "screenSnip", "colorPicker", "onScreenKeyboard", "mic", "audio", "notifications", "powerProfile", "musicRecognition", "antiFlashbang", "vpn", "winterSnow", "livingScene", "mouseClickRipple", "badApple", "shimejiCat", "airplaneMode", "touchpad", "kbdBacklight", "dropdownTerm", "tilingLayout", "rainbowBorders", "screensaver", "screenShader"]);
            const curToggles = Array.from(configOptionsJsonAdapter.sidebar.quickToggles.android.toggles ?? []);
            const cleanedToggles = curToggles.filter(t => t && validToggles.has(t.type));
            if (cleanedToggles.length !== curToggles.length) {
                configOptionsJsonAdapter.sidebar.quickToggles.android.toggles = cleanedToggles;
            }
            // Strip removed bar widget IDs (e.g. showDesktop moved to keybinds only) so Bar never loads missing QML.
            const barLayouts = configOptionsJsonAdapter.bar?.layouts;
            if (barLayouts) {
                for (const side of ["leftLayout", "middleLayout", "rightLayout"]) {
                    const arr = Array.from(barLayouts[side] ?? []);
                    const filtered = arr.filter(id => id !== "showDesktop");
                    if (filtered.length !== arr.length) barLayouts[side] = filtered;
                }
            }
            // Clamp Right Sidebar Android quick-toggle columns to [3, 4].
            const cols = configOptionsJsonAdapter.sidebar.quickToggles.android.columns;
            if (cols < 3) configOptionsJsonAdapter.sidebar.quickToggles.android.columns = 3;
            else if (cols > 4) configOptionsJsonAdapter.sidebar.quickToggles.android.columns = 4;
            // Clamp Prayer Times pre-notification lead time to [1, 15] minutes.
            const lead = configOptionsJsonAdapter.prayerTimes.reminderBufferMinutes;
            if (lead < 1) configOptionsJsonAdapter.prayerTimes.reminderBufferMinutes = 1;
            else if (lead > 15) configOptionsJsonAdapter.prayerTimes.reminderBufferMinutes = 15;
        }
        onLoadFailed: error => {
            root._reloadingConfig = false
            if (error == FileViewError.FileNotFound) {
                root._writingConfig = true
                _clearConfigWriteFlag.restart()
                writeAdapter();
            }
        }

        JsonAdapter {
            id: configOptionsJsonAdapter

            property string panelFamily: "ii" // "ii", "waffle"

            property JsonObject policies: JsonObject {
                property int ai: 1 // 0: No | 1: Yes | 2: Local
                property int weeb: 1 // 0: No | 1: Open | 2: Closet
            }

            property JsonObject ai: JsonObject {
                property string systemPrompt: "## Style\n- Use casual tone, don't be formal!\n- Always be brief and to the point, unless asked otherwise\n- Don't repeat the user's question\n- Be approachable: Avoid using overly complicated, domain-specific terms and provide analogies when asked to explain a concept\n\n## Context (ignore when irrelevant)\n- You are a helpful and inspiring sidebar assistant on a {DISTRO} Linux system\n- Desktop environment: {DE}\n- Current date & time: {DATETIME}\n- Focused app: {WINDOWCLASS}\n\n## Presentation\n- Use Markdown features in your response: \n  - **Bold** text to **highlight keywords** in your response\n  - **Split long information into small sections** with h2 headers and a relevant emoji at the start of it (for example `## 🐧 Linux`). Bullet points are preferred over long paragraphs, unless you're offering writing support or instructed otherwise by the user.\n- Asked to compare different options? You should firstly use a table to compare the main aspects, then elaborate or include relevant comments from online forums *after* the table. Make sure to provide a final recommendation for the user's use case!\n- Use LaTeX formatting for mathematical and scientific notations whenever appropriate. Enclose all LaTeX '$$' delimiters. NEVER generate LaTeX code in a latex block unless the user explicitly asks for it. DO NOT use LaTeX for regular documents (resumes, letters, essays, CVs, etc.).\n\nThanks!\n"
                property string tool: "functions" // search, functions, or none
                property string vllmEndpoint: "http://localhost:8000"
                property int ollamaNumCtx: 32768
                property list<var> extraModels: [
                    {
                        "api_format": "openai", // Most of the time you want "openai". Use "gemini" for Google's models
                        "description": "This is a custom model. Edit the config to add more! | Anyway, this is DeepSeek R1 Distill LLaMA 70B",
                        "endpoint": "https://openrouter.ai/api/v1/chat/completions",
                        "homepage": "https://openrouter.ai/deepseek/deepseek-r1-distill-llama-70b:free", // Not mandatory
                        "icon": "spark-symbolic", // Not mandatory
                        "key_get_link": "https://openrouter.ai/settings/keys", // Not mandatory
                        "key_id": "openrouter",
                        "model": "deepseek/deepseek-r1-distill-llama-70b:free",
                        "name": "Custom: DS R1 Dstl. LLaMA 70B",
                        "requires_key": true
                    }
                ]
            }

            property JsonObject appearance: JsonObject {
                property string uiBackground: "themed"
                property bool extraBackgroundTint: true
                property bool accentSplash: true
                property int fakeScreenRounding: 2 // 0: None | 1: Always | 2: When not fullscreen
                property list<string> matugenDisabled: []
                property JsonObject solarTheme: JsonObject {
                    property bool enable: false
                    property string mode: "solar" // "solar" | "fixed"
                    property string lightTime: "07:00"
                    property string darkTime: "19:00"
                }
                property JsonObject icons: JsonObject {
                    property string theme: "Tela"
                    property bool followScheme: true
                    property bool dynamicColor: true
                    property bool preventBreezeOverride: true
                    property int keepGenerated: 6
                    property string lightVariant: "" // Optional explicit override, empty = auto
                    property string darkVariant: ""
                }
                property JsonObject fonts: JsonObject {
                    property string main: "Google Sans Flex"
                    property string numbers: "Google Sans Flex"
                    property string title: "Google Sans Flex"
                    property string iconNerd: "JetBrains Mono NF"
                    property string monospace: "JetBrains Mono NF"
                    property string reading: "Readex Pro"
                    property string expressive: "Space Grotesk"
                }
                property JsonObject transparency: JsonObject {
                    property bool enable: false
                    property bool automatic: true
                    property real backgroundTransparency: 0.11
                    property real contentTransparency: 0.57
                }
                property JsonObject wallpaperTheming: JsonObject {
                    property bool enableAppsAndShell: true
                    property bool enableQtApps: true
                    property bool lockKonsoleColors: true
                    property bool enableTerminal: true
                    property JsonObject terminalGenerationProps: JsonObject {
                        property real harmony: 0.6
                        property real harmonizeThreshold: 100
                        property real termFgBoost: 0.35
                        property bool forceDarkMode: false
                    }
                }
                property JsonObject palette: JsonObject {
                    property string type: "auto" // Allowed: auto, scheme-content, scheme-expressive, scheme-fidelity, scheme-fruit-salad, scheme-monochrome, scheme-neutral, scheme-rainbow, scheme-tonal-spot
                    property string accentColor: ""
                    property string namedScheme: "" // "" = from wallpaper. Allowed: any file name in scripts/colors/schemes (gruvbox)
                    property string namedSchemePrimary: ""
                    property string namedSchemeSecondary: ""
                }
            }

            property JsonObject audio: JsonObject {
                // Values in %
                property JsonObject protection: JsonObject {
                    // Prevent sudden bangs
                    property bool enable: false
                    property real maxAllowedIncrease: 10
                    property real maxAllowed: 99
                }
            }

            property JsonObject profile: JsonObject {
                property string avatarPath: ""
                property string avatarPicture: ""
                property string descriptionText: "::distro::"
                property string displayName: ""
                property bool onlinePresets: false
                property bool uploadGuideSeen: false

            }

            property JsonObject hyprland: JsonObject {
                property JsonObject animations: JsonObject {
                    property string animation: "normal"
                    property bool enable: true
                }
                property JsonObject autostartApps: JsonObject {
                    property bool enable: false
                    property list<var> apps: []
                }
                property JsonObject decoration: JsonObject {
                    property int rounding: 22
                    property real activeOpacity: 1.0
                    property real inactiveOpacity: 0.9
                    property JsonObject blur: JsonObject {
                        property bool enabled: true
                        property int size: 1
                        property int passes: 3
                    }
                    property JsonObject shadow: JsonObject {
                        property bool enabled: true
                        property int range: 4
                    }
                }
                property JsonObject general: JsonObject {
                    property int borderSize: 1
                    property int gapsIn: 2
                    property int gapsOut: 5
                    property string layout: "dwindle"
                    // Window border colors. Disabled by default so the colors
                    // generated by matugen in hyprland/colors.lua keep applying.
                    property JsonObject borderColor: JsonObject {
                        property bool enable: false
                        // Palette roles, resolved by Appearance.getColorFromName()
                        property string activeRole: "layer0Border"
                        property string inactiveRole: "layer0Border"
                        property real activeOpacity: 0.47
                        property real inactiveOpacity: 0.2
                    }
                }
                property JsonObject idle: JsonObject {
                    property int lock: 300
                    property int screenOff: 600
                    property int suspend: 10800
                }
                property JsonObject input: JsonObject {
                    property string kbLayout: "us"
                    property bool numlock: true
                    property int repeatDelay: 250
                    property int repeatRate: 35
                    property int followMouse: 1
                    property JsonObject touchpad: JsonObject {
                        property bool naturalScroll: false
                        property bool disableWhileTyping: true
                        property bool clickfingerBehavior: false
                        property real scrollFactor: 0.7
                    }
                }
                property JsonObject misc: JsonObject {
                    property bool focusOnActivate: false
                }
            }

            property JsonObject apps: JsonObject {
                property string bluetooth: "kcmshell6 kcm_bluetooth"
                property string changePassword: "kitty -1 --hold=yes fish -i -c 'passwd'"
                property string network: "kcmshell6 kcm_networkmanagement"
                property string manageUser: "kcmshell6 kcm_users"
                property string networkEthernet: "kcmshell6 kcm_networkmanagement"
                property string taskManager: "plasma-systemmonitor --page-name Processes"
                property string terminal: "kitty -1" // This is only for shell actions
                property string update: "kitty -1 --hold=yes fish -i -c 'pkexec pacman -Syu'"
                property string volumeMixer: `~/.config/hypr/hyprland/scripts/launch_first_available.sh "pavucontrol-qt" "pavucontrol"`
            }

            property JsonObject settings: JsonObject {
                property string style: "default" // default - minimal - dashboard
                property real borderSize: 1
                property real animationSpeed: 1
                property string borderColor: "layer0Border"
                property list<string> collapsedSections: []
            }

            property JsonObject background: JsonObject {
                property string lockWall: ""
                property string originalWallpaperPath: ""
                property string livingScene: "" // "" | "garyu" | "nagisa" | "yoake" | "susuki"
                property JsonObject slideshow: JsonObject {
                    property bool enable: false
                    property int intervalMinutes: 15
                    property string folder: ""
                    property bool shuffle: true
                    property bool pauseOnFullscreen: true
                    property bool pauseOnBattery: false
                }
                property bool widgetsLocked: false
                property JsonObject collage: JsonObject {
                    property bool enable: false
                    property int gap: 30
                    property int margin: 30
                    property int radius: 30
                    property int primaryId: 1
                    property int nextId: 2
                    property string tree: "{\"t\":\"leaf\",\"id\":1,\"img\":\"\"}"
                }
                property bool showGrid: true
                property bool showBlur: false
                property real blurRadius: 32
                property string splitRatio: "100" // 25 50 100
                property string splitSide: "left"
                property bool showSnapLines: true
                property JsonObject widgets: JsonObject {
                    property bool blurWidgets: false
                    property real blurRadius: 32
                    property JsonObject glass: JsonObject {
                        property bool enable: false
                        property string tint: "transparent"
                        property real tintStrength: 0.3
                        property real rimWidth: 16
                        property real pull: 26
                        property real split: 0.06
                        property real haze: 3
                        property real vividness: 1.3
                        property real sheen: 0.55
                    }
                    property bool shadow: true
                    property list<string> menuHidden: []
                    property JsonObject clock: JsonObject {
                        property bool enable: true
                        property bool blur: false
                        property bool tintBlur: true
                        property bool blurWhenLocked: true
                        property bool showOnlyWhenLocked: false
                        property string placementStrategy: "leastBusy" // "free", "leastBusy", "mostBusy"
                        property real x: 100
                        property real y: 100
                        property real z: 0
                        property string style: "cookie"        // Options: "cookie", "digital", "daily", "pixel"
                        property string color: ""
                        property string styleLocked: "cookie"  // Options: "cookie", "digital", "daily", "pixel"
                        property JsonObject cookie: JsonObject {
                            property bool aiStyling: false
                            property int sides: 14
                            property string dialNumberStyle: "full"   // Options: "dots" , "numbers", "full" , "none"
                            property string hourHandStyle: "fill"     // Options: "classic", "fill", "hollow", "hide"
                            property string minuteHandStyle: "medium" // Options "classic", "thin", "medium", "bold", "hide"
                            property string secondHandStyle: "dot"    // Options: "dot", "line", "classic", "hide"
                            property string dateStyle: "bubble"       // Options: "border", "rect", "bubble" , "hide"
                            property bool timeIndicators: true
                            property bool hourMarks: false
                            property bool dateInClock: true
                            property bool constantlyRotate: false
                            property bool useSineCookie: false
                        }
                        property JsonObject digital: JsonObject {
                            property bool adaptiveAlignment: true
                            property bool showDate: true
                            property bool animateChange: true
                            property bool vertical: false
                            property JsonObject font: JsonObject {
                                property string family: "Google Sans Flex"
                                property real weight: 350
                                property real width: 100
                                property real size: 90
                                property real roundness: 0
                            }
                        }
                        property JsonObject daily: JsonObject {
                            property string variant: "badge" // Options: "badge", "morning", "script", "bold"
                        }
                        property JsonObject pixel: JsonObject {
                            property string orientation: "vertical"
                        }
                        property JsonObject quote: JsonObject {
                            property bool enable: false
                            property string text: ""
                            property bool followClock: false
                        }
                    }
                    property JsonObject weather: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "1x3"
                        property bool expanded: false
                    }

                    property JsonObject calendar: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "2x2"
                    }
                    property JsonObject worldClock: JsonObject {
                        property bool enable: false
                        property list<string> timezones: ["Australia/Sydney", "Asia/Tokyo", "Europe/London", "America/New_York"]
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "2x2"
                        property bool vertical: false
                        property int clockCount: 4 
                    }

                    property JsonObject notes: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }

                    property JsonObject todo: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }

                    property JsonObject userCard: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "1x2" 
                    }

                    property JsonObject images: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }

                    property JsonObject github: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 120
                        property real y: 120
                        property real z: 0
                        property string sizeMode: "2x2"
                    }

                    property JsonObject visualizer: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 0
                        property real y: 0
                        property real z: -1000
                        property string style: "bars" // "bars", "mirror", "aurora", "ring", "dots", "blurred"
                        property string colorSource: "theme" // "theme", "cover"
                        property real sensitivity: 1
                        property int height: 260 // mirror, aurora, dots and blurred
                        property int ringSize: 380
                        property bool autoHide: false
                    }

                    property JsonObject customImage: JsonObject {
                        property bool enable: false
                        property bool blur: true
                        property bool tintBlur: true
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property string shape: "Cookie4Sided"
                        property real size: 200
                    }

                    property JsonObject imageCard: JsonObject {
                        property bool enable: false
                        property bool blur: true
                        property bool tintBlur: true
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property string sizeMode: "1x2"
                    }

                    property JsonObject sticker: JsonObject {
                        property bool enable: false
                        property bool blur: true
                        property bool tintBlur: true
                        property list<var> items: [] // if someone sees this and wants to add more stickers, make a PR too lazy 
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property real size: 200
                        property real rotation: 0
                        property string outlineColor: "#ffffff" //dont work =(
                        property real outlineWidth: 8
                    }

                    property JsonObject resources: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property bool vertical: false
                    }

                    property JsonObject timers: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property bool vertical: false
                    }

                    property JsonObject media: JsonObject {
                        property bool enable: false
                        property bool showControls: true
                        property bool showLyrics: false
                        property bool showTitles: true
                        property string backgroundShape: "Cookie4Sided"
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 800
                        property real y: 500
                        property real z: 0
                        property string sizeMode: "1x3" 
                    }

                    property JsonObject customText: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 300
                        property real z: 0
                        property string content: "Hello world"
                        property string fontFamily: "Caveat"
                        property int fontSize: 72
                        property string color: "" // "" = automatic, otherwise an Appearance color name
                        property string alignment: "center" // "left", "center", "right"
                        property bool shadow: true
                    }

                    property JsonObject stocks: JsonObject {
                        property bool enable: true
                        property string placementStrategy: "free"
                        property real x: 420
                        property real y: 120
                        property real z: 0
                        property string sizeMode: "2x2"
                        property string symbol: "NVDA"
                        property list<string> selectedSymbols: []
                        property string range: "1D"
                        property list<string> watchlist: ["NVDA", "AAPL", "MSFT", "TSLA", "GOOGL", "BTC-USD"]
                    }

                    property JsonObject news: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 420
                        property real y: 390
                        property real z: 0
                        property string sizeMode: "2x2"
                        property bool expanded: false
                    }

                    property JsonObject devices: JsonObject {
                        property bool enable: false
                        property string sizeMode: "2x2"
                        property string placementStrategy: "free"
                        property real x: 800
                        property real y: 100
                        property real z: 0
                    }

                    property JsonObject screentime: JsonObject {
                        property bool enable: false
                        property string sizeMode: "2x2"
                        property string placementStrategy: "free"
                        property real x: 200
                        property real y: 200
                        property real z: 0
                    }

                    property JsonObject lyrics: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 700
                        property real z: 0
                        property string style: "line" // "line", "karaoke"
                        property string fontFamily: "" // "" = the theme's title font
                        property int fontSize: 48
                        property string color: "" // "" = automatic, otherwise an Appearance color name
                        property string alignment: "center" // "left", "center", "right"
                        property bool shadow: true
                        property bool hideWhenPaused: true
                        property bool romanize: true
                    }

                    property JsonObject anitrack: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 100
                        property real y: 120
                        property real z: 0
                        property real width: 340
                        property real height: 360
                    }
                }
                property JsonObject liveWallpaper: JsonObject {
                    property bool pauseOnBattery: false // Pause as soon as the charger is out
                    property real pauseBelowPercent: 0 // Or only under this charge, 0 to ignore
                }
                property list<string> screenList: [] 
                property string wallpaperPath: ""
                property bool centeredWallpaper: false
                property string centeredWallpaperShape: "Cookie7Sided"
                property bool centeredWallpaperShapeCycle: true
                property int centeredWallpaperSize: 400
                property string centeredWallpaperColor: "primaryContainer"
                property bool centeredWallpaperOnlyWhenLocked: false
                property string centeredWallpaperImage: ""
                property string wallpaperAnimation: "magic"
                property bool enableWallpaperPreview: false
                property string thumbnailPath: ""
                property bool hideWhenFullscreen: true
                property JsonObject parallax: JsonObject {
                    property bool vertical: false
                    property bool autoVertical: false
                    property bool enableWorkspace: true
                    property real workspaceZoom: 1.0 // Relative to wallpaper size
                    property bool enableSidebar: true
                    property real widgetsFactor: 1.2
                }
                property JsonObject desktopIcons: JsonObject {
                    property bool enable: false
                    property int iconSize: 48
                    property bool showHidden: false
                }
            }

            property JsonObject bar: JsonObject {
                property JsonObject autoHide: JsonObject {
                    property bool enable: false
                    property int hoverRegionWidth: 2
                    property bool pushWindows: false
                    property JsonObject showWhenPressingSuper: JsonObject {
                        property bool enable: true
                        property int delay: 140
                    }
                }
                property bool showFrame: false
                property real frameThickness: 4
                property string frameColor: "black"
                property bool followFrameColor: false
                property bool centerOnlyReserveFrame: false
                property bool bottom: false // Instead of top
                property int cornerStyle: 0 // 0: Hug | 1: Float | 2: Plain rectangle | 3: M3 | 4: M3 Hug | 5: Panel | 6: Split Hug
                property string groupColor: "layer1"
                property bool floatStyleShadow: true // Show shadow behind bar when cornerStyle == 1 (Float)
                property string borderless: "pills"
                property list<var> widgetStyles: []
                property string topLeftIcon: "spark" // Options: "distro" or any icon name in ~/.config/quickshell/ii/assets/icons
                property bool showBackground: true
                property bool verbose: true
                property bool vertical: false
                property JsonObject resources: JsonObject {
                    property string style: "filled"
                    property bool showValue: false
                    property bool alwaysShowSwap: false
                    property bool alwaysShowZram: false
                    property bool alwaysShowCpu: true
                    property bool alwaysShowCpuTemp: false
                    property bool alwaysShowGpu: false
                    property bool alwaysShowDisk: false
                    property bool alwaysShowRam: true
                    property int memoryWarningThreshold: 95
                    property int swapWarningThreshold: 85
                    property int zramWarningThreshold: 85
                    property int cpuWarningThreshold: 90
                    property int gpuWarningThreshold: 90
                }

                property JsonObject aiUsage: JsonObject {
                    property bool claudeEnabled: true
                    property bool codexEnabled: true
                    property int tokenLimit: 1000000
                    property int updateInterval: 60
                }

                property JsonObject stockTicker: JsonObject {
                    property bool showIcon: true
                    property bool showTicker: true
                    property bool showChangePercent: true
                    property bool scrollToSwitch: true
                    property bool compactSymbols: true
                }
                property JsonObject github: JsonObject {
                    property string username: ""
                }
                property JsonObject greeter: JsonObject {
                    property string customText: ""
                }

                property JsonObject newsTicker: JsonObject {
                    property bool enable: true
                    property bool showCategory: true
                    property bool showTickerBadge: true
                    property bool rotateHeadlines: true
                    property int rotateInterval: 10
                    property int maxWidth: 320
                }

                property JsonObject dynamicIsland: JsonObject {
                    property string visualizerStyle: "dots" // "dots", "wave", "none"
                    property bool showMediaControls: false
                    property string leftWidget: "none"
                    property string rightWidget: "none"
                    property list<string> leftWidgets: []
                    property list<string> rightWidgets: []
                }
                property JsonObject divider: JsonObject {
                    property string style: "rect" // rect - dot - space
                    property int spacing: 20
                }

                property JsonObject layouts: JsonObject {
                    property list<string> leftLayout: ["launcherButton", "workspaces", "activeWindow"]
                    property list<string> middleLayout: ["clockWidget"]
                    property list<string> rightLayout: ["sysTray", "utilButtons", "systemIcons", "powerButton"]
                }
                
                property list<string> screenList: [] // List of names, like "eDP-1", find out with 'hyprctl monitors' command
                property JsonObject battery: JsonObject {
                    property string style: "bar"
                    property bool showPercentage: true
                    property bool showCharging: true
                }
                property JsonObject utilButtons: JsonObject {
                    property bool showScreenSnip: true
                    property bool showColorPicker: true
                    property bool showMicToggle: false
                    property bool showKeyboardToggle: false
                    property bool showWallpaperToggle: true
                    property bool showDarkModeToggle: false
                    property bool showPerformanceProfileToggle: false
                    property bool showScreenRecord: false       
                    property bool isRecording: false
                }

                property JsonObject workspaces: JsonObject {
                    property bool monochromeIcons: true
                    property int shown: 10
                    property bool showAppIcons: false
                    property string indicatorStyle: "dot" // "dot" or "icon"
                    property string style: "default" // "default", "gnome", "dots", "ticks"
                    property bool alwaysShowNumbers: true
                    property int showNumberDelay: 300 // milliseconds
                    property list<string> numberMap: ["1", "2"] // Characters to show instead of numbers on workspace indicator
                    property bool useNerdFont: false
                }
                property JsonObject weather: JsonObject {
                    property bool enable: false
                    property bool enableGPS: true // gps based location
                    property string city: "" // When 'enableGPS' is false
                    property bool useUSCS: false // Instead of metric (SI) units
                    property int fetchInterval: 10 // minutes
                }
                property JsonObject indicators: JsonObject {
                    property JsonObject notifications: JsonObject {
                        property bool showUnreadCount: false
                    }
                }
                property JsonObject tooltips: JsonObject {
                    property bool enable: true
                    property bool clickToShow: false
                    property string style: "default"
                }
                property JsonObject media: JsonObject {
                    property string preferredPlayer: ""
                    property bool alwaysVisible: false
                    property bool hideWhenPlayerFocused: false
                    property bool onlyTitle: false
                    property int maxWidth: 280
                    property int minWidth: 100
                    property bool showLyrics: false
                }
            }

            property JsonObject battery: JsonObject {
                property int low: 20
                property int critical: 5
                property int full: 101
                property bool automaticSuspend: true
                property int suspend: 3
                property int peripheralLow: 20
                property int peripheralCritical: 5
                property bool peripheralNotify: true
                property bool autoPowerSaverOnLow: false
                property bool autoPowerSaverOnBattery: false
            }

            property JsonObject calendar: JsonObject {
                property string locale: "en-GB"
            }

            property JsonObject cheatsheet: JsonObject {
                property string superKey: ""
                property bool useMacSymbol: false
                property bool splitButtons: false
                property bool useMouseSymbol: false
                property bool useFnSymbol: false
                property JsonObject fontSize: JsonObject {
                    property int key: 0 // 0 = auto
                    property int comment: 0 // 0 = auto
                }
            }

            property JsonObject conflictKiller: JsonObject {
                property bool autoKillNotificationDaemons: false
                property bool autoKillTrays: false
            }

            property JsonObject crosshair: JsonObject {
                // Valorant crosshair format. Use https://www.vcrdb.net/builder
                property string code: "0;P;d;1;0l;10;0o;2;1b;0"
            }

            property JsonObject dock: JsonObject {
                property bool enable: false
                property bool showBackground: true
                property string style: "float" // float | hug
                property string position: "bottom" // bottom | left | right
                property bool showBorder: true
                property real borderWidth: 1
                property string borderColor: "layer0Border"
                property string backgroundColor: "layer0"
                property real radius: 23
                property bool followFrameColor: false
                property bool showPreviews: true
                property bool showTooltips: true // App name on hover; shown in the preview header when previews open
                property bool scrollToCycleWindows: false // Scroll on an app icon to focus its next/previous window
                property real iconSize: 33
                property real iconSpacing: 0
                property bool showPinButton: true
                property bool showAppsButton: true
                property bool showMedia: true
                property bool monochromeIcons: true
                property bool iconGlow: true
                property real height: 60
                property real magnification: 1.2
                property bool magnify: false
                property real hoverRegionHeight: 2
                property bool pinnedOnStartup: false
                property bool hoverToReveal: true // When false, only reveals on empty workspace
                property list<string> pinnedApps: [ // IDs of pinned entries
                    "org.kde.dolphin", "kitty",]
                property list<string> ignoredAppRegexes: []
            }

            property JsonObject interactions: JsonObject {
                property int valueScrollStep: 5
                property JsonObject scrolling: JsonObject {
                    property bool fasterTouchpadScroll: true // Apply shared touchpad sensitivity to scrollable views

                    // Both values multiply direct pixel movement and the angle fallback.
                    property real touchpadSensitivity: 3.5
                    property real touchpadScrollFactor: 1.0
                    // Legacy factors > 10 are divided by 450 to preserve relative
                    // preferences and per-list ratios, not the old absolute speed.

                    // Legacy fling/bounce options retained for config compatibility;
                    // direct touchpad tracking no longer adds inertia after release.
                    property real flingFriction: 0.002
                    property real flingStopThreshold: 0.01
                    property real bounceDamping: 0.3

                    // Legacy mouse options retained for config compatibility only.
                    // Native Qt scrolling does not use these or per-list boosts.
                    property int wheelScrollAmount: 100
                    property int wheelDurationMin: 200
                    property int wheelDurationMax: 400
                    property int mouseScrollDeltaThreshold: 120
                    property real mouseScrollFactor: 1.0
                }
                property JsonObject deadPixelWorkaround: JsonObject { // Hyprland leaves out 1 pixel on the right for interactions
                    property bool enable: false
                }
            }

            property JsonObject language: JsonObject {
                property string ui: "auto" // UI language. "auto" for system locale, or specific language code like "zh_CN", "en_US"
                property JsonObject translator: JsonObject {
                    property string engine: "auto" // Run `trans -list-engines` for available engines. auto should use google
                    property string targetLanguage: "auto" // Run `trans -list-all` for available languages
                    property string sourceLanguage: "auto"
                }
            }

            property JsonObject launcher: JsonObject {
                property list<string> pinnedApps: [ "org.kde.dolphin", "kitty", "cmake-gui"]
            }

            property JsonObject light: JsonObject {
                property JsonObject night: JsonObject {
                    property bool automatic: true
                    property string from: "19:00" // Format: "HH:mm", 24-hour time
                    property string to: "06:30"   // Format: "HH:mm", 24-hour time
                    property int colorTemperature: 5000
                }
                property JsonObject antiFlashbang: JsonObject {
                    property bool enable: false
                }
            }

            property JsonObject lock: JsonObject {
                property bool useHyprlock: false
                property bool launchOnStartup: false
                property bool showWidgets: false
                property bool showFetchCard: true
                property bool showDinoGame: false
                property list<string> hiddenWidgets: ["screentime"]
                property bool showMedia: true
                property bool showToolbars: true
                property JsonObject blur: JsonObject {
                    property bool enable: true
                    property real radius: 100
                    property real extraZoom: 1.1
                    property int size: 20
                }
                property bool centerClock: true
                property bool showLockedText: true
                property JsonObject security: JsonObject {
                    property bool unlockKeyring: true
                    property bool requirePasswordToPower: false
                }
                property bool materialShapeChars: true
            }

            property JsonObject media: JsonObject {
                // Attempt to remove dupes (the aggregator playerctl one and browsers' native ones when there's plasma browser integration)
                property bool filterDuplicatePlayers: true
                property JsonObject bongoCat: JsonObject {
                    property bool enable: true
                    property string gifPath: ""
                    property int speedDivisor: 120
                }
                property JsonObject radialCover: JsonObject {
                    property bool enable: false
                }
            }

            property JsonObject session: JsonObject {
                property JsonObject mascot: JsonObject {
                    property bool enable: true
                    property string gifPath: ""
                    property real speed: 1.0
                }
            }

            property JsonObject badApple: JsonObject {
                property string videoPath: ""
                property real opacity: 0.96
                property bool tintWithTheme: true
                property bool desktopLayerOnly: true
                property bool audio: true
            }

            property JsonObject shimejiCat: JsonObject {
                property int petCount: 1
                property bool aboveWindows: true
            }

            property JsonObject keyboard: JsonObject {
                property bool perWindowLayout: false
                property bool resetNewWindowLayout: false
            }

            property JsonObject dropdownTerminal: JsonObject {
                property string command: ""
            }

            property JsonObject radio: JsonObject {
                property int volume: 65
                property list<var> customStations: []
            }

            property JsonObject rainbowBorders: JsonObject {
                property int speed: 120
            }

            property JsonObject screensaver: JsonObject {
                property string style: "matrix" // matrix | asciiClock | starfield | bouncing
                property int idleMinutes: 0
                property string bannerText: "QSCROW"
            }

            property JsonObject fontSwitcher: JsonObject {
                property bool syncKitty: true
            }

            property JsonObject screenShader: JsonObject {
                property string active: "off"
            }

            property JsonObject safeClose: JsonObject {
                property bool enable: false
                property list<string> protectedApps: ["steam", "vesktop", "discord"]
            }

            property JsonObject winter: JsonObject {
                property string style: "snow" // snow | sakura | bubbles | fireflies | leaves
            }

            property JsonObject stageManager: JsonObject {
                property bool enable: false
                property string edge: "left" // left | right
            }

            property JsonObject toasts: JsonObject {
                property bool enable: true
                property string fullscreenPolicy: "important" // all | important | none
                property int maxVisible: 3
            }

            property JsonObject idle: JsonObject {
                property bool inhibitWhenAudio: true
                property bool inhibitWhenCharging: false
                property int lockTimeoutSeconds: 0
                property int dpmsTimeoutSeconds: 0
            }

            property JsonObject networking: JsonObject {
                property string userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
            }

            property JsonObject notifications: JsonObject {
                property int timeout: 3500
                property string position: "top_right"
                property string style: "standard" // "standard" | "bubble"
                property JsonObject sound: JsonObject {
                    property bool enable: false
                    property string file: "Drip.wav"
                    property real volume: 0.65
                    property list<string> mutedApps: []
                }
            }

            property JsonObject gameMode: JsonObject {
                property bool autoEnable: false
                property list<string> targetApps: ["steam_app_", "gamescope", "lutris", "minecraft"]
            }

            property JsonObject bluetooth: JsonObject {
                property bool autoReconnect: true
                property list<string> autoReconnectDevices: []
            }

            property JsonObject osd: JsonObject {
                property int timeout: 1000
                property bool hardwareToasts: true
            }

            property JsonObject osk: JsonObject {
                property string layout: "qwerty_full"
                property bool pinnedOnStartup: false
            }

            property JsonObject overlay: JsonObject {
                property JsonObject perfMonitor: JsonObject {
                    property bool gamesAutoWired: false
                    property bool autoPin: false
                    property string style: "bars" // bars | graph | text
                    property string palette: "accent" // accent | container | mono
                    property bool fpsOnly: false
                    property string title: ""
                    property string footerText: ""
                    property string cpuName: ""
                    property string gpuName: ""
                    property string gpuDevice: "auto"
                    property bool uppercase: true
                    property bool showIcons: false
                    property real scale: 0.95
                    property int width: 232
                    property real backgroundOpacity: 0.55
                    property bool blur: false
                    property string anchor: "none"
                    property int snapMargin: 16
                    property int updateInterval: 1000
                    property int statsWindow: 30
                    property int fpsTarget: 60
                    property bool colorCodeFps: true
                    property int hotTemp: 85
                    property bool showFps: true
                    property bool showFpsAverage: true
                    property bool showFpsLow1: true
                    property bool showFpsLow01: false
                    property bool showFrametime: true
                    property bool showFrametimeGraph: true
                    property bool showCpu: true
                    property bool showCpuUsage: true
                    property bool showCpuTemp: true
                    property bool showCpuClock: true
                    property bool showCpuPower: true
                    property bool showRam: true
                    property bool showSwap: false
                    property bool showGpu: true
                    property bool showGpuUsage: true
                    property bool showGpuTemp: true
                    property bool showGpuClock: true
                    property bool showGpuMemClock: false
                    property bool showGpuPower: true
                    property bool showGpuFan: false
                    property bool showVram: true
                    property bool showBattery: true
                    property bool showBatteryEnergy: true
                    property bool showBatteryPower: false
                    property bool showBatteryTime: false
                    property bool showDetails: true
                    property bool showProcess: true
                    property bool showResolution: true
                    property bool showDriver: true
                    property bool showSessionTime: true
                    property bool showClock: false
                    property bool showStutter: true
                    property bool showFpsCap: true
                    property bool showPowerProfile: true
                    property bool showGameMode: true
                    property bool showNetwork: false
                    property bool showNetJitter: false
                    property bool showNetLoss: false
                    property bool showNetDown: true
                    property bool showNetUp: true
                    property string pingTarget: ""
                    property bool monoNumbers: true
                    property int mangohudLogInterval: 100
                    property bool mangohudHideHud: true
                }
                property bool openingZoomAnimation: true
                property bool darkenScreen: true
                property bool mouseClickRipple: false
                property string mouseClickRipplePrimaryColor: "#A6BFFF00"
                property string mouseClickRippleSecondaryColor: "#A600BFFF"
                property string mouseClickRippleFinger3Color: "#A6FFD600"
                property string mouseClickRippleFinger4Color: "#A6FF6BD5"
                property string mouseClickRippleFinger5Color: "#A6B388FF"
                property real clickthroughOpacity: 0.8
                property JsonObject floatingImage: JsonObject {
                    property string imageSource: "https://media.tenor.com/H5U5bJzj3oAAAAAi/kukuru.gif"
                    property real scale: 0.5
                }
                property JsonObject liveCaptions: JsonObject {
                    property string source: "desktop" // "desktop" or "mic"
                    property int fontSize: 18
                    property bool uppercase: false
                    property bool filterProfanity: false
                    property bool showHistory: false
                    property bool forceLiveCaptions: false
                    property bool enableShazamFallback: false
                    property string modelPath: ""
                }
            }

            property JsonObject overview: JsonObject {
                property bool enable: true
                property string style: "default"
                property real scale: 0.18 // Relative to screen size
                property real rows: 2
                property real columns: 5
                property bool orderRightLeft: false
                property bool orderBottomUp: false
                property bool centerIcons: true
            }

            property JsonObject prayerTimes: JsonObject {
                property bool enable: true
                property bool enableAlerts: true
                property int reminderBufferMinutes: 5
                property bool use12HourFormat: true
                property string customSoundPath: ""
                property int methodId: -1 // -1 = auto by country
                property int school: 0 // 0 = Standard (Shafi/Maliki/Hanbali), 1 = Hanafi
                property string countryOverride: "" // ISO-2 code or "" for auto
                property int tuneFajr: 0
                property int tuneSunrise: 0
                property int tuneDhuhr: 0
                property int tuneAsr: 0
                property int tuneMaghrib: 0
                property int tuneIsha: 0
            }

            property JsonObject windowSwitcher: JsonObject {
                property bool enable: true
                property int cardWidth: 400 // Width of the focused card in px
                property string scope: "all" // workspace, monitor, all
                property bool fallback: true
                property string viewMode: "list" // list, grid
                property int gridColumns: 0
                property string workspaceScope: "monitor" // monitor, all
                property int workspacesPerMonitor: 10
                property int commitTimeoutMs: 400
                property list<string> pinnedApps: []
                property bool quickTogglePreview: false
            }

            property JsonObject overviewWindows: JsonObject {
                property bool enable: true
            }

            property JsonObject accentPicker: JsonObject {
                property bool enable: false
            }

            property JsonObject regionSelector: JsonObject {
                property JsonObject targetRegions: JsonObject {
                    property bool windows: true
                    property bool layers: false
                    property bool content: true
                    property bool showLabel: false
                    property real opacity: 0.3
                    property real contentRegionOpacity: 0.8
                    property int selectionPadding: 5
                }
                property JsonObject rect: JsonObject {
                    property bool showAimLines: true
                }
                property JsonObject circle: JsonObject {
                    property int strokeWidth: 6
                    property int padding: 10
                }
                property JsonObject annotation: JsonObject {
                    // native: in-shell annotation editor; satty / swappy: external apps
                    property string backend: "native"
                    property bool useSatty: false // legacy; backend wins when explicitly set
                }
            }

            property JsonObject screenshotEditor: JsonObject {
                property string defaultTool: "pen"
                property int brushSize: 4
                property int maxHistory: 200
                property int recentColorLimit: 8
            }

            property JsonObject resources: JsonObject {
                property int updateInterval: 3000
                property int historyLength: 60
            }

            property JsonObject tray: JsonObject {
                property bool monochromeIcons: true
                property bool showItemId: false
                property bool invertPinnedItems: true // Makes the below a whitelist for the tray and blacklist for the pinned area
                property list<var> pinnedItems: [ "Fcitx" ]
                property bool filterPassive: true
            }

            property JsonObject musicRecognition: JsonObject {
                property int timeout: 16
                property int interval: 4
            }

            property JsonObject advancedPaste: JsonObject {
                property bool showAi: true
                property string defaultTransform: "plain"
                property string aiPrompt: "Rewrite this text clearly and concisely."
                property string pasteCommand: "ydotool key -d 1 29:1 47:1 47:0 29:0"
                property real pasteDelay: 0.08
                property bool ocrOpensPopup: false
                property string ocrLanguages: "auto"
                property bool colorPickerOpensPopup: false
            }

            property JsonObject search: JsonObject {
                property bool enableCompletions: true
                property int nonAppResultDelay: 30 // This prevents lagging when typing
                property string engineBaseUrl: "https://www.google.com/search?q="
                property list<string> excludedSites: ["quora.com", "facebook.com"]
                property list<var> clipboardPins: []
                property bool clipboardPreviewPopup: true
                property bool clipboardPrivacyGuard: true
                property list<string> clipboardNeverKeptApps: ["keepassxc", "bitwarden", "1password", "keepass", "enpass"]
                property bool sloppy: false // Uses levenshtein distance based scoring instead of fuzzy sort. Very weird.
                property JsonObject prefix: JsonObject {
                    property bool showDefaultActionsWithoutPrefix: true
                    property string action: "/"
                    property string app: ">"
                    property string clipboard: ";"
                    property string emojis: ":"
                    property string keybinds: "<"
                    property string symbols: "."
                    property string math: "="
                    property string shellCommand: "$"
                    property string webSearch: "?"
                }
                property JsonObject openWith: JsonObject {
                    property string folders: ""
                    property string files: ""
                    property string images: ""
                    property string video: ""
                    property string audio: ""
                }
                property JsonObject imageSearch: JsonObject {
                    property string imageSearchEngineBaseUrl: "https://lens.google.com/uploadbyurl?url="
                    property string openCommand: ""
                    property bool useCircleSelection: false
                }
                property JsonObject tabs: JsonObject {
                    property string defaultCategory: "all"
                    property list<string> enabledCategories: ["apps", "links", "commands", "settings", "emojis", "clipboard", "media"]
                    property bool linksInAll: false
                    property JsonObject media: JsonObject {
                        property list<string> folders: []
                    }
                }
                property JsonObject omni: JsonObject {
                    property bool enableFileSearch: false // Opt-in: "/" path & file search
                    property bool enableBrowserHistory: false // Opt-in: read-only browser & launcher history suggestions
                    property bool enableDirectUrl: false // Opt-in: launch typed domains/URLs directly
                    property bool enableAiShortcuts: false // Opt-in: gpt / chatgpt / claude / ai prefixes
                    property bool enableSpotify: false // Opt-in: p <song> / q <song> prefixes + queue daemon
                }
            }

            property JsonObject sidebar: JsonObject {
                property list<string> sectionOrder: ["banner", "quickToggles", "sliders", "media", "notifications", "bottom"]
                property bool banner: true
                property bool bottomGroup: true
                property bool mediaPlayer: false
                property string bannerImage: ""
                property real bannerFocusX: 0.5
                property real bannerFocusY: 0.5
                property bool keepRightSidebarLoaded: true
                property string leftLastPage: "home"
                property bool leftRememberPage: true
                property JsonObject tailnet: JsonObject {
                    property bool enable: false
                }
                property JsonObject translator: JsonObject {
                    property bool enable: false
                    property int delay: 300 // Delay before sending request. Reduces (potential) rate limits and lag.
                }
                property JsonObject football: JsonObject {
                    property bool enable: false
                    property int legs: 4
                    property list<string> markets: ["result", "goals", "corners"]
                    property bool alerts: false
                    property string alertsScope: "parlay"
                    property bool goalSound: false
                    property string goalSoundPath: ""
                    property bool cornerSound: false
                    property string cornerSoundPath: ""
                    property int soundVolume: 100
                    property bool notify: true
                }
                property JsonObject news: JsonObject {
                    property bool enable: false
                    property string category: "business"
                    property bool trackStock: true
                    property bool syncWithStocks: true
                    property string ticker: "NVDA"
                    property string provider: "auto"
                    property int refreshInterval: 3
                    property int maxItems: 20
                }
                property JsonObject phone: JsonObject {
                    property bool enable: true
                }
                property JsonObject media: JsonObject {
                    property bool enable: true
                    property bool artColors: false
                    property string artShape: "Oval"
                    property bool showLyrics: true
                    property bool shapeArt: false
                    property bool blurredBackground: false
                }
                
                property JsonObject ai: JsonObject {
                    property bool textFadeIn: false
                }
                property JsonObject booru: JsonObject {
                    property bool allowNsfw: false
                    property string defaultProvider: "yandere"
                    property int limit: 20
                    property JsonObject zerochan: JsonObject {
                        property string username: "[unset]"
                    }
                }
                property JsonObject cornerOpen: JsonObject {
                    property bool enable: true
                    property bool bottom: false
                    property bool valueScroll: true
                    property bool clickless: false
                    property int cornerRegionWidth: 250
                    property int cornerRegionHeight: 5
                    property string bottomLeftAction: "sidebarLeftOpen"
                    property string bottomRightAction: "sidebarRightOpen"
                    property bool visualize: false
                    property bool clicklessCornerEnd: true
                    property int clicklessCornerVerticalOffset: 1
                }

                property JsonObject quickToggles: JsonObject {
                    property string style: "android" // Options: classic, android
                    property JsonObject android: JsonObject {
                        property int columns: 4
                        property list<var> toggles: [
                            { "size": 2, "type": "network" },
                            { "size": 2, "type": "bluetooth"  },
                            { "size": 1, "type": "idleInhibitor" },
                            { "size": 1, "type": "mic" },
                            { "size": 2, "type": "audio" },
                            { "size": 2, "type": "nightLight" }
                        ]
                    }
                }

                property JsonObject quickSliders: JsonObject {
                    property bool enable: true
                    property bool showMic: false
                    property bool showVolume: true
                    property bool showBrightness: true
                }
            }

            property JsonObject custom: JsonObject {
                property string distroIcon: "google-gemini-symbolic"
                property bool colorizeIcon: true
                property string iconColor: "onLayer0"
                property string iconsPath: ""
            }

            property JsonObject screenRecord: JsonObject {
                property string savePath: Directories.videos.replace("file://","") // strip "file://"
                property bool systemAudio: false
                property bool microphone: false
            }

            property JsonObject screenSnip: JsonObject {
                property string savePath: "" // only copy to clipboard when empty
            }

            property JsonObject sounds: JsonObject {
                property bool battery: false
                property bool pomodoro: false
                property string theme: "freedesktop"
                property bool uiMicroSounds: false
                property real uiMicroVolume: 0.45
            }

            property JsonObject time: JsonObject {
                // https://doc.qt.io/qt-6/qtime.html#toString
                property string format: "hh:mm"
                property bool showDate: true
                property string shortDateFormat: "dd/MM"
                property string dateWithYearFormat: "dd/MM/yyyy"
                property string dateFormat: "ddd, dd/MM"
                property JsonObject pomodoro: JsonObject {
                    property int breakTime: 300
                    property int cyclesBeforeLongBreak: 4
                    property int focus: 1500
                    property int longBreak: 900
                }
                property bool secondPrecision: false
                property int firstDayOfWeek: 0 // 0 = Monday, 6 = Sunday
            }

            property JsonObject updates: JsonObject {
                property bool enableCheck: true
                property int checkInterval: 120 // minutes
                property int adviseUpdateThreshold: 75 // packages
                property int stronglyAdviseUpdateThreshold: 200 // packages
            }
            
            property JsonObject wallpaperSelector: JsonObject {
                property bool useSystemFileDialog: false
                property bool showBlurBackground: false
                property bool showHomePath: true
                property string viewMode: "grid" // "grid" | "hex" | "slice" | "fan" | "bubbles"
                property bool simplifiedFan: false
                property string simplifiedStyle: "showcase" // "showcase" | "fan" | "slice" | "hex" | "bubbles" | "grid"
                property string userPath: "" // This can be set to any path and it will show up as a quick access in the wallpaper selector"
                property string liveWallpapersPath: ""
                property bool showSearchbar: true
                property int columns: 4
                property bool closeAfterSelection: true
                property int changeInterval: 0 
                property string sortMode: "time"
                property string wallhavenApiKey: "" // fallback; keyring ("/wallhaven <key>") takes precedence
                property string wallhavenCategories: "111"
                property string wallhavenPurity: "100"
                property string wallhavenSorting: "relevance"
                property string wallhavenOrder: "desc"
                property string wallhavenRatios: ""
                property string wallhavenColors: ""
                property string wallhavenQuery: ""
                property string wallhavenTopRange: "1y"
            }

            property JsonObject windows: JsonObject {
                property bool showTitlebar: true // Client-side decoration for shell apps
                property bool centerTitle: true
            }

            property JsonObject hacks: JsonObject {
                property int arbitraryRaceConditionDelay: 20 // milliseconds
            }

            property JsonObject phone: JsonObject {
                property bool kdeconnectEnabled: true
                property bool remoteCommands: true
                property bool mirrorNotificationsToDesktop: true
                property bool showPeripheralCards: true
                property JsonObject contacts: JsonObject {
                    property bool enabled: true
                    property list<string> favoriteIds: []
                    property bool showAvatars: true
                    property string sortBy: "first" // "first" | "last"
                    property bool hideUnnamed: true
                }
                property JsonObject scrcpy: JsonObject {
                    property bool stayAwake: false
                    property bool turnScreenOff: false
                    property bool noPowerOn: false
                    property bool noAudio: false
                    property bool showTouches: false
                    property bool fullscreen: false
                    property bool alwaysOnTop: false
                    property int maxFps: 0
                    property string bitRate: "8M"
                    property int maxSize: 0
                    property int videoBuffer: 0
                    property bool useWireless: false
                    property bool autoWirelessIp: true
                    property bool pinAdbPort: false
                    property bool autoResume: true
                    property string wirelessIp: ""
                    property string wirelessPort: "5555"
                    property bool showTerminal: false
                    property string keyboardMode: "uhid"
                    property bool clipboardSync: true
                    property JsonObject recording: JsonObject {
                        property string folder: ""
                        property bool withAudio: true
                    }
                    property JsonObject embed: JsonObject {
                        property bool enabled: false
                        property int keepWarmSeconds: 120
                    }
                    property JsonObject appMode: JsonObject {
                        property bool enabled: true
                        property bool showAppIcons: true
                        property string iconShape: "oneui"
                        property bool flexDisplay: true
                        property string onSessionEnd: "home"
                        property bool autoUnlock: true
                        property int displayWidth: 1280
                        property int displayHeight: 960
                        property int density: 160
                        property bool keepActive: true
                        property bool systemDecorations: true
                        property list<string> favoritePackages: []
                    }
                }
                property JsonObject webcam: JsonObject {
                    property bool enabled: false
                    property string cameraFacing: "front"
                    property string resolution: "1280x720"
                    property int fps: 30
                    property string bitrate: "4M"
                    property bool mirrorHorizontally: false
                    property int rotateDegrees: 0
                    property string connection: "wifi"
                    property string wifiIp: ""
                    property int port: 4747
                }
                property JsonObject microphone: JsonObject {
                    property bool enabled: false
                    property string connection: "wifi"
                    property string wifiIp: ""
                    property int port: 4748
                    property bool noiseSuppression: false
                    property bool echoCancellation: false
                    property bool autoGainControl: false
                    property int micGain: 100
                    property bool setAsDefault: false
                }
            }

            property JsonObject workSafety: JsonObject {
                property JsonObject enable: JsonObject {
                    property bool wallpaper: false
                    property bool clipboard: false
                }
                property JsonObject triggerCondition: JsonObject {
                    property list<string> networkNameKeywords: ["airport", "cafe", "college", "company", "eduroam", "free", "guest", "public", "school", "university"]
                    property list<string> fileKeywords: ["anime", "booru", "ecchi", "hentai", "yande.re", "konachan", "breast", "nipples", "pussy", "nsfw", "spoiler", "girl"]
                    property list<string> linkKeywords: ["hentai", "porn", "sukebei", "hitomi.la", "rule34", "gelbooru", "fanbox", "dlsite"]
                }
            }
        }
    }

    Timer {
        id: _clearCustomImagesWriteFlag
        interval: 250
        onTriggered: root._writingCustomImages = false
    }
    Timer {
        id: _reloadCustomImagesTimer
        interval: 100
        onTriggered: _customImagesFileView.reload()
    }
    FileView {
        id: _customImagesFileView
        path: root._customImagesPath()
        watchChanges: true
        onFileChanged: {
            if (!root._writingCustomImages) _reloadCustomImagesTimer.restart()
        }
        onLoaded: {
            const raw = _customImagesFileView.text()
            if (raw) {
                try {
                    const d = JSON.parse(raw)
                    if (Array.isArray(d))
                        root.customImages = d
                } catch (e) {
                    console.warn("Config: failed to parse custom-images.json:", e)
                }
            } else {
                root.customImages = []
            }
            root._customImagesLoaded = true
            root._migrateLegacyMultiWidgets()
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                root._customImagesLoaded = true
                root._migrateLegacyMultiWidgets()
                if (root.customImages.length === 0)
                    root._saveCustomImages()
            }
        }
    }

    Timer {
        id: _clearImageCardsWriteFlag
        interval: 250
        onTriggered: root._writingImageCards = false
    }
    Timer {
        id: _reloadImageCardsTimer
        interval: 100
        onTriggered: _imageCardsFileView.reload()
    }
    FileView {
        id: _imageCardsFileView
        path: root._imageCardsPath()
        watchChanges: true
        onFileChanged: {
            if (!root._writingImageCards) _reloadImageCardsTimer.restart()
        }
        onLoaded: {
            const raw = _imageCardsFileView.text()
            if (raw) {
                try {
                    const d = JSON.parse(raw)
                    if (Array.isArray(d))
                        root.imageCards = d
                } catch (e) {
                    console.warn("Config: failed to parse image-cards.json:", e)
                }
            } else {
                root.imageCards = []
            }
            root._imageCardsLoaded = true
            root._migrateLegacyMultiWidgets()
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                root._imageCardsLoaded = true
                root._migrateLegacyMultiWidgets()
                if (root.imageCards.length === 0)
                    root._saveImageCards()
            }
        }
    }

    Timer {
        id: _clearStickersWriteFlag
        interval: 250
        onTriggered: root._writingStickers = false
    }
    Timer {
        id: _reloadStickersTimer
        interval: 100
        onTriggered: _stickersFileView.reload()
    }
    FileView {
        id: _stickersFileView
        path: root._stickersPath()
        watchChanges: true
        onFileChanged: {
            if (!root._writingStickers) _reloadStickersTimer.restart()
        }
        onLoaded: {
            const raw = _stickersFileView.text()
            if (raw) {
                try {
                    const d = JSON.parse(raw)
                    if (Array.isArray(d))
                        root.stickers = d
                } catch (e) {
                    console.warn("Config: failed to parse stickers.json:", e)
                }
            } else {
                root.stickers = []
            }
            root._stickersLoaded = true
            root._migrateLegacyMultiWidgets()
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                root._stickersLoaded = true
                root._migrateLegacyMultiWidgets()
                if (root.stickers.length === 0)
                    root._saveStickers()
            }
        }
    }
}
