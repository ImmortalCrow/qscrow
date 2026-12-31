pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Full-Screen Simplified Fan Wallpaper Showcase.
 * Frameless cascading slanted cards floating across the entire screen with a
 * minimal floating top pill bar (Wallpapers / Live Wallpapers / Folders / Search / Window View).
 */
Item {
    id: root
    focus: true

    property real virtualIndex: 0
    property bool dragging: false
    readonly property int currentIndex: wrapIndex(Math.round(virtualIndex))
    property string activeTab: "wallpapers" // "wallpapers" | "live"
    property string formatFilter: "all"     // "all" | "static" | "animated"
    property bool searchOpen: false
    property string searchQuery: ""
    property bool useDarkMode: Appearance.m3colors.darkmode
    Connections {
        target: Appearance.m3colors
        function onDarkmodeChanged() {
            root.useDarkMode = Appearance.m3colors.darkmode;
        }
    }
    property string savedStaticDir: ""
    property string resolvedLiveDir: ""
    readonly property string activeStyle: Config.options.wallpaperSelector.simplifiedStyle ?? "showcase"
    readonly property bool isShowcaseStyle: activeStyle === "showcase"

    function wrapIndex(i) {
        const n = root.totalCount;
        if (n <= 0) return 0;
        return ((i % n) + n) % n;
    }
    function cleanDir(p) {
        return FileUtils.trimFileProtocol(String(p ?? "")).replace(/^~/, Quickshell.env("HOME")).replace(/\/+$/, "");
    }
    readonly property string wallpapersRootDir: root.cleanDir(Config.options.wallpaperSelector.userPath || `${Directories.pictures}/Wallpapers`)
    readonly property string picWallpapersRootDir: root.cleanDir(`${Directories.pictures}/Wallpapers`)
    readonly property string liveRootDir: root.cleanDir(root.resolvedLiveDir || Config.options.wallpaperSelector.liveWallpapersPath || `${Directories.videos}/Wallpapers`)
    readonly property string activeDirClean: root.cleanDir(Wallpapers.effectiveDirectory)
    readonly property bool canGoUpInWallpapers: {
        const cur = root.activeDirClean;
        return (root.wallpapersRootDir.length > 1 && cur.startsWith(root.wallpapersRootDir + "/"))
            || (root.picWallpapersRootDir.length > 1 && cur.startsWith(root.picWallpapersRootDir + "/"))
            || (root.liveRootDir.length > 1 && cur.startsWith(root.liveRootDir + "/"));
    }
    function goUpInWallpapers() {
        if (!root.canGoUpInWallpapers) return;
        Wallpapers.setDirectory(FileUtils.parentDirectory(root.activeDirClean));
        root.virtualIndex = 0;
    }

    readonly property int halfSpan: 5

    // Probe best live-wallpapers directory once
    Process {
        id: liveDirProbe
        command: [
            "bash", "-c",
            'for d in "$@"; do [ -d "$d" ] && { printf "%s" "$d"; exit 0; }; done', "_",
            (Config.options.wallpaperSelector.liveWallpapersPath || "").replace(/^~/, Quickshell.env("HOME")),
            `${FileUtils.trimFileProtocol(Directories.videos)}/Wallpapers`,
            `${FileUtils.trimFileProtocol(Directories.pictures)}/Wallpapers`,
            FileUtils.trimFileProtocol(Directories.videos)
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = (text ?? "").trim();
                if (found.length > 0) root.resolvedLiveDir = found;
            }
        }
    }

    Component.onCompleted: {
        root.savedStaticDir = Wallpapers.directory;
        liveDirProbe.running = true;
        forceActiveFocus();
        // Start centered on the currently active wallpaper if it's in the current list
        Qt.callLater(root.focusActiveWallpaper);
    }

    function focusActiveWallpaper() {
        const cur = FileUtils.trimFileProtocol(String(Config.options.background.wallpaperPath ?? ""));
        const items = root.visibleWallpapers;
        if (!cur || items.length === 0) return;
        for (let i = 0; i < items.length; i++) {
            if (FileUtils.trimFileProtocol(items[i].filePath) === cur) {
                root.virtualIndex = i;
                return;
            }
        }
    }

    function switchTab(tab) {
        if (root.activeTab === tab) return;
        if (tab === "live") {
            root.savedStaticDir = Wallpapers.directory;
            root.activeTab = "live";
            root.formatFilter = "animated";
            if (root.resolvedLiveDir.length > 0) {
                Wallpapers.setDirectory(root.resolvedLiveDir);
            }
        } else {
            root.activeTab = "wallpapers";
            root.formatFilter = "all";
            if (root.savedStaticDir.length > 0) {
                Wallpapers.setDirectory(root.savedStaticDir);
            }
        }
        root.virtualIndex = 0;
    }

    function isAnimatedFile(path) {
        const p = String(path ?? "").toLowerCase();
        return Images.isVideoPath(p) || p.endsWith(".gif") || p.endsWith(".webp");
    }

    // Subfolders in current directory (shown as sleek quick-jump pills)
    readonly property var subFolders: {
        const model = Wallpapers.wallpaperModel;
        const count = model.count;
        const out = [];
        for (let i = 0; i < count; i++) {
            const it = model.get(i);
            if (it && it.fileIsDir) {
                out.push({ name: it.fileName, path: it.filePath });
            }
            if (out.length >= 9) break;
        }
        return out;
    }

    // Filtered wallpaper items (images/videos only — folders live in the top chip strip!)
    readonly property var visibleWallpapers: {
        const model = Wallpapers.wallpaperModel;
        const count = model.count;
        const q = root.searchQuery.trim().toLowerCase();
        const mode = root.formatFilter;
        const out = [];
        for (let i = 0; i < count; i++) {
            const it = model.get(i);
            if (!it || it.fileIsDir || !it.filePath) continue;
            const anim = root.isAnimatedFile(it.filePath);
            if (mode === "animated" && !anim) continue;
            if (mode === "static" && anim) continue;
            if (q && !(it.fileName ?? "").toLowerCase().includes(q)) continue;
            out.push({
                fileName: it.fileName ?? "",
                filePath: it.filePath ?? "",
                isAnimated: anim
            });
        }
        return out;
    }

    readonly property int totalCount: visibleWallpapers.length
    readonly property int effectiveHalfSpan: Math.min(root.halfSpan, Math.max(0, Math.floor((totalCount - 1) / 2)))
    readonly property int showcaseSlotCount: totalCount > 0 ? (effectiveHalfSpan * 2 + 1) : 0

    onTotalCountChanged: {
        if (totalCount <= 0) virtualIndex = 0;
    }

    NumberAnimation {
        id: showcaseSnapAnim
        target: root
        property: "virtualIndex"
        duration: 240
        easing.type: Easing.OutCubic
    }

    function moveSelection(delta) {
        if (root.totalCount <= 0) return;
        showcaseSnapAnim.stop();
        showcaseSnapAnim.to = Math.round(root.virtualIndex) + delta;
        showcaseSnapAnim.start();
    }

    function applyWallpaper(filePath) {
        if (!filePath) return;
        if (GlobalStates.wallpaperSelectorTarget === "lockWall") {
            Wallpapers.select(filePath, root.useDarkMode, finalPath => {
                Config.options.background.lockWall = finalPath;
                GlobalStates.wallpaperSelectorTarget = "wallpaper";
                GlobalStates.wallpaperSelectorOpen = false;
            });
        } else {
            if (Config.options.background.enableWallpaperPreview)
                Wallpapers.stopPreview();
            Wallpapers.select(filePath, root.useDarkMode);
            if (Config.options.wallpaperSelector.closeAfterSelection) {
                GlobalStates.wallpaperSelectorOpen = false;
            }
        }
    }

    function activateCurrent() {
        if (root.currentIndex < 0 || root.currentIndex >= root.totalCount) return;
        root.applyWallpaper(root.visibleWallpapers[root.currentIndex].filePath);
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (root.searchOpen) {
                root.searchOpen = false;
                root.searchQuery = "";
                root.forceActiveFocus();
            } else {
                Wallpapers.stopPreview();
                GlobalStates.wallpaperSelectorOpen = false;
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_A) {
            if (!searchField.activeFocus) {
                if (root.isShowcaseStyle) root.moveSelection(-1);
                else if (altStyleLoader.item?.moveSelection) altStyleLoader.item.moveSelection(-1);
                event.accepted = true;
            }
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_D) {
            if (!searchField.activeFocus) {
                if (root.isShowcaseStyle) root.moveSelection(1);
                else if (altStyleLoader.item?.moveSelection) altStyleLoader.item.moveSelection(1);
                event.accepted = true;
            }
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_W) {
            if (!searchField.activeFocus) {
                if (root.isShowcaseStyle) root.moveSelection(-1);
                else if (altStyleLoader.item?.moveVertical) altStyleLoader.item.moveVertical(-1);
                else if (altStyleLoader.item?.moveSelection) altStyleLoader.item.moveSelection(-1);
                event.accepted = true;
            }
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_S) {
            if (!searchField.activeFocus) {
                if (root.isShowcaseStyle) root.moveSelection(1);
                else if (altStyleLoader.item?.moveVertical) altStyleLoader.item.moveVertical(1);
                else if (altStyleLoader.item?.moveSelection) altStyleLoader.item.moveSelection(1);
                event.accepted = true;
            }
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.isShowcaseStyle) root.activateCurrent();
            else if (altStyleLoader.item?.activateCurrent) altStyleLoader.item.activateCurrent();
            event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
            root.searchOpen = !root.searchOpen;
            if (root.searchOpen) searchField.forceActiveFocus();
            event.accepted = true;
        }
    }

    // Subtle full-screen dark vignette (keeps desktop & widgets visible underneath!)
    Rectangle {
        anchors.fill: parent
        color: "#44000000"

        MouseArea {
            anchors.fill: parent
            onClicked: {
                Wallpapers.stopPreview();
                GlobalStates.wallpaperSelectorOpen = false;
            }
        }
    }

    // Mouse-wheel scrolling anywhere on screen flips through cards smoothly (Showcase mode)
    WheelHandler {
        enabled: root.isShowcaseStyle
        property real accum: 0
        onWheel: event => {
            accum += event.angleDelta.y;
            if (Math.abs(accum) >= 55) {
                root.moveSelection(accum > 0 ? -1 : 1);
                accum = 0;
            }
        }
    }

    // ─── TOP FLOATING PILL BAR ───────────────────────────────────────────────
    ColumnLayout {
        id: topHeader
        z: 60
        anchors {
            top: parent.top
            topMargin: (Config.options.bar.vertical ? 16 : Appearance.sizes.barHeight + 14)
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 10

        // Main segmented pill: Wallpapers | Live Wallpapers + Random + Search + Return to Window View
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: mainPillRow.implicitWidth + 14
            implicitHeight: 42
            radius: 21
            color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.14)
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.45)

            RowLayout {
                id: mainPillRow
                anchors.centerIn: parent
                spacing: 6

                // Wallpapers / Live Wallpapers tabs
                Repeater {
                    model: [
                        { id: "wallpapers", icon: "image", label: Translation.tr("Wallpapers") },
                        { id: "live", icon: "play_circle", label: Translation.tr("Live Wallpapers") }
                    ]
                    delegate: RippleButton {
                        required property var modelData
                        readonly property bool active: root.activeTab === modelData.id
                        implicitHeight: 32
                        implicitWidth: tabInner.implicitWidth + 22
                        buttonRadius: 16
                        toggled: active
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colBackgroundToggled: Appearance.colors.colPrimaryContainer
                        downAction: () => root.switchTab(modelData.id)

                        contentItem: Row {
                            id: tabInner
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.icon
                                iconSize: 16
                                color: active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: active ? Font.DemiBold : Font.Medium
                                color: active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }

                Rectangle {
                    implicitWidth: 1
                    implicitHeight: 20
                    color: Appearance.colors.colOutlineVariant
                }

                // Style switcher: Slanted Cascade + 360° Fan Deck + Slice + Hex + Bubbles + Grid
                Row {
                    spacing: 3
                    Repeater {
                        model: [
                            { mode: "showcase", icon: "auto_awesome_motion", tip: Translation.tr("Slanted 360° cascade showcase") },
                            { mode: "fan",      icon: "style",               tip: Translation.tr("360° curved fan deck") },
                            { mode: "slice",    icon: "view_carousel",       tip: Translation.tr("Diagonal slice view") },
                            { mode: "hex",      icon: "hexagon",             tip: Translation.tr("Hexagonal view") },
                            { mode: "bubbles",  icon: "bubble_chart",        tip: Translation.tr("Soap bubbles view") },
                            { mode: "grid",     icon: "grid_view",           tip: Translation.tr("Grid view") }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            readonly property bool selected: root.activeStyle === modelData.mode
                            implicitWidth: 30
                            implicitHeight: 30
                            buttonRadius: 15
                            toggled: selected
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                            downAction: () => { Config.options.wallpaperSelector.simplifiedStyle = modelData.mode; }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: modelData.icon
                                iconSize: 16
                                color: selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                            }
                            StyledToolTip { text: modelData.tip }
                        }
                    }
                }

                Rectangle {
                    implicitWidth: 1
                    implicitHeight: 20
                    color: Appearance.colors.colOutlineVariant
                }

                // Random wallpaper
                RippleButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: 16
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    downAction: () => {
                        if (root.totalCount > 0) {
                            const r = Math.floor(Math.random() * root.totalCount);
                            root.virtualIndex = r;
                            root.applyWallpaper(root.visibleWallpapers[r].filePath);
                        }
                    }
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "shuffle"
                        iconSize: 17
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledToolTip { text: Translation.tr("Random wallpaper") }
                }

                // Search toggle
                RippleButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: 16
                    toggled: root.searchOpen
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundToggled: Appearance.colors.colSecondaryContainer
                    downAction: () => {
                        root.searchOpen = !root.searchOpen;
                        if (root.searchOpen) searchField.forceActiveFocus();
                        else { root.searchQuery = ""; root.forceActiveFocus(); }
                    }
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "search"
                        iconSize: 17
                        color: root.searchOpen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                    StyledToolTip { text: Translation.tr("Filter wallpapers (Ctrl+F)") }
                }

                // Return to default Window View button
                RippleButton {
                    implicitHeight: 32
                    implicitWidth: winBtnRow.implicitWidth + 18
                    buttonRadius: 16
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    downAction: () => {
                        Qt.callLater(() => { Config.options.wallpaperSelector.simplifiedFan = false; });
                    }
                    contentItem: Row {
                        id: winBtnRow
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "web_asset"
                            iconSize: 16
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Window View")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer2
                        }
                    }
                    StyledToolTip { text: Translation.tr("Switch back to the default windowed selector") }
                }
            }
        }

        // Row 2: Quick filter / folder chips OR inline search input
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            visible: root.searchOpen || root.subFolders.length > 0 || root.canGoUpInWallpapers
            implicitWidth: Math.min(root.width - 60, (root.searchOpen ? 360 : chipsRow.implicitWidth + 16))
            implicitHeight: 34
            radius: 17
            color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.18)
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)

            MaterialTextField {
                id: searchField
                visible: root.searchOpen
                anchors.fill: parent
                anchors.margins: 2
                placeholderText: Translation.tr("Filter wallpapers by name...")
                text: root.searchQuery
                onTextChanged: {
                    root.searchQuery = text;
                    root.virtualIndex = 0;
                }
            }

            Row {
                id: chipsRow
                visible: !root.searchOpen
                anchors.centerIn: parent
                spacing: 6

                // Back button — ONLY visible when inside a subfolder of Wallpapers / Live Wallpapers (never climbs above root!)
                RippleButton {
                    visible: root.canGoUpInWallpapers
                    implicitHeight: 24
                    implicitWidth: upRow.implicitWidth + 14
                    buttonRadius: 12
                    colBackground: Appearance.colors.colPrimaryContainer
                    colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                    downAction: () => root.goUpInWallpapers()
                    contentItem: Row {
                        id: upRow
                        anchors.centerIn: parent
                        spacing: 3
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "arrow_back"
                            iconSize: 13
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Back")
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }
                }

                // Format chips (All / Static / Animated)
                Repeater {
                    model: [
                        { id: "all", label: Translation.tr("All"), dot: Appearance.colors.colPrimary },
                        { id: "static", label: Translation.tr("Static"), dot: Appearance.colors.colSecondary },
                        { id: "animated", label: Translation.tr("Animated"), dot: Appearance.colors.colTertiary }
                    ]
                    delegate: RippleButton {
                        required property var modelData
                        readonly property bool active: root.formatFilter === modelData.id
                        implicitHeight: 24
                        implicitWidth: fmtChipRow.implicitWidth + 16
                        buttonRadius: 12
                        toggled: active
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                        downAction: () => { root.formatFilter = modelData.id; root.virtualIndex = 0; }
                        contentItem: Row {
                            id: fmtChipRow
                            anchors.centerIn: parent
                            spacing: 5
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 7; height: 7; radius: 4
                                color: modelData.dot
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                font.pixelSize: 11
                                font.weight: active ? Font.DemiBold : Font.Normal
                                color: active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }

                // Subfolder quick-jump chips
                Repeater {
                    model: root.subFolders
                    delegate: RippleButton {
                        required property var modelData
                        implicitHeight: 24
                        implicitWidth: dirChipRow.implicitWidth + 16
                        buttonRadius: 12
                        colBackground: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.35)
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        downAction: () => {
                            Wallpapers.setDirectory(modelData.path);
                            root.virtualIndex = 0;
                        }
                        contentItem: Row {
                            id: dirChipRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "folder"
                                iconSize: 13
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.name
                                font.pixelSize: 11
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }
            }
        }
    }

    // ─── FULL-SCREEN STAGE (SLANTED FAN DECK OR ALT FULL-SCREEN VIEWS) ──────
    Item {
        id: deckStage
        z: 20
        readonly property bool edgeToEdgeFan: root.activeStyle === "fan"
        anchors {
            left: parent.left
            right: parent.right
            top: edgeToEdgeFan ? parent.top : topHeader.bottom
            bottom: edgeToEdgeFan ? parent.bottom : bottomBar.top
            topMargin: edgeToEdgeFan ? 0 : 12
            bottomMargin: edgeToEdgeFan ? 0 : 12
        }

        // Alternate full-screen styles (360° Radial Fan / Slice / Hex / Bubbles / Grid) — frameless over desktop!
        Loader {
            id: altStyleLoader
            anchors.fill: parent
            anchors.leftMargin: deckStage.edgeToEdgeFan ? 0 : 28
            anchors.rightMargin: deckStage.edgeToEdgeFan ? 0 : 28
            active: !root.isShowcaseStyle
            visible: active
            sourceComponent: {
                switch (root.activeStyle) {
                    case "fan":     return altFanComp;
                    case "slice":   return altSliceComp;
                    case "hex":     return altHexComp;
                    case "bubbles": return altBubbleComp;
                    case "grid":    return altGridComp;
                    default:        return null;
                }
            }
        }

        Component {
            id: altFanComp
            FanWallpaperView {
                onWallpaperSelected: path => root.applyWallpaper(path)
            }
        }
        Component {
            id: altSliceComp
            SliceWallpaperView {
                onWallpaperSelected: path => root.applyWallpaper(path)
            }
        }
        Component {
            id: altHexComp
            HexWallpaperView {
                columns: Math.max(3, Math.floor(deckStage.width / 370))
                onWallpaperSelected: path => root.applyWallpaper(path)
            }
        }
        Component {
            id: altBubbleComp
            BubbleWallpaperView {
                onWallpaperSelected: path => root.applyWallpaper(path)
            }
        }
        Component {
            id: altGridComp
            LocalWallpaperGrid {
                columns: Math.max(4, Math.floor(deckStage.width / 320))
                previewCellAspectRatio: 16 / 10
                onWallpaperSelected: path => root.applyWallpaper(path)
            }
        }

        readonly property real centerCardW: Math.min(285, Math.max(200, width * 0.145))
        readonly property real centerCardH: Math.min(580, Math.max(340, height * 0.84))
        readonly property real stepX: Math.min(185, Math.max(125, width * 0.095))
        readonly property int baseIndex: Math.round(root.virtualIndex)
        readonly property real fracShift: root.virtualIndex - baseIndex

        // Empty state message
        Rectangle {
            visible: root.isShowcaseStyle && root.totalCount === 0
            anchors.centerIn: parent
            implicitWidth: emptyLbl.implicitWidth + 36
            implicitHeight: 48
            radius: 24
            color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.12)
            StyledText {
                id: emptyLbl
                anchors.centerIn: parent
                text: Translation.tr("No matching wallpapers in this folder")
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.colors.colOnLayer1
            }
        }

        // Full-stage mouse drag & click handler for 360° Slanted Cascade Showcase
        MouseArea {
            id: showcaseMouse
            visible: root.isShowcaseStyle && root.totalCount > 0
            anchors.fill: parent
            z: 80
            cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

            property real pressX: 0
            property real lastX: 0
            property real velocityX: 0
            property real startVirtual: 0
            property bool movedAsDrag: false

            onPressed: mouse => {
                showcaseSnapAnim.stop();
                pressX = mouse.x;
                lastX = mouse.x;
                velocityX = 0;
                startVirtual = root.virtualIndex;
                movedAsDrag = false;
                root.dragging = true;
            }

            onPositionChanged: mouse => {
                if (!pressed || root.totalCount <= 1) return;
                const dx = mouse.x - pressX;
                velocityX = mouse.x - lastX;
                lastX = mouse.x;
                if (Math.abs(dx) > 6) movedAsDrag = true;
                if (movedAsDrag) {
                    root.virtualIndex = startVirtual - (dx / Math.max(100, deckStage.stepX));
                }
            }

            onReleased: mouse => {
                root.dragging = false;
                if (root.totalCount <= 0) return;
                if (movedAsDrag) {
                    const kick = Math.max(-2.5, Math.min(2.5, -velocityX * 0.05));
                    showcaseSnapAnim.to = Math.round(root.virtualIndex + kick);
                    showcaseSnapAnim.start();
                } else {
                    const relX = mouse.x - (deckStage.width / 2);
                    const approxOffset = Math.round(relX / Math.max(100, deckStage.stepX));
                    const half = root.effectiveHalfSpan;
                    const clamped = Math.max(-half, Math.min(half, approxOffset));
                    if (clamped === 0) root.activateCurrent();
                    else root.moveSelection(clamped);
                }
            }

            onCanceled: {
                root.dragging = false;
                showcaseSnapAnim.to = Math.round(root.virtualIndex);
                showcaseSnapAnim.start();
            }
        }

        Repeater {
            model: root.isShowcaseStyle ? root.showcaseSlotCount : 0

            delegate: Item {
                id: cardSlot
                required property int index // persistent ring-buffer ID: 0 .. showcaseSlotCount-1
                readonly property int ringDiff: root.showcaseSlotCount > 0
                    ? (((index - deckStage.baseIndex) % root.showcaseSlotCount) + root.showcaseSlotCount) % root.showcaseSlotCount
                    : 0
                readonly property int slotOffset: ringDiff > root.effectiveHalfSpan ? (ringDiff - root.showcaseSlotCount) : ringDiff
                readonly property int itemIdx: root.wrapIndex(deckStage.baseIndex + slotOffset)
                readonly property var entry: root.visibleWallpapers[itemIdx]
                readonly property string fileName: entry?.fileName ?? ""
                readonly property string filePath: entry?.filePath ?? ""
                readonly property bool isAnimated: Boolean(entry?.isAnimated)

                readonly property real offset: slotOffset - deckStage.fracShift
                readonly property real absOffset: Math.abs(offset)
                readonly property bool isCenter: absOffset < 0.35

                // Dramatic center card stepping down gracefully across the entire screen
                readonly property real cardScale: Math.max(0.54, 1.0 - absOffset * 0.095)

                width: deckStage.centerCardW * cardScale
                height: deckStage.centerCardH * cardScale

                // Spread edge-to-edge with slight perspective compression at outer edges
                // (+ height * 0.0375 compensates for the -0.075 horizontal shear so center card sits dead-center)
                x: (deckStage.width - width) / 2
                    + height * 0.0375
                    + offset * deckStage.stepX * (1.0 - absOffset * 0.03)
                y: (deckStage.height - height) / 2
                    + absOffset * 10
                    - (isCenter ? 10 : 0)
                z: Math.round(50 - absOffset * 6)
                opacity: Math.max(0.55, 1.0 - absOffset * 0.085)

                // Iconic sleek slant (matches the cascading slanted card deck aesthetic!)
                transform: Matrix4x4 {
                    matrix: Qt.matrix4x4(
                        1, -0.075, 0, 0,
                        0,  1,     0, 0,
                        0,  0,     1, 0,
                        0,  0,     0, 1
                    )
                }

                // Soft elevation shadow on center & nearby cards
                Rectangle {
                    anchors.fill: cardBody
                    anchors.margins: -3
                    radius: cardBody.radius + 3
                    color: cardSlot.isCenter ? "#66000000" : "#38000000"
                    z: -1
                }

                Rectangle {
                    id: cardBody
                    anchors.fill: parent
                    radius: 18
                    color: Appearance.colors.colLayer2
                    border.width: cardSlot.isCenter ? 2.5 : 0
                    border.color: Qt.lighter(Appearance.colors.colPrimary, 1.35)
                    clip: true

                    Item {
                        anchors.fill: parent
                        anchors.margins: cardBody.border.width
                        layer.enabled: true
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                width: cardBody.width - cardBody.border.width * 2
                                height: cardBody.height - cardBody.border.width * 2
                                radius: Math.max(4, cardBody.radius - cardBody.border.width)
                            }
                        }

                        Image {
                            id: cardImg
                            anchors.fill: parent
                            property bool failedOnce: false
                            property string lastPath: ""
                            source: {
                                if (!cardSlot.filePath) return "";
                                if (failedOnce && lastPath === cardSlot.filePath) return "";
                                return Wallpapers.displayPathFor(cardSlot.filePath);
                            }
                            onSourceChanged: {
                                if (cardSlot.filePath !== lastPath) {
                                    lastPath = cardSlot.filePath;
                                    failedOnce = false;
                                }
                            }
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 480
                            sourceSize.height: 760
                            asynchronous: true
                            cache: false
                            onStatusChanged: {
                                if (status === Image.Error && !failedOnce) {
                                    failedOnce = true;
                                }
                            }
                        }

                        MaterialSymbol {
                            visible: cardImg.failedOnce || cardImg.status === Image.Error
                            anchors.centerIn: parent
                            text: cardSlot.isAnimated ? "movie" : "image"
                            iconSize: 44
                            color: Appearance.colors.colSubtext
                        }

                        // Subtle dim on non-focused side cards so the center card pops
                        Rectangle {
                            anchors.fill: parent
                            color: cardSlot.isCenter ? "transparent" : "#24000000"
                        }

                        // Animated / Video badge at top-right
                        Rectangle {
                            visible: cardSlot.isAnimated
                            anchors {
                                top: parent.top
                                right: parent.right
                                margins: 10
                            }
                            implicitWidth: 26
                            implicitHeight: 26
                            radius: 13
                            color: "#99000000"
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "play_arrow"
                                iconSize: 16
                                color: "#ffffff"
                            }
                        }

                        // Bottom filename pill on center card
                        Rectangle {
                            visible: cardSlot.isCenter
                            anchors {
                                horizontalCenter: parent.horizontalCenter
                                bottom: parent.bottom
                                bottomMargin: 12
                            }
                            implicitWidth: Math.min(parent.width - 24, nameLbl.implicitWidth + 20)
                            implicitHeight: 26
                            radius: 13
                            color: "#bb141418"
                            border.width: 1
                            border.color: "#33ffffff"

                            StyledText {
                                id: nameLbl
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, parent.width - 14)
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideMiddle
                                text: cardSlot.fileName
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: "#ffffff"
                            }
                        }
                    }
                }
            }
        }
    }

    // ─── BOTTOM FLOATING CONTROLS PILL ───────────────────────────────────────
    Rectangle {
        id: bottomBar
        z: 60
        visible: root.activeStyle !== "fan"
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: 22
        }
        implicitWidth: bottomRow.implicitWidth + 22
        implicitHeight: 36
        radius: 18
        color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.16)
        border.width: 1
        border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.4)

        RowLayout {
            id: bottomRow
            anchors.centerIn: parent
            spacing: 10

            RippleButton {
                visible: root.isShowcaseStyle
                implicitWidth: 26
                implicitHeight: 26
                buttonRadius: 13
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer2Hover
                downAction: () => root.moveSelection(-1)
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "chevron_left"
                    iconSize: 18
                    color: Appearance.colors.colOnLayer1
                }
            }

            StyledText {
                visible: root.isShowcaseStyle
                text: root.totalCount > 0 ? `${root.currentIndex + 1} / ${root.totalCount}` : "0 / 0"
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.Medium
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colOnLayer1
            }

            RippleButton {
                visible: root.isShowcaseStyle
                implicitWidth: 26
                implicitHeight: 26
                buttonRadius: 13
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer2Hover
                downAction: () => root.moveSelection(1)
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "chevron_right"
                    iconSize: 18
                    color: Appearance.colors.colOnLayer1
                }
            }

            Rectangle {
                visible: root.isShowcaseStyle
                implicitWidth: 1
                implicitHeight: 16
                color: Appearance.colors.colOutlineVariant
            }

            // Dark/Light mode apply toggle
            RippleButton {
                implicitWidth: 26
                implicitHeight: 26
                buttonRadius: 13
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer2Hover
                downAction: () => {
                    const nextDark = !root.useDarkMode;
                    root.useDarkMode = nextDark;
                    Quickshell.execDetached([
                        Directories.wallpaperSwitchScriptPath,
                        "--mode", nextDark ? "dark" : "light",
                        "--noswitch"
                    ]);
                }
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.useDarkMode ? "dark_mode" : "light_mode"
                    iconSize: 16
                    color: Appearance.colors.colPrimary
                }
                StyledToolTip { text: root.useDarkMode ? Translation.tr("Apply with Dark scheme") : Translation.tr("Apply with Light scheme") }
            }

            StyledText {
                text: Translation.tr("Drag / Scroll / ← → · Click center or Enter to apply · Esc")
                font.pixelSize: 11
                color: Appearance.colors.colSubtext
            }
        }
    }
}
