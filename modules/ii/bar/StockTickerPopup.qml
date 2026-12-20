pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

PopupWindow {
    id: root

    signal popupClosed()

    readonly property real cardWidth: 382
    readonly property real cardRadius: 24
    readonly property real cardPadding: 12
    readonly property real innerRadius: 14
    readonly property real bounceRoom: 24

    property bool closing: false
    property bool showingSwitcher: false
    property int focusRetryCount: 0

    readonly property bool barVertical: Config.options.bar.vertical
    readonly property string barEdge: {
        if (!barVertical) return Config.options.bar.bottom ? "bottom" : "top"
        return Config.options.bar.bottom ? "right" : "left"
    }

    readonly property var quote: Stocks.activeQuote
    readonly property var chart: Stocks.activeChart
    readonly property bool hasPrice: (root.quote?.price ?? 0) > 0
    readonly property bool isPositive: {
        if (Stocks.activeRange !== "1D" && root.chart) {
            return (root.chart.rangeChange ?? 0) >= 0
        }
        return (root.quote?.change ?? 0) >= 0
    }

    readonly property color upColor: "#4ade80"
    readonly property color downColor: "#f87171"
    readonly property color trendColor: !root.hasPrice
        ? Appearance.colors.colPrimary
        : (root.isPositive ? root.upColor : root.downColor)
    readonly property color tileBg: Appearance.colors.colSurfaceContainerLow
    readonly property color tileFg: Appearance.colors.colOnSurface

    readonly property real displayChange: (Stocks.activeRange !== "1D" && root.chart)
        ? (root.chart.rangeChange ?? 0)
        : (root.quote?.change ?? 0)
    readonly property real displayChangePercent: (Stocks.activeRange !== "1D" && root.chart)
        ? (root.chart.rangeChangePercent ?? 0)
        : (root.quote?.changePercent ?? 0)

    color: "transparent"
    implicitWidth: root.cardWidth + Appearance.sizes.elevationMargin * 2 + (barVertical ? bounceRoom : 0)
    implicitHeight: card.implicitHeight + Appearance.sizes.elevationMargin * 2 + (barVertical ? 0 : bounceRoom)

    function open() {
        root.visible = true
        closeAnim.stop()
        openAnim.restart()
    }

    function close() {
        if (root.closing) return
        root.closing = true
        focusRetryTimer.stop()
        Stocks.clearSearch()
        openAnim.stop()
        closeAnim.restart()
    }

    function activateBackingWindow() {
        const bw = root._backingWindow
        if (bw && typeof bw.requestActivate === "function") {
            bw.requestActivate()
        }
    }

    function focusSearchInput() {
        if (!root.showingSwitcher || !root.visible || root.closing) return
        root.activateBackingWindow()
        popupKeyScope.forceActiveFocus()
        searchInput.forceActiveFocus()
        root.focusRetryCount = 0
        focusRetryTimer.restart()
    }

    function toggleSwitcher() {
        root.showingSwitcher = !root.showingSwitcher
        if (root.showingSwitcher) {
            searchInput.text = ""
            Stocks.clearSearch()
            root.activateBackingWindow()
            Qt.callLater(() => root.focusSearchInput())
        } else {
            focusRetryTimer.stop()
            root.focusRetryCount = 0
            Stocks.clearSearch()
            popupKeyScope.forceActiveFocus()
        }
    }

    function pickSymbol(sym, addToList) {
        if (!Stocks.selectSymbol(sym, addToList)) return
        if (root.showingSwitcher) {
            root.showingSwitcher = false
            focusRetryTimer.stop()
            root.focusRetryCount = 0
            Stocks.clearSearch()
            popupKeyScope.forceActiveFocus()
        }
    }

    function togglePinSymbol(sym) {
        Stocks.toggleSelectedSymbol(sym)
        if (root.showingSwitcher) {
            Qt.callLater(() => root.focusSearchInput())
        }
    }

    function submitSearch() {
        const q = searchInput.text.trim()
        if (!q) return
        if (Stocks.searchResults.length > 0) {
            root.pickSymbol(Stocks.searchResults[0].symbol, true)
            return
        }
        const normalized = Stocks.normalizeSymbol(q)
        if (normalized) {
            root.pickSymbol(normalized, true)
        }
    }

    Component.onCompleted: {
        GlobalFocusGrab.addDismissable(root)
        root.open()
    }

    Component.onDestruction: {
        focusRetryTimer.stop()
        Stocks.clearSearch()
        GlobalFocusGrab.removeDismissable(root)
    }

    Connections {
        target: GlobalFocusGrab
        function onDismissed() { root.close() }
    }

    onBackingWindowVisibleChanged: {
        if (root.backingWindowVisible && root.showingSwitcher && !root.closing) {
            Qt.callLater(() => root.focusSearchInput())
        }
    }

    // Multi-pass focus assurance after popup layout/reposition settles so typing works on first keypress
    Timer {
        id: focusRetryTimer
        interval: 45
        repeat: true
        onTriggered: {
            if (!root.showingSwitcher || !root.visible || root.closing) {
                stop()
                return
            }
            root.focusRetryCount++
            if (!searchInput.activeFocus) {
                root.activateBackingWindow()
                popupKeyScope.forceActiveFocus()
                searchInput.forceActiveFocus()
            }
            if ((searchInput.activeFocus && root.focusRetryCount >= 2) || root.focusRetryCount >= 5) {
                stop()
            }
        }
    }

    // Small circular icon button
    component PopupIconBtn: Rectangle {
        id: iconBtn
        property string icon: ""
        property int btnSize: 28
        property bool spinning: false
        property color iconColor: Appearance.colors.colOnSurface
        property color bgColor: Appearance.colors.colSurfaceContainerLow
        signal clicked()

        implicitWidth: btnSize
        implicitHeight: btnSize
        radius: Appearance.rounding.full
        color: btnMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : bgColor

        Behavior on color { ColorAnimation { duration: 120 } }

        MaterialSymbol {
            anchors.centerIn: parent
            text: iconBtn.icon
            iconSize: Math.round(iconBtn.btnSize * 0.58)
            color: iconBtn.iconColor

            RotationAnimation on rotation {
                from: 0
                to: 360
                duration: 800
                loops: Animation.Infinite
                alwaysRunToEnd: true
                running: iconBtn.spinning && root.visible
            }
        }

        MouseArea {
            id: btnMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: iconBtn.clicked()
        }
    }

    // Range bar (Day Range / 52W Range)
    component PopupRangeBar: ColumnLayout {
        id: rangeBarRoot
        property string title: ""
        property real low: 0
        property real high: 0
        property real current: 0
        property string currency: "USD"
        property color accent: root.trendColor

        readonly property bool valid: low > 0 && high > low && current > 0
        readonly property real ratio: valid ? Math.max(0, Math.min(1, (current - low) / (high - low))) : 0.5

        spacing: 4

        RowLayout {
            Layout.fillWidth: true
            StyledText {
                text: rangeBarRoot.title
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.Medium
                color: Appearance.colors.colOnSurfaceVariant
                opacity: 0.78
            }
            Item { Layout.fillWidth: true }
            StyledText {
                text: rangeBarRoot.valid
                    ? `${Stocks.formatCompactPrice(rangeBarRoot.low, rangeBarRoot.currency)} – ${Stocks.formatCompactPrice(rangeBarRoot.high, rangeBarRoot.currency)}`
                    : "--"
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colOnSurface
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 8

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 4
                radius: 2
                color: Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.18)

                Rectangle {
                    width: parent.width * rangeBarRoot.ratio
                    height: parent.height
                    radius: 2
                    color: Qt.alpha(rangeBarRoot.accent, 0.78)
                }
            }

            Rectangle {
                visible: rangeBarRoot.valid
                x: Math.max(0, Math.min(parent.width - width, parent.width * rangeBarRoot.ratio - width / 2))
                anchors.verticalCenter: parent.verticalCenter
                width: 8
                height: 8
                radius: 4
                color: rangeBarRoot.accent
                border.width: 1.5
                border.color: Appearance.colors.colUiPopupBackground
            }
        }
    }

    // Stat tile
    component StatTile: Rectangle {
        id: tileRoot
        property string icon: ""
        property string label: ""
        property string value: "--"

        radius: Appearance.rounding.small
        color: root.tileBg
        implicitHeight: 42

        ColumnLayout {
            anchors {
                fill: parent
                leftMargin: 8
                rightMargin: 8
                topMargin: 5
                bottomMargin: 5
            }
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 3
                MaterialSymbol {
                    text: tileRoot.icon
                    iconSize: 12
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: tileRoot.label
                    font.pixelSize: 10
                    color: Appearance.colors.colOnSurfaceVariant
                    opacity: 0.75
                    elide: Text.ElideRight
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: tileRoot.value
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
                color: root.tileFg
                elide: Text.ElideRight
            }
        }
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "xScale" : "yScale"
            to: 1
            duration: 500
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "yScale" : "xScale"
            to: 1
            duration: Appearance.animationCurves.expressiveDefaultSpatialDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
        }
        NumberAnimation {
            target: card
            property: "opacity"
            to: 1
            duration: Appearance.animationCurves.expressiveEffectsDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveEffects
        }
        SequentialAnimation {
            PauseAnimation { duration: 90 }
            ParallelAnimation {
                NumberAnimation {
                    target: content
                    property: "opacity"
                    to: 1
                    duration: Appearance.animationCurves.expressiveEffectsDuration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                }
                NumberAnimation {
                    target: contentShift
                    properties: "x,y"
                    to: 0
                    duration: Appearance.animationCurves.expressiveDefaultSpatialDuration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
                }
            }
        }
    }

    ParallelAnimation {
        id: closeAnim
        onFinished: {
            root.visible = false
            root.popupClosed()
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "xScale" : "yScale"
            to: 0.4
            duration: 220
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "yScale" : "xScale"
            to: 0.85
            duration: 220
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        NumberAnimation {
            target: card
            property: "opacity"
            to: 0
            duration: 200
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        NumberAnimation {
            target: content
            property: "opacity"
            to: 0
            duration: 120
        }
    }

    FocusScope {
        id: popupKeyScope
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            if (root.showingSwitcher) root.toggleSwitcher()
            else root.close()
        }
        Keys.onPressed: (event) => {
            if (!root.showingSwitcher || searchInput.activeFocus) return
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.submitSearch()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_Backspace) {
                searchInput.forceActiveFocus()
                if (searchInput.text.length > 0) {
                    searchInput.text = searchInput.text.slice(0, -1)
                    searchInput.cursorPosition = searchInput.text.length
                }
                event.accepted = true
                return
            }
            if (event.text && event.text.length > 0
                    && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                    && event.key !== Qt.Key_Escape
                    && event.key !== Qt.Key_Tab
                    && event.key !== Qt.Key_Backtab) {
                searchInput.forceActiveFocus()
                searchInput.insert(searchInput.cursorPosition, event.text)
                event.accepted = true
            }
        }

        StyledRectangularShadow {
            target: card
            opacity: card.opacity
        }

        Rectangle {
            id: card
            WindowGlass {
                anchors.fill: parent
                glassEnabled: (parent?.color.a ?? 0) > 0
                cardRadius: parent?.radius ?? 0
                tint: parent?.color ?? 'transparent'
            }
            anchors {
                fill: parent
                leftMargin: Appearance.sizes.elevationMargin + (root.barEdge === "right" ? root.bounceRoom : 0)
                rightMargin: Appearance.sizes.elevationMargin + (root.barEdge === "left" ? root.bounceRoom : 0)
                topMargin: Appearance.sizes.elevationMargin + (root.barEdge === "bottom" ? root.bounceRoom : 0)
                bottomMargin: Appearance.sizes.elevationMargin + (root.barEdge === "top" ? root.bounceRoom : 0)
            }
            implicitHeight: content.implicitHeight + root.cardPadding * 2
            radius: root.cardRadius
            color: Appearance.colors.colUiPopupBackground
            border.width: 1
            border.color: Appearance.colors.colLayer0Border
            opacity: 0
            transform: Scale {
                id: cardScale
                origin.x: root.barEdge === "left" ? 0 : root.barEdge === "right" ? card.width : card.width / 2
                origin.y: root.barEdge === "top" ? 0 : root.barEdge === "bottom" ? card.height : card.height / 2
                xScale: root.barVertical ? 0.4 : 0.8
                yScale: root.barVertical ? 0.8 : 0.4
            }

            Item {
                id: content
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: root.cardPadding
                }
                implicitHeight: root.showingSwitcher ? switcherCol.implicitHeight : marketCol.implicitHeight
                opacity: 0
                transform: Translate {
                    id: contentShift
                    x: root.barEdge === "left" ? -16 : root.barEdge === "right" ? 16 : 0
                    y: root.barEdge === "top" ? -16 : root.barEdge === "bottom" ? 16 : 0
                }

                // VIEW 1: LIVE MARKET TERMINAL
                ColumnLayout {
                    id: marketCol
                    visible: !root.showingSwitcher
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    spacing: 10

                    // Pinned Stocks Switcher Tabs (visible when 2 or 3 stocks are selected)
                    RowLayout {
                        visible: Stocks.selectedSymbols.length > 1
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: Stocks.selectedSymbols
                            delegate: Rectangle {
                                id: selTab
                                required property string modelData
                                readonly property var q: Stocks.quoteFor(modelData)
                                readonly property bool isActive: modelData === Stocks.activeSymbol
                                readonly property bool hasP: (q?.price ?? 0) > 0
                                readonly property bool isUp: (q?.change ?? 0) >= 0

                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                radius: Appearance.rounding.small
                                color: isActive
                                    ? Appearance.colors.colPrimary
                                    : (selTabMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.16) : root.tileBg)

                                Behavior on color { ColorAnimation { duration: 120 } }

                                MouseArea {
                                    id: selTabMouse
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            Stocks.toggleSelectedSymbol(selTab.modelData)
                                        } else {
                                            Stocks.selectSymbol(selTab.modelData, false)
                                        }
                                    }
                                }

                                ColumnLayout {
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 4; bottomMargin: 4 }
                                    spacing: -2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: Stocks.shortSymbol(selTab.modelData)
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.Bold
                                            color: selTab.isActive ? Appearance.colors.colOnPrimary : root.tileFg
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            visible: selTab.hasP
                                            text: Stocks.formatPercent(selTab.q.changePercent)
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            font.features: ({ "tnum": 1 })
                                            color: selTab.isActive
                                                ? Appearance.colors.colOnPrimary
                                                : (selTab.isUp ? root.upColor : root.downColor)
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: selTab.hasP
                                            ? Stocks.formatCompactPrice(selTab.q.price, selTab.q.currency)
                                            : "--"
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Bold
                                        font.features: ({ "tnum": 1 })
                                        color: selTab.isActive
                                            ? Appearance.colors.colOnPrimary
                                            : root.tileFg
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }

                    // Header: Ticker selector + Company Name + Live Pill + Refresh + Search
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            implicitWidth: tickerChipRow.implicitWidth + 14
                            implicitHeight: 28
                            radius: Appearance.rounding.full
                            color: Appearance.colors.colPrimary

                            RowLayout {
                                id: tickerChipRow
                                anchors.centerIn: parent
                                spacing: 3

                                StyledText {
                                    text: Stocks.shortSymbol(Stocks.activeSymbol)
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnPrimary
                                }
                                MaterialSymbol {
                                    text: "unfold_more"
                                    iconSize: 15
                                    color: Appearance.colors.colOnPrimary
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSwitcher()
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: -2

                            StyledText {
                                Layout.fillWidth: true
                                text: root.quote?.name || Stocks.activeSymbol
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSurface
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: [root.quote?.exchange, root.quote?.currency].filter(Boolean).join(" · ") || "Live Market"
                                font.pixelSize: 10
                                color: Appearance.colors.colOnSurfaceVariant
                                opacity: 0.72
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            implicitWidth: liveStatusRow.implicitWidth + 10
                            implicitHeight: 20
                            radius: Appearance.rounding.full
                            color: Stocks.wsConnected
                                ? Qt.alpha(root.upColor, 0.16)
                                : Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.14)

                            RowLayout {
                                id: liveStatusRow
                                anchors.centerIn: parent
                                spacing: 4

                                Rectangle {
                                    implicitWidth: 6
                                    implicitHeight: 6
                                    radius: 3
                                    color: Stocks.wsConnected ? root.upColor : Appearance.colors.colOnSurfaceVariant

                                    SequentialAnimation on opacity {
                                        running: Stocks.wsConnected && root.visible
                                        loops: Animation.Infinite
                                        NumberAnimation { to: 0.35; duration: 900; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutSine }
                                    }
                                }

                                StyledText {
                                    text: Stocks.wsConnected ? Stocks.marketSessionLabel(root.quote) : "SYNC"
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Stocks.wsConnected ? root.upColor : Appearance.colors.colOnSurfaceVariant
                                }
                            }
                        }

                        PopupIconBtn {
                            icon: "refresh"
                            btnSize: 28
                            spinning: Stocks.refreshing
                            onClicked: Stocks.refreshNow()
                        }

                        PopupIconBtn {
                            icon: "search"
                            btnSize: 28
                            onClicked: root.toggleSwitcher()
                        }
                    }

                    // Price Hero Row (live ticks + hover scrub)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        StyledText {
                            text: popupChart.hoverActive
                                ? Stocks.formatPrice(popupChart.hoverPrice, root.quote.currency)
                                : (root.hasPrice ? Stocks.formatPrice(root.quote.price, root.quote.currency) : "--")
                            font.pixelSize: 30
                            font.weight: Font.Bold
                            font.features: ({ "tnum": 1 })
                            color: popupChart.hoverActive
                                ? Appearance.colors.colOnSurface
                                : (root.quote.tickDirection > 0
                                    ? root.upColor
                                    : (root.quote.tickDirection < 0 ? root.downColor : Appearance.colors.colOnSurface))

                            Behavior on color {
                                ColorAnimation { duration: root.quote.tickDirection !== 0 ? 100 : 450 }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: -1

                            StyledText {
                                Layout.fillWidth: true
                                text: popupChart.hoverActive
                                    ? `${Stocks.formatChange(popupChart.hoverChange, "")} (${Stocks.formatPercent(popupChart.hoverChangePercent)})`
                                    : (root.hasPrice
                                        ? `${Stocks.formatChange(root.displayChange, root.quote.currency)} (${Stocks.formatPercent(root.displayChangePercent)})`
                                        : (Stocks.lastError || "Syncing..."))
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                color: popupChart.hoverActive
                                    ? (popupChart.hoverChange >= 0 ? root.upColor : root.downColor)
                                    : root.trendColor
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: popupChart.hoverActive
                                    ? Stocks.formatChartTimestamp(popupChart.hoverTime, Stocks.activeRange)
                                    : (Stocks.activeRange === "1D"
                                        ? `Today · Updated ${Stocks.formatUpdatedTime(root.quote.lastUpdateMs)}`
                                        : `${Stocks.activeRange} Performance`)
                                font.pixelSize: 10
                                font.features: ({ "tnum": 1 })
                                color: Appearance.colors.colOnSurfaceVariant
                                opacity: 0.72
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // Interactive Chart Container
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 118
                        radius: root.innerRadius
                        color: root.tileBg

                        Item {
                            id: popupChart
                            anchors { fill: parent; margins: 8 }
                            property int hoverIndex: -1
                            readonly property var chartData: root.chart
                            readonly property bool hoverActive: chartHoverArea.containsMouse && hoverIndex >= 0 && chartData && chartData.points && hoverIndex < chartData.points.length
                            readonly property real hoverPrice: hoverActive ? chartData.points[hoverIndex].p : 0
                            readonly property double hoverTime: hoverActive ? chartData.points[hoverIndex].t : 0
                            readonly property real hoverBase: (chartData && chartData.previousClose > 0)
                                ? chartData.previousClose
                                : ((chartData && chartData.firstPrice > 0) ? chartData.firstPrice : 0)
                            readonly property real hoverChange: hoverActive && hoverBase > 0 ? (hoverPrice - hoverBase) : 0
                            readonly property real hoverChangePercent: hoverActive && hoverBase > 0 ? ((hoverPrice - hoverBase) / hoverBase) * 100 : 0

                            onChartDataChanged: chartCanvas.requestPaint()
                            onHoverIndexChanged: chartCanvas.requestPaint()

                            Canvas {
                                id: chartCanvas
                                anchors.fill: parent
                                antialiasing: true
                                property color lineCol: root.trendColor
                                onLineColChanged: requestPaint()
                                onWidthChanged: requestPaint()
                                onHeightChanged: requestPaint()

                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.reset()
                                    const w = width
                                    const h = height
                                    if (w <= 4 || h <= 4) return

                                    function drawDashedLine(x1, y1, x2, y2, dashLen, gapLen) {
                                        const dx = x2 - x1
                                        const dy = y2 - y1
                                        const dist = Math.hypot(dx, dy)
                                        if (dist <= 0) return
                                        const ux = dx / dist
                                        const uy = dy / dist
                                        let pos = 0
                                        ctx.beginPath()
                                        while (pos < dist) {
                                            const segEnd = Math.min(pos + dashLen, dist)
                                            ctx.moveTo(x1 + ux * pos, y1 + uy * pos)
                                            ctx.lineTo(x1 + ux * segEnd, y1 + uy * segEnd)
                                            pos += dashLen + gapLen
                                        }
                                        ctx.stroke()
                                    }

                                    const data = popupChart.chartData
                                    const pts = data?.points
                                    if (!pts || pts.length < 2) {
                                        ctx.strokeStyle = Qt.alpha(lineCol, 0.25)
                                        ctx.lineWidth = 1.5
                                        drawDashedLine(4, h * 0.55, w - 4, h * 0.55, 4, 4)
                                        return
                                    }

                                    const padX = 4
                                    const padTop = 8
                                    const padBottom = 8
                                    const plotW = Math.max(1, w - padX * 2)
                                    const plotH = Math.max(1, h - padTop - padBottom)

                                    let minVal = data.min
                                    let maxVal = data.max
                                    const refVal = data.previousClose || 0
                                    if (refVal > 0 && Stocks.activeRange === "1D") {
                                        minVal = Math.min(minVal, refVal)
                                        maxVal = Math.max(maxVal, refVal)
                                    }
                                    const span = Math.max(maxVal - minVal, minVal * 0.0005, 0.0001)

                                    function xAt(idx) { return padX + (idx / (pts.length - 1)) * plotW }
                                    function yAt(price) { return padTop + (1 - (price - minVal) / span) * plotH }

                                    if (refVal > 0 && Stocks.activeRange === "1D") {
                                        const ry = yAt(refVal)
                                        ctx.strokeStyle = Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.25)
                                        ctx.lineWidth = 1
                                        drawDashedLine(padX, ry, w - padX, ry, 3, 3)
                                    }

                                    const grad = ctx.createLinearGradient(0, padTop, 0, h - padBottom)
                                    grad.addColorStop(0, Qt.alpha(lineCol, 0.28))
                                    grad.addColorStop(1, Qt.alpha(lineCol, 0.0))

                                    ctx.beginPath()
                                    ctx.moveTo(xAt(0), yAt(pts[0].p))
                                    for (let i = 1; i < pts.length; i++) ctx.lineTo(xAt(i), yAt(pts[i].p))
                                    ctx.lineTo(xAt(pts.length - 1), h - padBottom)
                                    ctx.lineTo(xAt(0), h - padBottom)
                                    ctx.closePath()
                                    ctx.fillStyle = grad
                                    ctx.fill()

                                    ctx.beginPath()
                                    ctx.moveTo(xAt(0), yAt(pts[0].p))
                                    for (let i = 1; i < pts.length; i++) ctx.lineTo(xAt(i), yAt(pts[i].p))
                                    ctx.strokeStyle = lineCol
                                    ctx.lineWidth = 2.1
                                    ctx.lineJoin = "round"
                                    ctx.lineCap = "round"
                                    ctx.stroke()

                                    if (popupChart.hoverActive) {
                                        const hx = xAt(popupChart.hoverIndex)
                                        const hy = yAt(pts[popupChart.hoverIndex].p)
                                        ctx.strokeStyle = Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.4)
                                        ctx.lineWidth = 1
                                        drawDashedLine(hx, padTop, hx, h - padBottom, 2, 2)

                                        ctx.beginPath()
                                        ctx.arc(hx, hy, 6, 0, Math.PI * 2)
                                        ctx.fillStyle = Qt.alpha(lineCol, 0.25)
                                        ctx.fill()

                                        ctx.beginPath()
                                        ctx.arc(hx, hy, 3.2, 0, Math.PI * 2)
                                        ctx.fillStyle = lineCol
                                        ctx.fill()
                                    } else {
                                        const lx = xAt(pts.length - 1)
                                        const ly = yAt(pts[pts.length - 1].p)
                                        ctx.beginPath()
                                        ctx.arc(lx, ly, 5.5, 0, Math.PI * 2)
                                        ctx.fillStyle = Qt.alpha(lineCol, 0.24)
                                        ctx.fill()

                                        ctx.beginPath()
                                        ctx.arc(lx, ly, 2.8, 0, Math.PI * 2)
                                        ctx.fillStyle = lineCol
                                        ctx.fill()
                                    }
                                }
                            }

                            MouseArea {
                                id: chartHoverArea
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                                cursorShape: Qt.CrossCursor

                                function updateIdx(mx) {
                                    const pts = popupChart.chartData?.points
                                    if (!pts || pts.length < 2) {
                                        popupChart.hoverIndex = -1
                                        return
                                    }
                                    const padX = 4
                                    const plotW = Math.max(1, width - padX * 2)
                                    const ratio = Math.max(0, Math.min(1, (mx - padX) / plotW))
                                    popupChart.hoverIndex = Math.round(ratio * (pts.length - 1))
                                }

                                onPositionChanged: (mouse) => updateIdx(mouse.x)
                                onEntered: updateIdx(mouseX)
                                onExited: popupChart.hoverIndex = -1
                            }

                            StyledText {
                                visible: Stocks.loadingChart && (!root.chart || root.chart.points.length === 0)
                                anchors.centerIn: parent
                                text: Translation.tr("Loading chart...")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colOnSurfaceVariant
                                opacity: 0.7
                            }
                        }
                    }

                    // Timeframe Pills
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        Repeater {
                            model: Stocks.availableRanges
                            delegate: Rectangle {
                                id: rngPill
                                required property string modelData
                                readonly property bool selected: modelData === Stocks.activeRange

                                Layout.fillWidth: true
                                Layout.preferredHeight: 24
                                radius: Appearance.rounding.full
                                color: selected
                                    ? Qt.alpha(root.trendColor, 0.2)
                                    : root.tileBg

                                StyledText {
                                    anchors.centerIn: parent
                                    text: rngPill.modelData
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: rngPill.selected ? Font.Bold : Font.Medium
                                    color: rngPill.selected ? root.trendColor : Appearance.colors.colOnSurfaceVariant
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Stocks.selectRange(rngPill.modelData)
                                }
                            }
                        }
                    }

                    // Day Range & 52W Range Card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: rangeCol.implicitHeight + 16
                        radius: root.innerRadius
                        color: root.tileBg

                        ColumnLayout {
                            id: rangeCol
                            anchors { fill: parent; margins: 10 }
                            spacing: 8

                            PopupRangeBar {
                                Layout.fillWidth: true
                                title: Translation.tr("Day Range")
                                low: root.quote.dayLow
                                high: root.quote.dayHigh
                                current: root.quote.price
                                currency: root.quote.currency
                                accent: root.trendColor
                            }

                            PopupRangeBar {
                                Layout.fillWidth: true
                                title: Translation.tr("52-Week Range")
                                low: root.quote.week52Low
                                high: root.quote.week52High
                                current: root.quote.price
                                currency: root.quote.currency
                                accent: Appearance.colors.colPrimary
                            }
                        }
                    }

                    // 4 Key Metric Tiles
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        StatTile {
                            Layout.fillWidth: true
                            icon: "history"
                            label: "Prev"
                            value: Stocks.formatCompactPrice(root.quote.previousClose, root.quote.currency)
                        }
                        StatTile {
                            Layout.fillWidth: true
                            icon: "wb_twilight"
                            label: "Open"
                            value: Stocks.formatCompactPrice(root.quote.open, root.quote.currency)
                        }
                        StatTile {
                            Layout.fillWidth: true
                            icon: "bar_chart"
                            label: "Vol"
                            value: Stocks.formatVolume(root.quote.volume)
                        }
                        StatTile {
                            Layout.fillWidth: true
                            icon: "bolt"
                            label: "Tick"
                            value: Stocks.formatUpdatedTime(root.quote.lastUpdateMs)
                        }
                    }

                    // Instant 1-Click Live Watchlist Strip (right-click any chip to pin/unpin up to 3)
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30

                        Flickable {
                            id: wlFlick
                            anchors.fill: parent
                            contentWidth: wlRow.implicitWidth
                            contentHeight: height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            flickableDirection: Flickable.HorizontalFlick

                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: (event) => {
                                    const delta = event.angleDelta.y !== 0 ? -event.angleDelta.y : -event.angleDelta.x
                                    const maxScroll = Math.max(0, wlFlick.contentWidth - wlFlick.width)
                                    wlFlick.contentX = Math.max(0, Math.min(maxScroll, wlFlick.contentX + delta * 0.5))
                                }
                            }

                            RowLayout {
                                id: wlRow
                                height: wlFlick.height
                                spacing: 5

                                Repeater {
                                    model: Stocks.watchlist
                                    delegate: Rectangle {
                                        id: wlChip
                                        required property string modelData
                                        readonly property var q: Stocks.quoteFor(modelData)
                                        readonly property bool isActive: modelData === Stocks.activeSymbol
                                        readonly property bool isPinned: Stocks.selectedSymbols.includes(modelData)
                                        readonly property bool hasP: (q?.price ?? 0) > 0
                                        readonly property bool isUp: (q?.change ?? 0) >= 0

                                        Layout.preferredHeight: 28
                                        implicitWidth: wlChipRow.implicitWidth + 14
                                        radius: Appearance.rounding.full
                                        color: isActive
                                            ? Appearance.colors.colPrimary
                                            : (isPinned ? Qt.alpha(Appearance.colors.colPrimary, 0.2) : root.tileBg)
                                        border.width: isPinned && !isActive ? 1 : 0
                                        border.color: Appearance.colors.colPrimary

                                        Behavior on color { ColorAnimation { duration: 140 } }

                                        RowLayout {
                                            id: wlChipRow
                                            anchors.centerIn: parent
                                            spacing: 4

                                            MaterialSymbol {
                                                visible: wlChip.isPinned
                                                text: "keep"
                                                iconSize: 11
                                                color: wlChip.isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                                            }

                                            StyledText {
                                                text: Stocks.shortSymbol(wlChip.modelData)
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: Font.Bold
                                                color: wlChip.isActive ? Appearance.colors.colOnPrimary : root.tileFg
                                            }

                                            StyledText {
                                                visible: wlChip.hasP
                                                text: Stocks.formatCompactPrice(wlChip.q.price, wlChip.q.currency)
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.features: ({ "tnum": 1 })
                                                color: wlChip.isActive
                                                    ? Qt.alpha(Appearance.colors.colOnPrimary, 0.85)
                                                    : Appearance.colors.colOnSurfaceVariant
                                            }

                                            StyledText {
                                                visible: wlChip.hasP
                                                text: Stocks.formatPercent(wlChip.q.changePercent)
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: Font.DemiBold
                                                font.features: ({ "tnum": 1 })
                                                color: wlChip.isActive
                                                    ? Appearance.colors.colOnPrimary
                                                    : (wlChip.isUp ? root.upColor : root.downColor)
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (mouse) => {
                                                if (mouse.button === Qt.RightButton) {
                                                    Stocks.toggleSelectedSymbol(wlChip.modelData)
                                                } else {
                                                    Stocks.selectSymbol(wlChip.modelData, false)
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    radius: Appearance.rounding.full
                                    color: root.tileBg

                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "add"
                                        iconSize: 16
                                        color: Appearance.colors.colPrimary
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleSwitcher()
                                    }
                                }
                            }
                        }
                    }
                }

                // VIEW 2: SMART STOCK SEARCH & MULTI-STOCK MANAGER (UP TO 3)
                ColumnLayout {
                    id: switcherCol
                    visible: root.showingSwitcher
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        PopupIconBtn {
                            icon: "arrow_back"
                            btnSize: 32
                            onClicked: root.toggleSwitcher()
                        }

                        Rectangle {
                            id: searchBox
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            radius: Appearance.rounding.full
                            color: root.tileBg
                            border.width: searchInput.activeFocus ? 1.5 : 1
                            border.color: searchInput.activeFocus
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colLayer0Border

                            // Clicking padding/icon inside the pill focuses the search input immediately
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.IBeamCursor
                                onPressed: root.focusSearchInput()
                            }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                spacing: 6

                                MaterialSymbol {
                                    text: Stocks.searching ? "progress_activity" : "search"
                                    iconSize: 17
                                    color: Appearance.colors.colPrimary
                                }

                                TextInput {
                                    id: searchInput
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    focus: root.showingSwitcher
                                    activeFocusOnPress: true
                                    inputMethodHints: Qt.ImhNoPredictiveText
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: Appearance.colors.colOnSurface
                                    selectionColor: Appearance.colors.colPrimary
                                    selectedTextColor: Appearance.colors.colOnPrimary
                                    selectByMouse: true
                                    clip: true
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: Appearance.font.pixelSize.small

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: searchInput.text.length === 0
                                        text: Translation.tr("Search ticker, bStock (NVDAB), or crypto...")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colOnSurfaceVariant
                                        opacity: 0.6
                                    }

                                    onActiveFocusChanged: {
                                        if (activeFocus) root.activateBackingWindow()
                                    }
                                    onTextChanged: Stocks.search(text)
                                    Keys.onReturnPressed: root.submitSearch()
                                    Keys.onEnterPressed: root.submitSearch()
                                    Keys.onEscapePressed: root.toggleSwitcher()
                                }

                                Rectangle {
                                    visible: searchInput.text.length > 0
                                    Layout.preferredWidth: 22
                                    Layout.preferredHeight: 22
                                    radius: Appearance.rounding.full
                                    color: clearSearchMouse.containsMouse
                                        ? Qt.alpha(Appearance.colors.colOnSurface, 0.12)
                                        : "transparent"

                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "close"
                                        iconSize: 15
                                        color: Appearance.colors.colOnSurfaceVariant
                                    }

                                    MouseArea {
                                        id: clearSearchMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            searchInput.text = ""
                                            Stocks.clearSearch()
                                            root.focusSearchInput()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Active Pinned Stocks Strip (Up to 3 stocks shown in Bar & Desktop Widget)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: pinnedCol.implicitHeight + 14
                        radius: root.innerRadius
                        color: root.tileBg

                        ColumnLayout {
                            id: pinnedCol
                            anchors { fill: parent; margins: 8 }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                MaterialSymbol {
                                    text: "keep"
                                    iconSize: 14
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    text: Translation.tr("Pinned in Bar & Widget (%1/3)").arg(Stocks.selectedSymbols.length)
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnSurface
                                }
                                Item { Layout.fillWidth: true }
                                StyledText {
                                    text: Stocks.selectedSymbols.length < Stocks.maxSelectedSymbols
                                        ? Translation.tr("%1 slot(s) free · Tap + Pin").arg(Stocks.maxSelectedSymbols - Stocks.selectedSymbols.length)
                                        : Translation.tr("Max 3 pinned · Tap × or Swap")
                                    font.pixelSize: 9
                                    color: Appearance.colors.colOnSurfaceVariant
                                    opacity: 0.72
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: Stocks.selectedSymbols
                                    delegate: Rectangle {
                                        id: pinnedChip
                                        required property string modelData
                                        implicitWidth: pinnedChipRow.implicitWidth + (Stocks.selectedSymbols.length > 1 ? 10 : 14)
                                        implicitHeight: 26
                                        radius: Appearance.rounding.full
                                        color: Appearance.colors.colPrimary

                                        RowLayout {
                                            id: pinnedChipRow
                                            anchors.centerIn: parent
                                            spacing: 4

                                            StyledText {
                                                Layout.leftMargin: Stocks.selectedSymbols.length > 1 ? 4 : 0
                                                text: Stocks.shortSymbol(pinnedChip.modelData)
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: Font.Bold
                                                color: Appearance.colors.colOnPrimary
                                            }

                                            Rectangle {
                                                visible: Stocks.selectedSymbols.length > 1
                                                Layout.preferredWidth: 20
                                                Layout.preferredHeight: 20
                                                radius: Appearance.rounding.full
                                                color: unpinChipMouse.containsMouse
                                                    ? Qt.alpha(Appearance.colors.colOnPrimary, 0.24)
                                                    : "transparent"

                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "close"
                                                    iconSize: 13
                                                    color: Appearance.colors.colOnPrimary
                                                }

                                                MouseArea {
                                                    id: unpinChipMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.togglePinSymbol(pinnedChip.modelData)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Search Results List
                    StyledListView {
                        id: searchResultsList
                        visible: searchInput.text.trim().length > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 260
                        focus: false
                        activeFocusOnTab: false
                        clip: true
                        spacing: 6
                        model: Stocks.searchResults

                        delegate: Rectangle {
                            id: resultItem
                            required property var modelData
                            readonly property bool isPinned: Stocks.selectedSymbols.includes(modelData.symbol)
                            readonly property bool atCap: Stocks.selectedSymbols.length >= Stocks.maxSelectedSymbols

                            width: searchResultsList.width
                            height: 46
                            radius: Appearance.rounding.normal
                            color: resMouse.containsMouse
                                ? Qt.alpha(Appearance.colors.colPrimary, 0.2)
                                : root.tileBg

                            Behavior on color { ColorAnimation { duration: 100 } }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                                spacing: 8

                                // Left info area (non-overlapping with Pin button so clicks never conflict)
                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    ColumnLayout {
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                        spacing: -1

                                        RowLayout {
                                            spacing: 6
                                            StyledText {
                                                text: resultItem.modelData.symbol
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.Bold
                                                color: root.tileFg
                                            }
                                            StyledText {
                                                visible: (resultItem.modelData.exchange || resultItem.modelData.type).length > 0
                                                text: [resultItem.modelData.exchange, resultItem.modelData.type].filter(Boolean).join(" · ")
                                                font.pixelSize: 10
                                                color: Appearance.colors.colOnSurfaceVariant
                                                opacity: 0.72
                                                elide: Text.ElideRight
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: resultItem.modelData.name
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: Appearance.colors.colOnSurfaceVariant
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: resMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.pickSymbol(resultItem.modelData.symbol, true)
                                    }
                                }

                                // Pin/unpin toggle pill (allows picking up to 3 stocks without closing search)
                                Rectangle {
                                    Layout.preferredWidth: pinResRow.implicitWidth + 14
                                    Layout.preferredHeight: 28
                                    radius: Appearance.rounding.full
                                    color: resultItem.isPinned
                                        ? Appearance.colors.colPrimary
                                        : (pinResMouse.containsMouse
                                            ? Qt.alpha(Appearance.colors.colPrimary, 0.26)
                                            : Qt.alpha(Appearance.colors.colPrimary, 0.12))
                                    border.width: resultItem.isPinned ? 0 : 1
                                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.35)

                                    RowLayout {
                                        id: pinResRow
                                        anchors.centerIn: parent
                                        spacing: 3

                                        MaterialSymbol {
                                            text: resultItem.isPinned ? "check" : (resultItem.atCap ? "swap_horiz" : "add")
                                            iconSize: 14
                                            color: resultItem.isPinned ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                                        }

                                        StyledText {
                                            text: resultItem.isPinned
                                                ? Translation.tr("Pinned")
                                                : (resultItem.atCap ? Translation.tr("Swap") : Translation.tr("Pin"))
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: resultItem.isPinned ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                                        }
                                    }

                                    MouseArea {
                                        id: pinResMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.togglePinSymbol(resultItem.modelData.symbol)
                                    }
                                }
                            }
                        }

                        footer: Item {
                            width: searchResultsList.width
                            height: (!Stocks.searching && searchInput.text.trim().length > 0) ? 48 : 0
                            visible: height > 0

                            Rectangle {
                                anchors { fill: parent; topMargin: 4 }
                                radius: Appearance.rounding.normal
                                color: Qt.alpha(Appearance.colors.colPrimary, 0.16)

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                                    spacing: 8

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        RowLayout {
                                            anchors.fill: parent
                                            spacing: 6
                                            MaterialSymbol {
                                                text: "bolt"
                                                iconSize: 18
                                                color: Appearance.colors.colPrimary
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: `Load "${searchInput.text.trim().toUpperCase()}" directly`
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnSurface
                                                elide: Text.ElideRight
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const sym = Stocks.normalizeSymbol(searchInput.text.trim())
                                                if (sym) root.pickSymbol(sym, true)
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: pinDirectRow.implicitWidth + 14
                                        Layout.preferredHeight: 28
                                        radius: Appearance.rounding.full
                                        color: pinDirectMouse.containsMouse
                                            ? Qt.alpha(Appearance.colors.colPrimary, 0.3)
                                            : Qt.alpha(Appearance.colors.colPrimary, 0.18)
                                        border.width: 1
                                        border.color: Qt.alpha(Appearance.colors.colPrimary, 0.4)

                                        RowLayout {
                                            id: pinDirectRow
                                            anchors.centerIn: parent
                                            spacing: 3
                                            MaterialSymbol {
                                                text: "add"
                                                iconSize: 14
                                                color: Appearance.colors.colPrimary
                                            }
                                            StyledText {
                                                text: Translation.tr("Pin")
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: Appearance.colors.colPrimary
                                            }
                                        }

                                        MouseArea {
                                            id: pinDirectMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const sym = Stocks.normalizeSymbol(searchInput.text.trim())
                                                if (sym) root.togglePinSymbol(sym)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Watchlist & Quick Add (when search box is empty)
                    Flickable {
                        id: manageFlick
                        visible: searchInput.text.trim().length === 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 260
                        focus: false
                        activeFocusOnTab: false
                        clip: true
                        contentWidth: width
                        contentHeight: manageCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        TouchpadScrollArea { flickable: manageFlick }

                        ColumnLayout {
                            id: manageCol
                            width: manageFlick.width
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Watchlist")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnSurfaceVariant
                                opacity: 0.75
                            }

                            Repeater {
                                model: Stocks.watchlist
                                delegate: Rectangle {
                                    id: wlManageRow
                                    required property string modelData
                                    readonly property var q: Stocks.quoteFor(modelData)
                                    readonly property bool isActive: modelData === Stocks.activeSymbol
                                    readonly property bool isPinned: Stocks.selectedSymbols.includes(modelData)
                                    readonly property bool atCap: Stocks.selectedSymbols.length >= Stocks.maxSelectedSymbols
                                    readonly property bool hasP: (q?.price ?? 0) > 0
                                    readonly property bool isUp: (q?.change ?? 0) >= 0

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 44
                                    radius: Appearance.rounding.normal
                                    color: isActive
                                        ? Appearance.colors.colPrimary
                                        : (wlRowMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.18) : root.tileBg)

                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    RowLayout {
                                        anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                                        spacing: 6

                                        // Non-overlapping info click area so Pin & Remove buttons never get swallowed
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true

                                            RowLayout {
                                                anchors.fill: parent
                                                spacing: 6

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: -2

                                                    StyledText {
                                                        text: wlManageRow.modelData
                                                        font.pixelSize: Appearance.font.pixelSize.small
                                                        font.weight: Font.Bold
                                                        color: wlManageRow.isActive ? Appearance.colors.colOnPrimary : root.tileFg
                                                    }
                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        text: wlManageRow.q?.name || wlManageRow.modelData
                                                        font.pixelSize: 10
                                                        color: wlManageRow.isActive
                                                            ? Qt.alpha(Appearance.colors.colOnPrimary, 0.8)
                                                            : Appearance.colors.colOnSurfaceVariant
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                ColumnLayout {
                                                    spacing: -2
                                                    Layout.alignment: Qt.AlignVCenter

                                                    StyledText {
                                                        Layout.alignment: Qt.AlignRight
                                                        text: wlManageRow.hasP
                                                            ? Stocks.formatCompactPrice(wlManageRow.q.price, wlManageRow.q.currency)
                                                            : "--"
                                                        font.pixelSize: Appearance.font.pixelSize.small
                                                        font.weight: Font.Bold
                                                        font.features: ({ "tnum": 1 })
                                                        color: wlManageRow.isActive ? Appearance.colors.colOnPrimary : root.tileFg
                                                    }
                                                    StyledText {
                                                        Layout.alignment: Qt.AlignRight
                                                        visible: wlManageRow.hasP
                                                        text: Stocks.formatPercent(wlManageRow.q.changePercent)
                                                        font.pixelSize: 10
                                                        font.weight: Font.DemiBold
                                                        font.features: ({ "tnum": 1 })
                                                        color: wlManageRow.isActive
                                                            ? Appearance.colors.colOnPrimary
                                                            : (wlManageRow.isUp ? root.upColor : root.downColor)
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: wlRowMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.pickSymbol(wlManageRow.modelData, false)
                                            }
                                        }

                                        // Pin / unpin pill button (up to 3)
                                        Rectangle {
                                            Layout.preferredWidth: pinWlRow.implicitWidth + 12
                                            Layout.preferredHeight: 26
                                            radius: Appearance.rounding.full
                                            color: wlManageRow.isPinned
                                                ? (wlManageRow.isActive
                                                    ? Qt.alpha(Appearance.colors.colOnPrimary, 0.22)
                                                    : Appearance.colors.colPrimary)
                                                : (pinWlMouse.containsMouse
                                                    ? Qt.alpha(wlManageRow.isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary, 0.25)
                                                    : Qt.alpha(wlManageRow.isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary, 0.12))
                                            border.width: wlManageRow.isPinned ? 0 : 1
                                            border.color: Qt.alpha(wlManageRow.isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary, 0.35)

                                            RowLayout {
                                                id: pinWlRow
                                                anchors.centerIn: parent
                                                spacing: 3

                                                MaterialSymbol {
                                                    text: wlManageRow.isPinned ? "check" : (wlManageRow.atCap ? "swap_horiz" : "add")
                                                    iconSize: 13
                                                    color: wlManageRow.isPinned
                                                        ? Appearance.colors.colOnPrimary
                                                        : (wlManageRow.isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary)
                                                }

                                                StyledText {
                                                    text: wlManageRow.isPinned
                                                        ? Translation.tr("Pinned")
                                                        : (wlManageRow.atCap ? Translation.tr("Swap") : Translation.tr("Pin"))
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: wlManageRow.isPinned
                                                        ? Appearance.colors.colOnPrimary
                                                        : (wlManageRow.isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary)
                                                }
                                            }

                                            MouseArea {
                                                id: pinWlMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.togglePinSymbol(wlManageRow.modelData)
                                            }
                                        }

                                        Rectangle {
                                            visible: Stocks.watchlist.length > 1
                                            Layout.preferredWidth: 26
                                            Layout.preferredHeight: 26
                                            radius: Appearance.rounding.full
                                            color: rmMouse.containsMouse ? Qt.alpha(Appearance.colors.colError, 0.25) : "transparent"

                                            MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "close"
                                                iconSize: 15
                                                color: wlManageRow.isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
                                            }

                                            MouseArea {
                                                id: rmMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: Stocks.removeWatchlistSymbol(wlManageRow.modelData)
                                            }
                                        }
                                    }
                                }
                            }

                            StyledText {
                                Layout.topMargin: 6
                                text: Translation.tr("Quick Add")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnSurfaceVariant
                                opacity: 0.75
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: Stocks.popularPresets.filter(p => !Stocks.watchlist.includes(p.symbol))
                                    delegate: Rectangle {
                                        id: presetBtn
                                        required property var modelData
                                        implicitWidth: presetBtnRow.implicitWidth + 14
                                        implicitHeight: 26
                                        radius: Appearance.rounding.full
                                        color: presetBtnMouse.containsMouse
                                            ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                            : root.tileBg

                                        RowLayout {
                                            id: presetBtnRow
                                            anchors.centerIn: parent
                                            spacing: 3
                                            MaterialSymbol {
                                                text: "add"
                                                iconSize: 13
                                                color: Appearance.colors.colPrimary
                                            }
                                            StyledText {
                                                text: Stocks.shortSymbol(presetBtn.modelData.symbol)
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: Font.DemiBold
                                                color: root.tileFg
                                            }
                                        }

                                        MouseArea {
                                            id: presetBtnMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.togglePinSymbol(presetBtn.modelData.symbol)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
