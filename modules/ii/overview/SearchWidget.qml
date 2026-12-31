pragma ComponentBehavior: Bound

import Qt.labs.synchronizer
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item { // Wrapper
    id: root

    readonly property string xdgConfigHome: Directories.config
    readonly property int typingDebounceInterval: 200
    readonly property int typingResultLimit: 15 // Should be enough to cover the whole view

    property string searchingText: LauncherSearch.query
    readonly property bool isAiQuickMode: {
        const t = root.searchingText.trim();
        return t.startsWith("?") || /^ai(\s|$)/i.test(t);
    }
    readonly property string aiQuickPrompt: {
        const t = root.searchingText.trim();
        if (t.startsWith("?")) return t.slice(1).trim();
        if (/^ai\s+/i.test(t)) return t.replace(/^ai\s+/i, "").trim();
        return "";
    }
    property bool aiQuickSubmitted: false
    readonly property var aiLatestAssistantMsg: {
        const ids = Ai.messageIDs;
        for (let i = ids.length - 1; i >= 0; i--) {
            const msg = Ai.messageByID[ids[i]];
            if (msg && msg.role === "assistant") return msg;
        }
        return null;
    }
    readonly property bool isEmojiMode: !root.isAiQuickMode && (LauncherSearch.emojiTabActive
        || LauncherSearch.hasPrefix(root.searchingText, Config.options.search.prefix.emojis))
    property bool showResults: searchingText != ""
        || LauncherSearch.activeCategory === "media"
        || LauncherSearch.settingsTabActive
        || LauncherSearch.emojiTabActive
        || LauncherSearch.clipboardTabActive
    // The engine debounces the query and the list debounces the model, so the
    // empty row waits for both: otherwise it flashes on every keystroke.
    readonly property bool resultsSettled: LauncherSearch.resultQuery === LauncherSearch.query
        && !debounceTimer.running
    implicitWidth: searchWidgetContent.implicitWidth + Appearance.sizes.elevationMargin * 2
    implicitHeight: searchWidgetContent.implicitHeight + searchBar.verticalPadding * 2 + Appearance.sizes.elevationMargin * 2

    property Item previewItem: null
    property alias clipboardPopover: clipboardPopoverItem
    property alias searchBar: searchBarItem
    property alias resultsView: appResults
    property alias emptyState: emptyResults
    property alias tabs: categoryTabs
    property real previewAnchorY: 0
    property real previewMinY: 8
    property real previewMaxBottom: 100000
    readonly property bool previewOnRight: {
        const winWidth = root.Window.width
        const rightEdge = searchWidgetContent.x + searchWidgetContent.width
        const sceneRight = root.mapToItem(null, rightEdge, 0).x
        return sceneRight + clipboardPopover.arrowSize + clipboardPopover.maxContentWidth + 60 < winWidth
    }

    function updatePreviewAnchor() {
        if (!root.previewItem) return
        root.previewAnchorY = root.previewItem.mapToItem(root, 0, root.previewItem.height / 2).y
        const rootTop = root.mapToItem(null, 0, 0).y
        root.previewMinY = 10 - rootTop
        root.previewMaxBottom = root.Window.height - 10 - rootTop
    }

    Timer {
        id: previewDelay
        interval: 120
        onTriggered: {
            root.updatePreviewAnchor()
            clipboardPopover.entry = root.previewItem?.entry ?? null
        }
    }

    function setPreviewItem(item, selected) {
        const wantsPreview = selected && Config.options.search.clipboardPreviewPopup && (item.entry?.clipboard ?? false)
        if (wantsPreview) {
            root.previewItem = item
            previewDelay.interval = clipboardPopover.active ? 60 : 220
            previewDelay.restart()
        } else if (root.previewItem === item) {
            previewDelay.stop()
            previewCloseDelay.restart()
        }
        if (wantsPreview) previewCloseDelay.stop()
    }

    function resetPreview() {
        previewDelay.stop()
        previewCloseDelay.stop()
        root.previewItem = null
        clipboardPopover.reset()
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen) {
                LauncherSearch.setTabbedSearchActive(true)
            } else {
                LauncherSearch.setTabbedSearchActive(false)
                root.resetPreview()
                LauncherSearch.resetCategory()
                searchBar.searchInput.text = ""
                LauncherSearch.query = ""
                root.aiQuickSubmitted = false
                appResults.currentIndex = -1
            }
        }
    }

    Timer {
        id: previewCloseDelay
        interval: 220
        onTriggered: {
            if (clipboardPopover.hovered) return
            root.previewItem = null
            clipboardPopover.entry = null
        }
    }

    Connections {
        target: clipboardPopover
        function onHoveredChanged() {
            if (!clipboardPopover.hovered && root.previewItem) previewCloseDelay.restart()
        }
    }

    function focusFirstItem() {
        root.focusField();
    }

    // The keyboard cursor moves through the result list; focus stays in the
    // input so typing continues and Tab can keep applying highlighted rows.
    function focusNextItem() {
        if (appResults.count === 0)
            return;
        if (appResults.currentIndex < 0)
            appResults.currentIndex = 0;
        else
            appResults.incrementCurrentIndex();
    }

    function focusSearchInput() {
        root.focusField();
    }

    function focusField() {
        searchBar.forceFocus();
    }

    function disableExpandAnimation() {
        searchBar.animateWidth = false;
    }

    // Start fresh with an empty search input so the workspaces grid is immediately visible.
    function clearSearch() {
        searchBar.animateWidth = true;
        searchBar.searchInput.text = "";
        LauncherSearch.query = "";
        LauncherSearch.resetCategory();
        root.resetPreview();
        appResults.currentIndex = -1;
    }

    function restoreSearch() {
        root.clearSearch();
        searchBar.forceFocus();
    }

    function setSearchingText(text) {
        searchBar.searchInput.text = text;
        LauncherSearch.query = text;
    }

    // Tab fills the input with the option highlighted in the results list,
    // like fish/kitty. Arrows move the highlight; Tab never cycles by itself.
    function acceptHighlightedResult() {
        const item = appResults.currentItem;
        if (!root.showResults || !item || !item.itemName)
            return false;
        const nextText = LauncherSearch.acceptResultOption(item.itemName, item.itemIsDir);
        searchBar.searchInput.text = nextText;
        searchBar.searchInput.cursorPosition = nextText.length;
        root.focusSearchInput();
        return true;
    }

    // Enter activates the highlighted row rather than always the first one.
    // The accepted() signal belongs to the TextField, not to the RowLayout
    // wrapper -- connecting to the wrapper emitted the QML warning and the
    // handler never ran.
    Connections {
        target: searchBar.searchInput
        function onAccepted() {
            if (!root.showResults) return;
            if (root.isAiQuickMode) {
                if (root.aiQuickPrompt.length > 0 && !Ai.generating) {
                    root.aiQuickSubmitted = true;
                    Ai.sendUserMessage(root.aiQuickPrompt);
                }
                return;
            }
            if (root.isEmojiMode) {
                const idx = emojiGrid.currentIndex >= 0 ? emojiGrid.currentIndex : 0;
                const entry = resultModel.values[idx];
                if (entry && entry.execute) {
                    entry.execute();
                    GlobalStates.overviewOpen = false;
                }
                return;
            }
            if (appResults.currentItem && appResults.currentItem.clicked)
                appResults.currentItem.clicked();
        }
    }

    function handleTab(shift, control) {
        // Tab (and Shift+Tab / Ctrl+Tab) applies the highlighted option into
        // the search field; it never cycles keyboard focus.
        root.acceptHighlightedResult();
    }

    function handleArrowKey(key) {
        if (key === Qt.Key_Left || key === Qt.Key_Right) {
            categoryTabs.moveSelection(key === Qt.Key_Left ? -1 : 1);
            return;
        }
        if (root.isEmojiMode) {
            if (emojiGrid.count === 0) return;
            if (key === Qt.Key_Down) emojiGrid.moveCurrentIndexDown();
            else if (key === Qt.Key_Up) emojiGrid.moveCurrentIndexUp();
            return;
        }
        if (appResults.count === 0)
            return;
        if (key === Qt.Key_Down) {
            root.focusNextItem();
        } else if (key === Qt.Key_Up && appResults.currentIndex > 0) {
            appResults.decrementCurrentIndex();
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            root.handleTab(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier),
                           event.modifiers & Qt.ControlModifier);
            event.accepted = true;
            return;
        }

        if (event.key === Qt.Key_Left || event.key === Qt.Key_Right
            || event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            root.handleArrowKey(event.key);
            event.accepted = true;
            return;
        }

        // Prevent Esc and Backspace from registering
        if (event.key === Qt.Key_Escape)
            return;

        // Handle Backspace: focus and delete character if not focused
        if (event.key === Qt.Key_Backspace) {
            if (!searchBar.searchInput.activeFocus) {
                root.focusSearchInput();
                if (event.modifiers & Qt.ControlModifier) {
                    // Delete word before cursor
                    let text = searchBar.searchInput.text;
                    let pos = searchBar.searchInput.cursorPosition;
                    if (pos > 0) {
                        // Find the start of the previous word
                        let left = text.slice(0, pos);
                        let match = left.match(/(\s*\S+)\s*$/);
                        let deleteLen = match ? match[0].length : 1;
                        searchBar.searchInput.text = text.slice(0, pos - deleteLen) + text.slice(pos);
                        searchBar.searchInput.cursorPosition = pos - deleteLen;
                    }
                } else {
                    // Delete character before cursor if any
                    if (searchBar.searchInput.cursorPosition > 0) {
                        searchBar.searchInput.text = searchBar.searchInput.text.slice(0, searchBar.searchInput.cursorPosition - 1) + searchBar.searchInput.text.slice(searchBar.searchInput.cursorPosition);
                        searchBar.searchInput.cursorPosition -= 1;
                    }
                }
                // Always move cursor to end after programmatic edit
                searchBar.searchInput.cursorPosition = searchBar.searchInput.text.length;
                event.accepted = true;
            }
            // If already focused, let TextField handle it
            return;
        }

        // Only handle visible printable characters (ignore control chars, arrows, etc.)
        if (event.text && event.text.length === 1 && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Return && event.key !== Qt.Key_Delete && event.text.charCodeAt(0) >= 0x20) // ignore control chars like Backspace, Tab, etc.
        {
            if (!searchBar.searchInput.activeFocus) {
                root.focusSearchInput();
                // Insert the character at the cursor position
                searchBar.searchInput.text = searchBar.searchInput.text.slice(0, searchBar.searchInput.cursorPosition) + event.text + searchBar.searchInput.text.slice(searchBar.searchInput.cursorPosition);
                searchBar.searchInput.cursorPosition += 1;
                event.accepted = true;
            }
        }
    }

    StyledRectangularShadow {
        target: searchWidgetContent
    }

    DockContextMenu {
        id: appContextMenu
        anchorBelow: true
        popupVertical: true
    }

    ClipboardPopover {
        id: clipboardPopoverItem
        z: 50
        pointLeft: root.previewOnRight
        anchorX: root.previewOnRight ? searchWidgetContent.x + searchWidgetContent.width + 2 : searchWidgetContent.x - 2
        anchorY: root.previewAnchorY
        minY: root.previewMinY
        maxBottom: root.previewMaxBottom
    }
    Rectangle { // Background
        id: searchWidgetContent
        WindowGlass {
            anchors.fill: parent
            glassEnabled: (parent?.color.a ?? 0) > 0
            cardRadius: parent?.radius ?? 0
            tint: parent?.color ?? 'transparent'
        }
        anchors {
            top: parent.top
            horizontalCenter: parent.horizontalCenter
            topMargin: Appearance.sizes.elevationMargin
        }
        clip: true
        implicitWidth: columnLayout.implicitWidth
        implicitHeight: columnLayout.implicitHeight
        radius: searchBar.height / 2 + searchBar.verticalPadding
        color: Appearance.colors.colUiSurfaceContainer

        Behavior on implicitHeight {
            id: searchHeightBehavior
            enabled: GlobalStates.overviewOpen && root.showResults
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        ColumnLayout {
            id: columnLayout
            anchors {
                top: parent.top
                horizontalCenter: parent.horizontalCenter
            }
            spacing: 0

            // clip: true
            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: searchWidgetContent.width
                    height: searchWidgetContent.width
                    radius: searchWidgetContent.radius
                }
            }

            Item {
                id: searchBarWrapper
                Layout.fillWidth: true
                implicitWidth: searchBar.implicitWidth
                Layout.leftMargin: 10
                Layout.rightMargin: 4
                implicitHeight: searchBar.implicitHeight + 8

                SearchBar {
                    id: searchBarItem
                    property real verticalPadding: 4
                    anchors.fill: parent
                    onTabKey: (shift, control) => root.handleTab(shift, control)
                    onArrowKey: key => root.handleArrowKey(key)
                    Synchronizer on searchingText {
                        property alias source: root.searchingText
                    }
                }
            }

            Item {
                id: categoryTabsWrapper
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                implicitWidth: searchBar.implicitWidth - 20
                Layout.topMargin: 2
                Layout.bottomMargin: 4
                visible: GlobalStates.overviewOpen
                implicitHeight: categoryTabs.implicitHeight

                CategoryTabs {
                    id: categoryTabs
                    anchors.centerIn: parent
                    availableWidth: Math.max(260, searchBar.implicitWidth - 20)
                    onActivated: root.focusSearchInput()
                }
            }

            Rectangle {
                // Separator
                visible: root.showResults
                Layout.fillWidth: true
                height: 1
                color: Appearance.colors.colOutlineVariant
            }

            Item {
                id: resultsWrapper
                Layout.fillWidth: true
                implicitWidth: searchBar.implicitWidth
                visible: root.showResults
                implicitHeight: root.isAiQuickMode
                    ? Math.min(420, Math.max(120, aiQuickPanel.implicitHeight + 16))
                    : emptyResults.visible
                        ? emptyResults.implicitHeight + appResults.topMargin + appResults.bottomMargin
                        : root.isEmojiMode
                            ? Math.min(228, Math.max(52, emojiGrid.contentHeight + 16))
                            : Math.min(600, appResults.contentHeight + appResults.topMargin + appResults.bottomMargin)

                ScriptModel {
                    id: resultModel
                    objectProp: "key"
                }

                // Inline Launcher AI Quick-Answer panel (? <question> or ai <question>)
                ColumnLayout {
                    id: aiQuickPanel
                    visible: root.isAiQuickMode
                    anchors {
                        fill: parent
                        margins: 10
                    }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MaterialSymbol {
                            text: "neurology"
                            iconSize: 18
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Ai.generating
                                ? Translation.tr("Thinking with %1...").arg(Ai.getModel()?.name ?? "AI")
                                : Translation.tr("Quick AI · %1").arg(Ai.getModel()?.name ?? "AI")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer0
                            elide: Text.ElideRight
                        }
                        RippleButton {
                            visible: Ai.generating
                            implicitHeight: 26
                            implicitWidth: 64
                            buttonRadius: Appearance.rounding.verysmall
                            colBackground: Appearance.m3colors.m3error
                            downAction: () => Ai.stopGeneration()
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Stop")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.m3colors.m3onError
                            }
                        }
                        RippleButton {
                            visible: !Ai.generating && root.aiQuickSubmitted && (root.aiLatestAssistantMsg?.content ?? "").length > 0
                            implicitHeight: 26
                            implicitWidth: 58
                            buttonRadius: Appearance.rounding.verysmall
                            colBackground: Appearance.colors.colLayer2
                            downAction: () => {
                                const txt = root.aiLatestAssistantMsg?.content ?? "";
                                if (txt) Quickshell.clipboardText = txt;
                            }
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Copy")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                        RippleButton {
                            implicitHeight: 26
                            implicitWidth: 96
                            buttonRadius: Appearance.rounding.verysmall
                            colBackground: Appearance.colors.colPrimaryContainer
                            downAction: () => {
                                GlobalStates.overviewOpen = false;
                                GlobalStates.sidebarLeftOpen = true;
                            }
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Open Sidebar")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 64
                        Layout.maximumHeight: 330
                        clip: true
                        contentHeight: aiQuickText.implicitHeight
                        contentWidth: width

                        StyledText {
                            id: aiQuickText
                            width: parent.width
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnLayer0
                            text: {
                                if (!root.aiQuickSubmitted) {
                                    if (!Ai.currentModelHasApiKey) {
                                        return Translation.tr("No API key set for %1. Click \"Open Sidebar\" to pick a model or set your key.").arg(Ai.getModel()?.name ?? "this model");
                                    }
                                    return root.aiQuickPrompt.length > 0
                                        ? Translation.tr("Press Enter to ask: \"%1\"").arg(root.aiQuickPrompt)
                                        : Translation.tr("Type a question after ? or ai and press Enter...");
                                }
                                const msg = root.aiLatestAssistantMsg;
                                if (!msg) return Translation.tr("Waiting for response...");
                                const raw = (msg.content ?? "").replace(/<think>[\s\S]*?<\/think>/g, "").trim();
                                return raw.length > 0 ? raw : (Ai.generating ? Translation.tr("Thinking...") : Translation.tr("Empty response."));
                            }
                        }
                    }
                }

                Item {
                    id: emptyResults
                    anchors.fill: parent
                    visible: !root.isAiQuickMode && root.showResults && resultModel.values.length === 0 && root.resultsSettled
                    implicitHeight: emptyColumn.implicitHeight + 32

                    Column {
                        id: emptyColumn
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol {
                            anchors.horizontalCenter: parent.horizontalCenter
                            iconSize: 28
                            text: "search_off"
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                        StyledText {
                            text: Translation.tr("No results found")
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                }

                // Compact Emojis / Unicode & Nerd Font Glyphs switcher
                Row {
                    id: emojiModeBar
                    visible: root.isEmojiMode
                    anchors {
                        top: parent.top
                        horizontalCenter: parent.horizontalCenter
                        topMargin: 6
                    }
                    spacing: 6

                    Repeater {
                        model: [
                            { id: "emojis", label: Translation.tr("Emojis"), icon: "add_reaction" },
                            { id: "glyphs", label: Translation.tr("Glyphs & Symbols"), icon: "code" }
                        ]
                        delegate: RippleButton {
                            id: subModeBtn
                            required property var modelData
                            implicitHeight: 26
                            implicitWidth: subModeRow.implicitWidth + 18
                            buttonRadius: 13
                            toggled: LauncherSearch.emojiSubMode === subModeBtn.modelData.id
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                            colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                            onClicked: LauncherSearch.emojiSubMode = subModeBtn.modelData.id
                            contentItem: Row {
                                id: subModeRow
                                anchors.centerIn: parent
                                spacing: 5
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: subModeBtn.modelData.icon
                                    iconSize: 14
                                    color: subModeBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: subModeBtn.modelData.label
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: subModeBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                                }
                            }
                        }
                    }
                }

                // Compact icon-only Emoji & Glyph Grid (no text descriptions, dense rows)
                GridView {
                    id: emojiGrid
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: emojiModeBar.bottom
                        bottom: parent.bottom
                        margins: 8
                        topMargin: 4
                    }
                    clip: true
                    visible: root.isEmojiMode && resultModel.values.length > 0
                    readonly property int cols: Math.max(8, Math.floor(width / 36))
                    cellWidth: cols > 0 ? Math.floor(width / cols) : 36
                    cellHeight: 36
                    model: root.isEmojiMode ? resultModel : null

                    TouchpadScrollArea { flickable: emojiGrid }

                    delegate: Item {
                        id: emojiTile
                        required property var modelData
                        required property int index
                        width: emojiGrid.cellWidth
                        height: emojiGrid.cellHeight
                        readonly property bool selected: emojiGrid.currentIndex === index

                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.min(parent.width - 4, 32)
                            height: 32
                            radius: Appearance.rounding.small
                            color: emojiTile.selected
                                ? Appearance.colors.colPrimaryContainer
                                : (emojiMouse.containsMouse ? Appearance.colors.colLayer2 : "transparent")

                            StyledText {
                                anchors.centerIn: parent
                                text: emojiTile.modelData?.iconName ?? ""
                                font.family: LauncherSearch.emojiSubMode === "glyphs"
                                    ? Appearance.font.family.monospace
                                    : Appearance.font.family.main
                                font.pixelSize: LauncherSearch.emojiSubMode === "glyphs" ? 18 : 20
                                color: emojiTile.selected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer0
                            }
                        }

                        MouseArea {
                            id: emojiMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: emojiGrid.currentIndex = emojiTile.index
                            onClicked: {
                                if (emojiTile.modelData?.execute)
                                    emojiTile.modelData.execute();
                                GlobalStates.overviewOpen = false;
                            }
                            StyledToolTip {
                                visible: emojiMouse.containsMouse && (emojiTile.modelData?.name ?? "").length > 0
                                text: emojiTile.modelData?.name ?? ""
                            }
                        }
                    }
                }

                ListView { // App results
                id: appResults
                anchors.fill: parent
                clip: true
                visible: !root.isAiQuickMode && !root.isEmojiMode && appResults.count > 0
                topMargin: 10
                bottomMargin: 10
                spacing: 2
                activeFocusOnTab: false
                highlightMoveDuration: 100

                onFocusChanged: {
                    if (focus && appResults.currentIndex < 0)
                        appResults.currentIndex = 0;
                }
                onContentYChanged: root.updatePreviewAnchor()

                TouchpadScrollArea { flickable: appResults }

                Connections {
                    target: root
                    function onSearchingTextChanged() {
                        if (appResults.count > 0)
                            appResults.currentIndex = 0;
                    }
                }

                // A model replacement can leave currentIndex stale (or -1), so
                // reselect the first row after every update to keep keyboard
                // navigation anchored at the top of the fresh result list.
                function resetSelection() {
                    appResults.currentIndex = 0;
                    emojiGrid.currentIndex = 0;
                }

                Timer {
                    id: debounceTimer
                    interval: root.typingDebounceInterval
                    onTriggered: {
                        resultModel.values = LauncherSearch.tabResults ?? [];
                        appResults.resetSelection();
                    }
                }

                Connections {
                    target: LauncherSearch
                    function onTabResultsChanged() {
                        const list = LauncherSearch.tabResults ?? [];
                        resultModel.values = root.isEmojiMode ? list : list.slice(0, root.typingResultLimit);
                        appResults.resetSelection();
                        debounceTimer.restart();
                    }
                }

                model: root.isEmojiMode ? null : resultModel

                delegate: SearchItem {
                    id: searchItem
                    // The selectable item for each search result
                    required property var modelData
                    anchors.left: parent?.left
                    anchors.right: parent?.right
                    entry: modelData
                    contextMenu: appContextMenu
                    onSelectedChanged: root.setPreviewItem(searchItem, selected)
                    onHoveredChanged: root.setPreviewItem(searchItem, searchItem.hovered)
                    Component.onDestruction: root.setPreviewItem(searchItem, false)
                    query: StringUtils.cleanOnePrefix(root.searchingText, [Config.options.search.prefix.action, Config.options.search.prefix.app, Config.options.search.prefix.clipboard, Config.options.search.prefix.emojis, Config.options.search.prefix.symbols, Config.options.search.prefix.math, Config.options.search.prefix.shellCommand, Config.options.search.prefix.webSearch])

                }
            }
            }
        }
    }
}
