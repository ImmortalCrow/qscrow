pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item {
    id: root

    property string searchQuery: ""
    property bool editingTicker: false
    property string tickerError: ""

    // Dynamic Matugen translucent glass palette matching WindowGlass / StockWidget / SidebarLeft
    // Semantic green/red reserved strictly for stock price % change & quote trend indicators
    readonly property color upColor: "#4ade80"
    readonly property color downColor: "#f87171"
    readonly property color accentColor: Appearance.colors.colPrimary
    readonly property color accentOnColor: Appearance.colors.colOnPrimary
    readonly property color textPrimary: Appearance.colors.colOnLayer1
    readonly property color textOnCard: Appearance.colors.colOnLayer2
    readonly property color textSecondary: Appearance.colors.colSubtext
    readonly property color glassSurface: Appearance.colors.colLayer2
    readonly property color glassSurfaceHover: Appearance.colors.colLayer2Hover
    readonly property color glassChipBg: Appearance.colors.colLayer1
    readonly property color glassChipHover: Appearance.colors.colLayer2Hover
    readonly property color glassBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)
    readonly property color glassBorderAccent: Qt.alpha(Appearance.colors.colPrimary, 0.55)

    readonly property var quote: Stocks.quoteFor(News.ticker)
    readonly property bool hasQuote: (root.quote?.price ?? 0) > 0
    readonly property bool quotePositive: (root.quote?.change ?? 0) >= 0

    readonly property var filteredHeadlines: {
        const q = root.searchQuery.trim().toLowerCase()
        const list = News.items ?? []
        if (q.length === 0) return list
        return list.filter(item =>
            (item.title ?? "").toLowerCase().includes(q)
            || (item.source ?? "").toLowerCase().includes(q)
            || (item.summary ?? "").toLowerCase().includes(q)
            || (item.ticker ?? "").toLowerCase().includes(q)
        )
    }

    readonly property var quickTickers: {
        const base = Array.from(Stocks.watchlist ?? ["NVDA", "AAPL", "MSFT", "TSLA", "GOOGL", "AMD"])
        const active = News.trackedTickers ?? [News.ticker]
        for (let i = active.length - 1; i >= 0; i--) {
            const sym = active[i]
            if (sym && !base.includes(sym)) base.unshift(sym)
        }
        if (!base.includes("NVDA")) base.unshift("NVDA")
        return base.slice(0, 8)
    }

    function statusSubtitle() {
        if (News.loading) return Translation.tr("Updating %1…").arg(News.activeFeedShortLabel)
        const parts = [News.activeFeedLabel]
        if (News.activeUpdatedMs > 0) {
            parts.push(News.relativeTime(News.activeUpdatedMs))
        }
        const prov = News.providerLabel(News.activeProvider)
        if (prov.length > 0) {
            parts.push(prov)
        }
        if (News.offline) parts.push(Translation.tr("Offline"))
        else if (News.rateLimited) parts.push(Translation.tr("Rate limited"))
        else if (News.fromCache && News.stale) parts.push(Translation.tr("Cached"))
        return parts.join(" · ")
    }

    function applyTickerInput() {
        const cleaned = News.normalizeTicker(tickerField.text)
        if (!cleaned) {
            root.tickerError = Translation.tr("Enter a valid symbol (e.g. NVDA, AAPL, BTC-USD)")
            return
        }
        root.tickerError = ""
        if (News.syncWithStocks) {
            News.setSyncWithStocks(false)
        }
        News.setTicker(cleaned)
        root.editingTicker = false
    }

    Component.onCompleted: {
        News.consumers++
        News.ensureFresh()
    }
    Component.onDestruction: {
        News.consumers = Math.max(0, News.consumers - 1)
    }
    onVisibleChanged: {
        if (visible) News.ensureFresh()
    }

    StyledFlickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.implicitHeight + 24
        clip: true

        ColumnLayout {
            id: content
            x: 12
            y: 12
            width: flick.width - 24
            spacing: 12

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    implicitWidth: 40
                    implicitHeight: 40
                    radius: 13
                    color: Qt.alpha(root.accentColor, 0.18)
                    border.width: 1
                    border.color: Qt.alpha(root.accentColor, 0.45)

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: News.activeFeedIcon
                        iconSize: 22
                        fill: 1
                        color: root.accentColor
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    StyledText {
                        Layout.fillWidth: true
                        text: News.activeFeedLabel
                        font.pixelSize: Appearance.font.pixelSize.larger
                        font.family: Appearance.font.family.title
                        font.weight: Font.Bold
                        color: root.textPrimary
                        elide: Text.ElideRight
                    }
                    StyledText {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: root.statusSubtitle()
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.textSecondary
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    implicitWidth: 36
                    implicitHeight: 36
                    radius: 18
                    color: (refreshBtnMouse.containsMouse && !News.loading)
                        ? Qt.alpha(root.accentColor, 0.22)
                        : root.glassChipBg
                    border.width: 1
                    border.color: (refreshBtnMouse.containsMouse && !News.loading)
                        ? Qt.alpha(root.accentColor, 0.55)
                        : root.glassBorder
                    opacity: News.loading ? 0.65 : 1.0

                    Behavior on color { ColorAnimation { duration: 120 } }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "refresh"
                        iconSize: 18
                        color: refreshBtnMouse.containsMouse ? root.accentColor : root.textPrimary

                        RotationAnimation on rotation {
                            running: News.loading && root.visible
                            loops: Animation.Infinite
                            from: 0
                            to: 360
                            duration: 900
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
                        text: Translation.tr("Refresh %1 headlines").arg(News.activeFeedShortLabel)
                    }
                }
            }

            // Category chips strip (Business, Markets, Tech, Health, Selected Stocks, Top, ...)
            Flickable {
                id: catFlick
                Layout.fillWidth: true
                implicitHeight: 34
                contentWidth: catRow.implicitWidth
                contentHeight: height
                clip: true
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (event) => {
                        const delta = event.angleDelta.y !== 0 ? -event.angleDelta.y : -event.angleDelta.x
                        const maxScroll = Math.max(0, catFlick.contentWidth - catFlick.width)
                        catFlick.contentX = Math.max(0, Math.min(maxScroll, catFlick.contentX + delta * 0.5))
                    }
                }

                RowLayout {
                    id: catRow
                    height: catFlick.height
                    spacing: 6

                    Repeater {
                        model: News.categories
                        delegate: Rectangle {
                            id: chip
                            required property var modelData
                            readonly property bool isActive: News.category === modelData.id

                            implicitHeight: 32
                            implicitWidth: chipRow.implicitWidth + 20
                            radius: Appearance.rounding.full
                            color: chip.isActive
                                ? root.accentColor
                                : (chipMouse.containsMouse ? root.glassChipHover : root.glassChipBg)
                            border.width: chip.isActive ? 0 : 1
                            border.color: chipMouse.containsMouse
                                ? Qt.alpha(root.accentColor, 0.45)
                                : root.glassBorder

                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on border.color { ColorAnimation { duration: 120 } }

                            RowLayout {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    visible: (chip.modelData.icon ?? "") !== ""
                                    text: chip.modelData.icon ?? "newspaper"
                                    iconSize: 15
                                    fill: chip.isActive ? 1 : 0
                                    color: chip.isActive ? root.accentOnColor : root.textSecondary
                                }

                                StyledText {
                                    text: chip.modelData.shortName ?? chip.modelData.name
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: chip.isActive ? Font.DemiBold : Font.Normal
                                    color: chip.isActive ? root.accentOnColor : root.textPrimary
                                }
                            }

                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: News.setCategory(chip.modelData.id)
                            }
                        }
                    }
                }
            }

            // Compact active-stock jump pill when browsing non-stock categories (never injects stock articles!)
            Rectangle {
                visible: !News.isStockCategory && News.trackStock && News.ticker.length > 0
                Layout.fillWidth: true
                implicitHeight: 40
                radius: Appearance.rounding.normal
                color: stockStripMouse.containsMouse ? root.glassSurfaceHover : root.glassSurface
                border.width: 1
                border.color: stockStripMouse.containsMouse ? root.glassBorderAccent : root.glassBorder

                Behavior on color { ColorAnimation { duration: 120 } }
                Behavior on border.color { ColorAnimation { duration: 120 } }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 10
                        rightMargin: 10
                    }
                    spacing: 8

                    Rectangle {
                        implicitWidth: quickStockPillRow.implicitWidth + 14
                        implicitHeight: 24
                        radius: Appearance.rounding.full
                        color: Qt.alpha(root.accentColor, 0.18)
                        border.width: 1
                        border.color: Qt.alpha(root.accentColor, 0.50)

                        RowLayout {
                            id: quickStockPillRow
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
                                color: root.accentColor
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.hasQuote
                            ? `${Stocks.formatPrice(root.quote.price, root.quote.currency)}  ${Stocks.formatPercent(root.quote.changePercent)}`
                            : Translation.tr("Tracked stock: %1").arg((News.trackedTickers ?? [News.ticker]).join(", "))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        font.features: ({ "tnum": 1 })
                        color: root.hasQuote
                            ? (root.quotePositive ? root.upColor : root.downColor)
                            : root.textOnCard
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        spacing: 3
                        StyledText {
                            text: Translation.tr("Stock News")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Medium
                            color: root.accentColor
                        }
                        MaterialSymbol {
                            text: "arrow_forward"
                            iconSize: 13
                            color: root.accentColor
                        }
                    }
                }

                MouseArea {
                    id: stockStripMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: News.setCategory("stocks")
                }
            }

            // Full Tracked Stocks Controls Card (shown ONLY when viewing the Selected Stocks feed)
            Rectangle {
                visible: News.isStockCategory
                Layout.fillWidth: true
                implicitHeight: stockCardCol.implicitHeight + 22
                radius: Appearance.rounding.large
                color: root.glassSurface
                border.width: 1
                border.color: Qt.alpha(root.accentColor, 0.38)

                ColumnLayout {
                    id: stockCardCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 11
                    }
                    spacing: 9

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MaterialSymbol {
                            text: "candlestick_chart"
                            iconSize: 18
                            color: root.accentColor
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                text: News.syncWithStocks
                                    ? Translation.tr("Synced with Pinned Stocks")
                                    : Translation.tr("Custom Stock Feed")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.textOnCard
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: (News.trackedTickers ?? [News.ticker]).join(" · ")
                                font.pixelSize: 10
                                color: root.textSecondary
                                elide: Text.ElideRight
                            }
                        }

                        // Sync with Stocks toggle pill
                        Rectangle {
                            implicitWidth: syncRow.implicitWidth + 14
                            implicitHeight: 26
                            radius: Appearance.rounding.full
                            color: News.syncWithStocks
                                ? Qt.alpha(root.accentColor, 0.22)
                                : (syncMouse.containsMouse ? root.glassChipHover : root.glassChipBg)
                            border.width: 1
                            border.color: News.syncWithStocks
                                ? Qt.alpha(root.accentColor, 0.65)
                                : root.glassBorder

                            RowLayout {
                                id: syncRow
                                anchors.centerIn: parent
                                spacing: 4
                                MaterialSymbol {
                                    text: News.syncWithStocks ? "sync" : "edit"
                                    iconSize: 13
                                    color: News.syncWithStocks ? root.accentColor : root.textSecondary
                                }
                                StyledText {
                                    text: News.syncWithStocks ? Translation.tr("Synced") : Translation.tr("Custom")
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: News.syncWithStocks ? root.accentColor : root.textPrimary
                                }
                            }

                            MouseArea {
                                id: syncMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: News.setSyncWithStocks(!News.syncWithStocks)
                            }
                        }

                        // Ticker search / edit button
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 28
                            radius: 14
                            color: editTickMouse.containsMouse ? Qt.alpha(root.accentColor, 0.22) : root.glassChipBg
                            border.width: 1
                            border.color: root.editingTicker ? Qt.alpha(root.accentColor, 0.65) : root.glassBorder

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: root.editingTicker ? "close" : "search"
                                iconSize: 15
                                color: root.editingTicker ? root.accentColor : root.textPrimary
                            }

                            MouseArea {
                                id: editTickMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.editingTicker = !root.editingTicker
                                    if (root.editingTicker) {
                                        tickerField.text = News.ticker
                                        root.tickerError = ""
                                        Qt.callLater(() => tickerField.forceActiveFocus())
                                    }
                                }
                            }
                        }
                    }

                    // Active tracked ticker live quote pills
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: News.trackedTickers ?? [News.ticker]
                            delegate: Rectangle {
                                id: activeSymPill
                                required property string modelData
                                readonly property var q: Stocks.quoteFor(modelData)
                                readonly property bool hasP: (q?.price ?? 0) > 0
                                readonly property bool isUp: (q?.change ?? 0) >= 0

                                implicitWidth: activeSymRow.implicitWidth + 14
                                implicitHeight: 26
                                radius: Appearance.rounding.full
                                color: Qt.alpha(root.accentColor, 0.16)
                                border.width: 1
                                border.color: Qt.alpha(root.accentColor, 0.45)

                                RowLayout {
                                    id: activeSymRow
                                    anchors.centerIn: parent
                                    spacing: 5

                                    StyledText {
                                        text: Stocks.shortSymbol(activeSymPill.modelData)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: root.accentColor
                                    }
                                    StyledText {
                                        visible: activeSymPill.hasP
                                        text: Stocks.formatCompactPrice(activeSymPill.q.price, activeSymPill.q.currency)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Medium
                                        font.features: ({ "tnum": 1 })
                                        color: root.textOnCard
                                    }
                                    StyledText {
                                        visible: activeSymPill.hasP
                                        text: Stocks.formatPercent(activeSymPill.q.changePercent)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.DemiBold
                                        font.features: ({ "tnum": 1 })
                                        color: activeSymPill.isUp ? root.upColor : root.downColor
                                    }
                                }
                            }
                        }
                    }

                    // Inline custom ticker input + quick presets
                    ColumnLayout {
                        visible: root.editingTicker
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            MaterialTextField {
                                id: tickerField
                                Layout.fillWidth: true
                                placeholderText: Translation.tr("Ticker symbol (e.g. NVDA, AAPL, MSFT)")
                                text: News.ticker
                                Keys.onReturnPressed: root.applyTickerInput()
                                Keys.onEnterPressed: root.applyTickerInput()
                                Keys.onEscapePressed: root.editingTicker = false
                            }

                            Rectangle {
                                implicitHeight: 36
                                implicitWidth: trackLbl.implicitWidth + 24
                                radius: Appearance.rounding.small
                                color: trackBtnMouse.containsMouse
                                    ? Appearance.colors.colPrimaryHover
                                    : root.accentColor

                                StyledText {
                                    id: trackLbl
                                    anchors.centerIn: parent
                                    text: Translation.tr("Track")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: root.accentOnColor
                                }

                                MouseArea {
                                    id: trackBtnMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.applyTickerInput()
                                }
                            }
                        }

                        StyledText {
                            visible: root.tickerError !== ""
                            text: root.tickerError
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.downColor
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: root.quickTickers
                                delegate: Rectangle {
                                    id: qChip
                                    required property string modelData
                                    readonly property bool isCurrent: modelData === News.ticker

                                    implicitHeight: 24
                                    implicitWidth: qChipLbl.implicitWidth + 16
                                    radius: Appearance.rounding.full
                                    color: qChip.isCurrent
                                        ? root.accentColor
                                        : (qChipMouse.containsMouse ? root.glassChipHover : root.glassChipBg)
                                    border.width: qChip.isCurrent ? 0 : 1
                                    border.color: root.glassBorder

                                    StyledText {
                                        id: qChipLbl
                                        anchors.centerIn: parent
                                        text: Stocks.shortSymbol(qChip.modelData)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Medium
                                        color: qChip.isCurrent ? root.accentOnColor : root.textPrimary
                                    }

                                    MouseArea {
                                        id: qChipMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (News.syncWithStocks) News.setSyncWithStocks(false)
                                            News.setTicker(qChip.modelData)
                                            root.editingTicker = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Offline / Rate-limit / Error banner
            Rectangle {
                visible: News.offline || News.rateLimited || News.lastError !== ""
                Layout.fillWidth: true
                implicitHeight: statusBannerRow.implicitHeight + 16
                radius: Appearance.rounding.normal
                color: News.offline
                    ? root.glassSurface
                    : Appearance.colors.colTertiaryContainer
                border.width: 1
                border.color: News.offline
                    ? root.glassBorder
                    : Qt.alpha(Appearance.colors.colTertiary, 0.45)

                RowLayout {
                    id: statusBannerRow
                    anchors {
                        fill: parent
                        leftMargin: 12
                        rightMargin: 12
                        topMargin: 8
                        bottomMargin: 8
                    }
                    spacing: 10

                    MaterialSymbol {
                        text: News.offline ? "wifi_off" : (News.rateLimited ? "schedule" : "error")
                        iconSize: 18
                        color: News.offline ? root.textSecondary : Appearance.colors.colOnTertiaryContainer
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            Layout.fillWidth: true
                            text: News.offline
                                ? Translation.tr("Offline — showing cached headlines")
                                : (News.rateLimited
                                    ? Translation.tr("Provider rate limited — retrying in %1s").arg(News.retryAfterSec)
                                    : News.lastError)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: News.offline ? root.textOnCard : Appearance.colors.colOnTertiaryContainer
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: News.notice !== "" && News.notice !== News.lastError
                            text: News.notice
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: News.offline ? root.textSecondary : Appearance.colors.colOnTertiaryContainer
                            opacity: 0.85
                            wrapMode: Text.Wrap
                        }
                    }

                    Rectangle {
                        implicitHeight: 26
                        implicitWidth: bannerRetryLbl.implicitWidth + 18
                        radius: Appearance.rounding.full
                        color: bannerRetryMouse.containsMouse ? Qt.alpha(root.accentColor, 0.24) : root.glassChipBg
                        border.width: 1
                        border.color: Qt.alpha(root.accentColor, 0.45)
                        opacity: News.loading ? 0.5 : 1.0

                        StyledText {
                            id: bannerRetryLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Retry")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: root.accentColor
                        }

                        MouseArea {
                            id: bannerRetryMouse
                            anchors.fill: parent
                            enabled: !News.loading
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: News.refresh(true)
                        }
                    }
                }
            }

            // Dynamic translucent glass headline filter input
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 38
                radius: Appearance.rounding.normal
                color: root.glassSurface
                border.width: 1
                border.color: searchField.activeFocus
                    ? Qt.alpha(root.accentColor, 0.72)
                    : root.glassBorder

                Behavior on border.color { ColorAnimation { duration: 130 } }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onClicked: searchField.forceActiveFocus()
                }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 12
                        rightMargin: 10
                    }
                    spacing: 8

                    MaterialSymbol {
                        text: "search"
                        iconSize: 16
                        color: searchField.activeFocus ? root.accentColor : root.textSecondary
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        StyledText {
                            visible: searchField.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            text: Translation.tr("Filter %1…").arg(News.activeFeedLabel)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: root.textSecondary
                            opacity: 0.78
                            elide: Text.ElideRight
                        }

                        TextInput {
                            id: searchField
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                            }
                            color: root.textOnCard
                            selectionColor: Qt.alpha(root.accentColor, 0.35)
                            selectedTextColor: root.textOnCard
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            clip: true
                            selectByMouse: true
                            text: root.searchQuery
                            onTextChanged: root.searchQuery = text
                        }
                    }

                    Rectangle {
                        visible: root.searchQuery.length > 0
                        implicitWidth: 22
                        implicitHeight: 22
                        radius: 11
                        color: clearSearchMouse.containsMouse ? root.glassChipHover : "transparent"

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 14
                            color: root.textSecondary
                        }

                        MouseArea {
                            id: clearSearchMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                searchField.text = ""
                                root.searchQuery = ""
                            }
                        }
                    }
                }
            }

            // Loading state
            Item {
                visible: News.loading && root.filteredHeadlines.length === 0
                Layout.fillWidth: true
                implicitHeight: 160

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10

                    MaterialLoadingIndicator {
                        Layout.alignment: Qt.AlignHCenter
                        loading: true
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Translation.tr("Fetching %1…").arg(News.activeFeedLabel)
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: root.textSecondary
                    }
                }
            }

            // Empty state
            Rectangle {
                visible: !News.loading && root.filteredHeadlines.length === 0
                Layout.fillWidth: true
                implicitHeight: emptyCol.implicitHeight + 32
                radius: Appearance.rounding.normal
                color: root.glassSurface
                border.width: 1
                border.color: root.glassBorder

                ColumnLayout {
                    id: emptyCol
                    anchors.centerIn: parent
                    width: parent.width - 32
                    spacing: 8

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: News.offline ? "wifi_off" : News.activeFeedIcon
                        iconSize: 30
                        color: root.textSecondary
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: root.searchQuery.trim().length > 0
                            ? Translation.tr("No %1 stories match \"%2\"").arg(News.activeFeedShortLabel).arg(root.searchQuery.trim())
                            : Translation.tr("No %1 headlines available right now").arg(News.activeFeedShortLabel)
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: root.textOnCard
                        wrapMode: Text.Wrap
                    }

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        implicitHeight: 32
                        implicitWidth: emptyActionLbl.implicitWidth + 26
                        radius: Appearance.rounding.full
                        color: emptyActionMouse.containsMouse
                            ? Qt.alpha(root.accentColor, 0.28)
                            : Qt.alpha(root.accentColor, 0.16)
                        border.width: 1
                        border.color: Qt.alpha(root.accentColor, 0.55)

                        StyledText {
                            id: emptyActionLbl
                            anchors.centerIn: parent
                            text: root.searchQuery.trim().length > 0
                                ? Translation.tr("Clear filter")
                                : Translation.tr("Try again")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.accentColor
                        }

                        MouseArea {
                            id: emptyActionMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.searchQuery.trim().length > 0) {
                                    searchField.text = ""
                                    root.searchQuery = ""
                                } else {
                                    News.refresh(true)
                                }
                            }
                        }
                    }
                }
            }

            // Active feed headlines list (strictly matches active category!)
            ColumnLayout {
                visible: root.filteredHeadlines.length > 0
                Layout.fillWidth: true
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    MaterialSymbol {
                        text: News.activeFeedIcon
                        iconSize: 15
                        color: root.accentColor
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: News.isStockCategory
                            ? News.activeFeedLabel
                            : Translation.tr("%1 Headlines").arg(News.activeFeedLabel)
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.textPrimary
                        elide: Text.ElideRight
                    }
                    StyledText {
                        text: Translation.tr("%1 stories").arg(root.filteredHeadlines.length)
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.textSecondary
                    }
                }

                Repeater {
                    model: root.filteredHeadlines
                    delegate: Rectangle {
                        id: card
                        required property var modelData

                        Layout.fillWidth: true
                        implicitHeight: cardCol.implicitHeight + 22
                        radius: Appearance.rounding.normal
                        color: cardMouse.containsMouse ? root.glassSurfaceHover : root.glassSurface
                        border.width: 1
                        border.color: cardMouse.containsMouse ? root.glassBorderAccent : root.glassBorder

                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on border.color { ColorAnimation { duration: 120 } }

                        ColumnLayout {
                            id: cardCol
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                leftMargin: 12
                                rightMargin: 12
                            }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Rectangle {
                                    visible: News.isStockCategory && (card.modelData.ticker ?? "").length > 0
                                    implicitWidth: tickBadgeText.implicitWidth + 10
                                    implicitHeight: 18
                                    radius: Appearance.rounding.full
                                    color: Qt.alpha(root.accentColor, 0.18)
                                    border.width: 1
                                    border.color: Qt.alpha(root.accentColor, 0.50)

                                    StyledText {
                                        id: tickBadgeText
                                        anchors.centerIn: parent
                                        text: card.modelData.ticker ?? ""
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: root.accentColor
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: card.modelData.source ?? Translation.tr("News")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: root.accentColor
                                    opacity: 0.92
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    visible: (card.modelData.publishedMs ?? 0) > 0
                                    text: News.relativeTime(card.modelData.publishedMs)
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.textSecondary
                                }

                                MaterialSymbol {
                                    text: "open_in_new"
                                    iconSize: 14
                                    color: cardMouse.containsMouse ? root.accentColor : root.textSecondary
                                    opacity: cardMouse.containsMouse ? 1.0 : 0.7
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: card.modelData.title ?? ""
                                textFormat: Text.PlainText
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Medium
                                color: root.textOnCard
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: (card.modelData.summary ?? "").length > 0
                                text: card.modelData.summary ?? ""
                                textFormat: Text.PlainText
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: root.textSecondary
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: News.openArticle(card.modelData.url)
                        }
                    }
                }
            }

            // Subtle provider footer
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 6

                MaterialSymbol {
                    text: News.hasAnyApiKey ? "key" : "rss_feed"
                    iconSize: 13
                    color: root.textSecondary
                    opacity: 0.72
                }
                StyledText {
                    Layout.fillWidth: true
                    text: News.hasAnyApiKey
                        ? Translation.tr("API provider configured via environment/keyring")
                        : Translation.tr("Public RSS/Yahoo feeds · Optional: FINNHUB_API_KEY, NEWSAPI_KEY, GNEWS_API_KEY")
                    font.pixelSize: 10
                    color: root.textSecondary
                    opacity: 0.72
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}
