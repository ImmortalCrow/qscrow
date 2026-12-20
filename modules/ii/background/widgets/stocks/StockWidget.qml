import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root
    configEntryName: "stocks"
    hoverEnabled: true

    readonly property real cardSpacing: 12
    readonly property real singleWidth: 132
    readonly property real cardHeight: 120
    readonly property real doubleHeight: root.cardHeight * 2 + root.cardSpacing

    readonly property real snapWidth1: root.singleWidth
    readonly property real snapWidth2: root.singleWidth * 2 + root.cardSpacing
    readonly property real snapWidth3: root.singleWidth * 3 + root.cardSpacing * 2

    property string sizeMode: root.configEntry.sizeMode ?? "2x2"
    property bool showingSwitcher: false
    property bool multiOverviewMode: true
    property string resizeStartMode: ""
    property bool flipInProgress: false
    property int focusRetryPass: 0

    readonly property var selectedList: (Stocks.selectedSymbols && Stocks.selectedSymbols.length > 0)
        ? Stocks.selectedSymbols
        : [Stocks.activeSymbol]
    readonly property bool multiMode: selectedList.length > 1

    readonly property real baseWidth: {
        switch (root.sizeMode) {
        case "1x1": return root.snapWidth1
        case "1x2": return root.snapWidth2
        case "2x3": return root.snapWidth3
        default:    return root.snapWidth2 // "2x2"
        }
    }
    readonly property real baseHeight: (root.sizeMode === "2x2" || root.sizeMode === "2x3")
        ? root.doubleHeight
        : root.cardHeight

    // Expand smoothly if user opens switcher from compact 1x1 / 1x2 modes
    property real widgetWidth: root.showingSwitcher ? Math.max(root.baseWidth, root.snapWidth2) : root.baseWidth
    property real widgetHeight: root.showingSwitcher ? Math.max(root.baseHeight, root.doubleHeight) : root.baseHeight

    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight

    draggable: placementStrategy === "free" && !Config.options.background.widgetsLocked && !root.showingSwitcher

    function ensureSearchFocus() {
        if (!root.showingSwitcher || GlobalStates.screenLocked) return
        // Focus searchInput FIRST, then assert GlobalStates.desktopWidgetKeyboardFocus = true
        // AFTERWARD: if WidgetCanvas previously held activeFocus, forceActiveFocus() synchronously
        // triggers WidgetCanvas.onActiveFocusChanged -> desktopWidgetKeyboardFocus = false.
        // Re-asserting true immediately (paired with Background.qml's release grace) prevents
        // WlrLayershell.keyboardFocus from dropping to None mid-handoff.
        searchInput.forceActiveFocus()
        GlobalStates.desktopWidgetKeyboardFocus = true
    }

    onShowingSwitcherChanged: {
        if (root.showingSwitcher) {
            searchInput.text = ""
            Stocks.clearSearch()
            root.focusRetryPass = 0
            root.ensureSearchFocus()
            Qt.callLater(() => root.ensureSearchFocus())
            focusRetryTimer.restart()
        } else {
            focusRetryTimer.stop()
            root.focusRetryPass = 0
            GlobalStates.desktopWidgetKeyboardFocus = false
            Stocks.clearSearch()
        }
    }

    onMultiModeChanged: {
        if (root.multiMode) root.multiOverviewMode = true
    }

    Component.onCompleted: Stocks.consumers++

    Component.onDestruction: {
        focusRetryTimer.stop()
        flipGuardTimer.stop()
        Stocks.consumers = Math.max(0, Stocks.consumers - 1)
        if (root.showingSwitcher) GlobalStates.desktopWidgetKeyboardFocus = false
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked && root.showingSwitcher) {
                root.showingSwitcher = false
            }
        }
        function onDesktopWidgetKeyboardFocusChanged() {
            if (root.showingSwitcher && !GlobalStates.desktopWidgetKeyboardFocus && !GlobalStates.screenLocked) {
                GlobalStates.desktopWidgetKeyboardFocus = true
            }
        }
    }

    Timer {
        id: flipGuardTimer
        interval: 320
        repeat: false
        onTriggered: root.flipInProgress = false
    }

    // Multi-pass focus assertion across flip + resize animations so typing works on first keypress
    Timer {
        id: focusRetryTimer
        interval: 120
        repeat: true
        onTriggered: {
            root.focusRetryPass += 1
            if (!root.showingSwitcher || GlobalStates.screenLocked) {
                stop()
                return
            }
            if (!searchInput.activeFocus) {
                root.ensureSearchFocus()
            } else {
                GlobalStates.desktopWidgetKeyboardFocus = true
            }
            if (root.focusRetryPass >= 3) {
                stop()
            }
        }
    }

    Behavior on widgetWidth {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    Behavior on widgetHeight {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    function modeForDrag(dx, dy, startWidth) {
        if (root.resizeStartMode === "") root.resizeStartMode = root.sizeMode
        const startTall = (root.resizeStartMode === "2x2" || root.resizeStartMode === "2x3")
        const targetH = (startTall ? root.doubleHeight : root.cardHeight) + dy
        const wantTall = targetH > (root.cardHeight + root.doubleHeight) * 0.5
        const targetW = startWidth + dx

        if (!wantTall) {
            return targetW < (root.snapWidth1 + root.snapWidth2) * 0.5 ? "1x1" : "1x2"
        }
        return targetW < (root.snapWidth2 + root.snapWidth3) * 0.5 ? "2x2" : "2x3"
    }

    function toggleSwitcher() {
        if (root.flipInProgress) return
        root.flipInProgress = true
        flipGuardTimer.restart()
        // Claim keyboard focus immediately when opening so Wayland activates before the flip finishes
        if (!root.showingSwitcher) {
            GlobalStates.desktopWidgetKeyboardFocus = true
        }
        cardWrapper.flip()
    }

    function openDetailFor(sym) {
        if (sym) Stocks.selectSymbol(sym, false)
        root.multiOverviewMode = false
    }

    function pickSymbol(sym, addToList) {
        if (!Stocks.selectSymbol(sym, addToList)) return
        if (root.showingSwitcher) root.toggleSwitcher()
    }

    function togglePinSymbol(sym) {
        Stocks.toggleSelectedSymbol(sym)
        if (root.showingSwitcher) {
            Qt.callLater(() => root.ensureSearchFocus())
        }
    }

    function addFromSearch(sym) {
        const clean = Stocks.normalizeSymbol(sym)
        if (!clean) return
        if (root.selectedList.includes(clean)) {
            Stocks.selectSymbol(clean, true)
        } else {
            Stocks.toggleSelectedSymbol(clean)
        }
        searchInput.text = ""
        Stocks.clearSearch()
        if (root.showingSwitcher) {
            Qt.callLater(() => root.ensureSearchFocus())
        }
    }

    function submitSearch() {
        const q = searchInput.text.trim()
        if (!q) {
            if (root.showingSwitcher) root.toggleSwitcher()
            return
        }
        if (Stocks.searchResults.length > 0) {
            root.addFromSearch(Stocks.searchResults[0].symbol)
            return
        }
        const normalized = Stocks.normalizeSymbol(q)
        if (normalized) {
            root.addFromSearch(normalized)
        }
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
    readonly property color textPrimary: Appearance.colors.colOnPrimaryContainer
    readonly property color tileBg: Appearance.colors.colSurfaceVariant ?? ColorUtils.transparentize(Appearance.colors.colLayer0, 0.78)
    readonly property color tileFg: Appearance.colors.colOnSurfaceVariant ?? Appearance.colors.colOnPrimaryContainer

    readonly property real displayChange: (Stocks.activeRange !== "1D" && root.chart)
        ? (root.chart.rangeChange ?? 0)
        : (root.quote?.change ?? 0)
    readonly property real displayChangePercent: (Stocks.activeRange !== "1D" && root.chart)
        ? (root.chart.rangeChangePercent ?? 0)
        : (root.quote?.changePercent ?? 0)

    // Reusable interactive chart component
    component StockChart: Item {
        id: chartRoot
        property var chartData: null
        property color lineColor: root.trendColor
        property bool interactive: true
        property bool showRefLine: true
        property string rangeKey: Stocks.activeRange
        property string currency: root.quote?.currency ?? "USD"

        property int hoverIndex: -1
        readonly property bool hoverActive: interactive && hoverArea.containsMouse && hoverIndex >= 0 && chartData && chartData.points && hoverIndex < chartData.points.length
        readonly property real hoverPrice: hoverActive ? chartData.points[hoverIndex].p : 0
        readonly property double hoverTime: hoverActive ? chartData.points[hoverIndex].t : 0
        readonly property real hoverBase: (chartData && chartData.previousClose > 0)
            ? chartData.previousClose
            : ((chartData && chartData.firstPrice > 0) ? chartData.firstPrice : 0)
        readonly property real hoverChange: hoverActive && hoverBase > 0 ? (hoverPrice - hoverBase) : 0
        readonly property real hoverChangePercent: hoverActive && hoverBase > 0 ? ((hoverPrice - hoverBase) / hoverBase) * 100 : 0

        onChartDataChanged: canvas.requestPaint()
        onLineColorChanged: canvas.requestPaint()
        onHoverIndexChanged: canvas.requestPaint()
        onWidthChanged: canvas.requestPaint()
        onHeightChanged: canvas.requestPaint()

        Canvas {
            id: canvas
            anchors.fill: parent
            antialiasing: true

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

                const data = chartRoot.chartData
                const pts = data?.points
                if (!pts || pts.length < 2) {
                    ctx.strokeStyle = Qt.alpha(chartRoot.lineColor, 0.25)
                    ctx.lineWidth = 1.5
                    drawDashedLine(4, h * 0.55, w - 4, h * 0.55, 4, 4)
                    return
                }

                const padX = chartRoot.interactive ? 4 : 2
                const padTop = chartRoot.interactive ? 8 : 4
                const padBottom = chartRoot.interactive ? 8 : 4
                const plotW = Math.max(1, w - padX * 2)
                const plotH = Math.max(1, h - padTop - padBottom)

                let minVal = data.min
                let maxVal = data.max
                const refVal = data.previousClose || 0
                if (chartRoot.showRefLine && refVal > 0 && chartRoot.rangeKey === "1D") {
                    minVal = Math.min(minVal, refVal)
                    maxVal = Math.max(maxVal, refVal)
                }
                const span = Math.max(maxVal - minVal, minVal * 0.0005, 0.0001)

                function xAt(idx) {
                    return padX + (idx / (pts.length - 1)) * plotW
                }
                function yAt(price) {
                    return padTop + (1 - (price - minVal) / span) * plotH
                }

                if (chartRoot.showRefLine && refVal > 0 && chartRoot.rangeKey === "1D") {
                    const ry = yAt(refVal)
                    ctx.strokeStyle = Qt.alpha(root.textPrimary, 0.22)
                    ctx.lineWidth = 1
                    drawDashedLine(padX, ry, w - padX, ry, 3, 3)
                }

                const grad = ctx.createLinearGradient(0, padTop, 0, h - padBottom)
                grad.addColorStop(0, Qt.alpha(chartRoot.lineColor, 0.28))
                grad.addColorStop(1, Qt.alpha(chartRoot.lineColor, 0.0))

                ctx.beginPath()
                ctx.moveTo(xAt(0), yAt(pts[0].p))
                for (let i = 1; i < pts.length; i++) {
                    ctx.lineTo(xAt(i), yAt(pts[i].p))
                }
                ctx.lineTo(xAt(pts.length - 1), h - padBottom)
                ctx.lineTo(xAt(0), h - padBottom)
                ctx.closePath()
                ctx.fillStyle = grad
                ctx.fill()

                ctx.beginPath()
                ctx.moveTo(xAt(0), yAt(pts[0].p))
                for (let i = 1; i < pts.length; i++) {
                    ctx.lineTo(xAt(i), yAt(pts[i].p))
                }
                ctx.strokeStyle = chartRoot.lineColor
                ctx.lineWidth = chartRoot.interactive ? 2.1 : 1.7
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                ctx.stroke()

                if (chartRoot.hoverActive) {
                    const hx = xAt(chartRoot.hoverIndex)
                    const hy = yAt(pts[chartRoot.hoverIndex].p)

                    ctx.strokeStyle = Qt.alpha(root.textPrimary, 0.35)
                    ctx.lineWidth = 1
                    drawDashedLine(hx, padTop, hx, h - padBottom, 2, 2)

                    ctx.beginPath()
                    ctx.arc(hx, hy, 6, 0, Math.PI * 2)
                    ctx.fillStyle = Qt.alpha(chartRoot.lineColor, 0.25)
                    ctx.fill()

                    ctx.beginPath()
                    ctx.arc(hx, hy, 3.2, 0, Math.PI * 2)
                    ctx.fillStyle = chartRoot.lineColor
                    ctx.fill()
                } else if (chartRoot.interactive) {
                    const lx = xAt(pts.length - 1)
                    const ly = yAt(pts[pts.length - 1].p)
                    ctx.beginPath()
                    ctx.arc(lx, ly, 5.5, 0, Math.PI * 2)
                    ctx.fillStyle = Qt.alpha(chartRoot.lineColor, 0.24)
                    ctx.fill()

                    ctx.beginPath()
                    ctx.arc(lx, ly, 2.8, 0, Math.PI * 2)
                    ctx.fillStyle = chartRoot.lineColor
                    ctx.fill()
                }
            }
        }

        MouseArea {
            id: hoverArea
            anchors.fill: parent
            enabled: chartRoot.interactive
            hoverEnabled: chartRoot.interactive
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.CrossCursor

            function updateIndex(mx) {
                const pts = chartRoot.chartData?.points
                if (!pts || pts.length < 2) {
                    chartRoot.hoverIndex = -1
                    return
                }
                const padX = 4
                const plotW = Math.max(1, width - padX * 2)
                const ratio = Math.max(0, Math.min(1, (mx - padX) / plotW))
                chartRoot.hoverIndex = Math.round(ratio * (pts.length - 1))
            }

            onPositionChanged: (mouse) => updateIndex(mouse.x)
            onEntered: updateIndex(mouseX)
            onExited: chartRoot.hoverIndex = -1
        }
    }

    // Visual range slider indicator (Day Range / 52W Range)
    component RangeBar: ColumnLayout {
        id: rangeBarRoot
        property string title: ""
        property real low: 0
        property real high: 0
        property real current: 0
        property string currency: "USD"
        property color accent: root.trendColor

        readonly property bool valid: low > 0 && high > low && current > 0
        readonly property real ratio: valid ? Math.max(0, Math.min(1, (current - low) / (high - low))) : 0.5

        spacing: 3

        RowLayout {
            Layout.fillWidth: true
            StyledText {
                text: rangeBarRoot.title
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.Medium
                color: root.tileFg
                opacity: 0.65
            }
            Item { Layout.fillWidth: true }
            StyledText {
                text: rangeBarRoot.valid
                    ? `${Stocks.formatCompactPrice(rangeBarRoot.low, rangeBarRoot.currency)} – ${Stocks.formatCompactPrice(rangeBarRoot.high, rangeBarRoot.currency)}`
                    : "--"
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
                color: root.tileFg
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
                color: Qt.alpha(root.tileFg, 0.16)

                Rectangle {
                    width: parent.width * rangeBarRoot.ratio
                    height: parent.height
                    radius: 2
                    color: Qt.alpha(rangeBarRoot.accent, 0.75)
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
                border.color: Appearance.colors.colLayer0
            }
        }
    }

    // Compact metric tile
    component MetricTile: Rectangle {
        id: tileRoot
        property string label: ""
        property string value: "--"
        property string icon: ""

        radius: Appearance.rounding?.small ?? 10
        color: root.tileBg
        implicitHeight: 38

        ColumnLayout {
            anchors {
                fill: parent
                leftMargin: 8
                rightMargin: 8
                topMargin: 4
                bottomMargin: 4
            }
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 3
                MaterialSymbol {
                    visible: tileRoot.icon.length > 0
                    text: tileRoot.icon
                    iconSize: 11
                    color: Appearance.colors.colPrimary
                    opacity: 0.85
                }
                StyledText {
                    Layout.fillWidth: true
                    text: tileRoot.label
                    font.pixelSize: 10
                    color: root.tileFg
                    opacity: 0.6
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

    // Horizontal live watchlist chip strip (right-click any chip to pin/unpin up to 3)
    component WatchlistStrip: Item {
        id: stripRoot
        property bool showPrice: false
        implicitHeight: 28

        Flickable {
            id: chipFlick
            anchors.fill: parent
            contentWidth: chipRow.implicitWidth
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (event) => {
                    const delta = event.angleDelta.y !== 0 ? -event.angleDelta.y : -event.angleDelta.x
                    const maxScroll = Math.max(0, chipFlick.contentWidth - chipFlick.width)
                    chipFlick.contentX = Math.max(0, Math.min(maxScroll, chipFlick.contentX + delta * 0.5))
                }
            }

            RowLayout {
                id: chipRow
                height: chipFlick.height
                spacing: 5

                Repeater {
                    model: Stocks.watchlist
                    delegate: Rectangle {
                        id: chipItem
                        required property string modelData
                        readonly property var q: Stocks.quoteFor(modelData)
                        readonly property bool isActive: modelData === Stocks.activeSymbol
                        readonly property bool isPinned: root.selectedList.includes(modelData)
                        readonly property bool hasP: (q?.price ?? 0) > 0
                        readonly property bool isUp: (q?.change ?? 0) >= 0

                        Layout.preferredHeight: 26
                        implicitWidth: chipInner.implicitWidth + 14
                        radius: Appearance.rounding.full
                        color: isActive
                            ? Appearance.colors.colPrimary
                            : (isPinned ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : root.tileBg)
                        border.width: isPinned && !isActive ? 1 : 0
                        border.color: Appearance.colors.colPrimary

                        Behavior on color { ColorAnimation { duration: 150 } }

                        RowLayout {
                            id: chipInner
                            anchors.centerIn: parent
                            spacing: 4

                            MaterialSymbol {
                                visible: chipItem.isPinned
                                text: "keep"
                                iconSize: 10
                                color: chipItem.isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                            }

                            StyledText {
                                text: Stocks.shortSymbol(chipItem.modelData)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                                color: chipItem.isActive
                                    ? Appearance.colors.colOnPrimary
                                    : root.tileFg
                            }

                            StyledText {
                                visible: stripRoot.showPrice && chipItem.hasP
                                text: Stocks.formatCompactPrice(chipItem.q.price, chipItem.q.currency)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Medium
                                font.features: ({ "tnum": 1 })
                                color: chipItem.isActive
                                    ? Qt.alpha(Appearance.colors.colOnPrimary, 0.85)
                                    : Qt.alpha(root.tileFg, 0.75)
                            }

                            StyledText {
                                visible: chipItem.hasP
                                text: Stocks.formatPercent(chipItem.q.changePercent)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                color: chipItem.isActive
                                    ? Appearance.colors.colOnPrimary
                                    : (chipItem.isUp ? root.upColor : root.downColor)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) {
                                    Stocks.toggleSelectedSymbol(chipItem.modelData)
                                } else {
                                    Stocks.selectSymbol(chipItem.modelData, false)
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: Appearance.rounding.full
                    color: root.tileBg

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "add"
                        iconSize: 15
                        color: root.tileFg
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: GlobalStates.desktopWidgetKeyboardFocus = true
                        onClicked: root.toggleSwitcher()
                    }
                }
            }
        }
    }

    // Small circular icon button
    component CircleIconBtn: Rectangle {
        id: iconBtn
        property string icon: ""
        property int btnSize: 24
        property bool spinning: false
        property bool claimKeyboardFocus: false
        property color iconColor: root.textPrimary
        property color bgColor: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.78)
        signal clicked()

        implicitWidth: btnSize
        implicitHeight: btnSize
        radius: Appearance.rounding.full
        color: btnMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : bgColor

        Behavior on color { ColorAnimation { duration: 120 } }

        MaterialSymbol {
            anchors.centerIn: parent
            text: iconBtn.icon
            iconSize: Math.round(iconBtn.btnSize * 0.6)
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
            onPressed: {
                if (iconBtn.claimKeyboardFocus) GlobalStates.desktopWidgetKeyboardFocus = true
            }
            onClicked: iconBtn.clicked()
        }
    }

    // Live status pill
    component LivePill: Rectangle {
        id: livePill
        property bool compact: false
        implicitWidth: liveRow.implicitWidth + (compact ? 8 : 10)
        implicitHeight: 18
        radius: Appearance.rounding.full
        color: Stocks.wsConnected
            ? Qt.alpha(root.upColor, 0.16)
            : Qt.alpha(root.textPrimary, 0.12)

        RowLayout {
            id: liveRow
            anchors.centerIn: parent
            spacing: 4

            Rectangle {
                implicitWidth: 6
                implicitHeight: 6
                radius: 3
                color: Stocks.wsConnected ? root.upColor : Qt.alpha(root.textPrimary, 0.55)

                SequentialAnimation on opacity {
                    running: Stocks.wsConnected && root.visible
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.35; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutSine }
                }
            }

            StyledText {
                text: livePill.compact
                    ? (Stocks.wsConnected ? "LIVE" : "SYNC")
                    : (Stocks.wsConnected ? Stocks.marketSessionLabel(root.quote) : "SYNC")
                font.pixelSize: 10
                font.weight: Font.Bold
                color: Stocks.wsConnected ? root.upColor : Qt.alpha(root.textPrimary, 0.7)
            }
        }
    }

    FlipCard {
        id: cardWrapper
        anchors.fill: parent
        onFlipped: root.showingSwitcher = !root.showingSwitcher

        WidgetCard {
            id: card
            implicitWidth: root.widgetWidth
            implicitHeight: root.widgetHeight
            widget: root

            // FRONT FACE: Adaptive layout by sizeMode
            Loader {
                id: frontLoader
                anchors.fill: parent
                visible: !root.showingSwitcher
                active: !root.showingSwitcher
                sourceComponent: {
                    if (root.sizeMode === "1x1") return oneByOneContent
                    if (root.sizeMode === "1x2") return oneByTwoContent
                    if (root.sizeMode === "2x3") return twoByThreeContent
                    return twoByTwoContent
                }
            }

            // 1x1 Compact Live Card (adapts cleanly for 1 stock or 2-3 stacked stocks)
            Component {
                id: oneByOneContent
                ColumnLayout {
                    anchors { fill: parent; margins: 11 }
                    spacing: 4

                    // Multi-stock compact stack (2-3 stocks)
                    ColumnLayout {
                        visible: root.multiMode
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Rectangle {
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: 3
                                color: Stocks.wsConnected ? root.upColor : Qt.alpha(root.textPrimary, 0.45)
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: `${root.selectedList.length} Stocks`
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: root.textPrimary
                                opacity: 0.78
                            }
                            CircleIconBtn {
                                icon: "search"
                                btnSize: 20
                                claimKeyboardFocus: true
                                onClicked: root.toggleSwitcher()
                            }
                        }

                        Repeater {
                            model: root.selectedList
                            delegate: Item {
                                id: mini1x1Row
                                required property string modelData
                                readonly property var q: Stocks.quoteFor(modelData)
                                readonly property bool hasP: (q?.price ?? 0) > 0
                                readonly property bool isUp: (q?.change ?? 0) >= 0

                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 4

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Stocks.shortSymbol(mini1x1Row.modelData)
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: root.textPrimary
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        text: mini1x1Row.hasP ? Stocks.formatCompactPrice(mini1x1Row.q.price, mini1x1Row.q.currency) : "--"
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        font.features: ({ "tnum": 1 })
                                        color: !mini1x1Row.hasP ? root.textPrimary : (mini1x1Row.isUp ? root.upColor : root.downColor)
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: GlobalStates.desktopWidgetKeyboardFocus = true
                                    onClicked: root.toggleSwitcher()
                                }
                            }
                        }
                    }

                    // Single-stock classic 1x1 card
                    ColumnLayout {
                        visible: !root.multiMode
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Rectangle {
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: 3
                                color: Stocks.wsConnected ? root.upColor : Qt.alpha(root.textPrimary, 0.45)
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Stocks.shortSymbol(Stocks.activeSymbol)
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Bold
                                color: root.textPrimary
                                elide: Text.ElideRight

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleSwitcher()
                                }
                            }

                            CircleIconBtn {
                                icon: "search"
                                btnSize: 22
                                claimKeyboardFocus: true
                                onClicked: root.toggleSwitcher()
                            }
                        }

                        StockChart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            chartData: root.chart
                            lineColor: root.trendColor
                            interactive: false
                            showRefLine: false
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: -1

                            StyledText {
                                Layout.fillWidth: true
                                text: root.hasPrice
                                    ? Stocks.formatCompactPrice(root.quote.price, root.quote.currency)
                                    : "--"
                                font.pixelSize: Appearance.font.pixelSize.larger
                                font.weight: Font.Bold
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                                color: root.quote.tickDirection > 0
                                    ? root.upColor
                                    : (root.quote.tickDirection < 0 ? root.downColor : root.textPrimary)

                                Behavior on color {
                                    ColorAnimation { duration: root.quote.tickDirection !== 0 ? 100 : 450 }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 3

                                MaterialSymbol {
                                    text: !root.hasPrice ? "show_chart" : (root.isPositive ? "trending_up" : "trending_down")
                                    iconSize: 13
                                    color: root.trendColor
                                }

                                StyledText {
                                    text: root.hasPrice ? Stocks.formatPercent(root.displayChangePercent) : "Loading"
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.DemiBold
                                    font.features: ({ "tnum": 1 })
                                    color: root.trendColor
                                }
                            }
                        }
                    }
                }
            }

            // 1x2 Sleek Horizontal Ticker Card (single or 2-3 live mini rows)
            Component {
                id: oneByTwoContent
                Item {
                    anchors { fill: parent; margins: 10 }

                    // Multi-stock compact list (2-3 stocks with live sparklines)
                    ColumnLayout {
                        visible: root.multiMode
                        anchors.fill: parent
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            LivePill { compact: true }
                            StyledText {
                                Layout.fillWidth: true
                                text: `${root.selectedList.length}/3 Pinned`
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: root.textPrimary
                                opacity: 0.72
                            }
                            CircleIconBtn {
                                icon: "refresh"
                                btnSize: 20
                                spinning: Stocks.refreshing
                                onClicked: Stocks.refreshNow()
                            }
                            CircleIconBtn {
                                icon: "search"
                                btnSize: 20
                                claimKeyboardFocus: true
                                onClicked: root.toggleSwitcher()
                            }
                        }

                        Repeater {
                            model: root.selectedList
                            delegate: Item {
                                id: mini1x2Row
                                required property string modelData
                                readonly property var q: Stocks.quoteFor(modelData)
                                readonly property var ch: Stocks.chartFor(modelData, "1D")
                                readonly property bool hasP: (q?.price ?? 0) > 0
                                readonly property bool isUp: (q?.change ?? 0) >= 0
                                readonly property color col: !hasP ? Appearance.colors.colPrimary : (isUp ? root.upColor : root.downColor)

                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 6

                                    StyledText {
                                        Layout.preferredWidth: 54
                                        text: Stocks.shortSymbol(mini1x2Row.modelData)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: root.textPrimary
                                        elide: Text.ElideRight
                                    }

                                    StockChart {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        chartData: mini1x2Row.ch
                                        lineColor: mini1x2Row.col
                                        interactive: false
                                        showRefLine: false
                                        rangeKey: "1D"
                                    }

                                    StyledText {
                                        text: mini1x2Row.hasP ? Stocks.formatCompactPrice(mini1x2Row.q.price, mini1x2Row.q.currency) : "--"
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Bold
                                        font.features: ({ "tnum": 1 })
                                        color: mini1x2Row.q.tickDirection > 0
                                            ? root.upColor
                                            : (mini1x2Row.q.tickDirection < 0 ? root.downColor : root.textPrimary)
                                    }

                                    StyledText {
                                        Layout.preferredWidth: 46
                                        horizontalAlignment: Text.AlignRight
                                        text: mini1x2Row.hasP ? Stocks.formatPercent(mini1x2Row.q.changePercent) : ""
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.features: ({ "tnum": 1 })
                                        color: mini1x2Row.col
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: GlobalStates.desktopWidgetKeyboardFocus = true
                                    onClicked: root.toggleSwitcher()
                                }
                            }
                        }
                    }

                    // Single-stock classic 1x2 horizontal card
                    RowLayout {
                        visible: !root.multiMode
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 10

                        ColumnLayout {
                            Layout.preferredWidth: 124
                            Layout.fillHeight: true
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5

                                Rectangle {
                                    implicitWidth: tickerLabel1x2.implicitWidth + 10
                                    implicitHeight: 20
                                    radius: Appearance.rounding.full
                                    color: Appearance.colors.colPrimary

                                    StyledText {
                                        id: tickerLabel1x2
                                        anchors.centerIn: parent
                                        text: Stocks.shortSymbol(Stocks.activeSymbol)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimary
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleSwitcher()
                                    }
                                }

                                LivePill { compact: true }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.quote?.name || Stocks.activeSymbol
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.textPrimary
                                opacity: 0.65
                                elide: Text.ElideRight
                            }

                            Item { Layout.fillHeight: true }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.hasPrice
                                    ? Stocks.formatCompactPrice(root.quote.price, root.quote.currency)
                                    : "--"
                                font.pixelSize: 22
                                font.weight: Font.Bold
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                                color: root.quote.tickDirection > 0
                                    ? root.upColor
                                    : (root.quote.tickDirection < 0 ? root.downColor : root.textPrimary)

                                Behavior on color {
                                    ColorAnimation { duration: root.quote.tickDirection !== 0 ? 100 : 450 }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.hasPrice
                                    ? `${Stocks.formatChange(root.displayChange, "")} (${Stocks.formatPercent(root.displayChangePercent)})`
                                    : (Stocks.lastError || "Syncing...")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                color: root.trendColor
                                elide: Text.ElideRight
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Item { Layout.fillWidth: true }
                                CircleIconBtn {
                                    icon: "refresh"
                                    btnSize: 22
                                    spinning: Stocks.refreshing
                                    onClicked: Stocks.refreshNow()
                                }
                                CircleIconBtn {
                                    icon: "search"
                                    btnSize: 22
                                    onClicked: root.toggleSwitcher()
                                }
                            }

                            StockChart {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                chartData: root.chart
                                lineColor: root.trendColor
                                interactive: false
                                showRefLine: true
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                StyledText {
                                    text: root.quote.dayLow > 0
                                        ? `L ${Stocks.formatCompactPrice(root.quote.dayLow, root.quote.currency)}`
                                        : ""
                                    font.pixelSize: 10
                                    font.features: ({ "tnum": 1 })
                                    color: root.textPrimary
                                    opacity: 0.55
                                }
                                Item { Layout.fillWidth: true }
                                StyledText {
                                    text: root.quote.dayHigh > 0
                                        ? `H ${Stocks.formatCompactPrice(root.quote.dayHigh, root.quote.currency)}`
                                        : ""
                                    font.pixelSize: 10
                                    font.features: ({ "tnum": 1 })
                                    color: root.textPrimary
                                    opacity: 0.55
                                }
                            }
                        }
                    }
                }
            }

            // 2x2 Smart Interactive Card (Multi-Stock Cards OR Detail Chart)
            Component {
                id: twoByTwoContent
                ColumnLayout {
                    anchors { fill: parent; margins: 13 }
                    spacing: 7

                    // MULTI-STOCK OVERVIEW (when 2-3 stocks are pinned & overview active)
                    ColumnLayout {
                        visible: root.multiMode && root.multiOverviewMode
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Live Markets (%1/3)").arg(root.selectedList.length)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Bold
                                color: root.textPrimary
                            }

                            LivePill { compact: true }

                            CircleIconBtn {
                                icon: "show_chart"
                                btnSize: 24
                                onClicked: root.multiOverviewMode = false
                            }

                            CircleIconBtn {
                                icon: "refresh"
                                btnSize: 24
                                spinning: Stocks.refreshing
                                onClicked: Stocks.refreshNow()
                            }

                            CircleIconBtn {
                                icon: "search"
                                btnSize: 24
                                claimKeyboardFocus: true
                                onClicked: root.toggleSwitcher()
                            }
                        }

                        Repeater {
                            model: root.selectedList
                            delegate: Rectangle {
                                id: mRow
                                required property string modelData
                                readonly property string symbol: modelData
                                readonly property var q: Stocks.quoteFor(symbol)
                                readonly property var ch: Stocks.chartFor(symbol, "1D")
                                readonly property bool hasP: (q?.price ?? 0) > 0
                                readonly property bool isUp: (q?.change ?? 0) >= 0
                                readonly property color col: !hasP ? Appearance.colors.colPrimary : (isUp ? root.upColor : root.downColor)

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Appearance.rounding?.normal ?? 14
                                color: mRowMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.14) : root.tileBg
                                border.width: symbol === Stocks.activeSymbol ? 1 : 0
                                border.color: Qt.alpha(Appearance.colors.colPrimary, 0.55)

                                Behavior on color { ColorAnimation { duration: 120 } }

                                MouseArea {
                                    id: mRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openDetailFor(mRow.symbol)
                                }

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 10; rightMargin: 10; topMargin: 6; bottomMargin: 6 }
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.preferredWidth: 74
                                        spacing: -2

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: Stocks.shortSymbol(mRow.symbol)
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.Bold
                                            color: root.tileFg
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: Stocks.marketSessionLabel(mRow.q)
                                            font.pixelSize: 9
                                            color: root.tileFg
                                            opacity: 0.62
                                            elide: Text.ElideRight
                                        }
                                    }

                                    StockChart {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        chartData: mRow.ch
                                        lineColor: mRow.col
                                        interactive: false
                                        showRefLine: false
                                        rangeKey: "1D"
                                    }

                                    ColumnLayout {
                                        spacing: -2

                                        StyledText {
                                            Layout.alignment: Qt.AlignRight
                                            text: mRow.hasP ? Stocks.formatCompactPrice(mRow.q.price, mRow.q.currency) : "--"
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.Bold
                                            font.features: ({ "tnum": 1 })
                                            color: mRow.q.tickDirection > 0
                                                ? root.upColor
                                                : (mRow.q.tickDirection < 0 ? root.downColor : root.tileFg)

                                            Behavior on color {
                                                ColorAnimation { duration: mRow.q.tickDirection !== 0 ? 100 : 450 }
                                            }
                                        }

                                        StyledText {
                                            Layout.alignment: Qt.AlignRight
                                            text: mRow.hasP ? Stocks.formatPercent(mRow.q.changePercent) : "Sync"
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            font.features: ({ "tnum": 1 })
                                            color: mRow.col
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // DETAIL CHART VIEW (single stock OR focused stock from multi-stock)
                    ColumnLayout {
                        visible: !root.multiMode || !root.multiOverviewMode
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 7

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            CircleIconBtn {
                                visible: root.multiMode
                                icon: "grid_view"
                                btnSize: 24
                                onClicked: root.multiOverviewMode = true
                            }

                            Rectangle {
                                implicitWidth: tickerBtn2x2.implicitWidth + 12
                                implicitHeight: 24
                                radius: Appearance.rounding.full
                                color: Appearance.colors.colPrimary

                                RowLayout {
                                    id: tickerBtn2x2
                                    anchors.centerIn: parent
                                    spacing: 3

                                    StyledText {
                                        text: Stocks.shortSymbol(Stocks.activeSymbol)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimary
                                    }
                                    MaterialSymbol {
                                        text: "unfold_more"
                                        iconSize: 13
                                        color: Appearance.colors.colOnPrimary
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleSwitcher()
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.quote?.name || Stocks.activeSymbol
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: root.textPrimary
                                opacity: 0.72
                                elide: Text.ElideRight
                            }

                            LivePill { compact: true }

                            CircleIconBtn {
                                icon: "search"
                                btnSize: 24
                                claimKeyboardFocus: true
                                onClicked: root.toggleSwitcher()
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            StyledText {
                                text: chart2x2.hoverActive
                                    ? Stocks.formatPrice(chart2x2.hoverPrice, root.quote.currency)
                                    : (root.hasPrice ? Stocks.formatPrice(root.quote.price, root.quote.currency) : "--")
                                font.pixelSize: 26
                                font.weight: Font.Bold
                                font.features: ({ "tnum": 1 })
                                color: chart2x2.hoverActive
                                    ? root.textPrimary
                                    : (root.quote.tickDirection > 0
                                        ? root.upColor
                                        : (root.quote.tickDirection < 0 ? root.downColor : root.textPrimary))

                                Behavior on color {
                                    ColorAnimation { duration: root.quote.tickDirection !== 0 ? 100 : 450 }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: -1

                                StyledText {
                                    Layout.fillWidth: true
                                    text: chart2x2.hoverActive
                                        ? `${Stocks.formatChange(chart2x2.hoverChange, "")} (${Stocks.formatPercent(chart2x2.hoverChangePercent)})`
                                        : (root.hasPrice
                                            ? `${Stocks.formatChange(root.displayChange, "")} (${Stocks.formatPercent(root.displayChangePercent)})`
                                            : (Stocks.lastError || "Syncing..."))
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.DemiBold
                                    font.features: ({ "tnum": 1 })
                                    color: chart2x2.hoverActive
                                        ? (chart2x2.hoverChange >= 0 ? root.upColor : root.downColor)
                                        : root.trendColor
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: chart2x2.hoverActive
                                        ? Stocks.formatChartTimestamp(chart2x2.hoverTime, Stocks.activeRange)
                                        : `${Stocks.marketSessionLabel(root.quote)} · ${Stocks.formatUpdatedTime(root.quote.lastUpdateMs)}`
                                    font.pixelSize: 10
                                    font.features: ({ "tnum": 1 })
                                    color: root.textPrimary
                                    opacity: 0.55
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Appearance.rounding?.normal ?? 14
                            color: root.tileBg

                            StockChart {
                                id: chart2x2
                                anchors { fill: parent; margins: 6 }
                                chartData: root.chart
                                lineColor: root.trendColor
                                interactive: true
                                showRefLine: true
                            }

                            StyledText {
                                visible: Stocks.loadingChart && (!root.chart || root.chart.points.length === 0)
                                anchors.centerIn: parent
                                text: "Loading chart..."
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.tileFg
                                opacity: 0.6
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: Stocks.availableRanges
                                delegate: Rectangle {
                                    id: rngPill2x2
                                    required property string modelData
                                    readonly property bool selected: modelData === Stocks.activeRange

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 22
                                    radius: Appearance.rounding.full
                                    color: selected
                                        ? Qt.alpha(root.trendColor, 0.22)
                                        : "transparent"

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: rngPill2x2.modelData
                                        font.pixelSize: 10
                                        font.weight: rngPill2x2.selected ? Font.Bold : Font.Medium
                                        color: rngPill2x2.selected ? root.trendColor : Qt.alpha(root.textPrimary, 0.6)
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Stocks.selectRange(rngPill2x2.modelData)
                                    }
                                }
                            }

                            CircleIconBtn {
                                icon: "refresh"
                                btnSize: 22
                                spinning: Stocks.refreshing
                                onClicked: Stocks.refreshNow()
                            }
                        }

                        WatchlistStrip {
                            Layout.fillWidth: true
                            showPrice: false
                        }
                    }
                }
            }

            // 2x3 Pro Smart Stock Dashboard (Side-by-Side 2-3 Live Cards OR Pro Detail Terminal)
            Component {
                id: twoByThreeContent
                ColumnLayout {
                    anchors { fill: parent; margins: 14 }
                    spacing: 8

                    // MULTI-STOCK SIDE-BY-SIDE BOARD (when 2-3 stocks are pinned & overview active)
                    ColumnLayout {
                        visible: root.multiMode && root.multiOverviewMode
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            MaterialSymbol {
                                text: "candlestick_chart"
                                iconSize: 18
                                color: Appearance.colors.colPrimary
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Live Portfolio (%1/3)").arg(root.selectedList.length)
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Bold
                                color: root.textPrimary
                            }

                            LivePill { compact: true }

                            CircleIconBtn {
                                icon: "show_chart"
                                btnSize: 26
                                onClicked: root.multiOverviewMode = false
                            }

                            CircleIconBtn {
                                icon: "refresh"
                                btnSize: 26
                                spinning: Stocks.refreshing
                                onClicked: Stocks.refreshNow()
                            }

                            CircleIconBtn {
                                icon: "search"
                                btnSize: 26
                                claimKeyboardFocus: true
                                onClicked: root.toggleSwitcher()
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8

                            Repeater {
                                model: root.selectedList
                                delegate: Rectangle {
                                    id: mCol
                                    required property string modelData
                                    readonly property string symbol: modelData
                                    readonly property var q: Stocks.quoteFor(symbol)
                                    readonly property var ch: Stocks.chartFor(symbol, "1D")
                                    readonly property bool hasP: (q?.price ?? 0) > 0
                                    readonly property bool isUp: (q?.change ?? 0) >= 0
                                    readonly property color col: !hasP ? Appearance.colors.colPrimary : (isUp ? root.upColor : root.downColor)

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 1
                                    radius: Appearance.rounding?.normal ?? 14
                                    color: mColMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.14) : root.tileBg
                                    border.width: symbol === Stocks.activeSymbol ? 1.2 : 0
                                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.55)

                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    MouseArea {
                                        id: mColMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openDetailFor(mCol.symbol)
                                    }

                                    ColumnLayout {
                                        anchors { fill: parent; margins: 8 }
                                        spacing: 3

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            Rectangle {
                                                implicitWidth: mColTicker.implicitWidth + 10
                                                implicitHeight: 20
                                                radius: Appearance.rounding.full
                                                color: mCol.symbol === Stocks.activeSymbol
                                                    ? Appearance.colors.colPrimary
                                                    : Qt.alpha(Appearance.colors.colPrimary, 0.2)

                                                StyledText {
                                                    id: mColTicker
                                                    anchors.centerIn: parent
                                                    text: Stocks.shortSymbol(mCol.symbol)
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: mCol.symbol === Stocks.activeSymbol
                                                        ? Appearance.colors.colOnPrimary
                                                        : Appearance.colors.colPrimary
                                                }
                                            }

                                            Item { Layout.fillWidth: true }

                                            MaterialSymbol {
                                                text: !mCol.hasP ? "show_chart" : (mCol.isUp ? "trending_up" : "trending_down")
                                                iconSize: 15
                                                color: mCol.col
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: mCol.q?.name && mCol.q.name !== mCol.symbol ? mCol.q.name : Stocks.marketSessionLabel(mCol.q)
                                            font.pixelSize: 10
                                            color: root.tileFg
                                            opacity: 0.62
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: mCol.hasP ? Stocks.formatCompactPrice(mCol.q.price, mCol.q.currency) : "--"
                                            font.pixelSize: root.selectedList.length === 3 ? 17 : 22
                                            font.weight: Font.Bold
                                            font.features: ({ "tnum": 1 })
                                            elide: Text.ElideRight
                                            color: mCol.q.tickDirection > 0
                                                ? root.upColor
                                                : (mCol.q.tickDirection < 0 ? root.downColor : root.tileFg)

                                            Behavior on color {
                                                ColorAnimation { duration: mCol.q.tickDirection !== 0 ? 100 : 450 }
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: mCol.hasP
                                                ? `${Stocks.formatChange(mCol.q.change, "")} (${Stocks.formatPercent(mCol.q.changePercent)})`
                                                : "Syncing..."
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            font.features: ({ "tnum": 1 })
                                            color: mCol.col
                                            elide: Text.ElideRight
                                        }

                                        StockChart {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            chartData: mCol.ch
                                            lineColor: mCol.col
                                            interactive: false
                                            showRefLine: true
                                            rangeKey: "1D"
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            StyledText {
                                                text: Stocks.marketSessionLabel(mCol.q)
                                                font.pixelSize: 9
                                                color: root.tileFg
                                                opacity: 0.55
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            StyledText {
                                                text: Stocks.formatUpdatedTime(mCol.q.lastUpdateMs)
                                                font.pixelSize: 9
                                                font.features: ({ "tnum": 1 })
                                                color: root.tileFg
                                                opacity: 0.55
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        WatchlistStrip {
                            Layout.fillWidth: true
                            showPrice: true
                        }
                    }

                    // PRO DETAIL TERMINAL (single stock OR focused stock from multi-stock)
                    ColumnLayout {
                        visible: !root.multiMode || !root.multiOverviewMode
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            CircleIconBtn {
                                visible: root.multiMode
                                icon: "grid_view"
                                btnSize: 26
                                onClicked: root.multiOverviewMode = true
                            }

                            Rectangle {
                                implicitWidth: tickerBtn2x3.implicitWidth + 14
                                implicitHeight: 26
                                radius: Appearance.rounding.full
                                color: Appearance.colors.colPrimary

                                RowLayout {
                                    id: tickerBtn2x3
                                    anchors.centerIn: parent
                                    spacing: 4

                                    MaterialSymbol {
                                        text: !root.hasPrice ? "show_chart" : (root.isPositive ? "trending_up" : "trending_down")
                                        iconSize: 14
                                        color: Appearance.colors.colOnPrimary
                                    }
                                    StyledText {
                                        text: Stocks.shortSymbol(Stocks.activeSymbol)
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimary
                                    }
                                    MaterialSymbol {
                                        text: "unfold_more"
                                        iconSize: 14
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
                                    color: root.textPrimary
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: [root.quote?.exchange, root.quote?.currency].filter(Boolean).join(" · ") || "Live Market"
                                    font.pixelSize: 10
                                    color: root.textPrimary
                                    opacity: 0.55
                                    elide: Text.ElideRight
                                }
                            }

                            LivePill { compact: false }

                            CircleIconBtn {
                                icon: "refresh"
                                btnSize: 26
                                spinning: Stocks.refreshing
                                onClicked: Stocks.refreshNow()
                            }

                            CircleIconBtn {
                                icon: "search"
                                btnSize: 26
                                claimKeyboardFocus: true
                                onClicked: root.toggleSwitcher()
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    StyledText {
                                        text: chart2x3.hoverActive
                                            ? Stocks.formatPrice(chart2x3.hoverPrice, root.quote.currency)
                                            : (root.hasPrice ? Stocks.formatPrice(root.quote.price, root.quote.currency) : "--")
                                        font.pixelSize: 28
                                        font.weight: Font.Bold
                                        font.features: ({ "tnum": 1 })
                                        color: chart2x3.hoverActive
                                            ? root.textPrimary
                                            : (root.quote.tickDirection > 0
                                                ? root.upColor
                                                : (root.quote.tickDirection < 0 ? root.downColor : root.textPrimary))

                                        Behavior on color {
                                            ColorAnimation { duration: root.quote.tickDirection !== 0 ? 100 : 450 }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: -1

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: chart2x3.hoverActive
                                                ? `${Stocks.formatChange(chart2x3.hoverChange, "")} (${Stocks.formatPercent(chart2x3.hoverChangePercent)})`
                                                : (root.hasPrice
                                                    ? `${Stocks.formatChange(root.displayChange, "")} (${Stocks.formatPercent(root.displayChangePercent)})`
                                                    : (Stocks.lastError || "Syncing..."))
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.DemiBold
                                            font.features: ({ "tnum": 1 })
                                            color: chart2x3.hoverActive
                                                ? (chart2x3.hoverChange >= 0 ? root.upColor : root.downColor)
                                                : root.trendColor
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: chart2x3.hoverActive
                                                ? Stocks.formatChartTimestamp(chart2x3.hoverTime, Stocks.activeRange)
                                                : (Stocks.activeRange === "1D"
                                                    ? `Today · ${Stocks.formatUpdatedTime(root.quote.lastUpdateMs)}`
                                                    : `${Stocks.activeRange} Change`)
                                            font.pixelSize: 10
                                            font.features: ({ "tnum": 1 })
                                            color: root.textPrimary
                                            opacity: 0.55
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Appearance.rounding?.normal ?? 14
                                    color: root.tileBg

                                    StockChart {
                                        id: chart2x3
                                        anchors { fill: parent; margins: 7 }
                                        chartData: root.chart
                                        lineColor: root.trendColor
                                        interactive: true
                                        showRefLine: true
                                    }

                                    StyledText {
                                        visible: Stocks.loadingChart && (!root.chart || root.chart.points.length === 0)
                                        anchors.centerIn: parent
                                        text: "Loading chart..."
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: root.tileFg
                                        opacity: 0.6
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    Repeater {
                                        model: Stocks.availableRanges
                                        delegate: Rectangle {
                                            id: rngPill2x3
                                            required property string modelData
                                            readonly property bool selected: modelData === Stocks.activeRange

                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 22
                                            radius: Appearance.rounding.full
                                            color: selected
                                                ? Qt.alpha(root.trendColor, 0.22)
                                                : "transparent"

                                            StyledText {
                                                anchors.centerIn: parent
                                                text: rngPill2x3.modelData
                                                font.pixelSize: 10
                                                font.weight: rngPill2x3.selected ? Font.Bold : Font.Medium
                                                color: rngPill2x3.selected ? root.trendColor : Qt.alpha(root.textPrimary, 0.6)
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: Stocks.selectRange(rngPill2x3.modelData)
                                            }
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.preferredWidth: 152
                                Layout.fillHeight: true
                                spacing: 6

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 68
                                    radius: Appearance.rounding?.normal ?? 12
                                    color: root.tileBg

                                    ColumnLayout {
                                        anchors { fill: parent; margins: 8 }
                                        spacing: 6

                                        RangeBar {
                                            Layout.fillWidth: true
                                            title: "Day"
                                            low: root.quote.dayLow
                                            high: root.quote.dayHigh
                                            current: root.quote.price
                                            currency: root.quote.currency
                                            accent: root.trendColor
                                        }

                                        RangeBar {
                                            Layout.fillWidth: true
                                            title: "52W"
                                            low: root.quote.week52Low
                                            high: root.quote.week52High
                                            current: root.quote.price
                                            currency: root.quote.currency
                                            accent: Appearance.colors.colPrimary
                                        }
                                    }
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    columns: 2
                                    rowSpacing: 6
                                    columnSpacing: 6

                                    MetricTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        icon: "history"
                                        label: "Prev"
                                        value: Stocks.formatCompactPrice(root.quote.previousClose, root.quote.currency)
                                    }

                                    MetricTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        icon: "wb_twilight"
                                        label: "Open"
                                        value: Stocks.formatCompactPrice(root.quote.open, root.quote.currency)
                                    }

                                    MetricTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        icon: "bar_chart"
                                        label: "Vol"
                                        value: Stocks.formatVolume(root.quote.volume)
                                    }

                                    MetricTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        icon: "bolt"
                                        label: "Tick"
                                        value: Stocks.formatUpdatedTime(root.quote.lastUpdateMs)
                                    }
                                }
                            }
                        }

                        WatchlistStrip {
                            Layout.fillWidth: true
                            showPrice: true
                        }
                    }
                }
            }

            // BACK FACE: Smart Stock Search & Multi-Stock Manager (up to 3)
            FocusScope {
                id: switcherScope
                anchors.fill: parent
                visible: root.showingSwitcher
                focus: root.showingSwitcher

                // Capture early keystrokes if a key lands before TextInput finishes taking focus
                Keys.onPressed: (event) => {
                    if (!root.showingSwitcher) return
                    if (event.key === Qt.Key_Escape) {
                        event.accepted = true
                        root.toggleSwitcher()
                        return
                    }
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        event.accepted = true
                        root.submitSearch()
                        return
                    }
                    if (!searchInput.activeFocus) {
                        root.ensureSearchFocus()
                        if (event.key === Qt.Key_Backspace && searchInput.text.length > 0) {
                            searchInput.text = searchInput.text.slice(0, -1)
                            event.accepted = true
                        } else if (event.text && event.text.length > 0 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                            searchInput.text += event.text
                            searchInput.cursorPosition = searchInput.text.length
                            event.accepted = true
                        }
                    }
                }

                // Full-card click absorber: prevents clicks on switcher padding/headers from
                // bubbling up to AbstractWidget.onPressed -> WidgetCanvas.forceActiveFocus().
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPressed: (mouse) => {
                        mouse.accepted = true
                        root.ensureSearchFocus()
                    }
                }

                ColumnLayout {
                    id: switcherPage
                    anchors { fill: parent; margins: 13 }
                    spacing: 7

                    // Search bar header + Done button
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            radius: Appearance.rounding.full
                            color: Appearance.colors.colSurfaceContainerLow ?? ColorUtils.transparentize(Appearance.colors.colLayer0, 0.5)
                            border.width: searchInput.activeFocus ? 1.5 : 1
                            border.color: searchInput.activeFocus
                                ? Appearance.colors.colPrimary
                                : Qt.alpha(root.textPrimary, 0.16)

                            // Declared BEFORE RowLayout so TextInput & clear button sit above it in z-order.
                            // Accepts presses on box padding/icon so they never bubble to AbstractWidget.
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.IBeamCursor
                                onPressed: (mouse) => {
                                    mouse.accepted = true
                                    root.ensureSearchFocus()
                                    searchInput.cursorPosition = searchInput.text.length
                                }
                            }

                            RowLayout {
                                anchors {
                                    fill: parent
                                    leftMargin: 10
                                    rightMargin: 6
                                }
                                spacing: 6

                                MaterialSymbol {
                                    text: Stocks.searching ? "progress_activity" : "search"
                                    iconSize: 16
                                    color: Appearance.colors.colPrimary
                                }

                                TextInput {
                                    id: searchInput
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: Appearance.colors.colOnLayer0
                                    selectionColor: Appearance.colors.colPrimary
                                    selectedTextColor: Appearance.colors.colOnPrimary
                                    selectByMouse: true
                                    activeFocusOnPress: true
                                    focus: true
                                    inputMethodHints: Qt.ImhNoPredictiveText
                                    clip: true
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: Appearance.font.pixelSize.small

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: searchInput.text.length === 0
                                        text: Translation.tr("Search ticker, bStock (NVDAB)...")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colOnLayer0
                                        opacity: 0.45
                                    }

                                    onActiveFocusChanged: {
                                        if (activeFocus && root.showingSwitcher && !GlobalStates.screenLocked) {
                                            GlobalStates.desktopWidgetKeyboardFocus = true
                                        }
                                    }
                                    onTextChanged: Stocks.search(text)
                                    Keys.onReturnPressed: root.submitSearch()
                                    Keys.onEnterPressed: root.submitSearch()
                                    Keys.onEscapePressed: root.toggleSwitcher()
                                }

                                Rectangle {
                                    visible: searchInput.text.length > 0
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24
                                    radius: Appearance.rounding.full
                                    color: clearSearchMouse.containsMouse
                                        ? Qt.alpha(Appearance.colors.colOnLayer0, 0.14)
                                        : "transparent"

                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "close"
                                        iconSize: 15
                                        color: Appearance.colors.colOnLayer0
                                        opacity: 0.72
                                    }

                                    MouseArea {
                                        id: clearSearchMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            searchInput.text = ""
                                            Stocks.clearSearch()
                                            root.ensureSearchFocus()
                                        }
                                    }
                                }
                            }
                        }

                        // Clear Done button to close switcher after picking 1-3 stocks
                        Rectangle {
                            Layout.preferredHeight: 32
                            implicitWidth: doneBtnRow.implicitWidth + 16
                            radius: Appearance.rounding.full
                            color: doneBtnMouse.containsMouse
                                ? Qt.lighter(Appearance.colors.colPrimary, 1.08)
                                : Appearance.colors.colPrimary

                            RowLayout {
                                id: doneBtnRow
                                anchors.centerIn: parent
                                spacing: 4

                                MaterialSymbol {
                                    text: "check"
                                    iconSize: 15
                                    color: Appearance.colors.colOnPrimary
                                }

                                StyledText {
                                    visible: card.width >= 320
                                    text: Translation.tr("Done")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnPrimary
                                }
                            }

                            MouseArea {
                                id: doneBtnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSwitcher()
                            }
                        }
                    }

                    // Active Selected Stocks Bar (Up to 3 stocks simultaneously in Bar & Widget)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        MaterialSymbol {
                            text: "keep"
                            iconSize: 13
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            text: `${root.selectedList.length}/3`
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: root.textPrimary
                            opacity: 0.78
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 24
                            contentWidth: pinnedRow.implicitWidth
                            contentHeight: height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            flickableDirection: Flickable.HorizontalFlick

                            RowLayout {
                                id: pinnedRow
                                height: parent.height
                                spacing: 4

                                Repeater {
                                    model: root.selectedList
                                    delegate: Rectangle {
                                        id: pinChipW
                                        required property string modelData
                                        readonly property bool canRemove: root.selectedList.length > 1
                                        Layout.preferredHeight: 24
                                        implicitWidth: pinChipWRow.implicitWidth + 12
                                        radius: Appearance.rounding.full
                                        color: (canRemove && pinChipWMouse.containsMouse)
                                            ? Appearance.colors.colError
                                            : Appearance.colors.colPrimary

                                        Behavior on color { ColorAnimation { duration: 110 } }

                                        RowLayout {
                                            id: pinChipWRow
                                            anchors.centerIn: parent
                                            spacing: 3

                                            StyledText {
                                                text: Stocks.shortSymbol(pinChipW.modelData)
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: (pinChipW.canRemove && pinChipWMouse.containsMouse)
                                                    ? Appearance.colors.colOnError
                                                    : Appearance.colors.colOnPrimary
                                            }

                                            MaterialSymbol {
                                                visible: pinChipW.canRemove
                                                text: "close"
                                                iconSize: 12
                                                color: pinChipWMouse.containsMouse
                                                    ? Appearance.colors.colOnError
                                                    : Appearance.colors.colOnPrimary
                                            }
                                        }

                                        // Entire chip acts as generous hit target for unpinning
                                        MouseArea {
                                            id: pinChipWMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: pinChipW.canRemove ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: {
                                                if (pinChipW.canRemove) {
                                                    root.togglePinSymbol(pinChipW.modelData)
                                                } else {
                                                    root.ensureSearchFocus()
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: root.selectedList.length < 3
                                    Layout.preferredHeight: 22
                                    implicitWidth: slotHintText.implicitWidth + 12
                                    radius: Appearance.rounding.full
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)

                                    StyledText {
                                        id: slotHintText
                                        anchors.centerIn: parent
                                        text: Translation.tr("+%1 slot%2").arg(3 - root.selectedList.length).arg(3 - root.selectedList.length === 1 ? "" : "s")
                                        font.pixelSize: 9
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colPrimary
                                    }
                                }
                            }
                        }
                    }

                    // Live Search Results (when typing)
                    StyledListView {
                        id: searchResultsList
                        visible: searchInput.text.trim().length > 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 5
                        focus: false
                        activeFocusOnTab: false
                        animateAppearance: false
                        model: Stocks.searchResults

                        delegate: Rectangle {
                            id: resultRow
                            required property var modelData
                            readonly property bool isPinned: root.selectedList.includes(modelData.symbol)

                            width: searchResultsList.width
                            height: 42
                            radius: Appearance.rounding.small
                            color: resultRow.isPinned
                                ? Qt.alpha(Appearance.colors.colPrimary, 0.16)
                                : ((resultMainMouse.containsMouse || resPinMouse.containsMouse)
                                    ? Qt.alpha(Appearance.colors.colPrimary, 0.14)
                                    : root.tileBg)
                            border.width: resultRow.isPinned ? 1 : 0
                            border.color: Qt.alpha(Appearance.colors.colPrimary, 0.5)

                            Behavior on color { ColorAnimation { duration: 100 } }

                            // Non-overlapping sibling regions: left main area + right labeled Add/Added pill
                            RowLayout {
                                anchors { fill: parent; leftMargin: 8; rightMargin: 6 }
                                spacing: 6

                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 7

                                        MaterialSymbol {
                                            text: resultRow.isPinned ? "check_circle" : "add_circle_outline"
                                            iconSize: 16
                                            color: resultRow.isPinned
                                                ? Appearance.colors.colPrimary
                                                : Qt.alpha(root.tileFg, 0.55)
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: -1

                                            RowLayout {
                                                spacing: 6
                                                StyledText {
                                                    text: resultRow.modelData.symbol
                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                    font.weight: Font.Bold
                                                    color: root.tileFg
                                                }
                                                StyledText {
                                                    visible: (resultRow.modelData.exchange || resultRow.modelData.type).length > 0
                                                    text: [resultRow.modelData.exchange, resultRow.modelData.type].filter(Boolean).join(" · ")
                                                    font.pixelSize: 10
                                                    color: root.tileFg
                                                    opacity: 0.55
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: resultRow.modelData.name
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                color: root.tileFg
                                                opacity: 0.72
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: resultMainMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.togglePinSymbol(resultRow.modelData.symbol)
                                    }
                                }

                                Rectangle {
                                    Layout.preferredHeight: 26
                                    implicitWidth: resPinRow.implicitWidth + 12
                                    radius: Appearance.rounding.full
                                    color: resultRow.isPinned
                                        ? Appearance.colors.colPrimary
                                        : (resPinMouse.containsMouse
                                            ? Qt.alpha(Appearance.colors.colPrimary, 0.3)
                                            : Qt.alpha(Appearance.colors.colPrimary, 0.18))

                                    RowLayout {
                                        id: resPinRow
                                        anchors.centerIn: parent
                                        spacing: 3

                                        MaterialSymbol {
                                            text: resultRow.isPinned ? "check" : "add"
                                            iconSize: 13
                                            color: resultRow.isPinned ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                                        }

                                        StyledText {
                                            text: resultRow.isPinned
                                                ? Translation.tr("Pinned")
                                                : (root.selectedList.length >= 3 ? Translation.tr("Swap") : Translation.tr("Add"))
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: resultRow.isPinned ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                                        }
                                    }

                                    MouseArea {
                                        id: resPinMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.togglePinSymbol(resultRow.modelData.symbol)
                                    }
                                }
                            }
                        }

                        footer: Item {
                            width: searchResultsList.width
                            height: (!Stocks.searching && searchInput.text.trim().length > 0) ? 44 : 0
                            visible: height > 0

                            Rectangle {
                                anchors { fill: parent; topMargin: 4 }
                                radius: Appearance.rounding.small
                                color: directLoadMouse.containsMouse
                                    ? Qt.alpha(Appearance.colors.colPrimary, 0.24)
                                    : Qt.alpha(Appearance.colors.colPrimary, 0.14)

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                                    spacing: 6

                                    MaterialSymbol {
                                        text: "bolt"
                                        iconSize: 16
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Add \"%1\" directly").arg(searchInput.text.trim().toUpperCase())
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: root.textPrimary
                                        elide: Text.ElideRight
                                    }
                                    MaterialSymbol {
                                        text: "add_circle"
                                        iconSize: 16
                                        color: Appearance.colors.colPrimary
                                    }
                                }

                                MouseArea {
                                    id: directLoadMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        const sym = Stocks.normalizeSymbol(searchInput.text.trim())
                                        if (sym) root.addFromSearch(sym)
                                    }
                                }
                            }
                        }
                    }

                    // Watchlist + Quick Presets (when search input is empty)
                    Flickable {
                        id: watchlistFlick
                        visible: searchInput.text.trim().length === 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        focus: false
                        activeFocusOnTab: false
                        contentWidth: width
                        contentHeight: watchlistCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        TouchpadScrollArea { flickable: watchlistFlick }

                        ColumnLayout {
                            id: watchlistCol
                            width: watchlistFlick.width
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Tap stocks to pin up to 3 (%1/3)").arg(root.selectedList.length)
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: root.textPrimary
                                opacity: 0.65
                            }

                            Repeater {
                                model: Stocks.watchlist
                                delegate: Rectangle {
                                    id: wlRow
                                    required property string modelData
                                    readonly property var q: Stocks.quoteFor(modelData)
                                    readonly property bool isPinned: root.selectedList.includes(modelData)
                                    readonly property bool hasP: (q?.price ?? 0) > 0
                                    readonly property bool isUp: (q?.change ?? 0) >= 0

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 40
                                    radius: Appearance.rounding.small
                                    color: wlRow.isPinned
                                        ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                        : (wlMainMouse.containsMouse ? Qt.alpha(Appearance.colors.colPrimary, 0.14) : root.tileBg)
                                    border.width: wlRow.isPinned ? 1 : 0
                                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.65)

                                    Behavior on color { ColorAnimation { duration: 110 } }

                                    // Non-overlapping sibling regions: main toggle area + right delete button
                                    RowLayout {
                                        anchors { fill: parent; leftMargin: 8; rightMargin: 6 }
                                        spacing: 6

                                        Item {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true

                                            RowLayout {
                                                anchors.fill: parent
                                                spacing: 7

                                                MaterialSymbol {
                                                    text: wlRow.isPinned ? "check_circle" : "add_circle_outline"
                                                    iconSize: 16
                                                    color: wlRow.isPinned
                                                        ? Appearance.colors.colPrimary
                                                        : Qt.alpha(root.tileFg, 0.55)
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: -2

                                                    StyledText {
                                                        text: wlRow.modelData
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.Bold
                                                        color: root.tileFg
                                                    }

                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        text: wlRow.q?.name || wlRow.modelData
                                                        font.pixelSize: 10
                                                        color: root.tileFg
                                                        opacity: 0.62
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                ColumnLayout {
                                                    spacing: -2
                                                    Layout.alignment: Qt.AlignVCenter

                                                    StyledText {
                                                        Layout.alignment: Qt.AlignRight
                                                        text: wlRow.hasP
                                                            ? Stocks.formatCompactPrice(wlRow.q.price, wlRow.q.currency)
                                                            : "--"
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.Bold
                                                        font.features: ({ "tnum": 1 })
                                                        color: root.tileFg
                                                    }

                                                    StyledText {
                                                        Layout.alignment: Qt.AlignRight
                                                        visible: wlRow.hasP
                                                        text: Stocks.formatPercent(wlRow.q.changePercent)
                                                        font.pixelSize: 10
                                                        font.weight: Font.DemiBold
                                                        font.features: ({ "tnum": 1 })
                                                        color: wlRow.isUp ? root.upColor : root.downColor
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: wlMainMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.togglePinSymbol(wlRow.modelData)
                                            }
                                        }

                                        Rectangle {
                                            visible: Stocks.watchlist.length > 1
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24
                                            radius: Appearance.rounding.full
                                            color: delMouse.containsMouse ? Qt.alpha(Appearance.colors.colError, 0.25) : "transparent"

                                            MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "close"
                                                iconSize: 14
                                                color: delMouse.containsMouse ? Appearance.colors.colError : root.tileFg
                                                opacity: delMouse.containsMouse ? 1.0 : 0.65
                                            }

                                            MouseArea {
                                                id: delMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    Stocks.removeWatchlistSymbol(wlRow.modelData)
                                                    Qt.callLater(() => root.ensureSearchFocus())
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Quick Add Popular Stocks
                            StyledText {
                                Layout.topMargin: 4
                                text: Translation.tr("Quick Add")
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: root.textPrimary
                                opacity: 0.6
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 5

                                Repeater {
                                    model: Stocks.popularPresets.filter(p => !Stocks.watchlist.includes(p.symbol))
                                    delegate: Rectangle {
                                        id: presetChip
                                        required property var modelData
                                        readonly property bool isPinned: root.selectedList.includes(modelData.symbol)
                                        implicitWidth: presetRow.implicitWidth + 12
                                        implicitHeight: 24
                                        radius: Appearance.rounding.full
                                        color: presetChip.isPinned
                                            ? Appearance.colors.colPrimary
                                            : (presetMouse.containsMouse
                                                ? Qt.alpha(Appearance.colors.colPrimary, 0.24)
                                                : root.tileBg)

                                        RowLayout {
                                            id: presetRow
                                            anchors.centerIn: parent
                                            spacing: 3
                                            MaterialSymbol {
                                                text: presetChip.isPinned ? "check" : "add"
                                                iconSize: 12
                                                color: presetChip.isPinned ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                                            }
                                            StyledText {
                                                text: Stocks.shortSymbol(presetChip.modelData.symbol)
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                                color: presetChip.isPinned ? Appearance.colors.colOnPrimary : root.tileFg
                                            }
                                        }

                                        MouseArea {
                                            id: presetMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.togglePinSymbol(presetChip.modelData.symbol)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ResizeHandler {
                anchorItem: card
                hoverActive: root.containsMouse
                locked: Config.options.background.widgetsLocked || root.showingSwitcher
                currentWidth: root.widgetWidth
                resizeMode: "diagonal"
                onResizedXY: (dx, dy, startWidth) => { root.sizeMode = root.modeForDrag(dx, dy, startWidth) }
                onResizeFinished: {
                    root.resizeStartMode = ""
                    root.configEntry.sizeMode = root.sizeMode
                }
            }
        }
    }
}
