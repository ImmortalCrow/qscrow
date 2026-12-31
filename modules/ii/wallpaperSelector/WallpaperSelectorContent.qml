import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io

MouseArea {
    id: root
    property int columns: Config.options.wallpaperSelector.columns || 4
    property real previewCellAspectRatio: 4 / 3
    property bool useDarkMode: Appearance.m3colors.darkmode
    Connections {
        target: Appearance.m3colors
        function onDarkmodeChanged() {
            root.useDarkMode = Appearance.m3colors.darkmode;
        }
    }
    property bool showControls: false
    property string source: "local"
    property string selectedResolution: "1080p"
    property string selectedColorGroup: ""
    property bool toolbarVisible: showControls || Config.options.wallpaperSelector.showSearchbar
    property bool filterFieldFocused: false
    // The MoeWalls field lets arrows through to the grid while focused.
    property bool moeSearchFocused: false
    property Item activeFilterField: null

    readonly property string configuredLiveWallsPath: {
        let configured = String(Config.options.wallpaperSelector.liveWallpapersPath ?? "").trim();
        if (configured.startsWith("~"))
            configured = `${Quickshell.env("HOME")}${configured.slice(1)}`;
        return configured.replace(/\/+$/, "");
    }

    readonly property string liveWallsVideoParent: {
        const current = FileUtils.trimFileProtocol(String(Config.options.background.wallpaperPath ?? ""));
        if (!Images.isVideoPath(current)) return "";
        return FileUtils.parentDirectory(current).replace(/\/+$/, "");
    }

    function cleanDirCandidate(path) {
        return FileUtils.trimFileProtocol(String(path ?? "")).replace(/\/+$/, "");
    }

    readonly property var liveWallsCandidates: {
        const list = [];
        const add = p => {
            const clean = root.cleanDirCandidate(p);
            if (clean.length > 0 && !list.includes(clean)) list.push(clean);
        };
        add(root.configuredLiveWallsPath);
        add(root.liveWallsVideoParent);
        add(`${Directories.videos}/Wallpapers`);
        add(`${Directories.videos}`);
        add(`${Directories.pictures}/Wallpapers`);
        add(`${Directories.home}`);
        return list;
    }

    property string resolvedLiveWallsPath: ""
    property var pendingProbeCommand: null
    property bool probeDirty: false

    readonly property string liveWallsPath: root.resolvedLiveWallsPath.length > 0
        ? root.resolvedLiveWallsPath
        : (root.liveWallsVideoParent
            || root.cleanDirCandidate(root.configuredLiveWallsPath)
            || root.cleanDirCandidate(`${Directories.videos}/Wallpapers`))

    function probeLiveWalls() {
        const candidates = root.liveWallsCandidates;
        if (candidates.length === 0) return;
        root.pendingProbeCommand = ["bash", "-c",
            'for d in "$@"; do [ -d "$d" ] && { printf "%s" "$d"; exit 0; }; done',
            "_"].concat(candidates);
        if (liveWallsProbe.running) {
            root.probeDirty = true;
            return;
        }
        root.startLiveWallsProbe();
    }

    function startLiveWallsProbe() {
        if (root.pendingProbeCommand === null) return;
        liveWallsProbe.command = root.pendingProbeCommand;
        liveWallsProbe.running = true;
    }

    Process {
        id: liveWallsProbe
        stdout: StdioCollector {
            onStreamFinished: {
                const found = text.trim();
                if (found.length > 0) root.resolvedLiveWallsPath = found;
            }
        }
        onExited: {
            if (root.probeDirty) {
                root.probeDirty = false;
                root.startLiveWallsProbe();
            }
        }
    }

    Component.onCompleted: root.probeLiveWalls()
    onLiveWallsCandidatesChanged: root.probeLiveWalls()

    readonly property string cleanedUserPath: root.cleanDirCandidate(Config.options.wallpaperSelector.userPath)
    readonly property bool userPathIsDistinct: root.cleanedUserPath.length > 0
        && root.cleanedUserPath !== root.cleanDirCandidate(`${Directories.pictures}/Wallpapers`)
        && root.cleanedUserPath !== root.cleanDirCandidate(root.liveWallsPath)
        && (!Config.options.wallpaperSelector.showHomePath || root.cleanedUserPath !== root.cleanDirCandidate(`${Directories.home}`))

    readonly property string wallpapersRootDir: root.cleanDirCandidate(root.cleanedUserPath || `${Directories.pictures}/Wallpapers`)
    readonly property string picWallpapersRootDir: root.cleanDirCandidate(`${Directories.pictures}/Wallpapers`)
    readonly property string liveRootDir: root.cleanDirCandidate(root.liveWallsPath)
    readonly property string activeDirClean: root.cleanDirCandidate(Wallpapers.effectiveDirectory)
    readonly property bool canGoUpInWallpapers: {
        const cur = root.activeDirClean;
        return (root.wallpapersRootDir.length > 1 && cur.startsWith(root.wallpapersRootDir + "/"))
            || (root.picWallpapersRootDir.length > 1 && cur.startsWith(root.picWallpapersRootDir + "/"))
            || (root.liveRootDir.length > 1 && cur.startsWith(root.liveRootDir + "/"));
    }
    readonly property string currentSubfolderName: {
        if (!root.canGoUpInWallpapers) return "";
        const parts = root.activeDirClean.split("/").filter(s => s.length > 0);
        return parts.length > 0 ? parts[parts.length - 1] : "";
    }
    function goUpInWallpapers() {
        if (!root.canGoUpInWallpapers) return;
        Wallpapers.setDirectory(FileUtils.parentDirectory(root.activeDirClean));
    }

    property var quickDirs: [
        { icon: "home",          name: Translation.tr("Home"),       path: `${Directories.home}`,                alwaysVisible: Config.options.wallpaperSelector.showHomePath },
        { icon: "wallpaper",     name: Translation.tr("Wallpapers"), path: `${Directories.pictures}/Wallpapers`, alwaysVisible: true },
        { icon: "video_library", name: Translation.tr("Live"),       path: root.liveWallsPath,                   alwaysVisible: true },
        {
            icon: "image",
            name: root.cleanedUserPath.length > 0
                ? root.cleanedUserPath.split("/").filter(s => s.length > 0).pop()
                : Translation.tr("Custom"),
            path: root.cleanedUserPath,
            alwaysVisible: root.userPathIsDistinct
        }
    ]

    // Wallhaven 9-color filter groups — surfaced in the header array like blapples' picker.
    readonly property var wallhavenColorGroups: [
        { hex: "cc0000", name: Translation.tr("Red"),       q: "660000,990000,cc0000,cc3333" },
        { hex: "ff6600", name: Translation.tr("Orange"),    q: "ffcc33,ff9900,ff6600" },
        { hex: "cccc33", name: Translation.tr("Yellow"),    q: "666600,999900,cccc33,ffff00" },
        { hex: "669900", name: Translation.tr("Green"),     q: "77cc33,669900,336600" },
        { hex: "66cccc", name: Translation.tr("Cyan"),      q: "66cccc,0099cc" },
        { hex: "0066cc", name: Translation.tr("Blue"),      q: "0066cc,0099cc,333399" },
        { hex: "663399", name: Translation.tr("Purple"),    q: "ea4c88,993399,663399,333399" },
        { hex: "996633", name: Translation.tr("Brown"),     q: "cc6633,996633,663300" },
        { hex: "999999", name: Translation.tr("Grayscale"), q: "000000,999999,cccccc,ffffff,424153" }
    ]

    function updateThumbnails() {
        const item = gridLoader.item;
        const totalImageMargin = (Appearance.sizes.wallpaperSelectorItemMargins + Appearance.sizes.wallpaperSelectorItemPadding) * 2;
        const cellW = item?.cellWidth ?? (wallpaperGridBackground.width / root.columns);
        const cellH = item?.cellHeight ?? (cellW / root.previewCellAspectRatio);
        const thumbnailSizeName = Images.thumbnailSizeNameForDimensions(cellW - totalImageMargin, cellH - totalImageMargin);
        Wallpapers.setDirectory(`${Directories.pictures}/Wallpapers`);
        Qt.callLater(() => Wallpapers.generateThumbnail(thumbnailSizeName));
    }

    function handleFilePasting(event) {
        const currentClipboardEntry = Cliphist.entries[0];
        if (/^\d+\tfile:\/\/\S+/.test(currentClipboardEntry)) {
            const url = StringUtils.cleanCliphistEntry(currentClipboardEntry);
            Wallpapers.setDirectory(FileUtils.trimFileProtocol(decodeURIComponent(url)));
            event.accepted = true;
        } else {
            event.accepted = false;
        }
    }

    function selectWallpaperPath(filePath) {
        if (filePath && filePath.length > 0) {
            if (GlobalStates.wallpaperSelectorTarget === "lockWall") {
                Wallpapers.select(filePath, root.useDarkMode, finalPath => {
                    Config.options.background.lockWall = finalPath;
                    GlobalStates.wallpaperSelectorTarget = "wallpaper";
                    GlobalStates.wallpaperSelectorOpen = false;
                });
            } else {
                // Stop preview FIRST so wallpaperPath reverts to the old wallpaper,
                // then select() sets confirmedPath to the new one — this causes
                // onWallpaperPathChanged to fire with the real transition animation.
                if (Config.options.background.enableWallpaperPreview)
                    Wallpapers.stopPreview();
                Wallpapers.select(filePath, root.useDarkMode);
            }
        }
    }

    acceptedButtons: Qt.BackButton | Qt.ForwardButton
    onPressed: event => {
        if (event.button === Qt.BackButton) {
            if (root.source === "local") root.goUpInWallpapers();
            else Wallpapers.navigateBack();
        } else if (event.button === Qt.ForwardButton) {
            Wallpapers.navigateForward();
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            Wallpapers.stopPreview();
            GlobalStates.wallpaperSelectorOpen = false;
            event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V) {
            root.handleFilePasting(event);
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
            if (Config.options.wallpaperSelector.showSearchbar) {
                Config.options.wallpaperSelector.showSearchbar = false
                showControls = false
            } else {
                showControls = !showControls
            }
            event.accepted = true;
        } else if (event.modifiers & Qt.AltModifier && event.key === Qt.Key_Up) {
            Wallpapers.navigateUp();
            event.accepted = true;
        } else if (event.modifiers & Qt.AltModifier && event.key === Qt.Key_Left) {
            Wallpapers.navigateBack();
            event.accepted = true;
        } else if (event.modifiers & Qt.AltModifier && event.key === Qt.Key_Right) {
            Wallpapers.navigateForward();
            event.accepted = true;
        } else if (event.key === Qt.Key_Left || (!root.filterFieldFocused && event.modifiers === Qt.NoModifier && event.key === Qt.Key_A)) {
            if (!root.filterFieldFocused || root.moeSearchFocused) gridLoader.item?.moveSelection(-1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Right || (!root.filterFieldFocused && event.modifiers === Qt.NoModifier && event.key === Qt.Key_D)) {
            if (!root.filterFieldFocused || root.moeSearchFocused) gridLoader.item?.moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up || (!root.filterFieldFocused && event.modifiers === Qt.NoModifier && event.key === Qt.Key_W)) {
            if (!root.filterFieldFocused || root.moeSearchFocused) {
                if (gridLoader.item?.moveVertical) gridLoader.item.moveVertical(-1);
                else gridLoader.item?.moveSelection(-root.columns);
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Down || (!root.filterFieldFocused && event.modifiers === Qt.NoModifier && event.key === Qt.Key_S)) {
            if (!root.filterFieldFocused || root.moeSearchFocused) {
                if (gridLoader.item?.moveVertical) gridLoader.item.moveVertical(1);
                else gridLoader.item?.moveSelection(root.columns);
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!root.filterFieldFocused) gridLoader.item?.activateCurrent();
            event.accepted = true;
        } else if (event.key === Qt.Key_Backspace) {
            if (!root.filterFieldFocused) {
                root.activeFilterField?.forceActiveFocus();
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Slash) {
            root.activeFilterField?.forceActiveFocus();
            event.accepted = true;
        } else {
            const field = root.activeFilterField;
            if (field && event.text.length > 0 && !root.filterFieldFocused) {
                field.text += event.text;
                field.cursorPosition = field.text.length;
                field.forceActiveFocus();
            }
            event.accepted = true;
        }
    }

    implicitHeight: mainLayout.implicitHeight
    implicitWidth: mainLayout.implicitWidth

    StyledRectangularShadow {
        target: wallpaperGridBackground
    }

    Rectangle {
        id: wallpaperGridBackground
        WindowGlass {
            anchors.fill: parent
            glassEnabled: (parent?.color.a ?? 0) > 0
            cardRadius: parent?.radius ?? 0
            tint: parent?.color ?? 'transparent'
        }
        anchors {
            fill: parent
            margins: Appearance.sizes.elevationMargin
        }
        focus: true
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
        color: ColorSchemes.current !== "" ? Qt.rgba(Appearance.colors.colUiBackground.r, Appearance.colors.colUiBackground.g, Appearance.colors.colUiBackground.b, 1) : Appearance.colors.colUiBackground
        radius: Appearance.rounding.screenRounding + 5

        implicitWidth: gridColumnLayout.implicitWidth
        implicitHeight: gridColumnLayout.implicitHeight

        Item {
            anchors { fill: parent; margins: 8 }
            z: 0

            Rectangle {
                anchors.fill: parent
                radius: wallpaperGridBackground.radius - 4
                color: ColorSchemes.current !== "" ? wallpaperGridBackground.color : Appearance.colors.colLayer2
                visible: !Config.options.wallpaperSelector.showBlurBackground && !Config.options.background.widgets.glass.enable
            }

            StyledImage {
                id: wallpaperBgImage
                anchors.fill: parent
                visible: Config.options.wallpaperSelector.showBlurBackground
                fillMode: Image.PreserveAspectCrop
                source: Config.options.wallpaperSelector.showBlurBackground ? Config.options.background.wallpaperPath : ""
                // Only shown under a radius 48 blur, so a small decode looks the same
                // and stays small enough for the pixmap cache to keep it between openings
                sourceSize: Qt.size(480, 480)
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: wallpaperGridBackground.width - 16
                        height: wallpaperGridBackground.height - 16
                        radius: wallpaperGridBackground.radius - 4
                    }
                }
            }

            FastBlur {
                anchors.fill: parent
                z: 0
                visible: Config.options.wallpaperSelector.showBlurBackground
                source: wallpaperBgImage
                radius: 48
                layer.enabled: visible
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: wallpaperGridBackground.width - 16
                        height: wallpaperGridBackground.height - 16
                        radius: wallpaperGridBackground.radius - 4
                    }
                }
            }
        }

        RowLayout {
            id: mainLayout
            anchors.fill: parent
            anchors.topMargin: 0
            anchors.bottomMargin: 8
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: -4
            z: 1

            ColumnLayout {
                id: gridColumnLayout
                Layout.fillWidth: true
                Layout.fillHeight: true

                RowLayout {
                    id: topBar
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.bottomMargin: 8
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    spacing: 10
                    implicitHeight: 48

                    // Left: Back button (when inside a wallpaper subfolder) + compact title
                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8

                        RippleButton {
                            visible: root.source === "local" && root.canGoUpInWallpapers
                            implicitWidth: 34
                            implicitHeight: 34
                            buttonRadius: height / 2
                            glass: true
                            colBackground: Appearance.colors.colPrimaryContainer
                            colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                            onClicked: root.goUpInWallpapers()
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "arrow_back"
                                iconSize: 18
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                            StyledToolTip { text: Translation.tr("Back to parent wallpaper folder") }
                        }

                        MaterialShapeWrappedMaterialSymbol {
                            wrappedShape: MaterialShape.Shape.Gem
                            text: root.canGoUpInWallpapers ? "folder_open" : "image"
                            iconSize: Appearance.font.pixelSize.normal
                        }

                        StyledText {
                            text: root.canGoUpInWallpapers ? root.currentSubfolderName : Translation.tr("Wallpapers")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.maximumWidth: 160
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Center: Quick directory / resolution pill (never overlaps sides)
                    Toolbar {
                        Layout.alignment: Qt.AlignVCenter
                        visible: root.source !== "blapples" && root.source !== "naive" && root.source !== "wallhaven" && root.source !== "moewalls"
                        colBackground: Appearance.colors.colLayer1
                        outerShadow: true
                        glass: true

                        Loader {
                            active: root.source === "local"
                            visible: active
                            sourceComponent: RowLayout {
                                spacing: 2
                                Repeater {
                                    model: root.quickDirs
                                    delegate: RippleButton {
                                        id: dirBtn
                                        required property var modelData
                                        implicitHeight: 34
                                        buttonRadius: height / 2
                                        visible: modelData.alwaysVisible
                                        toggled: Wallpapers.effectiveDirectory === root.cleanDirCandidate(modelData.path)
                                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                                        onClicked: Wallpapers.setDirectory(modelData.path)
                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 5
                                            MaterialSymbol {
                                                text: dirBtn.modelData.icon
                                                iconSize: Appearance.font.pixelSize.normal
                                                color: dirBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                                fill: dirBtn.toggled ? 1 : 0
                                            }
                                            StyledText {
                                                text: dirBtn.modelData.name
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: dirBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Loader {
                            active: root.source !== "local" && root.source !== "blapples" && root.source !== "naive" && root.source !== "wallhaven" && root.source !== "moewalls"
                            visible: active
                            sourceComponent: RowLayout {
                                spacing: 4
                                Repeater {
                                    model: ["1080p", "2K", "4K"]
                                    delegate: RippleButton {
                                        required property string modelData
                                        implicitHeight: 34
                                        buttonRadius: height / 2
                                        toggled: root.selectedResolution === modelData
                                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                                        onClicked: root.selectedResolution = modelData
                                        contentItem: StyledText {
                                            anchors.centerIn: parent
                                            text: modelData
                                            color: parent.toggled
                                                ? Appearance.colors.colOnSecondaryContainer
                                                : Appearance.colors.colOnLayer2
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Loader {
                        Layout.alignment: Qt.AlignVCenter
                        active: root.source === "naive" || root.source === "blapples" || root.source === "wallhaven"
                        visible: active
                        sourceComponent: CustomColorSelectionArray {
                            currentValue: root.source === "wallhaven" ? WallhavenSearch.colors : root.selectedColorGroup
                            options: root.source === "wallhaven"
                                ? [{ value: "", displayName: Translation.tr("All colors"), color: "transparent", rainbow: true }]
                                    .concat(root.wallhavenColorGroups.map(g => ({ value: g.q, displayName: g.name, color: "#" + g.hex })))
                                : [
                                    { value: "",       displayName: Translation.tr("All colors"), color: "transparent", rainbow: true },
                                    { value: "red",    displayName: Translation.tr("Red"),        color: "#E0483E" },
                                    { value: "orange", displayName: Translation.tr("Orange"),     color: "#E08A3E" },
                                    { value: "yellow", displayName: Translation.tr("Yellow"),     color: "#E0C93E" },
                                    { value: "green",  displayName: Translation.tr("Green"),      color: "#6CBF5C" },
                                    { value: "blue",   displayName: Translation.tr("Blue"),       color: "#4C7FE0" },
                                    { value: "purple", displayName: Translation.tr("Purple"),     color: "#8A5CE0" },
                                ]
                            onSelected: newValue => {
                                if (root.source === "wallhaven") {
                                    // setColor toggles: picking the active color clears it.
                                    // Skip only the no-op "All colors" while already clear.
                                    if (newValue === "" && WallhavenSearch.colors === "") return
                                    WallhavenSearch.setColor(newValue)
                                } else {
                                    root.selectedColorGroup = newValue
                                }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Right: Source dropdown + compact grouped view-mode pill + fullscreen + search
                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 6

                        StyledComboBox {
                            id: sourceCombo
                            glass: true
                            implicitWidth: 98
                            model: [
                                { value: "local",     displayName: Translation.tr("Local") },
                                { value: "moewalls",  displayName: Translation.tr("MoeWalls") },
                                { value: "wallhaven", displayName: Translation.tr("Wallhaven") },
                                { value: "blapples",  displayName: Translation.tr("Blapples") },
                                { value: "naive",     displayName: Translation.tr("NA-ive") },
                                { value: "unsplash",  displayName: Translation.tr("Unsplash") },
                                { value: "pexels",    displayName: Translation.tr("Pexels") },
                            ]
                            textRole: "displayName"
                            onCurrentIndexChanged: {
                                root.source = model[currentIndex].value
                                root.forceActiveFocus()
                            }
                        }

                        // Compact grouped view-mode pill: Grid / Hex / Slice / Fan / Bubbles
                        Rectangle {
                            visible: root.source === "local"
                            implicitWidth: styleRow.implicitWidth + 6
                            implicitHeight: 34
                            radius: 17
                            color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.25)
                            border.width: 1
                            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.4)

                            Row {
                                id: styleRow
                                anchors.centerIn: parent
                                spacing: 2
                                Repeater {
                                    model: [
                                        { mode: "grid",    icon: "grid_view",     tip: Translation.tr("Grid view") },
                                        { mode: "hex",     icon: "hexagon",       tip: Translation.tr("Hexagonal view") },
                                        { mode: "slice",   icon: "view_carousel", tip: Translation.tr("Diagonal slice view") },
                                        { mode: "fan",     icon: "style",         tip: Translation.tr("Fan card deck view") },
                                        { mode: "bubbles", icon: "bubble_chart",  tip: Translation.tr("Shabon soap bubbles view") }
                                    ]
                                    delegate: RippleButton {
                                        required property var modelData
                                        readonly property bool activeMode: (Config.options.wallpaperSelector.viewMode ?? "grid") === modelData.mode
                                        implicitWidth: 28
                                        implicitHeight: 28
                                        buttonRadius: height / 2
                                        toggled: activeMode
                                        colBackground: "transparent"
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        colBackgroundToggled: Appearance.colors.colPrimaryContainer
                                        onClicked: Config.options.wallpaperSelector.viewMode = modelData.mode
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: modelData.icon
                                            iconSize: 16
                                            color: activeMode ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                                        }
                                        StyledToolTip { text: modelData.tip }
                                    }
                                }
                            }
                        }

                        // Switch to full-screen frameless Simplified Showcase
                        RippleButton {
                            implicitWidth: 32
                            implicitHeight: 32
                            buttonRadius: height / 2
                            glass: true
                            colBackground: Appearance.colors.colSecondaryContainer
                            onClicked: Qt.callLater(() => { Config.options.wallpaperSelector.simplifiedFan = true; })
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "fullscreen"
                                iconSize: 17
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                            StyledToolTip { text: Translation.tr("Simplified full-screen showcase") }
                        }

                        RippleButton {
                            implicitWidth: 32
                            implicitHeight: 32
                            buttonRadius: height / 2
                            toggled: root.toolbarVisible
                            glass: true
                            colBackground: Appearance.colors.colSecondaryContainer
                            onClicked: {
                                if (Config.options.wallpaperSelector.showSearchbar) {
                                    Config.options.wallpaperSelector.showSearchbar = false
                                    showControls = false
                                } else {
                                    showControls = !showControls
                                }
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "search"
                                iconSize: Appearance.font.pixelSize.larger
                                color: root.toolbarVisible
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colOnSecondaryContainer
                            }
                            StyledToolTip {
                                text: Translation.tr("Toggle search toolbar (Ctrl+F)")
                            }
                        }
                    }
                }

                Item {
                    id: gridDisplayRegion
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        id: gridLoader
                        anchors.fill: parent
                        sourceComponent: {
                            if (root.source === "local") {
                                const vm = Config.options.wallpaperSelector.viewMode ?? "grid";
                                if (vm === "hex") return hexGridComponent;
                                if (vm === "slice") return sliceGridComponent;
                                if (vm === "fan") return fanGridComponent;
                                if (vm === "bubbles") return bubbleGridComponent;
                                return localGridComponent;
                            }
                            if (root.source === "moewalls") return moeWallsGridComponent;
                            if (root.source === "wallhaven") return wallhavenGridComponent;
                            return onlineGridComponent;
                        }
                    }

                    Component {
                        id: hexGridComponent
                        HexWallpaperView {
                            columns: Math.max(3, root.columns - 1)
                            onWallpaperSelected: path => root.selectWallpaperPath(path)
                        }
                    }

                    Component {
                        id: sliceGridComponent
                        SliceWallpaperView {
                            onWallpaperSelected: path => root.selectWallpaperPath(path)
                        }
                    }

                    Component {
                        id: fanGridComponent
                        FanWallpaperView {
                            onWallpaperSelected: path => root.selectWallpaperPath(path)
                        }
                    }

                    Component {
                        id: bubbleGridComponent
                        BubbleWallpaperView {
                            onWallpaperSelected: path => root.selectWallpaperPath(path)
                        }
                    }

                    Component {
                        id: localGridComponent
                        LocalWallpaperGrid {
                            columns: root.columns
                            previewCellAspectRatio: root.previewCellAspectRatio
                            onWallpaperSelected: path => root.selectWallpaperPath(path)
                        }
                    }

                    Component {
                        id: moeWallsGridComponent
                        MoeWallsGrid {
                            columns: root.columns
                            previewCellAspectRatio: root.previewCellAspectRatio
                            configuredLiveWallsDir: root.liveWallsPath
                        }
                    }

                    Component {
                        id: wallhavenGridComponent
                        WallhavenSearchGrid {
                            columns: root.columns
                            previewCellAspectRatio: root.previewCellAspectRatio
                            useDarkMode: root.useDarkMode
                            onWallpaperApplied: {
                                if (Config.options.wallpaperSelector.closeAfterSelection)
                                    GlobalStates.wallpaperSelectorOpen = false;
                            }
                        }
                    }

                    Component {
                        id: onlineGridComponent
                        OnlineWallpaperGrid {
                            provider: root.source
                            resolution: root.selectedResolution
                            colorGroup: root.selectedColorGroup
                            onWallpaperSelected: path => root.selectWallpaperPath(path)
                            onUpdateThumbnailsRequested: root.updateThumbnails()
                        }
                    }

                    MouseArea {
                        id: sortMenuDismissArea
                        anchors.fill: parent
                        visible: sortMenuPopup.open || effectsMenuPopup.open
                        z: 9
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: {
                            sortMenuPopup.open = false;
                            effectsMenuPopup.open = false;
                        }
                    }

                    BouncyPopup {
                        id: sortMenuPopup
                        transformOrigin: Item.Bottom
                        z: 10
                        anchors.bottom: extraOptions.top
                        anchors.horizontalCenter: extraOptions.horizontalCenter
                        anchors.bottomMargin: 8
                        implicitWidth: sortMenuContent.implicitWidth + 24
                        implicitHeight: sortMenuContent.implicitHeight + 20

                        StyledRectangularShadow {
                            target: sortMenuBackground
                        }

                        Rectangle {
                            id: sortMenuBackground
                            anchors.fill: parent
                            radius: Appearance.rounding.normal
                            color: Appearance.m3colors.m3surfaceContainer
                            border.width: 1
                            border.color: Appearance.colors.colLayer0Border

                            ColumnLayout {
                                id: sortMenuContent
                                anchors.centerIn: parent
                                spacing: 3

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 10
                                    Layout.rightMargin: 10
                                    Layout.topMargin: 4
                                    Layout.bottomMargin: 2
                                    text: Translation.tr("Sort wallpapers")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                }

                                Repeater {
                                    model: [
                                        { id: "custom",   name: Translation.tr("Custom (manual order)"), icon: "dashboard_customize" },
                                        { id: "time",     name: Translation.tr("Date added (newest first)"), icon: "schedule" },
                                        { id: "time_rev", name: Translation.tr("Date added (oldest first)"), icon: "history" },
                                        { id: "name",     name: Translation.tr("Name (A to Z)"), icon: "sort_by_alpha" },
                                        { id: "name_rev", name: Translation.tr("Name (Z to A)"), icon: "sort_by_alpha" },
                                        { id: "size",     name: Translation.tr("Size (largest first)"), icon: "straighten" },
                                        { id: "size_rev", name: Translation.tr("Size (smallest first)"), icon: "straighten" },
                                    ]

                                    delegate: RippleButton {
                                        id: sortItemBtn
                                        required property var modelData
                                        implicitHeight: 32
                                        implicitWidth: 230
                                        buttonRadius: Appearance.rounding.small
                                        toggled: Wallpapers.sortMode === modelData.id
                                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                                        onClicked: {
                                            Wallpapers.setSortMode(modelData.id);
                                            sortMenuPopup.open = false;
                                        }

                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 8

                                            MaterialSymbol {
                                                text: sortItemBtn.modelData.icon
                                                iconSize: Appearance.font.pixelSize.normal
                                                color: sortItemBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: sortItemBtn.modelData.name
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: sortItemBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                            }

                                            MaterialSymbol {
                                                visible: sortItemBtn.toggled
                                                text: "check"
                                                iconSize: Appearance.font.pixelSize.small
                                                color: Appearance.colors.colPrimary
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    BouncyPopup {
                        id: effectsMenuPopup
                        transformOrigin: Item.Bottom
                        z: 10
                        anchors.bottom: extraOptions.top
                        anchors.horizontalCenter: extraOptions.horizontalCenter
                        anchors.bottomMargin: 8
                        implicitWidth: effectsMenuContent.implicitWidth + 24
                        implicitHeight: effectsMenuContent.implicitHeight + 20

                        StyledRectangularShadow {
                            target: effectsMenuBackground
                        }

                        Rectangle {
                            id: effectsMenuBackground
                            anchors.fill: parent
                            radius: Appearance.rounding.normal
                            color: Appearance.m3colors.m3surfaceContainer
                            border.width: 1
                            border.color: Appearance.colors.colLayer0Border

                            ColumnLayout {
                                id: effectsMenuContent
                                anchors.centerIn: parent
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 4
                                    Layout.rightMargin: 4
                                    spacing: 8
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: WallpaperEffects.busy
                                            ? Translation.tr("Rendering effect...")
                                            : Translation.tr("Wallpaper Effects (ImageMagick)")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                    RippleButton {
                                        visible: WallpaperEffects.hasEffectApplied
                                        implicitHeight: 24
                                        implicitWidth: resetEffRow.implicitWidth + 12
                                        buttonRadius: 12
                                        colBackground: Appearance.colors.colSecondaryContainer
                                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                                        onClicked: {
                                            WallpaperEffects.reset();
                                            effectsMenuPopup.open = false;
                                        }
                                        contentItem: Row {
                                            id: resetEffRow
                                            anchors.centerIn: parent
                                            spacing: 4
                                            MaterialSymbol {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "undo"
                                                iconSize: 13
                                                color: Appearance.colors.colOnSecondaryContainer
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: Translation.tr("Reset")
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                color: Appearance.colors.colOnSecondaryContainer
                                            }
                                        }
                                    }
                                }

                                GridLayout {
                                    columns: 3
                                    rowSpacing: 4
                                    columnSpacing: 4

                                    Repeater {
                                        model: WallpaperEffects.effects
                                        delegate: RippleButton {
                                            id: effMenuBtn
                                            required property var modelData
                                            implicitHeight: 32
                                            implicitWidth: 112
                                            enabled: !WallpaperEffects.busy
                                            buttonRadius: Appearance.rounding.small
                                            toggled: WallpaperEffects.activeEffect === effMenuBtn.modelData.id
                                            colBackground: Appearance.colors.colLayer2
                                            colBackgroundHover: Appearance.colors.colLayer2Hover
                                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                            colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                                            onClicked: {
                                                WallpaperEffects.applyEffect(effMenuBtn.modelData.id);
                                                effectsMenuPopup.open = false;
                                            }
                                            contentItem: RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 8
                                                anchors.rightMargin: 8
                                                spacing: 6
                                                MaterialSymbol {
                                                    text: effMenuBtn.modelData.icon
                                                    iconSize: 16
                                                    color: effMenuBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                                }
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    text: effMenuBtn.modelData.name
                                                    elide: Text.ElideRight
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    color: effMenuBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        id: extraOptions
                        anchors {
                            bottom: parent.bottom
                            horizontalCenter: parent.horizontalCenter
                            bottomMargin: 8
                        }
                        spacing: 6
                        z: root.toolbarVisible ? 2 : -1
                        opacity: root.toolbarVisible ? 1 : 0
                        transform: Translate {
                            y: root.toolbarVisible ? 0 : 20
                            Behavior on y {
                                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                            }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
                        }

                        Loader {
                            active: root.source === "local"
                            visible: active
                            sourceComponent: Toolbar {
                                glass: true
                                IconToolbarButton {
                                    implicitWidth: height
                                    onClicked: {
                                        Wallpapers.openFallbackPicker(root.useDarkMode);
                                        GlobalStates.wallpaperSelectorOpen = false;
                                    }
                                    altAction: () => {
                                        Wallpapers.openFallbackPicker(root.useDarkMode);
                                        GlobalStates.wallpaperSelectorOpen = false;
                                        Config.options.wallpaperSelector.useSystemFileDialog = true;
                                    }
                                    text: "open_in_new"
                                    StyledToolTip {
                                        text: Translation.tr("Use the system file picker instead\nRight-click to make this the default behavior")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    onClicked: Wallpapers.randomFromCurrentFolder()
                                    text: "ifl"
                                    StyledToolTip {
                                        text: Translation.tr("Random wallpaper from current folder")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    onClicked: {
                                        const nextDark = !root.useDarkMode;
                                        root.useDarkMode = nextDark;
                                        Quickshell.execDetached([
                                            Directories.wallpaperSwitchScriptPath,
                                            "--mode", nextDark ? "dark" : "light",
                                            "--noswitch"
                                        ]);
                                    }
                                    text: root.useDarkMode ? "dark_mode" : "light_mode"
                                    StyledToolTip {
                                        text: root.useDarkMode
                                            ? Translation.tr("Switch to light mode")
                                            : Translation.tr("Switch to dark mode")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    onClicked: root.updateThumbnails()
                                    text: "reset_image"
                                    StyledToolTip {
                                        text: Translation.tr("Update thumbnails")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    toggled: sortMenuPopup.open
                                    onClicked: {
                                        effectsMenuPopup.open = false;
                                        sortMenuPopup.open = !sortMenuPopup.open;
                                    }
                                    text: "sort"
                                    StyledToolTip {
                                        text: Translation.tr("Sort wallpapers")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    toggled: effectsMenuPopup.open || WallpaperEffects.hasEffectApplied
                                    onClicked: {
                                        sortMenuPopup.open = false;
                                        effectsMenuPopup.open = !effectsMenuPopup.open;
                                    }
                                    text: "auto_fix_high"
                                    StyledToolTip {
                                        text: Translation.tr("Wallpaper effects (ImageMagick)")
                                    }
                                }
                                ToolbarTextField {
                                    id: filterField
                                    Component.onCompleted: {
                                        root.activeFilterField = filterField
                                        Wallpapers.searchQuery = text
                                    }
                                    Component.onDestruction: if (root.activeFilterField === filterField) root.activeFilterField = null
                                    placeholderText: focus
                                        ? Translation.tr("Search wallpapers")
                                        : Translation.tr("Search wallpapers")
                                    clip: true
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    onTextChanged: Wallpapers.searchQuery = text
                                    onActiveFocusChanged: root.filterFieldFocused = activeFocus
                                    Keys.onPressed: event => {
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V) {
                                            root.handleFilePasting(event);
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            event.accepted = true;
                                            return;
                                        }
                                        if (text.length !== 0) {
                                            if (event.key === Qt.Key_Down) { event.accepted = true; return; }
                                            if (event.key === Qt.Key_Up)   { event.accepted = true; return; }
                                        }
                                        event.accepted = false;
                                    }
                                }
                            }
                        }

                        Loader {
                            active: root.source !== "local" && root.source !== "wallhaven" && root.source !== "moewalls"
                            visible: active
                            sourceComponent: Toolbar {
                                glass: true
                                ToolbarTextField {
                                    id: onlineSearchField
                                    Component.onCompleted: {
                                        root.activeFilterField = onlineSearchField
                                        OnlineWallpapers.query = text
                                    }
                                    Component.onDestruction: if (root.activeFilterField === onlineSearchField) root.activeFilterField = null
                                    placeholderText: Translation.tr("Search online wallpapers")
                                    clip: true
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    onTextChanged: OnlineWallpapers.query = text
                                    onAccepted: OnlineWallpapers.fetch()
                                    onActiveFocusChanged: root.filterFieldFocused = activeFocus
                                    Connections {
                                        target: GlobalStates
                                        function onWallpaperSelectorOpenChanged() {
                                            if (!GlobalStates.wallpaperSelectorOpen) onlineSearchField.text = ""
                                        }
                                    }
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            event.accepted = true;
                                            return;
                                        }
                                        event.accepted = false;
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "refresh"
                                    onClicked: OnlineWallpapers.fetch()
                                }
                            }
                        }

                        Loader {
                            active: root.source === "moewalls"
                            visible: active
                            sourceComponent: Toolbar {
                                glass: true
                                id: moeToolbar

                                property bool _searchFieldReady: false

                                Timer {
                                    id: moeSearchDebounce
                                    interval: 450
                                    onTriggered: {
                                        MoeWalls.query = moeSearchField.text;
                                        MoeWalls.fetch();
                                    }
                                }

                                ToolbarTextField {
                                    id: moeSearchField
                                    Component.onCompleted: {
                                        root.activeFilterField = moeSearchField;
                                        Qt.callLater(() => moeToolbar._searchFieldReady = true);
                                    }
                                    Component.onDestruction: {
                                        if (root.activeFilterField === moeSearchField) root.activeFilterField = null;
                                        root.moeSearchFocused = false;
                                    }
                                    text: MoeWalls.query
                                    placeholderText: Translation.tr("Search MoeWalls (or #tag)...")
                                    Layout.preferredWidth: 220
                                    onTextChanged: {
                                        if (moeToolbar._searchFieldReady)
                                            moeSearchDebounce.restart();
                                    }
                                    onAccepted: {
                                        moeSearchDebounce.stop();
                                        MoeWalls.query = text;
                                        MoeWalls.fetch();
                                    }
                                    onActiveFocusChanged: {
                                        root.filterFieldFocused = activeFocus;
                                        root.moeSearchFocused = activeFocus;
                                    }
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                                            gridLoader.item?.moveSelection(event.key === Qt.Key_Up ? -root.columns : root.columns);
                                            event.accepted = true;
                                            return;
                                        }
                                        event.accepted = false;
                                    }
                                }

                                RowLayout {
                                    visible: MoeWalls.loading || MoeWalls.results.count > 0 || MoeWalls.lastPage > 1
                                    spacing: 4

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !MoeWalls.loading && MoeWalls.page > 1
                                        text: "chevron_left"
                                        onClicked: MoeWalls.prevPage()
                                    }

                                    ToolbarTextField {
                                        id: moePageField
                                        implicitWidth: Math.max(40, moePageField.contentWidth + 24)
                                        horizontalAlignment: Text.AlignHCenter
                                        text: MoeWalls.page.toString()
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        validator: IntValidator {
                                            bottom: 1
                                            top: Math.max(1, MoeWalls.lastPage)
                                        }
                                        onAccepted: {
                                            const p = parseInt(text);
                                            if (p > 0 && p <= MoeWalls.lastPage) {
                                                MoeWalls.goToPage(p);
                                            } else {
                                                text = MoeWalls.page.toString();
                                            }
                                        }
                                        onActiveFocusChanged: {
                                            root.filterFieldFocused = activeFocus;
                                            root.moeSearchFocused = activeFocus;
                                        }
                                        Connections {
                                            target: MoeWalls
                                            function onFetched() {
                                                moePageField.text = MoeWalls.page.toString();
                                            }
                                        }
                                    }

                                    StyledText {
                                        text: "/ " + MoeWalls.lastPage
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                    }

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !MoeWalls.loading && MoeWalls.page < MoeWalls.lastPage
                                        text: "chevron_right"
                                        onClicked: MoeWalls.nextPage()
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "refresh"
                                    onClicked: MoeWalls.fetch()
                                    StyledToolTip { text: Translation.tr("Refresh search results") }
                                }
                            }
                        }

                        Loader {
                            active: root.source === "wallhaven"
                            visible: active
                            sourceComponent: Toolbar {
                                glass: true
                                id: wallhavenToolbar

                                property bool _searchFieldReady: false

                                Timer {
                                    id: searchDebounce
                                    interval: 500
                                    onTriggered: WallhavenSearch.search(wallhavenSearchField.text, 1)
                                }

                                ToolbarTextField {
                                    id: wallhavenSearchField
                                    Component.onDestruction: if (root.activeFilterField === wallhavenSearchField) root.activeFilterField = null
                                    text: WallhavenSearch.currentQuery
                                    placeholderText: Translation.tr("Search Wallhaven...")
                                    Layout.preferredWidth: 220
                                    onTextChanged: {
                                        if (wallhavenToolbar._searchFieldReady)
                                            searchDebounce.restart()
                                    }
                                    onAccepted: {
                                        searchDebounce.stop()
                                        WallhavenSearch.search(text, 1)
                                    }
                                    onActiveFocusChanged: root.filterFieldFocused = activeFocus
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            event.accepted = true
                                            return
                                        }
                                        event.accepted = false
                                    }
                                    Component.onCompleted: {
                                        root.activeFilterField = wallhavenSearchField
                                        Qt.callLater(() => wallhavenToolbar._searchFieldReady = true)
                                    }
                                }

                                RowLayout {
                                    visible: WallhavenSearch.currentResults.length > 0
                                    spacing: 4

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !WallhavenSearch.fetching && WallhavenSearch.currentPage > 1
                                        text: "chevron_left"
                                        onClicked: WallhavenSearch.previousPage()
                                    }

                                    ToolbarTextField {
                                        id: wallhavenPageField
                                        implicitWidth: Math.max(40, wallhavenPageField.contentWidth + 24)
                                        horizontalAlignment: Text.AlignHCenter
                                        text: WallhavenSearch.currentPage.toString()
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        validator: IntValidator { bottom: 1; top: WallhavenSearch.lastPage }
                                        onAccepted: {
                                            const p = parseInt(text);
                                            if (p > 0 && p <= WallhavenSearch.lastPage) {
                                                WallhavenSearch.search(WallhavenSearch.currentQuery, p);
                                            } else {
                                                text = WallhavenSearch.currentPage.toString();
                                            }
                                        }
                                        Connections {
                                            target: WallhavenSearch
                                            function onSearchCompleted() {
                                                wallhavenPageField.text = WallhavenSearch.currentPage.toString();
                                            }
                                        }
                                    }

                                    StyledText {
                                        text: "/ " + WallhavenSearch.lastPage
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                    }

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !WallhavenSearch.fetching && WallhavenSearch.currentPage < WallhavenSearch.lastPage
                                        text: "chevron_right"
                                        onClicked: WallhavenSearch.nextPage()
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "tune"
                                    toggled: gridLoader.item?.showSettings
                                    onClicked: { if (gridLoader.item) gridLoader.item.toggleSettings() }
                                    StyledToolTip {
                                        text: Translation.tr("Wallhaven search settings")
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: root.useDarkMode ? "dark_mode" : "light_mode"
                                    onClicked: root.useDarkMode = !root.useDarkMode
                                    StyledToolTip {
                                        text: Translation.tr("Toggle light/dark mode for applied wallpaper")
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "refresh"
                                    onClicked: WallhavenSearch.search(WallhavenSearch.currentQuery, 1)
                                    StyledToolTip {
                                        text: Translation.tr("Refresh search results")
                                    }
                                }
                            }
                        }

                        ToolbarPairedFab {
                            iconText: "close"
                            glass: true
                            onClicked: {
                                Wallpapers.stopPreview();
                                GlobalStates.wallpaperSelectorOpen = false;
                            }
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: GlobalStates
        function onWallpaperSelectorOpenChanged() {
            if (GlobalStates.wallpaperSelectorOpen && monitorIsFocused) {
                if (root.source === "local")
                    root.activeFilterField?.forceActiveFocus()
                else
                    root.forceActiveFocus()
            } else if (!GlobalStates.wallpaperSelectorOpen) {
                sortMenuPopup.open = false;
                effectsMenuPopup.open = false;
                Wallpapers.stopPreview();
                WallhavenSearch.clearQuery();
            }
        }
    }

    Timer {
        id: closeAfterSelectTimer
        interval: 350
        onTriggered: GlobalStates.wallpaperSelectorOpen = false
    }

    Connections {
        target: Wallpapers
        function onChanged() {
            if (Config.options.wallpaperSelector.closeAfterSelection)
                closeAfterSelectTimer.restart();
        }
    }
}
