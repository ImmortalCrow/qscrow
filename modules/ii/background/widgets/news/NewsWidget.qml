pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root
    configEntryName: "news"
    hoverEnabled: true

    readonly property real cardSpacing: 12
    readonly property real snapWidthCompact: 304
    readonly property real snapWidthMedium: 332
    readonly property real snapWidthWide: 468
    readonly property real snapWidthLarge: 492

    readonly property real snapHeightShort: 152
    readonly property real snapHeightMedium: 312
    readonly property real snapHeightTall: 468

    property string sizeMode: root.configEntry?.sizeMode ?? "2x2"
    property string previousCompactMode: "2x2"
    property string resizeStartMode: ""
    property real resizeStartHeight: root.widgetHeight

    readonly property bool isShort: root.sizeMode === "1x2" || root.sizeMode === "1x3"
    readonly property bool isWide: root.sizeMode === "1x3" || root.sizeMode === "2x3" || root.sizeMode === "3x3"
    readonly property bool isExpanded: root.sizeMode === "2x3" || root.sizeMode === "3x3"
    readonly property bool isTall: root.sizeMode === "3x3"

    property real widgetWidth: {
        switch (root.sizeMode) {
        case "1x2": return root.snapWidthCompact
        case "1x3": return root.snapWidthWide
        case "2x3": return root.snapWidthWide
        case "3x3": return root.snapWidthLarge
        default:    return root.snapWidthMedium // "2x2"
        }
    }

    property real widgetHeight: {
        switch (root.sizeMode) {
        case "1x2":
        case "1x3": return root.snapHeightShort
        case "3x3": return root.snapHeightTall
        default:    return root.snapHeightMedium // "2x2", "2x3"
        }
    }

    // Dynamic Matugen liquid-glass tokens matching StockWidget.qml
    // Semantic green/red reserved strictly for stock price % change & status dot
    readonly property color upColor: "#4ade80"
    readonly property color downColor: "#f87171"
    readonly property color accentColor: Appearance.colors.colPrimary
    readonly property color accentOnColor: Appearance.colors.colOnPrimary
    readonly property color textPrimary: Appearance.colors.colOnPrimaryContainer
    readonly property color textSecondary: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.72)
    readonly property color tileBg: Appearance.colors.colSurfaceVariant ?? ColorUtils.transparentize(Appearance.colors.colLayer0, 0.78)
    readonly property color tileBgHover: Qt.alpha(Appearance.colors.colPrimary, 0.16)
    readonly property color tileFg: Appearance.colors.colOnSurfaceVariant ?? Appearance.colors.colOnPrimaryContainer
    readonly property color tileFgMuted: Qt.alpha(root.tileFg, 0.68)
    readonly property color tileBorder: Qt.alpha(Appearance.colors.colOnPrimaryContainer, 0.08)
    readonly property color tileBorderHover: Qt.alpha(Appearance.colors.colPrimary, 0.48)
    readonly property color controlBg: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.78)
    readonly property color controlBgHover: Qt.alpha(Appearance.colors.colPrimary, 0.22)

    readonly property var quote: Stocks.quoteFor(News.ticker)
    readonly property bool hasQuote: (root.quote?.price ?? 0) > 0
    readonly property bool quotePositive: (root.quote?.change ?? 0) >= 0

    readonly property var visibleArticles: {
        const list = News.items ?? []
        if (root.isShort) return list.slice(0, 2)
        if (root.isTall) return list.slice(0, 18)
        if (root.sizeMode === "2x3") return list.slice(0, 12)
        return list.slice(0, 8)
    }

    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight

    draggable: placementStrategy === "free" && !Config.options.background.widgetsLocked

    Behavior on widgetWidth {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    Behavior on widgetHeight {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    function modeForDrag(dx, dy, startWidth) {
        if (root.resizeStartMode === "") {
            root.resizeStartMode = root.sizeMode
            root.resizeStartHeight = root.widgetHeight
        }
        const targetW = startWidth + dx
        const targetH = root.resizeStartHeight + dy
        const midW = (root.snapWidthMedium + root.snapWidthWide) * 0.5
        const midHShort = (root.snapHeightShort + root.snapHeightMedium) * 0.5
        const midHTall = (root.snapHeightMedium + root.snapHeightTall) * 0.5

        if (targetH < midHShort) {
            return targetW < midW ? "1x2" : "1x3"
        }
        if (targetH >= midHTall) {
            return "3x3"
        }
        return targetW < midW ? "2x2" : "2x3"
    }

    function toggleExpanded() {
        if (root.isExpanded) {
            const target = (root.previousCompactMode === "1x2" || root.previousCompactMode === "1x3" || root.previousCompactMode === "2x2")
                ? root.previousCompactMode
                : "2x2"
            root.sizeMode = target
            if (root.configEntry) {
                root.configEntry.sizeMode = target
                root.configEntry.expanded = false
            }
        } else {
            root.previousCompactMode = root.sizeMode
            root.sizeMode = "3x3"
            if (root.configEntry) {
                root.configEntry.sizeMode = "3x3"
                root.configEntry.expanded = true
            }
        }
    }

    function cyclePrimaryCategory() {
        const list = News.primaryCategories ?? News.categories ?? []
        if (list.length === 0) return
        const idx = list.findIndex(c => c.id === News.category)
        const next = list[(idx + 1 + list.length) % list.length]
        if (next?.id) News.setCategory(next.id)
    }

    function openNewsSidebar() {
        if (!Config.options.sidebar.news.enable) return
        GlobalStates.sidebarLeftOpen = true
        News.openSidebarRequested()
    }

    Component.onCompleted: {
        if (root.sizeMode === "1x2" || root.sizeMode === "1x3" || root.sizeMode === "2x2") {
            root.previousCompactMode = root.sizeMode
        }
        News.consumers++
        News.ensureFresh()
    }
    Component.onDestruction: {
        News.consumers = Math.max(0, News.consumers - 1)
    }

    WidgetCard {
        id: card
        implicitWidth: root.widgetWidth
        implicitHeight: root.widgetHeight
        widget: root

        ColumnLayout {
            anchors {
                fill: parent
                leftMargin: root.isShort ? 12 : 14
                rightMargin: root.isShort ? 12 : 14
                topMargin: root.isShort ? 10 : 12
                bottomMargin: root.isShort ? 10 : 12
            }
            spacing: root.isShort ? 6 : 8

            // 3-zone header: Left category title | Centered active-stock pill | Right controls
            Item {
                id: headerBar
                Layout.fillWidth: true
                Layout.preferredHeight: 28

                // Left zone: category icon + active feed title (constrained to never overlap center pill)
                Item {
                    id: leftZone
                    anchors {
                        left: parent.left
                        verticalCenter: parent.verticalCenter
                    }
                    height: parent.height
                    width: centerStockPill.visible
                        ? Math.max(0, centerStockPill.x - 6)
                        : Math.max(0, rightControls.x - 6)
                    clip: true

                    RowLayout {
                        id: leftHeaderRow
                        anchors {
                            left: parent.left
                            verticalCenter: parent.verticalCenter
                        }
                        width: parent.width
                        spacing: 5

                        MaterialSymbol {
                            text: News.offline ? "wifi_off" : News.activeFeedIcon
                            iconSize: 16
                            fill: 1
                            color: News.offline ? root.textSecondary : root.accentColor
                            Layout.alignment: Qt.AlignVCenter
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.isWide ? News.activeFeedLabel : News.activeFeedShortLabel
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Bold
                            color: root.textPrimary
                            elide: Text.ElideRight
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }

                    MouseArea {
                        id: titleCycleMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.cyclePrimaryCategory()
                    }

                    StyledToolTip {
                        extraVisibleCondition: titleCycleMouse.containsMouse
                        text: Translation.tr("%1 · Click to cycle category").arg(News.activeFeedLabel)
                    }
                }

                // Center zone: active-stock pill (strictly centered in widget header, dynamic Matugen tint)
                Rectangle {
                    id: centerStockPill
                    visible: News.trackStock && News.ticker.length > 0
                    anchors.centerIn: parent
                    implicitWidth: Math.min(headerBar.width * 0.44, stockPillRow.implicitWidth + 14)
                    implicitHeight: 24
                    radius: Appearance.rounding.full
                    color: News.isStockCategory
                        ? Qt.alpha(root.accentColor, 0.28)
                        : (stockPillMouse.containsMouse
                            ? Qt.alpha(root.accentColor, 0.24)
                            : root.tileBg)
                    border.width: 1
                    border.color: News.isStockCategory
                        ? Qt.alpha(root.accentColor, 0.85)
                        : Qt.alpha(root.accentColor, 0.45)

                    Behavior on color { ColorAnimation { duration: 130 } }
                    Behavior on border.color { ColorAnimation { duration: 130 } }

                    RowLayout {
                        id: stockPillRow
                        anchors.centerIn: parent
                        spacing: 4

                        Rectangle {
                            implicitWidth: 6
                            implicitHeight: 6
                            radius: 3
                            color: root.hasQuote
                                ? (root.quotePositive ? root.upColor : root.downColor)
                                : root.accentColor
                        }

                        StyledText {
                            text: Stocks.shortSymbol(News.ticker)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            color: root.textPrimary
                        }

                        StyledText {
                            visible: root.hasQuote && headerBar.width >= 272
                            text: Stocks.formatPercent(root.quote.changePercent)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            font.features: ({ "tnum": 1 })
                            color: root.quotePositive ? root.upColor : root.downColor
                        }

                        StyledText {
                            visible: (News.trackedTickers?.length ?? 0) > 1 && root.isWide
                            text: `+${News.trackedTickers.length - 1}`
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            color: root.textSecondary
                        }
                    }

                    MouseArea {
                        id: stockPillMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (News.isStockCategory) {
                                News.setCategory("markets")
                            } else {
                                News.setCategory("stocks")
                            }
                        }
                    }

                    StyledToolTip {
                        extraVisibleCondition: stockPillMouse.containsMouse
                        text: News.isStockCategory
                            ? Translation.tr("Viewing %1 stock news · Click for Markets").arg((News.trackedTickers ?? [News.ticker]).join(", "))
                            : Translation.tr("View %1 stock news").arg((News.trackedTickers ?? [News.ticker]).join(", "))
                    }
                }

                // Right zone: sidebar jump (wide), expand/collapse toggle, refresh
                RowLayout {
                    id: rightControls
                    anchors {
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: 4

                    Rectangle {
                        visible: root.isWide && Config.options.sidebar.news.enable
                        implicitWidth: 24
                        implicitHeight: 24
                        radius: Appearance.rounding.full
                        color: sidebarBtnMouse.containsMouse ? root.controlBgHover : root.controlBg
                        border.width: sidebarBtnMouse.containsMouse ? 1 : 0
                        border.color: Qt.alpha(root.accentColor, 0.45)

                        Behavior on color { ColorAnimation { duration: 130 } }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "dock_to_left"
                            iconSize: 15
                            color: sidebarBtnMouse.containsMouse ? root.accentColor : root.textPrimary
                        }

                        MouseArea {
                            id: sidebarBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openNewsSidebar()
                        }

                        StyledToolTip {
                            extraVisibleCondition: sidebarBtnMouse.containsMouse
                            text: Translation.tr("Open News sidebar")
                        }
                    }

                    Rectangle {
                        implicitWidth: 24
                        implicitHeight: 24
                        radius: Appearance.rounding.full
                        color: expandBtnMouse.containsMouse ? root.controlBgHover : root.controlBg
                        border.width: expandBtnMouse.containsMouse ? 1 : 0
                        border.color: Qt.alpha(root.accentColor, 0.45)

                        Behavior on color { ColorAnimation { duration: 130 } }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.isExpanded ? "close_fullscreen" : "open_in_full"
                            iconSize: 15
                            color: expandBtnMouse.containsMouse ? root.accentColor : root.textPrimary
                        }

                        MouseArea {
                            id: expandBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleExpanded()
                        }

                        StyledToolTip {
                            extraVisibleCondition: expandBtnMouse.containsMouse
                            text: root.isExpanded
                                ? Translation.tr("Collapse widget")
                                : Translation.tr("Expand widget")
                        }
                    }

                    Rectangle {
                        implicitWidth: 24
                        implicitHeight: 24
                        radius: Appearance.rounding.full
                        color: (refreshBtnMouse.containsMouse && !News.loading) ? root.controlBgHover : root.controlBg
                        border.width: (refreshBtnMouse.containsMouse && !News.loading) ? 1 : 0
                        border.color: Qt.alpha(root.accentColor, 0.45)
                        opacity: News.loading ? 0.45 : 1.0

                        Behavior on color { ColorAnimation { duration: 130 } }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "refresh"
                            iconSize: 15
                            color: (refreshBtnMouse.containsMouse && !News.loading) ? root.accentColor : root.textPrimary

                            RotationAnimation on rotation {
                                running: News.loading && root.visible
                                loops: Animation.Infinite
                                from: 0
                                to: 360
                                duration: 850
                                alwaysRunToEnd: true
                            }
                        }

                        MouseArea {
                            id: refreshBtnMouse
                            anchors.fill: parent
                            enabled: !News.loading
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: News.refresh(true)
                        }

                        StyledToolTip {
                            extraVisibleCondition: refreshBtnMouse.containsMouse
                            text: Translation.tr("Refresh %1").arg(News.activeFeedShortLabel)
                        }
                    }
                }
            }

            // Inline category tab strip (Business, Markets, Tech, Health, Stocks)
            Item {
                visible: !root.isShort
                Layout.fillWidth: true
                Layout.preferredHeight: 26

                Flickable {
                    id: catStripFlick
                    anchors.fill: parent
                    contentWidth: catStripRow.implicitWidth
                    contentHeight: height
                    clip: true
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds

                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: (event) => {
                            const delta = event.angleDelta.y !== 0 ? -event.angleDelta.y : -event.angleDelta.x
                            const maxScroll = Math.max(0, catStripFlick.contentWidth - catStripFlick.width)
                            catStripFlick.contentX = Math.max(0, Math.min(maxScroll, catStripFlick.contentX + delta * 0.5))
                        }
                    }

                    RowLayout {
                        id: catStripRow
                        height: catStripFlick.height
                        spacing: 5

                        Repeater {
                            model: News.primaryCategories
                            delegate: Rectangle {
                                id: catPill
                                required property var modelData
                                readonly property bool isActive: News.category === modelData.id

                                Layout.preferredHeight: 24
                                implicitWidth: catPillInner.implicitWidth + 14
                                radius: Appearance.rounding.full
                                color: catPill.isActive
                                    ? root.accentColor
                                    : (catPillMouse.containsMouse
                                        ? Qt.alpha(root.accentColor, 0.20)
                                        : root.tileBg)
                                border.width: catPill.isActive ? 0 : 1
                                border.color: catPillMouse.containsMouse
                                    ? Qt.alpha(root.accentColor, 0.45)
                                    : root.tileBorder

                                Behavior on color { ColorAnimation { duration: 120 } }
                                Behavior on border.color { ColorAnimation { duration: 120 } }

                                RowLayout {
                                    id: catPillInner
                                    anchors.centerIn: parent
                                    spacing: 4

                                    MaterialSymbol {
                                        visible: root.isWide || catPill.isActive
                                        text: catPill.modelData.icon ?? "newspaper"
                                        iconSize: 12
                                        fill: catPill.isActive ? 1 : 0
                                        color: catPill.isActive ? root.accentOnColor : root.tileFgMuted
                                    }

                                    StyledText {
                                        text: catPill.modelData.shortName ?? catPill.modelData.name
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: catPill.isActive ? Font.Bold : Font.Medium
                                        color: catPill.isActive ? root.accentOnColor : root.tileFg
                                    }
                                }

                                MouseArea {
                                    id: catPillMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: News.setCategory(catPill.modelData.id)
                                }
                            }
                        }
                    }
                }
            }

            // Headlines feed area (scrollable in 2x2 / 2x3 / 3x3; clean 2-item list in 1x2 / 1x3)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Flickable {
                    id: feedFlick
                    anchors.fill: parent
                    visible: root.visibleArticles.length > 0
                    contentWidth: width
                    contentHeight: feedCol.implicitHeight
                    clip: true
                    interactive: !root.isShort && contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds

                    TouchpadScrollArea { flickable: feedFlick }

                    ColumnLayout {
                        id: feedCol
                        width: feedFlick.width
                        spacing: root.isShort ? 5 : 6

                        Repeater {
                            model: root.visibleArticles
                            delegate: Rectangle {
                                id: articleTile
                                required property var modelData
                                readonly property bool showSummary: root.isTall && (modelData.summary ?? "").length > 0
                                readonly property bool showTickerBadge: News.isStockCategory && (modelData.ticker ?? "").length > 0

                                Layout.fillWidth: true
                                implicitHeight: articleCol.implicitHeight + (root.isShort ? 10 : 14)
                                radius: Appearance.rounding.small
                                color: articleMouse.containsMouse ? root.tileBgHover : root.tileBg
                                border.width: 1
                                border.color: articleMouse.containsMouse ? root.tileBorderHover : root.tileBorder

                                Behavior on color { ColorAnimation { duration: 120 } }
                                Behavior on border.color { ColorAnimation { duration: 120 } }

                                ColumnLayout {
                                    id: articleCol
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        verticalCenter: parent.verticalCenter
                                        leftMargin: 10
                                        rightMargin: 10
                                    }
                                    spacing: root.isShort ? 1 : 3

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: articleTile.modelData.title ?? ""
                                        textFormat: Text.PlainText
                                        font.pixelSize: root.isTall ? Appearance.font.pixelSize.smallie : Appearance.font.pixelSize.smaller
                                        font.weight: Font.Medium
                                        color: root.tileFg
                                        wrapMode: root.isShort ? Text.NoWrap : Text.Wrap
                                        maximumLineCount: root.isShort ? 1 : 2
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        visible: articleTile.showSummary
                                        Layout.fillWidth: true
                                        text: articleTile.modelData.summary ?? ""
                                        textFormat: Text.PlainText
                                        font.pixelSize: 11
                                        color: root.tileFgMuted
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 5

                                        Rectangle {
                                            visible: articleTile.showTickerBadge
                                            implicitWidth: artTickLbl.implicitWidth + 8
                                            implicitHeight: 15
                                            radius: Appearance.rounding.full
                                            color: Qt.alpha(root.accentColor, 0.20)
                                            border.width: 1
                                            border.color: Qt.alpha(root.accentColor, 0.50)

                                            StyledText {
                                                id: artTickLbl
                                                anchors.centerIn: parent
                                                text: articleTile.modelData.ticker ?? ""
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: root.accentColor
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: [
                                                articleTile.modelData.source,
                                                News.relativeTime(articleTile.modelData.publishedMs)
                                            ].filter(Boolean).join(" · ")
                                            font.pixelSize: 10
                                            color: root.tileFgMuted
                                            elide: Text.ElideRight
                                        }

                                        MaterialSymbol {
                                            visible: !root.isShort && articleMouse.containsMouse
                                            text: "open_in_new"
                                            iconSize: 12
                                            color: root.accentColor
                                        }
                                    }
                                }

                                MouseArea {
                                    id: articleMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: News.openArticle(articleTile.modelData.url)
                                }
                            }
                        }
                    }
                }

                // Loading / Empty state
                ColumnLayout {
                    visible: root.visibleArticles.length === 0
                    anchors.centerIn: parent
                    width: parent.width - 20
                    spacing: 6

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: News.loading ? "progress_activity" : (News.offline ? "wifi_off" : News.activeFeedIcon)
                        iconSize: root.isShort ? 18 : 24
                        color: News.loading ? root.accentColor : root.textSecondary

                        RotationAnimation on rotation {
                            running: News.loading && root.visible && root.visibleArticles.length === 0
                            loops: Animation.Infinite
                            from: 0
                            to: 360
                            duration: 900
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: News.loading
                            ? Translation.tr("Loading %1…").arg(News.activeFeedShortLabel)
                            : (News.offline
                                ? Translation.tr("Offline — no cached %1 headlines").arg(News.activeFeedShortLabel)
                                : Translation.tr("No %1 headlines yet").arg(News.activeFeedShortLabel))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.textSecondary
                        wrapMode: Text.Wrap
                    }

                    Rectangle {
                        visible: !News.loading && !root.isShort
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: retryLbl.implicitWidth + 18
                        implicitHeight: 24
                        radius: Appearance.rounding.full
                        color: retryMouse.containsMouse
                            ? Qt.alpha(root.accentColor, 0.26)
                            : Qt.alpha(root.accentColor, 0.16)
                        border.width: 1
                        border.color: Qt.alpha(root.accentColor, 0.48)

                        StyledText {
                            id: retryLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Retry")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: root.accentColor
                        }

                        MouseArea {
                            id: retryMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: News.refresh(true)
                        }
                    }
                }
            }

            // Subtle footer bar on expanded sizes (shows feed meta + updated time)
            RowLayout {
                visible: root.isExpanded
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    implicitWidth: 6
                    implicitHeight: 6
                    radius: 3
                    color: News.offline ? root.downColor : root.accentColor
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const parts = [News.activeFeedLabel]
                        if (News.activeUpdatedMs > 0) parts.push(News.relativeTime(News.activeUpdatedMs))
                        const prov = News.providerLabel(News.activeProvider)
                        if (prov.length > 0) parts.push(prov)
                        return parts.join(" · ")
                    }
                    font.pixelSize: 10
                    color: root.textSecondary
                    elide: Text.ElideRight
                }

                StyledText {
                    text: Translation.tr("%1 stories").arg((News.items ?? []).length)
                    font.pixelSize: 10
                    font.weight: Font.Medium
                    color: root.textSecondary
                }
            }
        }

        ResizeHandler {
            z: 20
            anchorItem: card
            hoverActive: root.containsMouse
            locked: Config.options.background.widgetsLocked
            currentWidth: root.widgetWidth
            resizeMode: "diagonal"
            onResizedXY: (dx, dy, startWidth) => { root.sizeMode = root.modeForDrag(dx, dy, startWidth) }
            onResizeFinished: {
                root.resizeStartMode = ""
                if (root.configEntry) {
                    root.configEntry.sizeMode = root.sizeMode
                    root.configEntry.expanded = root.isExpanded
                }
            }
        }
    }
}
